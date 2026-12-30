import CoreGraphics

/// The slots of an `arrange tall`: a main window beside a stack column, as in dwm and xmonad.
struct Tall: Arrangement {
    static let layout = Layout.tall
    static let coversEveryWindow = false
    static let defaultRatio: CGFloat = 0.6

    var windowIds: [CGWindowID]
    private(set) var ratio: CGFloat
    private(set) var stackShares: [CGFloat]
    /// The slot the main window was swapped in from, which a swap of the main window toward
    /// the stack goes back to.
    private(set) var mainCameFrom: Int?

    init(
        windowIds: [CGWindowID],
        ratio: CGFloat = Tall.defaultRatio,
        stackShares: [CGFloat]? = nil,
        mainCameFrom: Int? = nil
    ) {
        let stackCount = max(windowIds.count - 1, 0)
        self.windowIds = windowIds
        self.ratio = ratio
        self.stackShares = stackShares ?? Array(repeating: 1 / CGFloat(stackCount), count: stackCount)
        self.mainCameFrom = mainCameFrom
    }

    init(around focused: CGWindowID, frames: [CGWindowID: CGRect]) {
        let stack = frames
            .filter { $0.key != focused }
            .sorted { ($0.value.midY, $0.value.midX, $0.key) < ($1.value.midY, $1.value.midX, $1.key) }
            .map(\.key)
        self.init(windowIds: [focused] + stack)
    }

    func slots(in area: LayoutArea) -> [CGRect] {
        guard !stackShares.isEmpty else { return [area.bounds] }

        let mainWidth = (area.bounds.width - area.gap) * ratio
        let stackX = area.bounds.minX + mainWidth + area.gap
        let stackWidth = area.bounds.maxX - stackX
        let stackHeight = stackHeight(in: area)

        var y = area.bounds.minY
        let stack = stackShares.map { share in
            let slot = CGRect(x: stackX, y: y, width: stackWidth, height: stackHeight * share)
            y = slot.maxY + area.gap
            return slot
        }

        return [CGRect(x: area.bounds.minX, y: area.bounds.minY, width: mainWidth, height: area.bounds.height)] + stack
    }

    /// Moves the edge the window shares with its neighbour: the main and stack columns for a
    /// width change, the next stack window below for a height change, or above for the bottom one.
    /// - Returns: `nil` when the window has no such neighbour.
    func resizing(_ windowId: CGWindowID, _ resize: Resize, in area: LayoutArea) -> Tall? {
        guard let index = windowIds.firstIndex(of: windowId), !stackShares.isEmpty else { return nil }
        let grown = resize.change == .wider || resize.change == .taller ? resize.points : -resize.points

        var resized = self
        switch resize.change {
        case .wider, .narrower:
            resized.ratio += (index == 0 ? grown : -grown) / (area.bounds.width - area.gap)
        case .taller, .shorter:
            guard index > 0, stackShares.count > 1 else { return nil }
            let own = index - 1
            let neighbour = own + 1 < stackShares.count ? own + 1 : own - 1
            let moved = grown / stackHeight(in: area)
            resized.stackShares[own] += moved
            resized.stackShares[neighbour] -= moved
        }
        return resized
    }

    /// Moves the edges so each window gets at least its minimum size: a window held at its
    /// minimum height gives the rest of the column to the others, by their shares. A window
    /// with no known minimum keeps at least the floor of `area`.
    /// A fixed-size window is left out of the stack, which starts over at the default ratio and
    /// even shares. A fixed-size main window does not fit.
    /// A tall that fits is returned as it is: recomputing its edges can move them by a rounding error.
    /// - Returns: `nil` when the minimums do not fit.
    func fitted(
        to minimums: [CGWindowID: CGSize],
        fixedSizes: [CGWindowID: CGSize] = [:],
        in area: LayoutArea
    ) -> Tall? {
        if let main = windowIds.first, fixedSizes[main] != nil { return nil }

        let resizable = windowIds.filter { fixedSizes[$0] == nil }
        guard resizable.count == windowIds.count else {
            return Tall(windowIds: resizable).fitted(to: minimums, in: area)
        }
        guard !stackShares.isEmpty, !fits(minimums, in: area) else { return self }
        let stack = Array(windowIds.dropFirst())

        let width = area.bounds.width - area.gap
        let mainMinimum = area.minimum(known: minimums[windowIds[0]])
        let stackMinimum = stack.map { area.minimum(known: minimums[$0]).width }.max() ?? area.floor
        guard mainMinimum.width + stackMinimum <= width, mainMinimum.height <= area.bounds.height else { return nil }
        let mainWidth = min(max(width * ratio, mainMinimum.width), width - stackMinimum)

        let height = stackHeight(in: area)
        let floors = stack.map { area.minimum(known: minimums[$0]).height }
        guard let heights = Shares(weights: stackShares).split(height, floors: floors) else { return nil }

        var fitted = self
        fitted.ratio = mainWidth / width
        fitted.stackShares = heights.map { $0 / height }
        return fitted
    }

    /// Whether each slot holds the minimum size of its window, and at least the floor of `area` on each side.
    func fits(_ minimums: [CGWindowID: CGSize], in area: LayoutArea) -> Bool {
        zip(windowIds, slots(in: area)).allSatisfy { windowId, slot in
            let minimum = area.minimum(known: minimums[windowId])
            return slot.width >= minimum.width && slot.height >= minimum.height
        }
    }

    /// Trades slots with the window `direction` leads to. The main window only goes east, to
    /// the slot it came from when it was swapped in.
    func swapping(_ windowId: CGWindowID, _ direction: Direction, in area: LayoutArea) -> Tall? {
        guard let index = windowIds.firstIndex(of: windowId), index > 0 || direction == .east,
              let target = (index == 0 ? mainCameFrom : nil) ?? nearest(to: index, direction, in: area)
        else { return nil }

        var swapped = self
        swapped.windowIds.swapAt(index, target)
        swapped.mainCameFrom = index == 0 ? target : target == 0 ? index : mainCameFrom
        return swapped
    }

    /// The height of the stack column left after the gaps between its windows.
    private func stackHeight(in area: LayoutArea) -> CGFloat {
        area.bounds.height - area.gap * CGFloat(stackShares.count - 1)
    }

    private func nearest(to index: Int, _ direction: Direction, in area: LayoutArea) -> Int? {
        let slots = slots(in: area)
        let others = Dictionary(uniqueKeysWithValues: slots.indices.filter { $0 != index }.map { (CGWindowID($0), slots[$0]) })
        return Neighbors(around: slots[index], among: others).nearest(to: direction).map(Int.init)
    }
}
