//
//  ProductivityBrowserPresentationDeveloperActions.swift
//  TrackControl
//

import AppKit
import Foundation

// MARK: - Productivity Actions

public struct ProductivityShortcutAction: TrackControlAction {
    public enum Preset: Sendable {
        case copy, paste, cut, undo, redo, selectAll, insertText, customShortcut, shortcutSequence
    }

    public let preset: Preset
    public let metadata: ActionMetadata

    public init(preset: Preset) {
        self.preset = preset
        switch preset {
        case .copy:
            self.metadata = ActionMetadata(
                actionTypeID: "productivity.copy", displayName: "Copy",
                description: "Sends ⌘C.", category: .productivity, systemIconName: "doc.on.doc",
                requiredPermissions: [.accessibility]
            )
        case .paste:
            self.metadata = ActionMetadata(
                actionTypeID: "productivity.paste", displayName: "Paste",
                description: "Sends ⌘V.", category: .productivity, systemIconName: "doc.on.clipboard",
                requiredPermissions: [.accessibility]
            )
        case .cut:
            self.metadata = ActionMetadata(
                actionTypeID: "productivity.cut", displayName: "Cut",
                description: "Sends ⌘X.", category: .productivity, systemIconName: "scissors",
                requiredPermissions: [.accessibility]
            )
        case .undo:
            self.metadata = ActionMetadata(
                actionTypeID: "productivity.undo", displayName: "Undo",
                description: "Sends ⌘Z.", category: .productivity, systemIconName: "arrow.uturn.backward",
                requiredPermissions: [.accessibility]
            )
        case .redo:
            self.metadata = ActionMetadata(
                actionTypeID: "productivity.redo", displayName: "Redo",
                description: "Sends ⌘⇧Z.", category: .productivity, systemIconName: "arrow.uturn.forward",
                requiredPermissions: [.accessibility]
            )
        case .selectAll:
            self.metadata = ActionMetadata(
                actionTypeID: "productivity.select_all", displayName: "Select All",
                description: "Sends ⌘A.", category: .productivity, systemIconName: "selection.pin.in.out",
                requiredPermissions: [.accessibility]
            )
        case .insertText:
            self.metadata = ActionMetadata(
                actionTypeID: "productivity.insert_text", displayName: "Insert Predefined Text",
                description: "Types predefined non-sensitive text into the focused field.",
                category: .productivity, systemIconName: "text.cursor",
                parameters: [ActionParameterDescriptor(key: "text", title: "Text to Insert", kind: .text, defaultValue: "")],
                requiredPermissions: [.accessibility]
            )
        case .customShortcut:
            self.metadata = ActionMetadata(
                actionTypeID: "productivity.shortcut", displayName: "Custom Keyboard Shortcut",
                description: "Dispatches a configurable shortcut (e.g. cmd+shift+p).",
                category: .productivity, systemIconName: "command",
                parameters: [ActionParameterDescriptor(key: "shortcut", title: "Shortcut (e.g. cmd+shift+p)", kind: .text, defaultValue: "cmd+space")],
                requiredPermissions: [.accessibility]
            )
        case .shortcutSequence:
            self.metadata = ActionMetadata(
                actionTypeID: "productivity.shortcut_sequence", displayName: "Keyboard Shortcut Sequence",
                description: "Dispatches comma-separated shortcuts in sequence.",
                category: .productivity, systemIconName: "keyboard",
                parameters: [ActionParameterDescriptor(key: "sequence", title: "Shortcuts (comma-separated)", kind: .text, defaultValue: "cmd+c,cmd+v")],
                requiredPermissions: [.accessibility]
            )
        }
    }

    public func availability() -> ActionAvailability { .available }

    public func validate(parameters: [String: String]) throws {
        switch preset {
        case .customShortcut:
            let s = parameters["shortcut"] ?? ""
            guard SystemActionHelpers.parseShortcut(s) != nil else {
                throw ActionValidationError.invalidParameter("Invalid shortcut '\(s)'. Use format like 'cmd+shift+z'.")
            }
        case .shortcutSequence:
            let parts = (parameters["sequence"] ?? "").split(separator: ",").map(String.init)
            guard !parts.isEmpty, parts.allSatisfy({ SystemActionHelpers.parseShortcut($0) != nil }) else {
                throw ActionValidationError.invalidParameter("Invalid shortcut sequence.")
            }
        case .insertText:
            guard let t = parameters["text"], !t.isEmpty else {
                throw ActionValidationError.missingParameter("Text parameter cannot be empty.")
            }
        default:
            break
        }
    }

