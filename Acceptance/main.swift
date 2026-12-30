import Foundation

var session = Session.start(arranged: true, tabbed: true)
let movable = session.movable
let terminal = session.subject(named: "Terminal")

guard let tab = session.backgroundTab else { fail("the desk staged no tab to drive") }

// The focus starts on TextEdit at the bottom right, and the four moves end there.
report("posting lopt-k")
focusNeighbor(.north)
session.expectFocused(session.subject(named: "Safari"))

report("posting lopt-h")
focusNeighbor(.west)
session.expectFocused(session.subject(named: "Finder"))

report("posting lopt-j")
focusNeighbor(.south)
session.expectFocused(terminal)

report("posting lopt-l")
focusNeighbor(.east)
session.expectFocused(movable)

// Every scene starts from the arranged frame, so one can be added or dropped alone.
let start = movable.originalFrame

movable.putBack()
report("posting lopt-ctrl-c")
centerWindow()
session.expect("the \(movable.name) window centered", [movable]) { $0.stands(at: centeredFrame(start.size)) }

movable.putBack()
report("posting lopt-shift-l")
moveWindow(.east)
session.expect("the \(movable.name) window moved \(Int(moveWindowStep))pt east", [movable]) {
    $0.stands(at: start.offsetBy(dx: moveWindowStep, dy: 0))
}

movable.putBack()
report("posting lopt-ctrl-shift-l")
resizeWindow(.wider)
session.expect("the \(movable.name) window grew \(Int(moveWindowStep))pt wider", [movable]) {
    $0.stands(at: CGRect(origin: start.origin, size: CGSize(width: start.width + moveWindowStep, height: start.height)))
}

movable.putBack()
report("posting lopt-ctrl-shift-h")
resizeWindow(.narrower)
session.expect("the \(movable.name) window shrank \(Int(moveWindowStep))pt narrower", [movable]) {
    $0.stands(at: CGRect(origin: start.origin, size: CGSize(width: start.width - moveWindowStep, height: start.height)))
}

for direction in [Direction.west, .east] {
    movable.putBack()
    report("posting lopt-ctrl-\(direction == .west ? "h" : "l")")
    tileHalf(direction)
    session.expect("the \(movable.name) window tiled to the \(direction.rawValue) half", [movable]) {
        $0.stands(at: tiledFrame(direction), sizedWithin: refitTolerance)
    }

    report("posting lopt-ctrl-\(direction == .west ? "h" : "l") again")
    tileHalf(direction)
    session.expect("the \(movable.name) window went back to where it was tiled from", [movable]) { $0.isAsItWas }
}

movable.putBack()
report("posting lopt-ctrl-m")
maximize()
session.expect("the \(movable.name) window maximized", [movable]) {
    $0.stands(at: maximizedFrame(), sizedWithin: refitTolerance)
}

report("posting lopt-ctrl-m again")
maximize()
session.expect("the \(movable.name) window went back to where it maximized from", [movable]) { $0.isAsItWas }

// An application showing a sheet reports the sheet as its focused window.
movable.putBack()
report("opening Page Setup in \(movable.name) and posting lopt-ctrl-c")
let sheet = showPageSetupSheet(ofApplication: movable.bundleId, named: movable.name)
centerWindow()
session.expect("the \(movable.name) window showing a sheet centered", [movable]) { $0.stands(at: centeredFrame(start.size)) }
dismissSheet(sheet, ofApplication: movable.bundleId, named: movable.name)

movable.putBack()

// The second press goes through the other tab: the frame to go back to belongs to the window.
report("posting lopt-ctrl-m with the \(terminal.name) tab in front")
terminal.focus()
maximize()
session.expect("the tabbed window maximized", [terminal]) {
    $0.stands(at: maximizedFrame(), sizedWithin: refitTolerance)
}

report("bringing the \(tab.name) forward and posting lopt-ctrl-m")
tab.bringToFront()
tab.focus()
maximize()
session.expect("the tabbed window went back to where it maximized from", [tab]) {
    $0.stands(at: terminal.originalFrame, sizedWithin: refitTolerance)
}

let standing = session.subjects.filter { $0.name != terminal.name }

report("posting lopt-shift-3 with the tabbed window focused")
terminal.bringToFront()
terminal.focus()
moveWindowToWorkspace(3)
session.expect("the tabbed window parked", [terminal], session.isParked)
session.expect("the rest of the desk stayed where it was", standing) { $0.isWhereItWas }

report("posting lopt-3")
switchToWorkspace(3)
session.expect("the tabbed window came back", [terminal]) { $0.isWhereItWas }
session.expect("the rest of the desk parked", standing, session.isParked)

