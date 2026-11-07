import CoreGraphics

/// Lengths in proportion to weights.
struct Shares {
    let weights: [CGFloat]

    /// A length that falls below its floor is held at the floor, and the others share what is
    /// left by their weights.
    /// - Returns: `nil` when the floors add up to more than `length`.
    func split(_ length: CGFloat, floors: [CGFloat]) -> [CGFloat]? {
        guard floors.reduce(0, +) <= length else { return nil }

        var held = Set<Int>()
        var lengths = floors
        while true {
            let free = length - held.map { floors[$0] }.reduce(0, +)
            let others = weights.indices.filter { !held.contains($0) }
            let weight = others.map { weights[$0] }.reduce(0, +)
            for index in others { lengths[index] = free * weights[index] / weight }

            let below = others.filter { lengths[$0] < floors[$0] }
            guard !below.isEmpty else { return lengths }
            for index in below { lengths[index] = floors[index] }
            held.formUnion(below)
        }
    }
}
