//
//  DisplayActions.swift
//  TrackControl
//

import AppKit
import Foundation

public struct DisplayBrightnessAdjustAction: TrackControlAction {
    private static let nxKeyBrightnessUp: Int32 = 2
    private static let nxKeyBrightnessDown: Int32 = 3

    public let increase: Bool
    public let metadata: ActionMetadata

    public init(increase: Bool) {
        self.increase = increase
        self.metadata = ActionMetadata(
            actionTypeID: increase ? "display.brightness.up" : "display.brightness.down",
            displayName: increase ? "Increase Brightness" : "Decrease Brightness",
            description: "Adjusts built-in display brightness via DisplayServices with automatic HID key fallback.",
            category: .display,
            systemIconName: increase ? "sun.max.fill" : "sun.min.fill",
            parameters: [
                ActionParameterDescriptor(key: "step", title: "Step Size (0.01–0.25)", kind: .number, defaultValue: "0.06")
            ],
            supportsContinuousExecution: true
        )
    }

    public func availability() -> ActionAvailability { .available }

    public func validate(parameters: [String: String]) throws {
        if let raw = parameters["step"], let val = Double(raw), (val <= 0 || val > 0.5) {
            throw ActionValidationError.invalidParameter("Brightness step must be between 0.01 and 0.5.")
        }
    }

    public func execute(context: ActionExecutionContext) async -> ActionExecutionResult {
        let dir = increase ? 1.0 : -1.0
        let step = Double(context.parameters["step"] ?? "") ?? context.stepSize
        let bridge = SystemActionHelpers.DisplayServicesBridge.shared

        if bridge.isDirectControlAvailable, let current = bridge.getBrightness() {
            let delta = context.isContinuousStep ? abs(context.continuousDelta) * dir : step * dir
            let next = min(max(current + (delta == 0 ? step * dir : delta), 0.0), 1.0)
            if context.isDryRun {
                return .success("[Dry Run] Brightness -> \(Int((next * 100).rounded()))%", value: next)
            }
            if bridge.setBrightness(next) {
                return .success("Brightness \(Int((next * 100).rounded()))%", value: next)
            }
        }

        // Automatic fallback to public HID brightness key event
        if context.isDryRun {
            return .success("[Dry Run] Brightness \(increase ? "Up" : "Down") (HID fallback)")
        }
        let posted = await MainActor.run {
            SystemActionHelpers.postHIDSpecialKey(increase ? Self.nxKeyBrightnessUp : Self.nxKeyBrightnessDown)
        }
        return posted
            ? .success("Brightness \(increase ? "Increased" : "Decreased") (HID fallback)")
            : .failure("Failed to post brightness key event.")
    }
}

public struct DisplaySetBrightnessAction: TrackControlAction {
    public let metadata = ActionMetadata(
        actionTypeID: "display.brightness.set",
        displayName: "Set Exact Brightness",
        description: "Sets exact display brightness percentage when DisplayServices is permitted.",
        category: .display,
        systemIconName: "sun.max.circle.fill",
        parameters: [
            ActionParameterDescriptor(key: "level", title: "Brightness Percentage (0–100)", kind: .number, defaultValue: "65")
        ]
    )

    public init() {}

    public func availability() -> ActionAvailability {
        SystemActionHelpers.DisplayServicesBridge.shared.isDirectControlAvailable
            ? .available
            : ActionAvailability(isAvailable: false, reason: "DisplayServices direct brightness unavailable on current display/session.")
    }

    public func validate(parameters: [String: String]) throws {
        guard let raw = parameters["level"], let val = Double(raw), val >= 0, val <= 100 else {
            throw ActionValidationError.invalidParameter("Brightness level must be 0–100.")
        }
    }

    public func execute(context: ActionExecutionContext) async -> ActionExecutionResult {
        let pct = Double(context.parameters["level"] ?? "65") ?? 65
        let clamped = min(max(pct / 100.0, 0.0), 1.0)
        if context.isDryRun {
            return .success("[Dry Run] Set Brightness -> \(Int(pct))%", value: clamped)
        }
        let ok = SystemActionHelpers.DisplayServicesBridge.shared.setBrightness(clamped)
        return ok
            ? .success("Brightness set to \(Int(pct))%", value: clamped)
            : .failure("DisplayServices direct brightness control unavailable.")
    }
}

public struct DisplayAppearanceAction: TrackControlAction {
    public enum Mode: Sendable { case toggle, light, dark }
    public let mode: Mode
    public let metadata: ActionMetadata