    public func execute(context: ActionExecutionContext) async -> ActionExecutionResult {
        if context.isDryRun {
            return .success("[Dry Run] \(metadata.displayName)")
        }
        switch preset {
        case .copy: return post(0x08, .command, "Copied")
        case .paste: return post(0x09, .command, "Pasted")
        case .cut: return post(0x07, .command, "Cut")
        case .undo: return post(0x06, .command, "Undo")
        case .redo: return post(0x06, [.command, .shift], "Redo")
        case .selectAll: return post(0x00, .command, "Select All")
        case .insertText:
            let text = context.parameters["text"] ?? ""
            guard !text.isEmpty else { return .failure("Text parameter is empty.") }
            return SystemActionHelpers.typeText(text) ? .success("Inserted text") : .failure("Failed to insert text.")
        case .customShortcut:
            let raw = context.parameters["shortcut"] ?? ""
            guard let parsed = SystemActionHelpers.parseShortcut(raw) else {
                return .failure("Invalid shortcut '\(raw)'.")
            }
            return post(parsed.keyCode, parsed.modifiers, "Shortcut \(raw)")
        case .shortcutSequence:
            let parts = (context.parameters["sequence"] ?? "").split(separator: ",").map(String.init)
            let combos = parts.compactMap(SystemActionHelpers.parseShortcut)
            guard combos.count == parts.count, !combos.isEmpty else {
                return .failure("Invalid shortcut sequence.")
            }
            let ok = await SystemActionHelpers.postKeySequence(combos)
            return ok ? .success("Executed \(combos.count) shortcut(s)") : .failure("Shortcut sequence failed.")
        }
    }

    private func post(_ code: CGKeyCode, _ mods: KeyboardModifierMask, _ label: String) -> ActionExecutionResult {
        SystemActionHelpers.postKeyCombo(keyCode: code, modifiers: mods)
            ? .success(label)
            : .failure("Failed to post keyboard event.")
    }
}

// MARK: - Files & Browser Actions

public struct FilesAndBrowserAction: TrackControlAction {
    public enum Mode: Sendable {
        case openFile, openFolder, openURL
        case nextTab, previousTab, newTab, closeTab, refreshPage, navigateBack, navigateForward
    }

    public let mode: Mode
    public let metadata: ActionMetadata

    public init(mode: Mode) {
        self.mode = mode
        switch mode {
        case .openFile:
            self.metadata = ActionMetadata(
                actionTypeID: "files.open_file", displayName: "Open File",
                description: "Opens a specified local file with its default application.",
                category: .filesAndBrowser, systemIconName: "doc",
                parameters: [ActionParameterDescriptor(key: "path", title: "File Path", kind: .filePath, defaultValue: "")]
            )
        case .openFolder:
            self.metadata = ActionMetadata(
                actionTypeID: "files.open_folder", displayName: "Open Folder",
                description: "Opens a specified directory in Finder.",
                category: .filesAndBrowser, systemIconName: "folder",
                parameters: [ActionParameterDescriptor(key: "path", title: "Folder Path", kind: .filePath, defaultValue: "~/Documents")]
            )
        case .openURL:
            self.metadata = ActionMetadata(
                actionTypeID: "files.open_url", displayName: "Open URL",
                description: "Opens an HTTP/HTTPS URL in your default browser.",
                category: .filesAndBrowser, systemIconName: "globe",
                parameters: [ActionParameterDescriptor(key: "url", title: "URL", kind: .text, defaultValue: "https://apple.com")]
            )
        case .nextTab:
            self.metadata = ActionMetadata(
                actionTypeID: "browser.next_tab", displayName: "Next Browser Tab",
                description: "Switches to the next browser tab (⌃⇥).",
                category: .filesAndBrowser, systemIconName: "arrow.right.square", requiredPermissions: [.accessibility]
            )
        case .previousTab:
            self.metadata = ActionMetadata(
                actionTypeID: "browser.previous_tab", displayName: "Previous Browser Tab",
                description: "Switches to the previous browser tab (⌃⇧⇥).",
                category: .filesAndBrowser, systemIconName: "arrow.left.square", requiredPermissions: [.accessibility]
            )
        case .newTab:
            self.metadata = ActionMetadata(
                actionTypeID: "browser.new_tab", displayName: "New Browser Tab",
                description: "Opens a new tab (⌘T).",
                category: .filesAndBrowser, systemIconName: "plus.square", requiredPermissions: [.accessibility]
            )
        case .closeTab:
            self.metadata = ActionMetadata(
                actionTypeID: "browser.close_tab", displayName: "Close Browser Tab",
                description: "Closes the active tab (⌘W).",
                category: .filesAndBrowser, systemIconName: "xmark.square", requiredPermissions: [.accessibility]
            )
        case .refreshPage:
            self.metadata = ActionMetadata(
                actionTypeID: "browser.refresh", displayName: "Refresh Page",
                description: "Reloads the active browser page (⌘R).",
                category: .filesAndBrowser, systemIconName: "arrow.clockwise", requiredPermissions: [.accessibility]
            )
        case .navigateBack:
            self.metadata = ActionMetadata(
                actionTypeID: "browser.back", displayName: "Navigate Backward",
                description: "Navigates back in browser history (⌘[).",
                category: .filesAndBrowser, systemIconName: "chevron.backward.square", requiredPermissions: [.accessibility]
            )
        case .navigateForward:
            self.metadata = ActionMetadata(
                actionTypeID: "browser.forward", displayName: "Navigate Forward",
                description: "Navigates forward in browser history (⌘]).",
                category: .filesAndBrowser, systemIconName: "chevron.forward.square", requiredPermissions: [.accessibility]
            )
        }
    }

