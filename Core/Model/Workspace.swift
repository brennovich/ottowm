import CoreGraphics

struct Workspace {
    private(set) var windowIds: [CGWindowID] = []
    private var focusHistory: [CGWindowID] = []
    /// The last arrangement of the workspace. Nothing updates it as windows come and go: it
    /// holds while the windows still stand in their slots.
    var arranged: (any Arrangement)?

    var nextWindowToFocus: CGWindowID? {
        focusHistory.first ?? windowIds.first
    }

    mutating func add(_ windowId: CGWindowID) {
        windowIds.append(windowId)
    }

    mutating func remove(_ windowId: CGWindowID) {
        windowIds.removeAll { $0 == windowId }
        focusHistory.removeAll { $0 == windowId }
    }

    /// The focus history keeps its own windows first, so the next window to focus does not change.
    mutating func absorb(_ other: Workspace) {
        windowIds += other.windowIds
        focusHistory += other.focusHistory
    }

    func keeping(_ windowIds: Set<CGWindowID>) -> Workspace {
        Workspace(
            windowIds: self.windowIds.filter(windowIds.contains),
            focusHistory: focusHistory.filter(windowIds.contains),
            arranged: arranged
        )
    }

    mutating func recordFocus(on windowId: CGWindowID) {
        guard windowIds.contains(windowId) else { return }

        focusHistory = [windowId] + focusHistory.filter { $0 != windowId }
    }
}

extension Workspace: Equatable {
    static func == (lhs: Workspace, rhs: Workspace) -> Bool {
        lhs.windowIds == rhs.windowIds
            && lhs.focusHistory == rhs.focusHistory
            && lhs.arranged?.isEqual(to: rhs.arranged) ?? (rhs.arranged == nil)
    }
}

/// The arrangement is saved beside its layout. An arrangement saved without one is a tall, the
/// only layout before there were others.
extension Workspace: Codable {
    private enum CodingKeys: String, CodingKey {
        case windowIds, focusHistory, arranged, layout
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        windowIds = try container.decode([CGWindowID].self, forKey: .windowIds)
        focusHistory = try container.decode([CGWindowID].self, forKey: .focusHistory)
        let layout = try container.decodeIfPresent(Layout.self, forKey: .layout) ?? .tall
        arranged = try container.decodeIfPresent(layout.arrangement, forKey: .arranged)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(windowIds, forKey: .windowIds)
        try container.encode(focusHistory, forKey: .focusHistory)
        guard let arranged else { return }

        try container.encode(type(of: arranged).layout, forKey: .layout)
        try container.encode(arranged, forKey: .arranged)
    }
}
