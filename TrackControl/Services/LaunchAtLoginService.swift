//
//  LaunchAtLoginService.swift
//  TrackControl
//

import Foundation
import OSLog
import ServiceManagement

@MainActor
public final class LaunchAtLoginService {
    public init() {}

    public var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    public var statusDescription: String {
        switch SMAppService.mainApp.status {
        case .enabled: return "Enabled"
        case .notRegistered: return "Not Registered"
        case .requiresApproval: return "Requires Approval in System Settings"
        case .notFound: return "App bundle not registered (available when installed in /Applications)"
        @unknown default: return "Unknown"
        }
    }

    public func setEnabled(_ enabled: Bool) -> Result<Bool, Error> {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            return .success(isEnabled)
        } catch {
            TCLog.config.error("SMAppService update failed: \(error.localizedDescription, privacy: .public)")
            return .failure(error)
        }
    }
}
