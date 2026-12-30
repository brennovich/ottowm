import Foundation

let harness = ProcessInfo.processInfo.processName

let pollInterval: TimeInterval = 0.1
let placementTimeout: TimeInterval = 15
// Shorter than `placementTimeout`: a run waits this out once per tab it tries.
let tabSwitchTimeout: TimeInterval = 3

var cleanups: [() -> Void] = []

func report(_ message: String) {
    print("\(harness): \(message)")
    fflush(stdout)
}

func warn(_ message: String) {
    FileHandle.standardError.write(Data("\(harness): WARNING, \(message)\n".utf8))
}

func fail(_ message: String) -> Never {
    for cleanup in cleanups.reversed() { cleanup() }
    FileHandle.standardError.write(Data("\(harness): FAILED, \(message)\n".utf8))
    exit(EXIT_FAILURE)
}

// The probe returns nil once satisfied, otherwise what it sees now, for the timeout message.
func eventually(
    _ description: String,
    timeout: TimeInterval = placementTimeout,
    interval: TimeInterval = pollInterval,
    announce: Bool = true,
    _ probe: () -> String?
) {
    let deadline = Date().addingTimeInterval(timeout)
    var observed: String?

    repeat {
        observed = probe()
        if observed == nil {
            if announce { report("ok, \(description)") }
            return
        }
        // NSWorkspace updates the frontmost application only while the main run loop runs, so a
        // sleep here would leave the probe reading a stale value.
        RunLoop.current.run(until: Date().addingTimeInterval(interval))
    } while Date() < deadline

    fail("\(description), gave up after \(Int(timeout))s with \(observed ?? "nothing to report")")
}

func shell(_ launchPath: String, _ arguments: [String]) -> String {
    let process = Process()
    let output = Pipe()
    process.executableURL = URL(fileURLWithPath: launchPath)
    process.arguments = arguments
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice

    guard (try? process.run()) != nil else { fail("cannot run \(launchPath)") }

    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()

    return String(bytes: data, encoding: .utf8) ?? ""
}
