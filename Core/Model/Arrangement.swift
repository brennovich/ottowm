import CoreGraphics

/// The slots a layout gives the windows of a workspace.
protocol Arrangement: Codable, Equatable {
    static var layout: Layout { get }
    /// Whether a window on screen that the arrangement does not hold breaks it.
    static var coversEveryWindow: Bool { get }

    var windowIds: [CGWindowID] { get set }

    /// - Parameter frames: the windows to arrange, `focused` included.
    init(around focused: CGWindowID, frames: [CGWindowID: CGRect])

    func slots(within bounds: CGRect, gap: CGFloat) -> [CGRect]

    /// Gives each window at least its minimum size, and at least `floor` on each side when no
    /// minimum is known.
    /// - Parameter fixedSizes: the size each fixed-size window keeps whatever slot it is given.
    /// - Returns: `nil` when the windows do not fit.
    func fitted(
        to minimums: [CGWindowID: CGSize],
        fixedSizes: [CGWindowID: CGSize],
        within bounds: CGRect,
        gap: CGFloat,
        floor: CGFloat
    ) -> Self?
}

extension Arrangement {
    func isEqual(to other: (any Arrangement)?) -> Bool {
        other as? Self == self
    }
}
