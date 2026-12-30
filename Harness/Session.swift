import AppKit

let appPath = "/Applications/OttoWM.app"
let bundleId = "com.github.brennovich.ottowm"
let safariBundleId = "com.apple.Safari"
let terminalBundleId = "com.apple.Terminal"

let readyTimeout: TimeInterval = 30
let terminationTimeout: TimeInterval = 5
let tapSettleSeconds: TimeInterval = 1
let windowSettleSeconds: TimeInterval = 2

// Core/Model/HiddenEdge.swift parks a window 1px inside the right edge and macOS clamps it
// back by an unspecified amount. `HiddenEdge.holds` allows the same 10px.
let hiddenEdgeMargin: CGFloat = 10
let restoreTolerance: CGFloat = 2

struct Subject {
    let name: String
    let bundleId: String
    let window: AXUIElement
    let originalFrame: CGRect

    func frame() -> CGRect? {
        axFrame(of: window)
    }

    var isWhereItWas: Bool {
        guard let frame = frame() else { return false }

        return abs(frame.minX - originalFrame.minX) <= restoreTolerance
            && abs(frame.minY - originalFrame.minY) <= restoreTolerance
    }

    // The size gets more room than the origin: an application takes the position it is given but
    // rounds the size.
    func stands(at target: CGRect, sizedWithin sizeTolerance: CGFloat = restoreTolerance) -> Bool {
        guard let frame = frame() else { return false }

        return abs(frame.minX - target.minX) <= restoreTolerance
            && abs(frame.minY - target.minY) <= restoreTolerance
            && abs(frame.width - target.width) <= sizeTolerance
            && abs(frame.height - target.height) <= sizeTolerance
    }

    var isAsItWas: Bool {
        stands(at: originalFrame, sizedWithin: refitTolerance)
    }

    func bringToFront() {
        bringTabToFront(window, ofApplication: bundleId, named: name)
    }

    // The frame is written because no hotkey takes a window to an arbitrary frame. OttoWM records
    // nothing about a window that is only moved.
    func putBack() {
        eventually("\(name) is back at \(originalFrame)") {
            setAXFrame(of: window, to: originalFrame)

            return isAsItWas ? nil : "\(name) at \(frame().map { "\($0)" } ?? "nowhere")"
        }
    }

    func focus() {
        AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(window, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleId).first?.activate()

        eventually("\(name) is focused", announce: false) { lacksFocus() }
    }

    // No AX write is made to the window, unlike `focus`: each one is a focus notification OttoWM
    // could act on instead of the activation.
    func activateApplication() {
        guard let application = NSRunningApplication.runningApplications(withBundleIdentifier: bundleId).first else {
            fail("\(name) is not running")
        }

        application.activate()
    }

    func close() {
        guard let closeButton = attribute(window, kAXCloseButtonAttribute) else { fail("\(name) shows no close button") }
        // swiftlint:disable:next force_cast
        AXUIElementPerformAction(closeButton as! AXUIElement, kAXPressAction as CFString)

        eventually("the \(name) window closed") {
            let listed = NSRunningApplication.runningApplications(withBundleIdentifier: bundleId)
                .flatMap { windows(ofApplication: $0.processIdentifier) }

            return listed.contains { CFEqual($0, window) } ? "\(name) still listed" : nil
        }
    }

    // For a loop that polls without running the main run loop, which `lacksFocus` needs.
    var hasFocus: Bool {
        systemFocusedWindow().map { CFEqual($0, window) } ?? false
    }

    // Reads the focus the way `AXWindow.focused` does: the focused window of the frontmost
    // application.
    func lacksFocus() -> String? {
        guard let frontmost = NSWorkspace.shared.frontmostApplication else { return "nothing is frontmost" }
        guard frontmost.bundleIdentifier == bundleId else {
            return "frontmost is \(frontmost.localizedName ?? "an unnamed application")"
        }
        guard let focused = attribute(
            AXUIElementCreateApplication(frontmost.processIdentifier), kAXFocusedWindowAttribute
        ), CFEqual(focused, window) else {
            return "\(name) is frontmost with another of its windows focused"
        }
        return nil
    }
}

// Drives the installed OttoWM.app with real hotkeys and reads real windows through the
// accessibility API. It imports none of the app's code: the bundle under test is the one shipped
// in the release zip.
struct Session {
    private(set) var ottowm: Process
    // The window the hotkeys move between workspaces.
    let movable: Subject
    let others: [Subject]
    // Left out of `subjects`: a tab in the background reports the frame it had when it was last in
    // front.
    let backgroundTab: Subject?

    private let hiddenEdgeX: CGFloat

    var subjects: [Subject] { others + [movable] }

