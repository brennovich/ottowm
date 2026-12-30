extension Action {
    static func parse(_ text: String) -> Result<Action, ConfigError.Reason> {
        let parts = text.split(separator: " ").map(String.init)

        guard let verb = parts.first else { return .failure(.malformedAction(text)) }

        if let action = actionsByVerb[verb] {
            guard parts.count == 1 else { return .failure(.malformedAction(text)) }
            return .success(action)
        }

        guard let parse = argumentActionsByVerb[verb] else { return .failure(.unknownAction(verb)) }
        guard parts.count == 2 else { return .failure(.malformedAction(text)) }

        return parse(parts[1])
    }

    private static let actionsByVerb: [String: Action] = [
        "center-window": .centerWindow,
        "maximize": .maximize,
    ]

    private static let argumentActionsByVerb: [String: (String) -> Result<Action, ConfigError.Reason>] = [
        "switch-to-workspace": { workspace($0).map(Action.switchToWorkspace) },
        "move-window-to-workspace": { workspace($0).map(Action.moveWindowToWorkspace) },
        "focus": { word($0, or: ConfigError.Reason.invalidDirection).map(Action.focus) },
        "tile": { word($0, or: ConfigError.Reason.invalidDirection).map(Action.tile) },
        "move-window": { word($0, or: ConfigError.Reason.invalidDirection).map(Action.moveWindow) },
        "resize": { word($0, or: ConfigError.Reason.invalidResize).map(Action.resize) },
        "arrange": { word($0, or: ConfigError.Reason.invalidLayout).map(Action.arrange) },
    ]

    private static func workspace(_ text: String) -> Result<Int, ConfigError.Reason> {
        guard let workspace = Int(text), workspace >= 1 else { return .failure(.invalidWorkspace(text)) }

        return .success(workspace)
    }

    private static func word<Word: RawRepresentable>(
        _ text: String,
        or reason: (String) -> ConfigError.Reason
    ) -> Result<Word, ConfigError.Reason> where Word.RawValue == String {
        guard let word = Word(rawValue: text) else { return .failure(reason(text)) }

        return .success(word)
    }
}
