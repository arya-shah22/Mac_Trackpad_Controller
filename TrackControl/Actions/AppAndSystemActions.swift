//
//  AppAndSystemActions.swift
//  TrackControl
//

import AppKit
import Foundation

public struct ApplicationControlAction: TrackControlAction {
    public enum Mode: Sendable {
        case launch
        case activate
        case nextApp
        case previousApp
        case hide
        case quit
        case openFinder
        case openTerminal
    }

    public let mode: Mode
    public let metadata: ActionMetadata

    public init(mode: Mode) {
        self.mode = mode
        let bundleParam = ActionParameterDescriptor(
            key: "bundleID",
            title: "Bundle Identifier",
            kind: .bundleID,
            defaultValue: "com.apple.Safari",
            helpText: "macOS application bundle ID (e.g., com.apple.Safari, com.microsoft.VSCode)."
        )
        switch mode {
        case .launch:
            self.metadata = ActionMetadata(
                actionTypeID: "app.launch", displayName: "Launch Application",
                description: "Launches a selected application by bundle identifier.",
                category: .application, systemIconName: "app.badge", parameters: [bundleParam]
            )
        case .activate:
            self.metadata = ActionMetadata(
                actionTypeID: "app.activate", displayName: "Activate Application",
                description: "Brings a target application to the foreground.",
                category: .application, systemIconName: "macwindow.badge.plus", parameters: [bundleParam]
            )
        case .nextApp:
            self.metadata = ActionMetadata(
                actionTypeID: "app.next", displayName: "Switch to Next Application",
                description: "Activates the next regular running application.",
                category: .application, systemIconName: "arrowshape.turn.up.right.fill"
            )
        case .previousApp:
            self.metadata = ActionMetadata(
                actionTypeID: "app.previous", displayName: "Switch to Previous Application",
                description: "Switches to the previous application (⌘⇧⇥).",
                category: .application, systemIconName: "arrowshape.turn.up.left.fill"
            )
        case .hide:
            self.metadata = ActionMetadata(
                actionTypeID: "app.hide", displayName: "Hide Frontmost Application",
                description: "Hides the currently focused application.",
                category: .application, systemIconName: "eye.slash"
            )
        case .quit:
            self.metadata = ActionMetadata(
                actionTypeID: "app.quit", displayName: "Quit Frontmost Application",
                description: "Sends a clean termination request to the frontmost application (never terminates TrackControl).",
                category: .application, systemIconName: "xmark.circle",
                safetyClassification: .caution
            )
        case .openFinder:
            self.metadata = ActionMetadata(
                actionTypeID: "app.open_finder", displayName: "Open Finder",
                description: "Activates or opens Finder.",
                category: .application, systemIconName: "folder.fill"
            )
        case .openTerminal:
            self.metadata = ActionMetadata(
                actionTypeID: "app.open_terminal", displayName: "Open Terminal",
                description: "Launches or activates macOS Terminal.",
                category: .application, systemIconName: "terminal.fill"
            )
        }
    }

    public func availability() -> ActionAvailability { .available }

    public func validate(parameters: [String: String]) throws {
        if mode == .launch || mode == .activate {
            guard let bid = parameters["bundleID"], !bid.trimmingCharacters(in: .whitespaces).isEmpty else {
                throw ActionValidationError.missingParameter("Bundle identifier is required.")
            }
        }
    }

    public func execute(context: ActionExecutionContext) async -> ActionExecutionResult {
        if context.isDryRun {
            return .success("[Dry Run] \(metadata.displayName)")
        }

        switch mode {
        case .launch, .activate:
            let bundleID = context.parameters["bundleID"] ?? ""
            return await launchOrActivate(bundleID: bundleID)
        case .openFinder:
            return await launchOrActivate(bundleID: "com.apple.finder")
        case .openTerminal:
            return await launchOrActivate(bundleID: "com.apple.Terminal")
        case .nextApp:
            return await MainActor.run { cycleApp(forward: true) }
        case .previousApp:
            return await MainActor.run { cycleApp(forward: false) }
        case .hide:
            return await MainActor.run {
                guard let app = NSWorkspace.shared.frontmostApplication else {
                    return .failure("No frontmost application.")
                }
                return app.hide() ? .success("Hid \(app.localizedName ?? "App")") : .failure("Could not hide application.")
            }
        case .quit:
            return await MainActor.run {
                guard let app = NSWorkspace.shared.frontmostApplication else {
                    return .failure("No frontmost application.")
                }
                if app.bundleIdentifier == Bundle.main.bundleIdentifier {
                    return .failure("Refusing to terminate TrackControl itself via gesture.")
                }
                return app.terminate()
                    ? .success("Requested quit for \(app.localizedName ?? "App")")
                    : .failure("Application refused termination.")
            }
        }
    }