    // - Parameter instances: each one is a whole desk, so the difference between a run at two and a
    //   run at one is what its windows cost.
    // - Parameter arranged: puts the desk in the four quarters of the screen, for a run that
    //   asserts which window a focus move lands on.
    // - Parameter tabbed: merges a second terminal window into the first.
    static func start(instances: Int = 1, arranged: Bool = false, tabbed: Bool = false) -> Session {
        guard AXIsProcessTrusted() else {
            fail("""
            the harness itself has no Accessibility permission, it cannot post events nor read \
            window frames. Grant it to the terminal running make, or on CI to the process running \
            the \(harness) binary.
            """)
        }

        guard FileManager.default.fileExists(atPath: appPath) else {
            fail("no app at \(appPath), run `make install` first")
        }

        guard NSRunningApplication.runningApplications(withBundleIdentifier: bundleId).isEmpty else {
            fail("another OttoWM is already running, it would race this one for the same hotkeys, quit it first")
        }

        let sources = stageDesk(instances: instances)
        let ottowm = launchOttoWM()

        // Two instances show two windows of the same application, and the second must not be matched
        // by the title of the first.
        var claimed: [AXUIElement] = []
        let windows = sources.map { source -> (String, String, AXUIElement) in
            let window = openWindow(source, claimed: claimed)
            claimed.append(window)

            return (source.name, source.bundleId, window)
        }

        let tab = tabbed ? stageTab(alongside: windows, claimed: &claimed) : nil

        if arranged { arrange(windows) }

        // The frames read next are the ones the windows are expected back at.
        Thread.sleep(forTimeInterval: windowSettleSeconds)

        let hiddenEdgeX = CGDisplayBounds(CGMainDisplayID()).maxX - 1
        let subjects = windows.map { name, bundleId, window -> Subject in
            guard let frame = axFrame(of: window) else { fail("cannot read the \(name) window frame") }

            report("\(name) at \(frame)")

            guard frame.minX < hiddenEdgeX - hiddenEdgeMargin else {
                fail("the \(name) window already sits at the hidden edge, parking it would prove nothing")
            }

            return Subject(name: name, bundleId: bundleId, window: window, originalFrame: frame)
        }

        report("hidden edge at x=\(hiddenEdgeX)")

        guard let movable = subjects.last else { fail("no window to drive") }

        // The background tab reports a stale frame, so it takes the frame of the tab in front.
        let backgroundTab = tab.map { source, window -> Subject in
            guard let front = subjects.first(where: { $0.bundleId == source.bundleId }) else {
                fail("the desk shows no \(source.bundleId) window for the tab to stand behind")
            }

            return Subject(
                name: source.name, bundleId: source.bundleId, window: window, originalFrame: front.originalFrame
            )
        }

        let session = Session(
            ottowm: ottowm,
            movable: movable,
            others: subjects.dropLast(),
            backgroundTab: backgroundTab,
            hiddenEdgeX: hiddenEdgeX
        )
        session.movable.focus()

        return session
    }

    func subject(named name: String) -> Subject {
        guard let subject = subjects.first(where: { $0.name == name }) else {
            fail("no subject named \(name)")
        }
        return subject
    }

    func open(_ source: WindowSource) -> Subject {
        let window = openWindow(source, claimed: subjects.map(\.window))
        Thread.sleep(forTimeInterval: windowSettleSeconds)

        guard let frame = axFrame(of: window) else { fail("cannot read the \(source.name) window frame") }

        return Subject(name: source.name, bundleId: source.bundleId, window: window, originalFrame: frame)
    }

    func expectFocused(_ subject: Subject) {
        eventually("the \(subject.name) window took the focus") { subject.lacksFocus() }
    }

    var standing: String {
        subjects
            .map { "\($0.name) \(isParked($0) ? "parked" : "at \($0.frame().map { "\($0.origin)" } ?? "nowhere")")" }
            .joined(separator: ", ")
    }

    func isParked(_ subject: Subject) -> Bool {
        guard let frame = subject.frame() else { return false }

        return frame.minX >= hiddenEdgeX - hiddenEdgeMargin
    }

    func expect(_ description: String, _ subjects: [Subject], _ satisfies: (Subject) -> Bool) {
        eventually(description) {
            let pending = subjects.filter { !satisfies($0) }
            guard !pending.isEmpty else { return nil }

            return pending
                .map { "\($0.name) at \($0.frame().map { "\($0)" } ?? "nowhere")" }
                .joined(separator: ", ")
        }
    }

