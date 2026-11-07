import CoreGraphics

/// The arrangement of the current workspace. It is applied once: no window event updates it.
/// While every arranged window still stands in its slot, the arrangement is intact. A maximize
/// of a window of an intact arrangement sends it back to its slot. In an intact tall, a resize
/// or a move of an arranged window changes the arrangement instead of the window alone. In any
/// other layout, it drops the arrangement and acts on the window alone.
final class ArrangedWindows {
    private let desktop: any Desktop
    private let windowSystem: WindowSystem
    private let workspaces: Workspaces
    private let placement: WindowPlacement
    private let log: LogChannel

    /// The smallest size each window kept when given a smaller slot. The AX API does not
    /// report a minimum size, so it is learned from the windows that refuse one.
    private var minimumSizes: [CGWindowID: CGSize] = [:]
    /// The size each window kept when given a slot it does not cover, as a fixed-size window does.
    private var fixedSizes: [CGWindowID: CGSize] = [:]

    init(
        desktop: any Desktop,
        windowSystem: WindowSystem,
        workspaces: Workspaces,
        placement: WindowPlacement,
        log: LogChannel = Log.engine
    ) {
        self.desktop = desktop
        self.windowSystem = windowSystem
        self.workspaces = workspaces
        self.placement = placement
        self.log = log
    }

    /// Puts every window of an intact arrangement in `layout` back where it was before, else
    /// arranges the windows on screen around `focused` in `layout`. The windows of an intact
    /// arrangement in another layout are arranged from where they were before it.
    func arrange(_ layout: Layout, around focused: WindowSnapshot) {
        let current = workspaces.current
        let intact = intact()

        if let intact, type(of: intact).layout == layout {
            log.info("restoring the arrangement of workspace \(current)")
            restore(intact)
            return
        }

        let arrangement = layout.arrangement.init(around: focused.id, frames: frames(around: focused, before: intact))
        log.info("arranging workspace \(current) \(layout.rawValue): \(arrangement.windowIds)")

        // Each pass that moves a window learns a minimum size or a fixed size, so a pass per
        // window is enough. A window a pass leaves out goes back where it was.
        let workArea = desktop.workArea
        var placed: (any Arrangement)?
        for _ in 0 ... arrangement.windowIds.count {
            guard let fitted = arrangement.fitted(
                to: minimumSizes,
                fixedSizes: fixedSizes,
                within: workArea.filled,
                gap: workArea.spacing,
                floor: floor
            ) else {
                log.info("arrange dropped: the windows do not fit the screen: \(self.sizes(of: arrangement))")
                if let placed { restore(placed) }
                return
            }

            let previous = placed ?? intact
            restoreFrames(of: previous?.windowIds.filter { !fitted.windowIds.contains($0) } ?? [])
            workspaces.arrange(fitted, in: current)
            if place(fitted, replacing: previous) { return }
            placed = fitted
        }
        log.info("arrange left with a window short of its slot after a pass per window: \(arrangement.windowIds)")
    }

    /// Drops what arrange learned of the window's size. A window that comes back under the
    /// same id after a destroy, as the Music player does, can come back at another size.
    func forget(_ windowId: CGWindowID) {
        minimumSizes[windowId] = nil
        fixedSizes[windowId] = nil
    }

    func resize(_ focused: WindowSnapshot, _ change: Resize.Change) -> Bool {
        changeArrangement(of: focused, "resize \(change.rawValue)") { tall, workArea in
            let resize = Resize(change: change, points: workArea.spacing)
            return tall.resizing(focused.id, resize, within: workArea.filled, gap: workArea.spacing)
        }
    }

    /// The column edge moves when the minimum width of a window that changes column needs it.
    func swap(_ focused: WindowSnapshot, _ direction: Direction) -> Bool {
        changeArrangement(of: focused, "swap \(direction.rawValue)") { tall, workArea in
            guard let swapped = tall.swapping(focused.id, direction, within: workArea.filled, gap: workArea.spacing) else { return nil }
            return swapped.fitted(to: minimumSizes, within: workArea.filled, gap: workArea.spacing, floor: floor) ?? swapped
        }
    }

