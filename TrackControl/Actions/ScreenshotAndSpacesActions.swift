//
//  ScreenshotAndSpacesActions.swift
//  TrackControl
//

import AppKit
import CoreGraphics
import Foundation

public struct ScreenshotAction: TrackControlAction {
    public enum Mode: Sendable {
        case fullScreen
        case selectedArea
        case activeWindow
        case clipboard
    }

    public let mode: Mode
    public let metadata: ActionMetadata

    public init(mode: Mode) {
        self.mode = mode
        switch mode {
        case .fullScreen:
            self.metadata = ActionMetadata(
                actionTypeID: "screenshot.full",
                displayName: "Full-Screen Screenshot",
                description: "Captures the entire screen to file (or clipboard if configured).",
                category: .screenshot,
                systemIconName: "camera.viewfinder",
                parameters: Self.fileParams,
                requiredPermissions: [.screenRecording]
            )
        case .selectedArea:
            self.metadata = ActionMetadata(
                actionTypeID: "screenshot.selection",
                displayName: "Selected-Area Screenshot",
                description: "Opens interactive macOS crosshair selection capture.",
                category: .screenshot,
                systemIconName: "crop",
                parameters: Self.fileParams,
                requiredPermissions: [.screenRecording]
            )
        case .activeWindow:
            self.metadata = ActionMetadata(
                actionTypeID: "screenshot.window",
                displayName: "Active-Window Screenshot",
                description: "Captures the frontmost window.",
                category: .screenshot,
                systemIconName: "macwindow",
                parameters: Self.fileParams,
                requiredPermissions: [.screenRecording]
            )
        case .clipboard:
            self.metadata = ActionMetadata(
                actionTypeID: "screenshot.clipboard",
                displayName: "Screenshot to Clipboard",
                description: "Captures full screen directly to the system clipboard.",
                category: .screenshot,
                systemIconName: "doc.on.clipboard",
                requiredPermissions: [.screenRecording]
            )
        }
    }

    private static let fileParams = [
        ActionParameterDescriptor(key: "saveDirectory", title: "Save Folder", kind: .filePath, defaultValue: "~/Desktop"),
        ActionParameterDescriptor(key: "filenamePrefix", title: "Filename Prefix", kind: .text, defaultValue: "TrackControl-Screenshot"),
        ActionParameterDescriptor(key: "toClipboard", title: "Copy to Clipboard Instead", kind: .boolean, defaultValue: "false")
    ]

    public func availability() -> ActionAvailability {
        CGPreflightScreenCaptureAccess()
            ? .available
            : ActionAvailability(isAvailable: false, reason: "Screen Recording permission recommended for reliable capture.")
    }

    public func validate(parameters: [String: String]) throws {
        if let dir = parameters["saveDirectory"], !dir.isEmpty {
            let expanded = (dir as NSString).expandingTildeInPath
            if expanded.contains("..") {
                throw ActionValidationError.invalidParameter("Save folder path must not contain '..'.")
            }
        }
    }

    public func execute(context: ActionExecutionContext) async -> ActionExecutionResult {
        let toClip = (mode == .clipboard) || (context.parameters["toClipboard"]?.lowercased() == "true")
        let dirRaw = context.parameters["saveDirectory"] ?? "~/Desktop"
        let prefix = (context.parameters["filenamePrefix"] ?? "TrackControl-Screenshot")
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: "..", with: "")
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        let filename = "\(prefix)-\(formatter.string(from: Date())).png"
        let folderURL = URL(fileURLWithPath: (dirRaw as NSString).expandingTildeInPath, isDirectory: true)
        let targetURL = folderURL.appendingPathComponent(filename)

        if context.isDryRun {
            return .success("[Dry Run] \(metadata.displayName) -> \(toClip ? "Clipboard" : targetURL.path)")
        }

        var args: [String] = ["-x"]
        switch mode {
        case .fullScreen, .clipboard:
            break
        case .selectedArea:
            args.append("-i")
        case .activeWindow:
            args.append("-w")
        }

        if toClip {
            args.append("-c")
        } else {
            try? FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
            args.append(targetURL.path)
        }

