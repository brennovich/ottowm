import CoreGraphics

/// The slots of an `arrange ocd`: the windows tidied where they stand. Each window keeps its
/// side of the others and its size, and grows to line its edges up with its neighbours, in a
/// block centered on the screen. A block larger than the screen shrinks.
///
/// The slots are frames on the screen, fitted when the arrangement is made: a change of the
/// screen leaves them where they were.
struct Ocd: Arrangement {
    static let layout = Layout.ocd
    static let coversEveryWindow = true

    var windowIds: [CGWindowID]
    /// The frame each window was tidied from.
    private let sources: [CGRect]
    private var slots: [CGRect]

    init(around _: CGWindowID, frames: [CGWindowID: CGRect]) {
        let sorted = frames.sorted { ($0.value.midY, $0.value.midX, $0.key) < ($1.value.midY, $1.value.midX, $1.key) }
        windowIds = sorted.map(\.key)
        sources = sorted.map(\.value)
        slots = sources
    }

    func slots(within _: CGRect, gap _: CGFloat) -> [CGRect] {
        slots
    }

    /// Each window takes its source size when there is room, else shrinks with the others by
    /// their sizes down to its minimum. A fixed-size window keeps its size at the top left of
    /// its cell, and never shrinks below it.
    func fitted(
        to minimums: [CGWindowID: CGSize],
        fixedSizes: [CGWindowID: CGSize],
        within bounds: CGRect,
        gap: CGFloat,
        floor: CGFloat
    ) -> Ocd? {
        let minimum = windowIds.map { windowId in
            if let fixed = fixedSizes[windowId] { return fixed }
            let known = minimums[windowId] ?? .zero
            return CGSize(width: max(known.width, floor), height: max(known.height, floor))
        }
        let natural = zip(sources, minimum).map { source, minimum in
            CGSize(width: max(source.width, minimum.width), height: max(source.height, minimum.height))
        }

        let block = Part.cutting(Array(sources.indices), sources, preferring: bounds.width >= bounds.height ? .x : .y)
        let smallest = block.size(minimum, gap: gap)
        guard smallest.width <= bounds.width, smallest.height <= bounds.height else { return nil }

        let largest = block.size(natural, gap: gap)
        let size = CGSize(width: min(largest.width, bounds.width), height: min(largest.height, bounds.height))
        let rect = CGRect(origin: CGPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2), size: size)
        guard let cells = block.cells(in: rect, natural: natural, minimum: minimum, gap: gap) else { return nil }

        var fitted = self
        fitted.slots = zip(windowIds, cells.sorted { $0.key < $1.key }.map(\.value)).map { windowId, cell in
            fixedSizes[windowId].map { CGRect(origin: cell.origin, size: $0) } ?? cell
        }
        return fitted
    }
}

private enum Axis {
    case x, y

    var across: Axis {
        self == .x ? .y : .x
    }

    func length(of size: CGSize) -> CGFloat {
        self == .x ? size.width : size.height
    }

    func span(of frame: CGRect) -> ClosedRange<CGFloat> {
        self == .x ? frame.minX ... frame.maxX : frame.minY ... frame.maxY
    }

    func middle(of frame: CGRect) -> CGFloat {
        self == .x ? frame.midX : frame.midY
    }

    func size(along: CGFloat, across: CGFloat) -> CGSize {
        self == .x ? CGSize(width: along, height: across) : CGSize(width: across, height: along)
    }

    func moved(_ point: CGPoint, by length: CGFloat) -> CGPoint {
        self == .x ? CGPoint(x: point.x + length, y: point.y) : CGPoint(x: point.x, y: point.y + length)
    }
}

/// A window, or parts side by side along an axis. Indices refer to the windows of the `Ocd`.
private indirect enum Part {
    case window(Int)
    case parts(Axis, [Part])

    /// Cuts the frames in two groups where they overlap least, relative to the shorter group on
    /// that axis, and cuts each group again. An equal overlap cuts along `preferred`. A group cut
    /// along the axis it was cut from joins the parts of its parent.
    static func cutting(_ indices: [Int], _ frames: [CGRect], preferring preferred: Axis) -> Part {
        let cuts = [preferred, preferred.across].flatMap { axis in
            let sorted = indices.sorted { lhs, rhs in
                (axis.middle(of: frames[lhs]), axis.across.middle(of: frames[lhs]), lhs)
                    < (axis.middle(of: frames[rhs]), axis.across.middle(of: frames[rhs]), rhs)
            }
            return (1 ..< sorted.count).map { count in
                let groups = [Array(sorted[..<count]), Array(sorted[count...])]
                let spans = groups.map { group in axis.span(of: group.map { frames[$0] }.reduce(.null) { $0.union($1) }) }
                return (axis: axis, groups: groups, overlap: overlap(spans[0], spans[1]))
            }
        }
        guard let cut = cuts.enumerated().min(by: { ($0.element.overlap, $0.offset) < ($1.element.overlap, $1.offset) })?.element
        else { return .window(indices[0]) }

        return .parts(cut.axis, cut.groups.flatMap { group -> [Part] in
            let part = cutting(group, frames, preferring: preferred)
            if case let .parts(axis, inner) = part, axis == cut.axis { return inner }
            return [part]
        })
    }

    func size(_ sizes: [CGSize], gap: CGFloat) -> CGSize {
        switch self {
        case let .window(index):
            return sizes[index]
        case let .parts(axis, parts):
            let partSizes = parts.map { $0.size(sizes, gap: gap) }
            let along = partSizes.map(axis.length).reduce(0, +) + gap * CGFloat(parts.count - 1)
            return axis.size(along: along, across: partSizes.map(axis.across.length).max() ?? 0)
        }
    }

    /// Each part takes the whole of `rect` across the axis, and a length along it shared by
    /// the natural sizes, held at the minimum ones.
    /// - Returns: the cell of each window, `nil` when the minimums do not fit `rect`.
    func cells(in rect: CGRect, natural: [CGSize], minimum: [CGSize], gap: CGFloat) -> [Int: CGRect]? {
        switch self {
        case let .window(index):
            return [index: rect]
        case let .parts(axis, parts):
            let shares = Shares(weights: parts.map { axis.length(of: $0.size(natural, gap: gap)) })
            let floors = parts.map { axis.length(of: $0.size(minimum, gap: gap)) }
            let free = axis.length(of: rect.size) - gap * CGFloat(parts.count - 1)
            guard let lengths = shares.split(free, floors: floors) else { return nil }

            var cells: [Int: CGRect] = [:]
            var origin = rect.origin
            for (part, length) in zip(parts, lengths) {
                let partRect = CGRect(origin: origin, size: axis.size(along: length, across: axis.across.length(of: rect.size)))
                guard let partCells = part.cells(in: partRect, natural: natural, minimum: minimum, gap: gap) else { return nil }
                cells.merge(partCells) { $1 }
                origin = axis.moved(origin, by: length + gap)
            }
            return cells
        }
    }

    private static func overlap(_ span: ClosedRange<CGFloat>, _ other: ClosedRange<CGFloat>) -> CGFloat {
        let shorter = min(span.upperBound - span.lowerBound, other.upperBound - other.lowerBound)
        let overlap = max(0, min(span.upperBound, other.upperBound) - max(span.lowerBound, other.lowerBound))
        return shorter > 0 ? overlap / shorter : 0
    }
}
