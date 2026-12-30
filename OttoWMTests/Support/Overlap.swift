import Foundation

final class Overlap {
    private let condition = NSCondition()
    private var arrivals = 0
    private(set) var happened = false

    func arrive() {
        condition.lock()
        defer { condition.unlock() }

        arrivals += 1
        guard arrivals == 1 else { return condition.broadcast() }

        let deadline = Date() + 2
        while arrivals == 1, condition.wait(until: deadline) {}
        happened = arrivals > 1
    }
}
