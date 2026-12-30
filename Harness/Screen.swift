import AppKit

// The default `spacing` of Core/Input/Config.swift, which Core/Model/WorkArea.swift insets the
// visible frame by and leaves between two halves.
let fillInset: CGFloat = 15

// Terminal rounds its window to whole rows, 17pt at the default font. `WorkArea.filledTolerance`
// allows the same 30.
let refitTolerance: CGFloat = 30

// The frames below are computed here because the harness does not import the app's code. A change
// to Core/Model/Half.swift that is not mirrored here fails the run.

// The display without the menu bar and the Dock, in top left coordinates. AppKit measures from
// the bottom left of the primary display.
func visibleFrame() -> CGRect {
    let screen = NSScreen.screens[0]
    let primaryHeight = screen.frame.height
    let frame = screen.visibleFrame

    return CGRect(
        x: frame.origin.x,
        y: primaryHeight - frame.origin.y - frame.height,
        width: frame.width,
        height: frame.height
    )
}

func maximizedFrame() -> CGRect {
    visibleFrame().insetBy(dx: fillInset, dy: fillInset)
}

func tiledFrame(_ direction: Direction) -> CGRect {
    let bounds = maximizedFrame()
    let isVertical = direction == .north || direction == .south
    let width = isVertical ? bounds.width : (bounds.width - fillInset) / 2
    let height = isVertical ? (bounds.height - fillInset) / 2 : bounds.height

    return CGRect(
        x: direction == .east ? bounds.maxX - width : bounds.minX,
        y: direction == .south ? bounds.maxY - height : bounds.minY,
        width: width,
        height: height
    )
}

func centeredFrame(_ size: CGSize) -> CGRect {
    let bounds = visibleFrame()

    return CGRect(
        x: bounds.minX + (bounds.width - size.width) / 2,
        y: bounds.minY + (bounds.height - size.height) / 2,
        width: size.width,
        height: size.height
    )
}