eventually("the tabbed window still shows both of its tabs") {
    let tabs = tabButtons(of: terminal.window).count

    return tabs == 2 ? nil : "the tab bar shows \(tabs)"
}

report("posting lopt-shift-1 and lopt-1 to take the tabbed window home")
terminal.focus()
moveWindowToWorkspace(1)
switchToWorkspace(1)
session.expect("the whole desk is back on the workspace it started on", session.subjects) { $0.isWhereItWas }

// Opened before the move: opening a document activates the application, and activating an
// application whose only window is parked switches to that window's workspace.
report("opening a second \(movable.name) window")
let second = session.open(stageSecondDocumentSource())

report("posting lopt-shift-2")
movable.focus()
moveWindowToWorkspace(2)
session.expect("the \(movable.name) window parked at the hidden edge", [movable], session.isParked)
session.expect("the rest of the desk stayed where it was", session.others + [second]) { $0.isWhereItWas }

// The close moves the key window to TextEdit's other window, which is parked. The focus event
// it posts must not switch the workspace.
// The focus is checked first: the desk reads as unchanged before OttoWM handles the close.
let safari = session.subject(named: "Safari")
safari.focus()
second.focus()

report("closing the second \(movable.name) window")
second.close()
session.expectFocused(safari)
session.expect("the rest of the desk stayed where it was", session.others) { $0.isWhereItWas }
session.expect("the \(movable.name) window stayed parked", [movable], session.isParked)

report("activating \(movable.name) the way Cmd-Tab does")
movable.activateApplication()
session.expect("the \(movable.name) window came back", [movable]) { $0.isWhereItWas }
session.expect("the rest of the desk parked", session.others, session.isParked)
session.expectFocused(movable)

let pagerBefore = Set(pagerWindows(of: session.ottowm.processIdentifier).keys)

report("taking secure event input")
holdSecureEventInput()
eventually("the cue shows at the bottom right corner") {
    let shown = pagerWindows(of: session.ottowm.processIdentifier)
    let appeared = shown.filter { !pagerBefore.contains($0.key) }

    guard appeared.count == 1, let cue = appeared.first else {
        return "\(appeared.count) windows of OttoWM's own appeared"
    }
    let corner = pagerCorner()
    guard abs(cue.value.maxX - corner.x) <= restoreTolerance,
          abs(cue.value.maxY - corner.y) <= restoreTolerance
    else { return "the window that appeared is at \(cue.value), not at \(corner)" }

    return nil
}

report("releasing secure event input")
releaseSecureEventInput()
eventually("the cue went with the flag") {
    let shown = Set(pagerWindows(of: session.ottowm.processIdentifier).keys)

    return shown.subtracting(pagerBefore).isEmpty ? nil : "\(shown.subtracting(pagerBefore).count) still on screen"
}

report("binding lopt-5 to workspace 1 and posting hyper-r")
session.rebind("lopt-5 = switch-to-workspace 1")
restart()
session.waitForReload()

// lopt-5 is bound only by the reloaded config. Safari was the last window focused on workspace 1.
report("posting lopt-5")
switchToWorkspace(5)
session.expect("the rest of the desk came back", session.others) { $0.isWhereItWas }
session.expect("the \(movable.name) window parked again", [movable], session.isParked)
session.expectFocused(safari)

report("posting hyper-q")
quit()
session.waitForExit()
session.expect("the whole desk came back", session.subjects) { $0.isWhereItWas }

// The quit left workspace 1 current and the movable window in workspace 2.
report("launching OttoWM again")
session.relaunch()
session.expect("the \(movable.name) window parked again", [movable], session.isParked)
session.expect("the rest of the desk stayed where it was", session.others) { $0.isWhereItWas }

report("posting lopt-2")
let switchedToTwo = Date()
switchToWorkspace(2)
session.expect("the \(movable.name) window came back", [movable]) { $0.isWhereItWas }
session.expect("the rest of the desk parked", session.others, session.isParked)

session.waitForStateSave(after: switchedToTwo)
report("killing OttoWM")
session.crash()

report("launching OttoWM after the crash")
session.relaunch()
session.expect("the \(movable.name) window stayed where it was", [movable]) { $0.isWhereItWas }
session.expect("the rest of the desk stayed parked", session.others, session.isParked)

report("posting lopt-1")
switchToWorkspace(1)
session.expect("the rest of the desk came back", session.others) { $0.isWhereItWas }
session.expect("the \(movable.name) window parked", [movable], session.isParked)

report("posting hyper-q")
quit()
session.waitForExit()
session.expect("the whole desk came back after the second quit", session.subjects) { $0.isWhereItWas }

session.finish()

report("PASSED")
