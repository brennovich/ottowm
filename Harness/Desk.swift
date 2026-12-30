import AppKit

struct WindowSource {
    let name: String
    let bundleId: String
    let opens: URL
    let open: (URL) -> Void
    let titled: (String) -> Bool
}

private func launching(_ application: String) -> (URL) -> Void {
    { url in _ = shell("/usr/bin/open", ["-a", application, url.path]) }
}

// `open -a Safari` opens the page as a tab of the window already up, and a tab in the background
// cannot be read through the accessibility API. An empty window is opened first because the page
// goes to the frontmost window.
//
// The menu item needs only the Accessibility permission. `make new document` needs an
// Automation grant and takes the two minute AppleEvent timeout to fail without one.
private func openSafariPage(_ url: URL) {
    if let safari = NSRunningApplication.runningApplications(withBundleIdentifier: safariBundleId).first {
        openEmptyWindow(of: safari)
    }

    launching("Safari")(url)
}

private func openEmptyWindow(of safari: NSRunningApplication) {
    safari.activate()

    guard let newWindow = menuItem(ofApplication: safari.processIdentifier, menu: "File", named: "New Window")
    else { fail("Safari offers no File > New Window, its page has no window of its own to open in") }

    let standing = windows(ofApplication: safari.processIdentifier).count
    AXUIElementPerformAction(newWindow, kAXPressAction as CFString)

    // The window arrives after the press returns, and the page opens in the frontmost window.
    eventually("Safari puts up an empty window", announce: false) {
        windows(ofApplication: safari.processIdentifier).count > standing ? nil : "still \(standing) windows"
    }
}

let temporaryDirectory = URL(fileURLWithPath: NSTemporaryDirectory())
    .appendingPathComponent("ottowm-\(harness)-\(ProcessInfo.processInfo.processIdentifier)")
let stagedConfig = temporaryDirectory.appendingPathComponent("ottowm/ottowm")
// Where Core/Lifecycle/StateFile.swift writes under the staged XDG_STATE_HOME.
let stateFile = temporaryDirectory.appendingPathComponent("ottowm/state.json")

// - Returns: the windows to open. The hotkeys move the last one.
func stageDesk(instances: Int) -> [WindowSource] {
    do {
        try FileManager.default.createDirectory(
            at: stagedConfig.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        // Read through XDG_CONFIG_HOME, so the config in the real ~/.config/ottowm is not used.
        try FileManager.default.copyItem(
            at: URL(fileURLWithPath: "\(appPath)/Contents/Resources/ottowm"),
            to: stagedConfig
        )
    } catch {
        fail("cannot stage the configuration, \(error.localizedDescription)")
    }

    cleanups.append { try? FileManager.default.removeItem(at: temporaryDirectory) }

    return (1...instances).flatMap(deskInstance)
}

// Every title carries the run and the instance, so no other window on screen matches it.
private func deskInstance(_ instance: Int) -> [WindowSource] {
    let stamp = "\(temporaryDirectory.lastPathComponent)-\(instance)"
    let directory = temporaryDirectory.appendingPathComponent(stamp)
    let page = temporaryDirectory.appendingPathComponent("\(stamp).html")
    let document = temporaryDirectory.appendingPathComponent("\(stamp).txt")
    let title = "OttoWM \(stamp)"

    guard (try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)) != nil
    else { fail("cannot stage the desk directory \(directory.path)") }

    write("<!doctype html><html><head><title>\(title)</title></head><body>\(title)</body></html>", to: page)
    write(title, to: document)

    return [
        WindowSource(
            name: "Finder", bundleId: "com.apple.finder", opens: directory, open: launching("Finder")
        ) {
            $0 == stamp
        },
        WindowSource(
            name: "Terminal", bundleId: terminalBundleId, opens: directory, open: launching("Terminal")
        ) {
            $0.contains(stamp)
        },
        WindowSource(name: "Safari", bundleId: safariBundleId, opens: page, open: openSafariPage) {
            $0 == title
        },
        WindowSource(
            name: "TextEdit", bundleId: "com.apple.TextEdit", opens: document, open: launching("TextEdit")
        ) {
            $0 == document.lastPathComponent
        },
    ]
}

