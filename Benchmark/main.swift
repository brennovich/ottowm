import CoreGraphics
import Foundation

// Measures the time from posting a hotkey to reading the window at its expected frame.

// A hotkey takes single digit milliseconds, so a 1ms sleep is too coarse. 100us reads the desk
// about every 0.13ms. Without a sleep the loop starves the application main threads that reply to
// the reads.
let samplingInterval: useconds_t = 100

// The previous operation is over once every window reads the same frame this many times. The wait
// is not timed.
let settleInterval: useconds_t = 5000
let settleQuietReads = 10
let settleTimeout: TimeInterval = 2

struct Options {
    var iterations = 100
    var warmup = 2
    var instances = 1
    var output = "build/benchmark.json"
    var summary = ProcessInfo.processInfo.environment["GITHUB_STEP_SUMMARY"]
    var budgetP95: Double?
}

func parseOptions() -> Options {
    var options = Options()
    var arguments = CommandLine.arguments.dropFirst().makeIterator()

    func next(_ flag: String) -> String {
        guard let value = arguments.next() else { fail("\(flag) needs a value") }
        return value
    }

    func number(_ flag: String) -> Double {
        guard let value = Double(next(flag)), value >= 0 else { fail("\(flag) needs a number") }
        return value
    }

    while let argument = arguments.next() {
        switch argument {
        case "--iterations": options.iterations = Int(number(argument))
        case "--warmup": options.warmup = Int(number(argument))
        case "--instances": options.instances = Int(number(argument))
        case "--output": options.output = next(argument)
        case "--summary": options.summary = next(argument)
        case "--budget-p95": options.budgetP95 = number(argument)
        default:
            fail("unknown argument \(argument), usage: benchmark [--iterations N] [--warmup N] "
                + "[--instances N] [--output PATH] [--summary PATH] [--budget-p95 MS]")
        }
    }

    guard options.iterations > 0 else { fail("--iterations needs at least one iteration") }
    guard options.instances > 0 else { fail("--instances needs at least one desk") }

    return options
}

func trimmed(_ output: String) -> String {
    output.trimmingCharacters(in: .whitespacesAndNewlines)
}

func installedApp() -> (version: String, build: String) {
    guard let info = Bundle(path: appPath)?.infoDictionary,
          let version = info["CFBundleShortVersionString"] as? String,
          let build = info["CFBundleVersion"] as? String
    else { fail("cannot read the version of \(appPath)") }

    return (version, build)
}

func operatingSystem() -> String {
    let version = ProcessInfo.processInfo.operatingSystemVersion

    return "macOS \(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
}

func commit() -> String {
    if let sha = ProcessInfo.processInfo.environment["GITHUB_SHA"] { return sha }
    let sha = trimmed(shell("/usr/bin/git", ["rev-parse", "HEAD"]))

    return sha.isEmpty ? "unknown" : sha
}

func sysctl(_ key: String) -> String {
    trimmed(shell("/usr/sbin/sysctl", ["-n", key]))
}

func write(_ data: Data, to path: String) {
    let url = URL(fileURLWithPath: path)
    try? FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true
    )
    guard (try? data.write(to: url)) != nil else { fail("cannot write \(path)") }
}

// The GitHub step summary file is shared by every step.
func append(_ text: String, to path: String) {
    guard FileManager.default.fileExists(atPath: path),
          let handle = FileHandle(forWritingAtPath: path)
    else { return write(Data("\(text)\n".utf8), to: path) }

    handle.seekToEndOfFile()
    handle.write(Data("\n\(text)\n".utf8))
    handle.closeFile()
}

let options = parseOptions()
// Arranged, because a focus move is measured against the window it is expected to land on.
let session = Session.start(instances: options.instances, arranged: true)

func settleDesk() {
    var previous: [CGRect?] = []
    var quiet = 0
    let deadline = Date().addingTimeInterval(settleTimeout)

    while Date() < deadline {
        let frames = session.subjects.map { $0.frame() }
        quiet = frames == previous ? quiet + 1 : 0
        previous = frames

        if quiet >= settleQuietReads { return }
        usleep(settleInterval)
    }

    report("the desk would not go quiet within \(Int(settleTimeout))s, measuring anyway")
}

