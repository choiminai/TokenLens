import Foundation
import ServiceManagement

enum LaunchAtLoginResult {
    case enabled
    case disabled
    case requiresApproval
    case failed(Error)
}

@MainActor
final class LaunchAtLoginManager {
    var status: SMAppService.Status {
        SMAppService.mainApp.status
    }

    var isEnabled: Bool {
        status == .enabled
    }

    func setEnabled(_ enable: Bool) -> LaunchAtLoginResult {
        do {
            if enable {
                try SMAppService.mainApp.register()
                switch SMAppService.mainApp.status {
                case .enabled:
                    return .enabled
                case .requiresApproval:
                    return .requiresApproval
                default:
                    return .enabled
                }
            } else {
                try SMAppService.mainApp.unregister()
                return .disabled
            }
        } catch {
            return .failed(error)
        }
    }
}
