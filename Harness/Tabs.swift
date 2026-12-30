import AppKit

// Terminal shows the tab bar only while a window has more than one tab, and the bar takes its
// height out of the window. With the bar already up, a window keeps its frame through a merge.
// The menu item is named `Hide Tab Bar` once the bar is up.
func showTabBar(ofApplication bundleId: String, named name: String) {
    guard let application = NSRunningApplication.runningApplications(withBundleIdentifier: bundleId).first else {
        fail("\(name) is not running, its tab bar cannot be shown")
    }

    application.activate()

    guard let show = menuItem(
        ofApplication: application.processIdentifier, menu: "View", named: "Show Tab Bar"
    ) else { return }

    AXUIElementPerformAction(show, kAXPressAction as CFString)
    report("ok, \(name) shows the tab bar")
}

// Terminal's `Shell > New Tab` opens a submenu of profiles, and pressing it adds no tab.
// Whether a new document opens as a tab is a system setting. `Window > Merge All Windows` is a
// flat item in every application that tabs its windows.
// It merges every window the application has, those of another desk instance included.
func mergeIntoTabs(ofApplication bundleId: String, named name: String) {
    guard let application = NSRunningApplication.runningApplications(withBundleIdentifier: bundleId).first else {
        fail("\(name) is not running, it has no windows to merge")
    }

    application.activate()

    guard let merge = menuItem(
        ofApplication: application.processIdentifier, menu: "Window", named: "Merge All Windows"
    ) else {
        fail("\(name) offers no Window > Merge All Windows, its windows cannot be made tabs of one")
    }

    let standing = windows(ofApplication: application.processIdentifier).count
    guard standing > 1 else { fail("\(name) has \(standing) window, there is nothing to merge it with") }

    AXUIElementPerformAction(merge, kAXPressAction as CFString)

    // Only the tab in front stays in the window list.
    eventually("\(name) merged its \(standing) windows into tabs") {
        let listed = windows(ofApplication: application.processIdentifier).count
        return listed == 1 ? nil : "\(name) still lists \(listed) windows"
    }
}

// Only the tab in front carries the tab group, so a tab in the background reports no button.
func tabButtons(of window: AXUIElement) -> [AXUIElement] {
    let children = attribute(window, kAXChildrenAttribute) as? [AXUIElement] ?? []

    for child in children where attribute(child, kAXRoleAttribute) as? String == kAXTabGroupRole {
        return (attribute(child, kAXChildrenAttribute) as? [AXUIElement] ?? [])
            .filter { attribute($0, kAXRoleAttribute) as? String == kAXRadioButtonRole }
    }

    return []
}

// A tab in the background is not in the application's window list. It reports the frame it had
// when it was last in front, and a frame written to it is reported back while the window stays
// where it is.
//
// The buttons are pressed in turn because Terminal titles them after the process running in
// each tab, `-zsh` for all of them. They are pressed rather than a key combo posted: a key event
// goes to whichever application is frontmost, and scripting needs an Automation grant.
func bringTabToFront(_ window: AXUIElement, ofApplication bundleId: String, named name: String) {
    guard let application = NSRunningApplication.runningApplications(withBundleIdentifier: bundleId).first else {
        fail("\(name) is not running, its tab cannot be brought to the front")
    }

    let pid = application.processIdentifier
    guard !isListed(window, of: pid) else { return }

    guard let tabbed = windows(ofApplication: pid).first(where: { !tabButtons(of: $0).isEmpty }) else {
        fail("\(name) shows no tabbed window to bring the \(name) tab out of")
    }

    // Read again on every press: the tab group belongs to the window in front.
    for index in 0 ..< tabButtons(of: tabbed).count {
        guard let front = windows(ofApplication: pid).first(where: { !tabButtons(of: $0).isEmpty }) else { break }

        let buttons = tabButtons(of: front)
        guard index < buttons.count else { break }

        AXUIElementPerformAction(buttons[index], kAXPressAction as CFString)

        if waitUntilListed(window, of: pid) {
            report("ok, \(name) is the tab in front")
            return
        }
    }

    fail("none of \(name)'s tabs brought the window the run claimed to the front")
}

private func isListed(_ window: AXUIElement, of pid: pid_t) -> Bool {
    windows(ofApplication: pid).contains { CFEqual($0, window) }
}

private func waitUntilListed(_ window: AXUIElement, of pid: pid_t) -> Bool {
    let deadline = Date().addingTimeInterval(tabSwitchTimeout)

    repeat {
        if isListed(window, of: pid) { return true }
        RunLoop.current.run(until: Date().addingTimeInterval(pollInterval))
    } while Date() < deadline

    return false
}