    // Appended: the run still needs the quit and restart bindings of the staged defaults.
    func rebind(_ line: String) {
        guard let staged = try? String(contentsOf: stagedConfig, encoding: .utf8) else {
            fail("cannot read the staged configuration at \(stagedConfig.path)")
        }

        write(staged + "\n\(line)\n", to: stagedConfig)
    }

    // A reload builds a new event tap, and a hotkey posted before it is up is lost.
    func waitForReload() {
        eventually("OttoWM reloaded its config") { [ottowm] in
            ottowmLog(of: ottowm.processIdentifier).contains("config reloaded")
                ? nil
                : "no reload line logged yet"
        }

        Thread.sleep(forTimeInterval: tapSettleSeconds)
    }

    func waitForExit() {
        eventually("OttoWM exited") { [ottowm] in
            ottowm.isRunning ? "still running" : nil
        }
    }

    // OttoWM saves its state on a timer, so a crash loses what changed since the last save.
    func waitForStateSave(after change: Date) {
        eventually("OttoWM saved its state") {
            let modified = (try? stateFile.resourceValues(forKeys: [.contentModificationDateKey]))?
                .contentModificationDate

            guard let modified else { return "no state file at \(stateFile.path)" }

            return modified > change ? nil : "last saved at \(modified)"
        }
    }

    // No quit handler runs, so no parked window is put back.
    func crash() {
        kill(ottowm.processIdentifier, SIGKILL)
        waitForExit()
    }

    mutating func relaunch() {
        waitForExit()
        ottowm = launchOttoWM()
    }

    func finish() {
        for cleanup in cleanups.reversed() { cleanup() }
        cleanups = []
    }
}

// Runs before the desk is arranged. The merge leaves an arbitrary tab in front, so the desk's
// own window is brought back to the front after it. The tab bar goes up before the second window
// opens so neither window changes size in the merge.
private func stageTab(
    alongside windows: [(String, String, AXUIElement)], claimed: inout [AXUIElement]
) -> (WindowSource, AXUIElement) {
    let source = stageTabSource()
    showTabBar(ofApplication: source.bundleId, named: source.name)
    let window = openWindow(source, claimed: claimed)
    claimed.append(window)

    mergeIntoTabs(ofApplication: source.bundleId, named: source.name)

    for (name, bundleId, deskWindow) in windows where bundleId == source.bundleId {
        bringTabToFront(deskWindow, ofApplication: bundleId, named: name)
    }

    return (source, window)
}

private func launchOttoWM() -> Process {
    let ottowm = Process()
    ottowm.executableURL = URL(fileURLWithPath: "\(appPath)/Contents/MacOS/OttoWM")
    // The staged state directory starts the run with no saved state and leaves the real one alone.
    ottowm.environment = ProcessInfo.processInfo.environment.merging(
        ["XDG_CONFIG_HOME": temporaryDirectory.path, "XDG_STATE_HOME": temporaryDirectory.path]
    ) { _, staged in staged }

    guard (try? ottowm.run()) != nil else { fail("cannot launch \(ottowm.executableURL!.path)") }

    // The next harness run refuses to start while an OttoWM is up. AppKit can delay a SIGTERM that
    // arrives while the app is still handling events.
    cleanups.append {
        guard ottowm.isRunning else { return }

        ottowm.terminate()
        let deadline = Date().addingTimeInterval(terminationTimeout)
        while ottowm.isRunning, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }

        guard ottowm.isRunning else { return }

        report("OttoWM pid=\(ottowm.processIdentifier) ignored SIGTERM for \(Int(terminationTimeout))s, killing it")
        kill(ottowm.processIdentifier, SIGKILL)
        ottowm.waitUntilExit()
    }

    report("launched OttoWM pid=\(ottowm.processIdentifier)")

    eventually("OttoWM is up", timeout: readyTimeout, interval: 0.5) {
        guard ottowm.isRunning else { fail("OttoWM exited with status \(ottowm.terminationStatus)") }

        let log = ottowmLog(of: ottowm.processIdentifier)

        if log.contains("accessibility permission missing") {
            fail("OttoWM has no Accessibility permission, grant it to \(appPath)")
        }
        if log.contains("event tap creation failed") {
            fail("OttoWM could not create its event tap, no hotkey will ever reach it")
        }
        return log.contains("launched") ? nil : "no launch line logged yet"
    }

    // The launch line is logged before the event tap is created, and a hotkey posted in between is
    // lost.
    Thread.sleep(forTimeInterval: tapSettleSeconds)

    return ottowm
}

private func ottowmLog(of pid: pid_t) -> String {
    shell("/usr/bin/log", [
        "show", "--style", "compact", "--last", "5m", "--info", "--debug",
        "--predicate", "subsystem == \"\(bundleId)\" AND processIdentifier == \(pid)",
    ])
}
