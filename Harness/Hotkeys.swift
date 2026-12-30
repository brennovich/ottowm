import CoreGraphics

// The device dependent bits of Core/Input/KeyCombo.swift. Only they tell the left Option key
// from the right one, and System Events cannot produce them.
let leftOptionBit: UInt64 = 0x20
let leftShiftBit: UInt64 = 0x2

// The bundled bindings name the left Option key. `ctrl` and `shift` are named without a side,
// so the mask alone matches them.
let leftOption = CGEventFlags(rawValue: CGEventFlags.maskAlternate.rawValue | leftOptionBit)
let leftOptionShift = CGEventFlags(
    rawValue: leftOption.rawValue | CGEventFlags.maskShift.rawValue | leftShiftBit
)
let leftOptionControl = CGEventFlags(rawValue: leftOption.rawValue | CGEventFlags.maskControl.rawValue)
let leftOptionControlShift = CGEventFlags(rawValue: leftOptionShift.rawValue | CGEventFlags.maskControl.rawValue)

let keyCodesByWorkspace: [Int: CGKeyCode] = [1: 18, 2: 19, 3: 20, 4: 21, 5: 23]
let quitKeyCode: CGKeyCode = 12
let restartKeyCode: CGKeyCode = 15
// The default `spacing` of Core/Input/Config.swift, which a move and a resize step by.
let moveWindowStep: CGFloat = 15

let centerKeyCode: CGKeyCode = 8
let maximizeKeyCode: CGKeyCode = 46

enum Direction: String {
    case north, east, south, west
}

let keyCodesByDirection: [Direction: CGKeyCode] = [.west: 4, .south: 38, .north: 40, .east: 37]

enum ResizeChange: String {
    case wider, narrower, taller, shorter
}

let keyCodesByResizeChange: [ResizeChange: CGKeyCode] = [.narrower: 4, .taller: 38, .shorter: 40, .wider: 37]

// Built once: the benchmark starts its clock before the hotkey is posted, so anything built
// inside post() counts as latency of the app.
let eventSource: CGEventSource = {
    guard let source = CGEventSource(stateID: .hidSystemState) else { fail("cannot create an event source") }

    return source
}()

func post(_ keyCode: CGKeyCode, _ flags: CGEventFlags) {
    for keyDown in [true, false] {
        guard let event = CGEvent(keyboardEventSource: eventSource, virtualKey: keyCode, keyDown: keyDown) else {
            fail("cannot create a key event")
        }
        event.flags = keyDown ? flags : []
        event.post(tap: .cgSessionEventTap)
    }
}

func keyCode(forWorkspace workspace: Int) -> CGKeyCode {
    guard let keyCode = keyCodesByWorkspace[workspace] else { fail("no key bound to workspace \(workspace)") }
    return keyCode
}

func switchToWorkspace(_ workspace: Int) {
    post(keyCode(forWorkspace: workspace), leftOption)
}

func moveWindowToWorkspace(_ workspace: Int) {
    post(keyCode(forWorkspace: workspace), leftOptionShift)
}

func keyCode(for direction: Direction, action: String) -> CGKeyCode {
    guard let keyCode = keyCodesByDirection[direction] else {
        fail("no key bound to \(action) \(direction.rawValue)")
    }
    return keyCode
}

func focusNeighbor(_ direction: Direction) {
    post(keyCode(for: direction, action: "focus"), leftOption)
}

func moveWindow(_ direction: Direction) {
    post(keyCode(for: direction, action: "move-window"), leftOptionShift)
}

func resizeWindow(_ change: ResizeChange) {
    guard let keyCode = keyCodesByResizeChange[change] else { fail("no key bound to resize \(change.rawValue)") }
    post(keyCode, leftOptionControlShift)
}

func tileHalf(_ direction: Direction) {
    post(keyCode(for: direction, action: "tile"), leftOptionControl)
}

func centerWindow() {
    post(centerKeyCode, leftOptionControl)
}

func maximize() {
    post(maximizeKeyCode, leftOptionControl)
}

func quit() {
    post(quitKeyCode, [.maskCommand, .maskControl, .maskAlternate, .maskShift])
}

func restart() {
    post(restartKeyCode, [.maskCommand, .maskControl, .maskAlternate, .maskShift])
}
