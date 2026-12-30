struct ConfigError: Error, Equatable, CustomStringConvertible {
    let line: Int
    let reason: Reason

    var description: String { "line \(line): \(reason)" }

    enum Reason: Error, Equatable, CustomStringConvertible {
        case syntax(String)
        case unknownModifier(String)
        case duplicateModifier(String)
        case missingKey(String)
        case unknownKey(String)
        case unknownAction(String)
        case malformedAction(String)
        case invalidWorkspace(String)
        case invalidDirection(String)
        case invalidResize(String)
        case invalidLayout(String)
        case invalidPager(String)
        case invalidPagerStyle(String)
        case invalidSpacing(String)

        var description: String {
            switch self {
            case let .syntax(line): return "expected `key combo = action`, got \(line)"
            case let .unknownModifier(name): return "unknown modifier \(name)"
            case let .duplicateModifier(name): return "modifier \(name) is already part of the combo"
            case let .missingKey(combo): return "\(combo) names no key"
            case let .unknownKey(name): return "unknown key \(name)"
            case let .unknownAction(name): return "unknown action \(name)"
            case let .malformedAction(action): return "expected `<action>` and its arguments, got \(action)"
            case let .invalidWorkspace(value): return "workspace must be a number from 1, got \(value)"
            case let .invalidDirection(value):
                return Self.expected("direction", oneOf: Direction.self, got: value)
            case let .invalidResize(value):
                return Self.expected("resize", oneOf: Resize.Change.self, got: value)
            case let .invalidLayout(value):
                return Self.expected("layout", oneOf: Layout.self, got: value)
            case let .invalidPager(value): return "pager must be on or off, got \(value)"
            case let .invalidPagerStyle(value):
                return Self.expected("pager-style", oneOf: Config.PagerStyle.self, got: value)
            case let .invalidSpacing(value): return "spacing must be a number of points from 1, got \(value)"
            }
        }

        private static func expected<Word: CaseIterable & RawRepresentable>(
            _ name: String,
            oneOf words: Word.Type,
            got value: String
        ) -> String where Word.RawValue == String {
            "\(name) must be one of \(words.allCases.map(\.rawValue).joined(separator: ", ")), got \(value)"
        }
    }
}