    /// - Returns: `false` unless the window is maximized out of an intact arrangement, which
    ///   leaves the maximize to restore the window alone. A slot that is the maximized frame,
    ///   as a tall of one window has, leaves the maximize to the window too.
    func returnToSlot(_ focused: WindowSnapshot) -> Bool {
        guard desktop.isMaximized(focused.frame),
              let arrangement = intact(ignoring: focused.id),
              let index = arrangement.windowIds.firstIndex(of: focused.id)
        else { return false }

        let slot = slots(of: arrangement)[index]
        guard !desktop.isMaximized(slot) else { return false }

        placement.reframe([FrameRequest(windowId: focused.id, change: .arrange(into: slot))])
        return true
    }

    /// The arrangement of the current workspace when each window, or a tab of its group, stands
    /// in its slot. The tab shown takes the place of the window recorded. An arrangement that
    /// covers every window also needs no other window of the workspace on screen.
    private func intact(ignoring ignored: CGWindowID? = nil) -> (any Arrangement)? {
        let current = workspaces.current
        guard let arrangement = workspaces.arranged(in: current) else { return nil }

        let workArea = desktop.workArea
        var shown: [CGWindowID] = []
        for (windowId, slot) in zip(arrangement.windowIds, slots(of: arrangement)) {
            let tabs = workspaces.tabGroupMembers(of: windowId)
                .filter { workspaces.workspace(for: $0) == current && !placement.isParked($0) }
            guard let (tabId, frame) = windowSystem.frames(of: tabs).first,
                  tabId == ignored || workArea.fills(frame, slot)
            else { return nil }

            shown.append(tabId)
        }

        if type(of: arrangement).coversEveryWindow {
            let others = Set(workspaces.windowIds(in: current)).subtracting(shown).filter { !placement.isParked($0) }
            guard !windowSystem.showsAny(others) else { return nil }
        }

        var intact = arrangement
        intact.windowIds = shown
        return intact
    }

    /// Records the change and moves the windows whose slot changed. A change is dropped when a
    /// slot is smaller than a known minimum size, and undone when a window does not take its
    /// new slot: a larger window would cover its neighbour.
    /// - Returns: `false` when the window is not part of an intact tall, which leaves the action
    ///   to the window alone.
    private func changeArrangement(of focused: WindowSnapshot, _ action: String, _ change: (Tall, WorkArea) -> Tall?) -> Bool {
        guard let arrangement = intact(), arrangement.windowIds.contains(focused.id) else { return false }
        guard let tall = arrangement as? Tall else {
            log.info("\(action) drops the \(type(of: arrangement).layout.rawValue) arrangement of workspace \(self.workspaces.current)")
            workspaces.arrange(nil, in: workspaces.current)
            return false
        }

        let workArea = desktop.workArea
        guard let changed = change(tall, workArea) else {
            log.info("\(action) dropped: no arranged window that way")
            return true
        }
        guard changed.fits(minimumSizes, within: workArea.filled, gap: workArea.spacing, floor: floor) else {
            log.info("\(action) dropped: a slot is smaller than the minimum size of its window")
            return true
        }

        workspaces.arrange(changed, in: workspaces.current)
        if place(changed, replacing: tall) {
            log.info("\(action) in the arrangement \(focused.logDescription)")
            return true
        }

        log.info("\(action) undone")
        workspaces.arrange(tall, in: workspaces.current)
        place(tall, replacing: changed)
        return true
    }

    /// The windows on screen in the current workspace, each window of `arrangement` at the frame
    /// it had before it.
    private func frames(around focused: WindowSnapshot, before arrangement: (any Arrangement)?) -> [CGWindowID: CGRect] {
        let others = workspaces.windowIds(in: workspaces.current).filter { $0 != focused.id && !placement.isParked($0) }
        var frames = windowSystem.frames(of: others)
        frames[focused.id] = focused.frame
        for windowId in arrangement?.windowIds ?? [] {
            frames[windowId] = placement.originalFrame(of: windowId) ?? frames[windowId]
        }
        return frames
    }