        do {
            let res = try await SystemActionHelpers.runExecutable(path: "/usr/sbin/screencapture", arguments: args, timeoutSeconds: 20)
            if res.terminationStatus == 0 {
                return .success(toClip ? "Screenshot copied to clipboard" : "Saved screenshot to \(targetURL.lastPathComponent)")
            }
            return .failure(res.stderr.isEmpty ? "Screenshot cancelled or permission denied." : res.stderr)
        } catch {
            return .failure(error.localizedDescription)
        }
    }
}

public struct SpacesAction: TrackControlAction {
    public enum Mode: Sendable {
        case nextDesktop
        case previousDesktop
        case missionControl
        case showDesktop
        case appWindows
    }

    public let mode: Mode
    public let metadata: ActionMetadata

    public init(mode: Mode) {
        self.mode = mode
        switch mode {
        case .nextDesktop:
            self.metadata = ActionMetadata(
                actionTypeID: "spaces.next", displayName: "Next Desktop",
                description: "Switches to the next macOS Space using standard shortcut (⌃→).",
                category: .spaces, systemIconName: "rectangle.arrowtriangle.2.outward",
                requiredPermissions: [.accessibility]
            )
        case .previousDesktop:
            self.metadata = ActionMetadata(
                actionTypeID: "spaces.previous", displayName: "Previous Desktop",
                description: "Switches to the previous macOS Space using standard shortcut (⌃←).",
                category: .spaces, systemIconName: "rectangle.arrowtriangle.2.inward",
                requiredPermissions: [.accessibility]
            )
        case .missionControl:
            self.metadata = ActionMetadata(
                actionTypeID: "spaces.mission_control", displayName: "Mission Control",
                description: "Opens macOS Mission Control.",
                category: .spaces, systemIconName: "squares.leading.rectangle"
            )
        case .showDesktop:
            self.metadata = ActionMetadata(
                actionTypeID: "spaces.show_desktop", displayName: "Show Desktop",
                description: "Toggles Show Desktop (F11).",
                category: .spaces, systemIconName: "menubar.dock.rectangle",
                requiredPermissions: [.accessibility]
            )
        case .appWindows:
            self.metadata = ActionMetadata(
                actionTypeID: "spaces.app_windows", displayName: "Application Windows Overview",
                description: "Shows all windows for the frontmost application (⌃↓).",
                category: .spaces, systemIconName: "macwindow.on.rectangle",
                requiredPermissions: [.accessibility]
            )
        }
    }

    public func availability() -> ActionAvailability { .available }
    public func validate(parameters: [String: String]) throws {}

    public func execute(context: ActionExecutionContext) async -> ActionExecutionResult {
        if context.isDryRun {
            return .success("[Dry Run] \(metadata.displayName)")
        }

        switch mode {
        case .nextDesktop:
            return SystemActionHelpers.postKeyCombo(keyCode: 0x7C, modifiers: .control)
                ? .success("Switched to Next Desktop")
                : .failure("Failed to post Next Desktop shortcut.")
        case .previousDesktop:
            return SystemActionHelpers.postKeyCombo(keyCode: 0x7B, modifiers: .control)
                ? .success("Switched to Previous Desktop")
                : .failure("Failed to post Previous Desktop shortcut.")
        case .missionControl:
            let mcURL = URL(fileURLWithPath: "/System/Applications/Mission Control.app")
            if FileManager.default.fileExists(atPath: mcURL.path) {
                let ok = NSWorkspace.shared.open(mcURL)
                return ok ? .success("Opened Mission Control") : .failure("Failed to open Mission Control.")
            }
            return SystemActionHelpers.postKeyCombo(keyCode: 0x7E, modifiers: .control)
                ? .success("Triggered Mission Control")
                : .failure("Mission Control failed.")
        case .showDesktop:
            return SystemActionHelpers.postKeyCombo(keyCode: 0x67, modifiers: [])
                ? .success("Toggled Show Desktop")
                : .failure("Failed to post Show Desktop shortcut.")
        case .appWindows:
            return SystemActionHelpers.postKeyCombo(keyCode: 0x7D, modifiers: .control)
                ? .success("Opened Application Windows")
                : .failure("Failed to post Application Windows shortcut.")
        }
    }
}
