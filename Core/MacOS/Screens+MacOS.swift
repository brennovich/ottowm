import AppKit
import CoreGraphics

extension Screens {
    static let system = Screens(
        all: {
            let screens = NSScreen.screens
            guard let primaryHeight = screens.first?.frame.height else { return [] }

            return screens.map { screen in
                Display(
                    id: screen.displayID,
                    fullFrame: screen.frame.flipped(primaryHeight: primaryHeight),
                    visibleFrame: screen.visibleFrame.flipped(primaryHeight: primaryHeight)
                )
            }
        },
        active: { NSScreen.main?.displayID },
        startWatching: { changed in
            _ = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: nil
            ) { _ in changed() }
        }
    )
}

extension Screens {
    /// AppKit does not report the shape of the panel. A display with a camera housing, reported as a top safe area, is
    /// the built-in display of a MacBook whose panel rounds the top corners.
    static func hasRoundedTopCorners(_ id: DisplayID) -> Bool {
        guard #available(macOS 12, *), let screen = NSScreen.screens.first(where: { $0.displayID == id }) else {
            return false
        }
        return screen.safeAreaInsets.top > 0
    }
}

extension NSScreen {
    /// AppKit measures every frame from the bottom left of the primary display.
    static var primaryHeight: CGFloat? { screens.first?.frame.height }
}

private extension NSScreen {
    var displayID: DisplayID {
        let number = (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue() else {
            return DisplayID(rawValue: "display-\(number)")
        }
        return DisplayID(rawValue: CFUUIDCreateString(nil, uuid) as String)
    }
}