func stageTabSource() -> WindowSource {
    let stamp = "\(temporaryDirectory.lastPathComponent)-tab"
    let directory = temporaryDirectory.appendingPathComponent(stamp)

    guard (try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)) != nil
    else { fail("cannot stage the tab directory \(directory.path)") }

    return WindowSource(
        name: "Terminal tab", bundleId: terminalBundleId, opens: directory, open: launching("Terminal")
    ) {
        $0.contains(stamp)
    }
}

func stageSecondDocumentSource() -> WindowSource {
    let document = temporaryDirectory.appendingPathComponent("\(temporaryDirectory.lastPathComponent)-second.txt")
    write(document.lastPathComponent, to: document)

    return WindowSource(
        name: "TextEdit second", bundleId: "com.apple.TextEdit", opens: document, open: launching("TextEdit")
    ) {
        $0 == document.lastPathComponent
    }
}

// Finder top left, Terminal bottom left, Safari top right and TextEdit bottom right.
func arrange(_ windows: [(String, String, AXUIElement)]) {
    let quarters = screenQuarters()

    for (index, (name, _, window)) in windows.enumerated() {
        let target = quarters[index % quarters.count].insetBy(dx: 10, dy: 10)

        // A window that has just opened can drop the position write, as Finder does, so it is written
        // until it takes.
        eventually("\(name) sits in its quarter", announce: false) {
            setAXFrame(of: window, to: target)
            guard let frame = axFrame(of: window) else { return "\(name) reads no frame" }

            return frame.origin.equalTo(target.origin) ? nil : "\(name) at \(frame.origin), wanted \(target.origin)"
        }
    }
}

// Inset from the display edges so no window starts under the menu bar or at the hidden edge.
private func screenQuarters() -> [CGRect] {
    let bounds = CGDisplayBounds(CGMainDisplayID()).insetBy(dx: 40, dy: 60)
    let quarter = CGSize(width: bounds.width / 2, height: bounds.height / 2)

    return [
        CGRect(origin: CGPoint(x: bounds.minX, y: bounds.minY), size: quarter),
        CGRect(origin: CGPoint(x: bounds.minX, y: bounds.midY), size: quarter),
        CGRect(origin: CGPoint(x: bounds.midX, y: bounds.minY), size: quarter),
        CGRect(origin: CGPoint(x: bounds.midX, y: bounds.midY), size: quarter),
    ]
}

func write(_ contents: String, to url: URL) {
    guard (try? contents.write(to: url, atomically: true, encoding: .utf8)) != nil else {
        fail("cannot write \(url.path)")
    }
}

func openWindow(_ source: WindowSource, claimed: [AXUIElement]) -> AXUIElement {
    let wasRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: source.bundleId).isEmpty

    source.open(source.opens)

    var opened: AXUIElement?

    // An application that was already running is left running, and only the window this run opened
    // is closed.
    cleanups.append {
        guard wasRunning else {
            NSRunningApplication.runningApplications(withBundleIdentifier: source.bundleId)
                .forEach { $0.terminate() }
            return
        }
        guard let opened, let closeButton = attribute(opened, kAXCloseButtonAttribute) else { return }
        // swiftlint:disable:next force_cast
        AXUIElementPerformAction(closeButton as! AXUIElement, kAXPressAction as CFString)
    }

    let shows: () -> String? = {
        guard let application = NSRunningApplication
            .runningApplications(withBundleIdentifier: source.bundleId).first
        else { return "\(source.name) is not running" }

        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == application.processIdentifier else {
            return "\(source.name) is not frontmost, its window is not ready to be read"
        }

        opened = windows(ofApplication: application.processIdentifier)
            .first { window in
                !claimed.contains { CFEqual($0, window) } && source.titled(title(of: window) ?? "")
            }

        return opened == nil ? "no \(source.name) window titled after \(source.opens.lastPathComponent)" : nil
    }

    eventually("\(source.name) shows \(source.opens.lastPathComponent)", timeout: readyTimeout, shows)

    guard let opened else { fail("no \(source.name) window to drive") }

    return opened
}