    public func availability() -> ActionAvailability { .available }

    public func validate(parameters: [String: String]) throws {
        switch mode {
        case .openFile, .openFolder:
            guard let p = parameters["path"], !p.trimmingCharacters(in: .whitespaces).isEmpty else {
                throw ActionValidationError.missingParameter("Path is required.")
            }
        case .openURL:
            guard let raw = parameters["url"],
                  let url = URL(string: raw),
                  let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https" else {
                throw ActionValidationError.invalidParameter("URL must start with http:// or https://.")
            }
        default:
            break
        }
    }

    public func execute(context: ActionExecutionContext) async -> ActionExecutionResult {
        if context.isDryRun {
            return .success("[Dry Run] \(metadata.displayName)")
        }
        switch mode {
        case .openFile, .openFolder:
            let expanded = ((context.parameters["path"] ?? "") as NSString).expandingTildeInPath
            guard FileManager.default.fileExists(atPath: expanded) else {
                return .failure("Path does not exist: \(expanded)")
            }
            let ok = await MainActor.run { NSWorkspace.shared.open(URL(fileURLWithPath: expanded)) }
            return ok ? .success("Opened \(expanded)") : .failure("Failed to open path.")
        case .openURL:
            let raw = context.parameters["url"] ?? ""
            guard let url = URL(string: raw), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
                return .failure("Invalid URL.")
            }
            let ok = await MainActor.run { NSWorkspace.shared.open(url) }
            return ok ? .success("Opened \(raw)") : .failure("Failed to open URL.")
        case .nextTab:
            return SystemActionHelpers.postKeyCombo(keyCode: 0x30, modifiers: .control) ? .success("Next Tab") : .failure("Failed.")
        case .previousTab:
            return SystemActionHelpers.postKeyCombo(keyCode: 0x30, modifiers: [.control, .shift]) ? .success("Previous Tab") : .failure("Failed.")
        case .newTab:
            return SystemActionHelpers.postKeyCombo(keyCode: 0x11, modifiers: .command) ? .success("New Tab") : .failure("Failed.")
        case .closeTab:
            return SystemActionHelpers.postKeyCombo(keyCode: 0x0D, modifiers: .command) ? .success("Close Tab") : .failure("Failed.")
        case .refreshPage:
            return SystemActionHelpers.postKeyCombo(keyCode: 0x0F, modifiers: .command) ? .success("Refresh") : .failure("Failed.")
        case .navigateBack:
            return SystemActionHelpers.postKeyCombo(keyCode: 0x21, modifiers: .command) ? .success("Back") : .failure("Failed.")
        case .navigateForward:
            return SystemActionHelpers.postKeyCombo(keyCode: 0x1E, modifiers: .command) ? .success("Forward") : .failure("Failed.")
        }
    }
}

// MARK: - Presentation Controls

