import CoreGraphics

/// The area an arrangement divides into slots.
struct LayoutArea {
    let bounds: CGRect
    /// The distance between neighbouring slots.
    let gap: CGFloat
    /// The smallest side a slot keeps for a window with no known minimum size.
    let floor: CGFloat

    /// The known minimum size of a window, held at `floor` on each side.
    func minimum(known: CGSize?) -> CGSize {
        CGSize(width: max(known?.width ?? 0, floor), height: max(known?.height ?? 0, floor))
    }
}