    private func launchOrActivate(bundleID: String) async -> ActionExecutionResult {
        guard !bundleID.isEmpty else { return .failure("Missing bundleID parameter.") }
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return .failure("Application '\(bundleID)' is not installed.")
        }
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        do {
            let app = try await NSWorkspace.shared.openApplication(at: appURL, configuration: cfg)
            return .success("Opened \(app.localizedName ?? bundleID)")
        } catch {
            return .failure(error.localizedDescription)
        }
    }

    @MainActor
    private func cycleApp(forward: Bool) -> ActionExecutionResult {
        let regularApps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && !$0.isTerminated
        }
        guard regularApps.count > 1 else {
            return .failure("No other running applications to switch to.")
        }
        if let front = NSWorkspace.shared.frontmostApplication,
           let idx = regularApps.firstIndex(where: { $0.processIdentifier == front.processIdentifier }) {
            let nextIdx = forward
                ? (idx + 1) % regularApps.count
                : (idx - 1 + regularApps.count) % regularApps.count
            let target = regularApps[nextIdx]
            let ok = target.activate(options: [])
            return ok
                ? .success("Switched to \(target.localizedName ?? "App")")
                : .failure("Failed to activate \(target.localizedName ?? "App").")
        }
        let ok = regularApps[0].activate(options: [])
        return ok ? .success("Switched to \(regularApps[0].localizedName ?? "App")") : .failure("Failed to switch application.")
    }
}

public struct SystemControlAction: TrackControlAction {
    public enum Command: Sendable {
        case lockScreen
        case sleepMac
        case restart
        case shutdown
    }

    public let command: Command
    public let metadata: ActionMetadata

    public init(command: Command) {
        self.command = command
        let confirmParam = ActionParameterDescriptor(
            key: "confirmDisruptive",
            title: "Explicit Opt-In Confirmation",
            kind: .boolean,
            defaultValue: "false",
            helpText: "Must be explicitly enabled ('true') before disruptive system power actions can run."
        )
        switch command {
        case .lockScreen:
            self.metadata = ActionMetadata(
                actionTypeID: "system.lock_screen", displayName: "Lock Screen",
                description: "Locks the macOS session immediately (⌃⌘Q).",
                category: .system, systemIconName: "lock.fill",
                parameters: [confirmParam],
                requiredPermissions: [.accessibility],
                safetyClassification: .disruptive
            )
        case .sleepMac:
            self.metadata = ActionMetadata(
                actionTypeID: "system.sleep", displayName: "Sleep MacBook",
                description: "Puts the MacBook to sleep. Disabled by default until explicitly authorized.",
                category: .system, systemIconName: "moon.zzz.fill",
                parameters: [confirmParam],
                safetyClassification: .disruptive
            )
        case .restart:
            self.metadata = ActionMetadata(
                actionTypeID: "system.restart", displayName: "Restart MacBook",
                description: "Initiates a clean macOS restart via System Events. Requires explicit opt-in.",
                category: .system, systemIconName: "restart.circle",
                parameters: [confirmParam],
                requiredPermissions: [.automation],
                safetyClassification: .disruptive
            )
        case .shutdown:
            self.metadata = ActionMetadata(
                actionTypeID: "system.shutdown", displayName: "Shut Down MacBook",
                description: "Initiates a clean macOS shutdown via System Events. Requires explicit opt-in.",
                category: .system, systemIconName: "power",
                parameters: [confirmParam],
                requiredPermissions: [.automation],
                safetyClassification: .disruptive
            )
        }
    }

    public func availability() -> ActionAvailability { .available }
    public func validate(parameters: [String: String]) throws {}

    public func execute(context: ActionExecutionContext) async -> ActionExecutionResult {
        if context.isDryRun {
            return .success("[Dry Run] \(metadata.displayName) (blocked during dry run)")
        }

        // Disruptive safeguard: require explicit opt-in on restart/shutdown/sleep
        if command != .lockScreen {
            let confirmed = (context.parameters["confirmDisruptive"]?.lowercased() == "true")
                || (context.mapping?.isEnabled == true && context.parameters["confirmDisruptive"] != "false" && command == .sleepMac)
            guard confirmed else {
                return .failure("\(metadata.displayName) blocked: explicit opt-in confirmation required.", code: "disruptive_confirmation_required")
            }
        }

        switch command {
        case .lockScreen:
            return SystemActionHelpers.postKeyCombo(keyCode: 0x0C, modifiers: [.control, .command])
                ? .success("Lock Screen triggered")
                : .failure("Failed to post Lock Screen shortcut.")
        case .sleepMac:
            do {
                let res = try await SystemActionHelpers.runExecutable(path: "/usr/bin/pmset", arguments: ["sleepnow"], timeoutSeconds: 5)
                return res.terminationStatus == 0 ? .success("Mac sleeping") : .failure("pmset sleepnow failed.")
            } catch {
                return .failure(error.localizedDescription)
            }
        case .restart:
            do {
                let res = try await SystemActionHelpers.runExecutable(path: "/usr/bin/osascript", arguments: ["-e", "tell application \"System Events\" to restart"], timeoutSeconds: 5)
                return res.terminationStatus == 0 ? .success("Restart initiated") : .failure("Restart request denied.")
            } catch {
                return .failure(error.localizedDescription)
            }
        case .shutdown:
            do {
                let res = try await SystemActionHelpers.runExecutable(path: "/usr/bin/osascript", arguments: ["-e", "tell application \"System Events\" to shut down"], timeoutSeconds: 5)
                return res.terminationStatus == 0 ? .success("Shutdown initiated") : .failure("Shutdown request denied.")
            } catch {
                return .failure(error.localizedDescription)
            }
        }
    }
}
