import Foundation

enum StatusAction: Equatable {
    case openSettings
    case revealConfig
    case createConfig
    case reload
    case copyDiagnostics
    case copyFixes
    case setLaunchAtLogin(Bool)
    case openLoginItems
}

protocol StatusPanel: AnyObject {
    var isVisible: Bool { get }
    var perform: ((StatusAction) -> Void)? { get set }

    func render(_ report: StatusReport)
    func show()
    func hide()
}
