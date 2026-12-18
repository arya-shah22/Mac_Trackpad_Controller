//
//  PermissionService.swift
//  TrackControl
//

import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

public struct PermissionStatus: Equatable, Sendable {
    public var accessibilityGranted: Bool
    public var inputMonitoringGranted: Bool
    public var screenRecordingGranted: Bool

    public init(
        accessibilityGranted: Bool = false,
        inputMonitoringGranted: Bool = false,
        screenRecordingGranted: Bool = false
    ) {
        self.accessibilityGranted = accessibilityGranted
        self.inputMonitoringGranted = inputMonitoringGranted
        self.screenRecordingGranted = screenRecordingGranted
    }

    public var allCorePermissionsGranted: Bool {
        accessibilityGranted && inputMonitoringGranted
    }
}

public enum PermissionKind: String, CaseIterable, Identifiable, Sendable {
    case accessibility
    case inputMonitoring
    case screenRecording
    case automation

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .accessibility: return "Accessibility"
        case .inputMonitoring: return "Input Monitoring"
        case .screenRecording: return "Screen Recording"
        case .automation: return "Automation"
        }
    }

    public var explanation: String {
        switch self {
        case .accessibility:
            return "Required for event interception (preventing unwanted clicks/drags during custom gestures), keyboard shortcuts, and window management."
        case .inputMonitoring:
            return "Required to read built-in trackpad touch coordinates and detect global modifier/emergency shortcuts."
        case .screenRecording:
            return "Required only when you trigger screenshot actions."
        case .automation:
            return "Required only when running user-authorized AppleScript, Shortcuts, or presentation controls."
        }
    }

    public var systemSettingsURL: URL? {
        switch self {
        case .accessibility:
            return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        case .inputMonitoring:
            return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")
        case .screenRecording:
            return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
        case .automation:
            return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")
        }
    }
}

@MainActor
public final class PermissionService {
    public init() {}

    public func currentStatus() -> PermissionStatus {
        PermissionStatus(
            accessibilityGranted: AXIsProcessTrusted(),
            inputMonitoringGranted: CGPreflightListenEventAccess(),
            screenRecordingGranted: CGPreflightScreenCaptureAccess()
        )
    }

    @discardableResult
    public func requestAccessibility() -> Bool {
        let key = "AXTrustedCheckOptionPrompt" as CFString
        let options = [key: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    @discardableResult
    public func requestInputMonitoring() -> Bool {
        CGRequestListenEventAccess()
    }

    @discardableResult
    public func requestScreenRecording() -> Bool {
        CGRequestScreenCaptureAccess()
    }

    public func openSystemSettings(for kind: PermissionKind) {
        guard let url = kind.systemSettingsURL else { return }
        NSWorkspace.shared.open(url)
    }
}
