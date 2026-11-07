import CoreGraphics

enum WorkspaceEvent: Equatable {
    case switched(Int)
}

final class Workspaces {
    enum Membership: Equatable {
        case fullScreen(Int)
        case assigned(Int)
        case unassigned
    }

    private(set) var fullScreenWindows: [CGWindowID: Int] = [:]
    private(set) var current = 1

    private var workspaces: [Int: Workspace] = [:]
    private var tabGroups: TabGroups

    private var subscribers = Broadcast<WorkspaceEvent>()

    init(tabGroups: TabGroups) {
        self.tabGroups = tabGroups
    }

    func startWatching(_ handler: @escaping (WorkspaceEvent) -> Void) {
        subscribers.watch(handler)
    }

    var allWindowIds: Set<CGWindowID> {
        record.allWindowIds
    }

    func recordFocus(on windowId: CGWindowID, in workspace: Int) {
        workspaces[workspace]?.recordFocus(on: windowId)
    }

    func workspace(for windowId: CGWindowID) -> Int? {
        workspaces.first { $0.value.windowIds.contains(windowId) }?.key
    }

    func windowIds(in workspace: Int) -> [CGWindowID] {
        workspaces[workspace]?.windowIds ?? []
    }

    func membership(of windowId: CGWindowID) -> Membership {
        if let workspace = fullScreenWindows[windowId] { return .fullScreen(workspace) }
        if let assigned = workspace(for: windowId) { return .assigned(assigned) }
        return .unassigned
    }

    func recordFullScreen(_ windowId: CGWindowID, leaving workspace: Int) {
        fullScreenWindows[windowId] = workspace
    }

    @discardableResult
    func assign(_ window: WindowSnapshot, to workspace: Int) -> Int {
        let leftForFullScreen = fullScreenWindows.removeValue(forKey: window.id)
        tabGroups.add(window)
        let target = workspaceOfTabGroup(of: window.id) ?? leftForFullScreen ?? workspace
        assignTabGroup(of: window.id, to: target)
        recordFocus(on: window.id, in: target)
        return target
    }

    func move(_ windowId: CGWindowID, to workspace: Int) {
        fullScreenWindows.removeValue(forKey: windowId)
        assignTabGroup(of: windowId, to: workspace)
        recordFocus(on: windowId, in: workspace)
    }

    /// Re-matches the tab group of a window already assigned, for windows merged into tabs
    /// after each was seen on its own. See `TabGroups.add`.
    func regroupTabs(of window: WindowSnapshot) {
        tabGroups.add(window)
    }

    func hasTabGroup(for window: WindowSnapshot) -> Bool {
        tabGroups.hasGroup(for: window)
    }

    func arranged(in workspace: Int) -> (any Arrangement)? {
        workspaces[workspace]?.arranged
    }

    func arrange(_ arrangement: (any Arrangement)?, in workspace: Int) {
        workspaces[workspace]?.arranged = arrangement
    }

    func tabGroupMembers(of windowId: CGWindowID) -> [CGWindowID] {
        tabGroups.members(of: windowId)
    }

    @discardableResult
    func remove(_ windowId: CGWindowID) -> Bool {
        fullScreenWindows.removeValue(forKey: windowId)

        var focusSettled = false
        if let firstTabSibling = tabGroups.siblings(of: windowId).first,
           let siblingWorkspace = workspace(for: firstTabSibling) {
            recordFocus(on: firstTabSibling, in: siblingWorkspace)
            focusSettled = true
        }
        tabGroups.remove(windowId)

        if let workspace = workspace(for: windowId) {
            workspaces[workspace]?.remove(windowId)
        }
        return focusSettled
    }

    func switchTo(_ targetWorkspace: Int, leavingFocusOn windowId: CGWindowID?) -> (activating: [CGWindowID], parking: [CGWindowID]) {
        guard targetWorkspace != current else { return (activating: [], parking: []) }

        if let windowId {
            recordFocus(on: windowId, in: current)
        }
        current = targetWorkspace
        report(.switched(targetWorkspace))

        return (
            activating: windowIds(in: targetWorkspace),
            parking: workspaces.filter { $0.key != targetWorkspace }.flatMap(\.value.windowIds)
        )
    }

    var nextWindowToFocus: CGWindowID? {
        workspaces[current]?.nextWindowToFocus
    }

    private func report(_ event: WorkspaceEvent) {
        subscribers.report(event)
    }

    private func workspaceOfTabGroup(of windowId: CGWindowID) -> Int? {
        tabGroups.siblings(of: windowId).lazy.compactMap { self.workspace(for: $0) }.first
    }

    private func assignTabGroup(of windowId: CGWindowID, to workspace: Int) {
        for memberId in tabGroups.members(of: windowId) {
            if let previousWorkspace = self.workspace(for: memberId) {
                guard previousWorkspace != workspace else { continue }
                workspaces[previousWorkspace]?.remove(memberId)
            }

            workspaces[workspace, default: Workspace()].add(memberId)
        }
    }
}

extension Workspaces {
    /// Leaves out the full screen windows: admission refuses them at launch.
    struct Record: Codable, Equatable {
        let current: Int
        let workspaces: [Int: Workspace]

        var allWindowIds: Set<CGWindowID> {
            Set(workspaces.values.flatMap(\.windowIds))
        }

        func keeping(_ windowIds: Set<CGWindowID>) -> Record {
            Record(current: current, workspaces: workspaces.mapValues { $0.keeping(windowIds) })
        }
    }

    var record: Record {
        Record(current: current, workspaces: workspaces)
    }

    /// Merges the workspaces of a removed display by number. A model holding no window also
    /// takes the record's current workspace, so the windows of that workspace stay on screen.
    func absorb(_ record: Record) {
        let holdsNoWindow = allWindowIds.isEmpty
        for (number, workspace) in record.workspaces {
            workspaces[number, default: Workspace()].absorb(workspace)
        }
        guard holdsNoWindow else { return }

        current = record.current
        report(.switched(current))
    }

    func load(_ record: Record) {
        workspaces = record.workspaces
        current = record.current
        report(.switched(current))
    }
}