    public init(mode: Mode) {
        self.mode = mode
        switch mode {
        case .toggle:
            self.metadata = ActionMetadata(
                actionTypeID: "display.appearance.toggle", displayName: "Toggle Dark Mode",
                description: "Switches macOS between Light and Dark appearance.",
                category: .display, systemIconName: "circle.lefthalf.filled",
                requiredPermissions: [.automation]
            )
        case .light:
            self.metadata = ActionMetadata(
                actionTypeID: "display.appearance.light", displayName: "Set Light Mode",
                description: "Sets macOS appearance to Light Mode.",
                category: .display, systemIconName: "sun.max",
                requiredPermissions: [.automation]
            )
        case .dark:
            self.metadata = ActionMetadata(
                actionTypeID: "display.appearance.dark", displayName: "Set Dark Mode",
                description: "Sets macOS appearance to Dark Mode.",
                category: .display, systemIconName: "moon.fill",
                requiredPermissions: [.automation]
            )
        }
    }

    public func availability() -> ActionAvailability { .available }
    public func validate(parameters: [String: String]) throws {}

    public func execute(context: ActionExecutionContext) async -> ActionExecutionResult {
        if context.isDryRun {
            return .success("[Dry Run] \(metadata.displayName)")
        }
        let scriptText: String = switch mode {
        case .toggle: "tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode"
        case .light: "tell application \"System Events\" to tell appearance preferences to set dark mode to false"
        case .dark: "tell application \"System Events\" to tell appearance preferences to set dark mode to true"
        }
        do {
            let out = try await SystemActionHelpers.runExecutable(path: "/usr/bin/osascript", arguments: ["-e", scriptText], timeoutSeconds: 5)
            return out.terminationStatus == 0
                ? .success("\(metadata.displayName) applied")
                : .failure(out.stderr.isEmpty ? "Appearance change failed (check Automation permission)." : out.stderr)
        } catch {
            return .failure(error.localizedDescription)
        }
    }
}

public struct DisplaySleepAction: TrackControlAction {
    public let metadata = ActionMetadata(
        actionTypeID: "display.sleep",
        displayName: "Display Sleep",
        description: "Puts the display to sleep without sleeping the MacBook.",
        category: .display,
        systemIconName: "display",
        safetyClassification: .caution
    )

    public init() {}
    public func availability() -> ActionAvailability { .available }
    public func validate(parameters: [String: String]) throws {}

    public func execute(context: ActionExecutionContext) async -> ActionExecutionResult {
        if context.isDryRun {
            return .success("[Dry Run] Display Sleep")
        }
        do {
            let out = try await SystemActionHelpers.runExecutable(path: "/usr/bin/pmset", arguments: ["displaysleepnow"], timeoutSeconds: 5)
            return out.terminationStatus == 0
                ? .success("Display slept")
                : .failure(out.stderr.isEmpty ? "pmset displaysleepnow failed." : out.stderr)
        } catch {
            return .failure(error.localizedDescription)
        }
    }
}

public struct KeyboardBacklightAdjustAction: TrackControlAction {
    public let increase: Bool
    public let metadata: ActionMetadata

    public init(increase: Bool) {
        self.increase = increase
        self.metadata = ActionMetadata(
            actionTypeID: increase ? "display.keyboard_backlight.up" : "display.keyboard_backlight.down",
            displayName: increase ? "Increase Keyboard Backlight" : "Decrease Keyboard Backlight",
            description: "Adjusts MacBook keyboard backlight via isolated CoreBrightness adapter.",
            category: .display,
            systemIconName: increase ? "light.max" : "light.min",
            supportsContinuousExecution: true
        )
    }

    public func availability() -> ActionAvailability {
        SystemActionHelpers.CoreBrightnessBridge.shared.isAvailable
            ? .available
            : ActionAvailability(isAvailable: false, reason: "CoreBrightness KeyboardBrightnessClient unavailable.")
    }

    public func validate(parameters: [String: String]) throws {}

    public func execute(context: ActionExecutionContext) async -> ActionExecutionResult {
        let delta = increase ? 0.1 : -0.1
        if context.isDryRun {
            return .success("[Dry Run] Keyboard Backlight \(increase ? "+" : "-")10%")
        }
        let result = await MainActor.run {
            SystemActionHelpers.CoreBrightnessBridge.shared.adjustKeyboardBacklight(delta: delta)
        }
        switch result {
        case .success(let val):
            return .success("Keyboard Backlight \(Int((val * 100).rounded()))%", value: val)
        case .failure(let err):
            return .failure(err.localizedDescription)
        }
    }
}