public struct PresentationControlAction: TrackControlAction {
    public enum Mode: Sendable { case nextSlide, previousSlide, startPresentation, endPresentation }
    public let mode: Mode
    public let metadata: ActionMetadata

    public init(mode: Mode) {
        self.mode = mode
        let targetParam = ActionParameterDescriptor(
            key: "app",
            title: "Presentation App",
            kind: .choice,
            defaultValue: "Auto",
            allowedValues: ["Auto", "Keynote", "PowerPoint", "Preview"]
        )
        switch mode {
        case .nextSlide:
            self.metadata = ActionMetadata(
                actionTypeID: "presentation.next_slide", displayName: "Next Slide",
                description: "Advances to the next slide.", category: .presentation,
                systemIconName: "arrow.right.circle.fill", parameters: [targetParam], requiredPermissions: [.accessibility]
            )
        case .previousSlide:
            self.metadata = ActionMetadata(
                actionTypeID: "presentation.previous_slide", displayName: "Previous Slide",
                description: "Returns to the previous slide.", category: .presentation,
                systemIconName: "arrow.left.circle.fill", parameters: [targetParam], requiredPermissions: [.accessibility]
            )
        case .startPresentation:
            self.metadata = ActionMetadata(
                actionTypeID: "presentation.start", displayName: "Start Presentation",
                description: "Starts slideshow mode (Keynote ⌥⌘P / PowerPoint ⇧⌘Return / Preview ⇧⌘F).",
                category: .presentation, systemIconName: "play.rectangle.fill", parameters: [targetParam], requiredPermissions: [.accessibility]
            )
        case .endPresentation:
            self.metadata = ActionMetadata(
                actionTypeID: "presentation.end", displayName: "End Presentation",
                description: "Exits slideshow mode (Escape).",
                category: .presentation, systemIconName: "stop.circle", parameters: [targetParam], requiredPermissions: [.accessibility]
            )
        }
    }

    public func availability() -> ActionAvailability { .available }
    public func validate(parameters: [String: String]) throws {}

    public func execute(context: ActionExecutionContext) async -> ActionExecutionResult {
        if context.isDryRun {
            return .success("[Dry Run] \(metadata.displayName)")
        }
        let frontBundle = await MainActor.run { NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "" }
        let appChoice = context.parameters["app"] ?? "Auto"

        switch mode {
        case .nextSlide:
            return SystemActionHelpers.postKeyCombo(keyCode: 0x7C, modifiers: [])
                ? .success("Next Slide")
                : .failure("Failed to send Next Slide key.")
        case .previousSlide:
            return SystemActionHelpers.postKeyCombo(keyCode: 0x7B, modifiers: [])
                ? .success("Previous Slide")
                : .failure("Failed to send Previous Slide key.")
        case .endPresentation:
            return SystemActionHelpers.postKeyCombo(keyCode: 0x35, modifiers: [])
                ? .success("Ended Presentation")
                : .failure("Failed to send Escape.")
        case .startPresentation:
            let isPowerPoint = (appChoice == "PowerPoint") || (appChoice == "Auto" && frontBundle.contains("Powerpoint"))
            let isPreview = (appChoice == "Preview") || (appChoice == "Auto" && frontBundle == "com.apple.Preview")
            if isPowerPoint {
                return SystemActionHelpers.postKeyCombo(keyCode: 0x24, modifiers: [.command, .shift])
                    ? .success("Started PowerPoint Slideshow")
                    : .failure("Failed.")
            } else if isPreview {
                return SystemActionHelpers.postKeyCombo(keyCode: 0x03, modifiers: [.command, .shift])
                    ? .success("Started Preview Fullscreen")
                    : .failure("Failed.")
            } else {
                return SystemActionHelpers.postKeyCombo(keyCode: 0x23, modifiers: [.option, .command])
                    ? .success("Started Keynote Presentation")
                    : .failure("Failed.")
            }
        }
    }
}

// MARK: - Developer & Custom Actions

public struct DeveloperCustomAction: TrackControlAction {
    public enum Mode: Sendable {
        case shellScript
        case appleScript
        case appleShortcut
        case command
        case openProjectFolder
        case launchDevTool
    }

    public let mode: Mode
    public let metadata: ActionMetadata