    private func restore(_ arrangement: any Arrangement) {
        workspaces.arrange(nil, in: workspaces.current)
        restoreFrames(of: arrangement.windowIds)
    }

    private func restoreFrames(of windowIds: [CGWindowID]) {
        placement.reframe(windowIds.compactMap { windowId in
            placement.originalFrame(of: windowId).map { FrameRequest(windowId: windowId, change: .restore($0)) }
        })
    }

    /// - Returns: whether every window took its slot.
    @discardableResult
    private func place(_ arrangement: any Arrangement, replacing previous: (any Arrangement)?) -> Bool {
        let before = previous.map { Dictionary(uniqueKeysWithValues: zip($0.windowIds, slots(of: $0))) } ?? [:]
        let after = zip(arrangement.windowIds, slots(of: arrangement))
        let requests = after.compactMap { windowId, slot in
            before[windowId] == slot ? nil : FrameRequest(windowId: windowId, change: .arrange(into: slot))
        }
        return learnSizes(from: placement.reframe(requests), slots: Dictionary(uniqueKeysWithValues: after))
    }

    /// Records the size of a window that does not cover its slot as fixed, and the size a window
    /// kept on each side where it is larger than its slot as its minimum. A fixed-size window
    /// can be larger than its slot on one side and short of it on the other. Every moved
    /// window is read. The frame is read from the window, not from the on-screen list: that
    /// list is read once per operation, before the move.
    /// - Returns: whether every window took its slot.
    private func learnSizes(from outcomes: [FrameOutcome], slots: [CGWindowID: CGRect]) -> Bool {
        let workArea = desktop.workArea
        let moved = outcomes.compactMap { if case let .filled(windowId, _) = $0 { windowId } else { nil } }
        let frames = windowSystem.readFrames(of: moved)
        var tookSlots = true
        for windowId in moved {
            guard let slot = slots[windowId], let frame = frames[windowId] else { continue }

            guard workArea.fills(frame.intersection(slot), slot) else {
                fixedSizes[windowId] = frame.size
                log.info("id=\(windowId) keeps \(frame.width)x\(frame.height), short of its slot, a fixed size")
                tookSlots = false
                continue
            }

            let kept = sides(of: frame, largerThan: slot)
            guard kept != .zero else { continue }

            let known = minimumSizes[windowId] ?? .zero
            minimumSizes[windowId] = CGSize(width: max(known.width, kept.width), height: max(known.height, kept.height))
            log.info("id=\(windowId) keeps \(frame.width)x\(frame.height), larger than its slot")
            tookSlots = false
        }
        return tookSlots
    }

    private func sizes(of arrangement: any Arrangement) -> String {
        arrangement.windowIds
            .compactMap { windowId in
                if let fixed = fixedSizes[windowId] { return "id=\(windowId) fixed \(fixed.width)x\(fixed.height)" }
                return minimumSizes[windowId].map { "id=\(windowId) minimum \($0.width)x\($0.height)" }
            }
            .joined(separator: ", ")
    }

    /// The width and height of `frame` where they exceed the slot's, else 0. 1pt of room is
    /// left because the window server rounds a fractional slot size.
    private func sides(of frame: CGRect, largerThan slot: CGRect) -> CGSize {
        CGSize(
            width: frame.width > slot.width + 1 ? frame.width : 0,
            height: frame.height > slot.height + 1 ? frame.height : 0
        )
    }

    /// The smallest side a slot keeps for a window with no known minimum size.
    private var floor: CGFloat {
        desktop.workArea.spacing * 4
    }

    private func slots(of arrangement: any Arrangement) -> [CGRect] {
        let workArea = desktop.workArea
        return arrangement.slots(within: workArea.filled, gap: workArea.spacing)
    }
}
