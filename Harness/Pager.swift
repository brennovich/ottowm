import AppKit
import Carbon

// The window server reports frames in top left coordinates. The owner, the number and the
// bounds need no Screen Recording grant.
func pagerWindows(of pid: pid_t) -> [CGWindowID: CGRect] {
    let listed = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []

    return listed.reduce(into: [:]) { windows, window in
        guard window[kCGWindowOwnerPID as String] as? pid_t == pid,
              let number = window[kCGWindowNumber as String] as? CGWindowID,
              let bounds = window[kCGWindowBounds as String] as? NSDictionary,
              let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary)
        else { return }

        windows[number] = frame
    }
}

func pagerCorner() -> CGPoint {
    let screen = NSScreen.screens[0]

    return CGPoint(x: screen.frame.maxX, y: screen.frame.height - screen.frame.minY)
}

// No key event is delivered to an event tap while the flag is set, the hotkeys this run posts
// included.
func holdSecureEventInput() {
    cleanups.append { DisableSecureEventInput() }
    EnableSecureEventInput()
}

func releaseSecureEventInput() {
    DisableSecureEventInput()
}