    public init(mode: Mode) {
        self.mode = mode
        switch mode {
        case .shellScript:
            self.metadata = ActionMetadata(
                actionTypeID: "developer.shell_script", displayName: "Run User Shell Script",
                description: "Executes a user-authored shell script after explicit user authorization.",
                category: .developer, systemIconName: "terminal",
                parameters: [
                    ActionParameterDescriptor(key: "script", title: "Shell Script", kind: .script, defaultValue: ""),
                    ActionParameterDescriptor(key: "timeout", title: "Timeout (seconds)", kind: .number, defaultValue: "10")
                ],
                requiredPermissions: [.userScriptAuthorization],
                safetyClassification: .disruptive
            )
        case .appleScript:
            self.metadata = ActionMetadata(
                actionTypeID: "developer.applescript", displayName: "Run AppleScript",
                description: "Executes a user-authorized AppleScript.",
                category: .developer, systemIconName: "applescript",
                parameters: [
                    ActionParameterDescriptor(key: "script", title: "AppleScript Source", kind: .script, defaultValue: ""),
                    ActionParameterDescriptor(key: "timeout", title: "Timeout (seconds)", kind: .number, defaultValue: "10")
                ],
                requiredPermissions: [.automation, .userScriptAuthorization],
                safetyClassification: .disruptive
            )
        case .appleShortcut:
            self.metadata = ActionMetadata(
                actionTypeID: "developer.shortcut", displayName: "Run Apple Shortcut",
                description: "Runs a named macOS Shortcut via /usr/bin/shortcuts.",
                category: .developer, systemIconName: "square.stack.3d.up.fill",
                parameters: [ActionParameterDescriptor(key: "shortcutName", title: "Shortcut Name", kind: .text, defaultValue: "")],
                requiredPermissions: [.automation, .userScriptAuthorization],
                safetyClassification: .caution
            )
        case .command:
            self.metadata = ActionMetadata(
                actionTypeID: "developer.command", displayName: "Launch Configured Executable",
                description: "Runs an executable path with explicit separated arguments (no shell interpolation).",
                category: .developer, systemIconName: "chevron.left.forwardslash.chevron.right",
                parameters: [
                    ActionParameterDescriptor(key: "executable", title: "Executable Path", kind: .filePath, defaultValue: "/usr/bin/open"),
                    ActionParameterDescriptor(key: "arguments", title: "Arguments (newline-separated)", kind: .text, defaultValue: "")
                ],
                requiredPermissions: [.userScriptAuthorization],
                safetyClassification: .disruptive
            )
        case .openProjectFolder:
            self.metadata = ActionMetadata(
                actionTypeID: "developer.open_project", displayName: "Open Project Folder",
                description: "Opens a local project directory in Finder or configured IDE.",
                category: .developer, systemIconName: "folder.badge.gearshape",
                parameters: [
                    ActionParameterDescriptor(key: "path", title: "Project Folder Path", kind: .filePath, defaultValue: "~/Documents"),
                    ActionParameterDescriptor(key: "appBundleID", title: "Optional App Bundle ID", kind: .bundleID, defaultValue: "")
                ]
            )
        case .launchDevTool:
            self.metadata = ActionMetadata(
                actionTypeID: "developer.launch_tool", displayName: "Launch Development Tool",
                description: "Launches Xcode, Terminal, or VS Code.",
                category: .developer, systemIconName: "hammer.fill",
                parameters: [
                    ActionParameterDescriptor(
                        key: "tool", title: "Tool", kind: .choice, defaultValue: "Terminal",
                        allowedValues: ["Terminal", "Xcode", "VS Code"]
                    )
                ]
            )
        }
    }

    public func availability() -> ActionAvailability { .available }

