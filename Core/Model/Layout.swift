enum Layout: String, CaseIterable, Codable {
    case tall
    case ocd

    var arrangement: any Arrangement.Type {
        switch self {
        case .tall: Tall.self
        case .ocd: Ocd.self
        }
    }
}