// Each operation keeps its own sampling, since they do not poll the same number of windows.
// - Returns: `nil` when the desk never settled, so one failed sample does not end the run.
func measure(_ description: String, _ trigger: () -> Void, until settled: () -> Bool) -> Observation? {
    settleDesk()

    guard !settled() else {
        warn("\(description) already, the hotkey would measure nothing, dropping the sample")
        return nil
    }

    var sampling = Sampling()
    let start = DispatchTime.now().uptimeNanoseconds
    trigger()

    var previous = start
    while true {
        let now = DispatchTime.now().uptimeNanoseconds
        sampling.record(now - previous)
        previous = now

        if settled() {
            return Observation(milliseconds: Double(now - start) / 1_000_000, sampling: sampling)
        }

        guard Double(now - start) < placementTimeout * 1_000_000_000 else {
            warn("\(description) did not happen within \(Int(placementTimeout))s, \(session.standing), "
                + "dropping the sample")
            return nil
        }
        usleep(samplingInterval)
    }
}

func movedAway() -> Bool {
    session.isParked(session.movable)
}

func swapped() -> Bool {
    session.movable.isWhereItWas && session.others.allSatisfy(session.isParked)
}

func deskIsBack() -> Bool {
    session.subjects.allSatisfy { $0.isWhereItWas }
}

func swappedBack() -> Bool {
    session.isParked(session.movable) && session.others.allSatisfy { $0.isWhereItWas }
}

var move = Latency("move-window-to-workspace")
var switchTo = Latency("switch-to-workspace")
var focusMove = Latency("focus-direction")
var activation = Latency("activate-parked-application")
let terminal = session.subject(named: "Terminal")

// Two desk instances put two Safari windows in the same quarter, and which one a focus move north
// lands on is not known here.
let measuresFocus = options.instances == 1

report("measuring \(options.iterations) iterations after \(options.warmup) warmup ones, "
    + "on \(session.subjects.count) windows across \(options.instances) desk instances")

if !measuresFocus {
    report("focus-direction is not measured across \(options.instances) desk instances")
}

for iteration in 1...(options.warmup + options.iterations) {
    session.movable.focus()

    let moved = measure("the moved window parked", { moveWindowToWorkspace(2) }, until: movedAway)
    let switched = measure("the desk swapped", { switchToWorkspace(2) }, until: swapped)
    let activatedBack = measure(
        "the desk swapped back", { terminal.activateApplication() }, until: swappedBack
    )

    // Not recorded: the way back starts from another state than the operations above.
    _ = measure("the desk swapped", { switchToWorkspace(2) }, until: swapped)
    session.movable.focus()
    _ = measure("the moved window parked", { moveWindowToWorkspace(1) }, until: movedAway)
    _ = measure("the desk came back", { switchToWorkspace(1) }, until: deskIsBack)

    // A switch can leave the focus on any window, and the move north lands on Safari only from the
    // movable one.
    var focused: Observation?
    if measuresFocus {
        session.movable.focus()
        focused = measure(
            "the focus moved north",
            { focusNeighbor(.north) },
            until: { session.subject(named: "Safari").hasFocus }
        )
    }

    guard iteration > options.warmup else { continue }

    if let moved { move.record(moved) }
    if let switched { switchTo.record(switched) }
    if let activatedBack { activation.record(activatedBack) }
    if let focused { focusMove.record(focused) }

    report("iteration \(iteration - options.warmup)/\(options.iterations)")
}

session.finish()

// An operation with no sample would be reported as zeros.
let latencies = measuresFocus ? [move, switchTo, activation, focusMove] : [move, switchTo, activation]
let unmeasured = latencies.filter { $0.samples.isEmpty }.map { $0.operation }
guard unmeasured.isEmpty else {
    fail("every iteration missed \(unmeasured.joined(separator: " and ")), there is nothing to report")
}

let app = installedApp()
let record = Record(
    recordedAt: ISO8601DateFormatter().string(from: Date()),
    version: app.version,
    build: app.build,
    commit: commit(),
    os: operatingSystem(),
    model: sysctl("hw.model"),
    cpu: sysctl("machdep.cpu.brand_string"),
    cores: ProcessInfo.processInfo.activeProcessorCount,
    windows: session.subjects.map { $0.name },
    instances: options.instances,
    iterations: options.iterations,
    warmup: options.warmup,
    summaries: latencies.map { $0.summary }
)

write(record.json, to: options.output)
if let summary = options.summary { append(record.markdown, to: summary) }

print(record.markdown)
report("recorded \(options.output)")

if let budget = options.budgetP95 {
    let overBudget = record.summaries.filter { $0.p95 > budget }
    guard overBudget.isEmpty else {
        fail(overBudget
            .map { "\($0.operation) p95 \(String(format: "%.1f", $0.p95))ms over the \(Int(budget))ms budget" }
            .joined(separator: ", "))
    }
}

report("PASSED")