    public func validate(parameters: [String: String]) throws {
        switch mode {
        case .shellScript, .appleScript:
            guard let s = parameters["script"], !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw ActionValidationError.missingParameter("Script source must not be empty.")
            }
        case .appleShortcut:
            guard let name = parameters["shortcutName"], !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw ActionValidationError.missingParameter("Shortcut name is required.")
            }
        case .command:
            guard let exe = parameters["executable"], exe.hasPrefix("/") else {
                throw ActionValidationError.invalidParameter("Executable must be an absolute path.")
            }
        case .openProjectFolder:
            guard let p = parameters["path"], !p.trimmingCharacters(in: .whitespaces).isEmpty else {
                throw ActionValidationError.missingParameter("Project folder path is required.")
            }
        case .launchDevTool:
            break
        }
    }

    public func execute(context: ActionExecutionContext) async -> ActionExecutionResult {
        if context.isDryRun {
            return .success("[Dry Run] \(metadata.displayName)")
        }

        // Strict authorization safeguard for arbitrary script/command execution
        if mode == .shellScript || mode == .appleScript || mode == .appleShortcut || mode == .command {
            guard context.isAuthorizedForScripts else {
                return .failure("Script/command execution requires explicit user authorization.", code: "script_unauthorized")
            }
        }

        switch mode {
        case .shellScript:
            let script = context.parameters["script"] ?? ""
            let timeout = min(max(Double(context.parameters["timeout"] ?? "10") ?? 10, 1), 60)
            guard !script.isEmpty else { return .failure("Empty shell script.") }
            do {
                let res = try await SystemActionHelpers.runExecutable(
                    path: "/bin/zsh",
                    arguments: ["-s"],
                    stdinText: script,
                    timeoutSeconds: timeout
                )
                return res.terminationStatus == 0
                    ? .success("Script succeeded")
                    : .failure("Script exited \(res.terminationStatus): \(res.stderr.prefix(120))")
            } catch {
                return .failure(error.localizedDescription)
            }

        case .appleScript:
            let script = context.parameters["script"] ?? ""
            let timeout = min(max(Double(context.parameters["timeout"] ?? "10") ?? 10, 1), 60)
            guard !script.isEmpty else { return .failure("Empty AppleScript.") }
            do {
                let res = try await SystemActionHelpers.runExecutable(
                    path: "/usr/bin/osascript",
                    arguments: ["-"],
                    stdinText: script,
                    timeoutSeconds: timeout
                )
                return res.terminationStatus == 0
                    ? .success("AppleScript succeeded")
                    : .failure(res.stderr.isEmpty ? "AppleScript failed." : String(res.stderr.prefix(120)))
            } catch {
                return .failure(error.localizedDescription)
            }

        case .appleShortcut:
            let name = (context.parameters["shortcutName"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return .failure("Missing shortcut name.") }
            do {
                let res = try await SystemActionHelpers.runExecutable(
                    path: "/usr/bin/shortcuts",
                    arguments: ["run", name],
                    timeoutSeconds: 20
                )
                return res.terminationStatus == 0 ? .success("Ran Shortcut '\(name)'") : .failure(res.stderr.isEmpty ? "Shortcut failed." : res.stderr)
            } catch {
                return .failure(error.localizedDescription)
            }

        case .command:
            let exe = context.parameters["executable"] ?? ""
            let args = (context.parameters["arguments"] ?? "")
                .split(separator: "\n")
                .map { String($0).trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            do {
                let res = try await SystemActionHelpers.runExecutable(path: exe, arguments: args, timeoutSeconds: 15)
                return res.terminationStatus == 0
                    ? .success("Command succeeded")
                    : .failure("Exited \(res.terminationStatus): \(res.stderr.prefix(120))")
            } catch {
                return .failure(error.localizedDescription)
            }

        case .openProjectFolder:
            let expanded = ((context.parameters["path"] ?? "") as NSString).expandingTildeInPath
            guard FileManager.default.fileExists(atPath: expanded) else {
                return .failure("Project path not found: \(expanded)")
            }
            let targetBundle = context.parameters["appBundleID"] ?? ""
            if !targetBundle.isEmpty, let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: targetBundle) {
                let cfg = NSWorkspace.OpenConfiguration()
                do {
                    _ = try await NSWorkspace.shared.open([URL(fileURLWithPath: expanded)], withApplicationAt: appURL, configuration: cfg)
                    return .success("Opened project in \(targetBundle)")
                } catch {
                    return .failure(error.localizedDescription)
                }
            }
            let ok = await MainActor.run { NSWorkspace.shared.open(URL(fileURLWithPath: expanded)) }
            return ok ? .success("Opened \(expanded)") : .failure("Failed to open folder.")

        case .launchDevTool:
            let tool = context.parameters["tool"] ?? "Terminal"
            let bundleID: String = switch tool {
            case "Xcode": "com.apple.dt.Xcode"
            case "VS Code": "com.microsoft.VSCode"
            default: "com.apple.Terminal"
            }
            return await ApplicationControlAction(mode: .launch).execute(
                context: ActionExecutionContext(parameters: ["bundleID": bundleID], isDryRun: false)
            )
        }
    }
}
