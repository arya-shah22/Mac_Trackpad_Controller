//
//  WindowAndMediaActions.swift
//  TrackControl
//

import AppKit
import ApplicationServices
import Foundation

public struct WindowManagementAction: TrackControlAction {
    public enum Operation: String, Sendable {
        case minimize
        case maximize
        case restore
        case close
        case move
        case resize
        case snapLeft
        case snapRight
        case center
        case toggleFullscreen
    }

    public let operation: Operation
    public let metadata: ActionMetadata

    public init(operation: Operation) {
        self.operation = operation
        switch operation {
        case .minimize:
            self.metadata = ActionMetadata(
                actionTypeID: "window.minimize", displayName: "Minimize Active Window",
                description: "Minimizes the frontmost window using Accessibility APIs.",
                category: .windowManagement, systemIconName: "minus.square",
                requiredPermissions: [.accessibility]
            )
        case .maximize:
            self.metadata = ActionMetadata(
                actionTypeID: "window.maximize", displayName: "Maximize / Zoom Window",
                description: "Expands the active window to fill the visible screen area.",
                category: .windowManagement, systemIconName: "arrow.up.left.and.arrow.down.right",
                requiredPermissions: [.accessibility]
            )
        case .restore:
            self.metadata = ActionMetadata(
                actionTypeID: "window.restore", displayName: "Restore Window",
                description: "Restores the active window to a standard centered size.",
                category: .windowManagement, systemIconName: "arrow.down.right.and.arrow.up.left",
                requiredPermissions: [.accessibility]
            )
        case .close:
            self.metadata = ActionMetadata(
                actionTypeID: "window.close", displayName: "Close Active Window",
                description: "Presses the close button of the frontmost window.",
                category: .windowManagement, systemIconName: "xmark.square",
                requiredPermissions: [.accessibility], safetyClassification: .caution
            )
        case .move:
            self.metadata = ActionMetadata(
                actionTypeID: "window.move", displayName: "Move Window",
                description: "Moves the active window by X/Y pixel offsets.",
                category: .windowManagement, systemIconName: "arrow.up.and.down.and.arrow.left.and.right",
                parameters: [
                    ActionParameterDescriptor(key: "dx", title: "Delta X (px)", kind: .number, defaultValue: "80"),
                    ActionParameterDescriptor(key: "dy", title: "Delta Y (px)", kind: .number, defaultValue: "0")
                ],
                requiredPermissions: [.accessibility]
            )
        case .resize:
            self.metadata = ActionMetadata(
                actionTypeID: "window.resize", displayName: "Resize Window",
                description: "Resizes the active window to explicit width and height.",
                category: .windowManagement, systemIconName: "rectangle.expand.vertical",
                parameters: [
                    ActionParameterDescriptor(key: "width", title: "Width (px)", kind: .number, defaultValue: "1000"),
                    ActionParameterDescriptor(key: "height", title: "Height (px)", kind: .number, defaultValue: "700")
                ],
                requiredPermissions: [.accessibility]
            )
        case .snapLeft:
            self.metadata = ActionMetadata(
                actionTypeID: "window.snap_left", displayName: "Snap Window Left",
                description: "Snaps the active window to the left half of the screen.",
                category: .windowManagement, systemIconName: "rectangle.lefthalf.filled",
                requiredPermissions: [.accessibility]
            )
        case .snapRight:
            self.metadata = ActionMetadata(
                actionTypeID: "window.snap_right", displayName: "Snap Window Right",
                description: "Snaps the active window to the right half of the screen.",
                category: .windowManagement, systemIconName: "rectangle.righthalf.filled",
                requiredPermissions: [.accessibility]
            )
        case .center:
            self.metadata = ActionMetadata(
                actionTypeID: "window.center", displayName: "Center Window",
                description: "Centers the active window on its screen.",
                category: .windowManagement, systemIconName: "rectangle.center.inset.filled",
                requiredPermissions: [.accessibility]
            )
        case .toggleFullscreen:
            self.metadata = ActionMetadata(
                actionTypeID: "window.fullscreen", displayName: "Toggle Fullscreen",
                description: "Toggles macOS native fullscreen on the frontmost window.",
                category: .windowManagement, systemIconName: "arrow.up.backward.and.arrow.down.forward.rectangle",
                requiredPermissions: [.accessibility]
            )
        }
    }

    public func availability() -> ActionAvailability {
        AXIsProcessTrusted()
            ? .available
            : ActionAvailability(isAvailable: false, reason: "Accessibility permission required for window management.")
    }

    public func validate(parameters: [String: String]) throws {
        if operation == .resize {
            if let w = Double(parameters["width"] ?? "1000"), w < 100 {
                throw ActionValidationError.invalidParameter("Window width must be at least 100px.")
            }
            if let h = Double(parameters["height"] ?? "700"), h < 100 {
                throw ActionValidationError.invalidParameter("Window height must be at least 100px.")
            }
        }
    }

    public func execute(context: ActionExecutionContext) async -> ActionExecutionResult {
        if context.isDryRun {
            return .success("[Dry Run] \(metadata.displayName)")
        }
        guard AXIsProcessTrusted() else {
            return .failure("Accessibility permission is required to control windows.", code: "missing_accessibility")
        }
        return await MainActor.run {
            performAXOperation(parameters: context.parameters)
        }
    }

    @MainActor
    private func performAXOperation(parameters: [String: String]) -> ActionExecutionResult {
        guard let frontApp = NSWorkspace.shared.frontmostApplication else {
            return .failure("No frontmost application found.")
        }
        let appElem = AXUIElementCreateApplication(frontApp.processIdentifier)
        var focusedRef: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(appElem, kAXFocusedWindowAttribute as CFString, &focusedRef)
        guard err == .success, let focusedRef else {
            return .failure("Frontmost app '\(frontApp.localizedName ?? "App")' has no accessible focused window.")
        }
        let window = unsafeDowncast(focusedRef, to: AXUIElement.self)

        let screen = NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let fullHeight = screen?.frame.height ?? visible.height
        // Convert Cocoa bottom-left visibleFrame to AX top-left origin
        let axTopY = fullHeight - (visible.origin.y + visible.height)

        switch operation {
        case .minimize:
            let res = AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
            return res == .success ? .success("Minimized window") : .failure("Application does not support AX minimize.")

        case .close:
            var btnRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(window, kAXCloseButtonAttribute as CFString, &btnRef) == .success,
                  let btnRef else {
                return .failure("Window does not expose a close button.")
            }
            let btn = unsafeDowncast(btnRef, to: AXUIElement.self)
            let res = AXUIElementPerformAction(btn, kAXPressAction as CFString)
            return res == .success ? .success("Closed window") : .failure("Unable to press window close button.")

        case .toggleFullscreen:
            var fsRef: CFTypeRef?
            let cur = (AXUIElementCopyAttributeValue(window, "AXFullScreen" as CFString, &fsRef) == .success)
                ? ((fsRef as? Bool) ?? false) : false
            let res = AXUIElementSetAttributeValue(window, "AXFullScreen" as CFString, (!cur) as CFBoolean)
            return res == .success ? .success("Toggled fullscreen") : .failure("Window does not support fullscreen attribute.")

        case .maximize:
            return setWindowFrame(window, origin: CGPoint(x: visible.origin.x, y: axTopY), size: visible.size, label: "Maximized window")

        case .restore:
            let size = CGSize(width: min(1024, visible.width * 0.72), height: min(720, visible.height * 0.78))
            let origin = CGPoint(x: visible.origin.x + (visible.width - size.width) / 2, y: axTopY + (visible.height - size.height) / 2)
            return setWindowFrame(window, origin: origin, size: size, label: "Restored window")

        case .snapLeft:
            let size = CGSize(width: visible.width / 2, height: visible.height)
            let origin = CGPoint(x: visible.origin.x, y: axTopY)
            return setWindowFrame(window, origin: origin, size: size, label: "Snapped window left")

        case .snapRight:
            let size = CGSize(width: visible.width / 2, height: visible.height)
            let origin = CGPoint(x: visible.origin.x + visible.width / 2, y: axTopY)
            return setWindowFrame(window, origin: origin, size: size, label: "Snapped window right")

        case .center:
            let currentSize = readSize(window) ?? CGSize(width: 900, height: 640)
            let origin = CGPoint(
                x: visible.origin.x + (visible.width - currentSize.width) / 2,
                y: axTopY + (visible.height - currentSize.height) / 2
            )
            return setWindowPosition(window, origin: origin) ? .success("Centered window") : .failure("Window position not settable.")

        case .move:
            let dx = Double(parameters["dx"] ?? "80") ?? 80
            let dy = Double(parameters["dy"] ?? "0") ?? 0
            let cur = readPosition(window) ?? CGPoint(x: visible.origin.x, y: axTopY)
            return setWindowPosition(window, origin: CGPoint(x: cur.x + dx, y: cur.y + dy))
                ? .success("Moved window by (\(Int(dx)), \(Int(dy)))")
                : .failure("Window position not settable.")

        case .resize:
            let w = max(100, Double(parameters["width"] ?? "1000") ?? 1000)
            let h = max(100, Double(parameters["height"] ?? "700") ?? 700)
            let cur = readPosition(window) ?? CGPoint(x: visible.origin.x, y: axTopY)
            return setWindowFrame(window, origin: cur, size: CGSize(width: w, height: h), label: "Resized window")
        }
    }

    private func readPosition(_ window: AXUIElement) -> CGPoint? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &ref) == .success, let ref else { return nil }
        var pt = CGPoint.zero
        return AXValueGetValue(unsafeDowncast(ref, to: AXValue.self), .cgPoint, &pt) ? pt : nil
    }

    private func readSize(_ window: AXUIElement) -> CGSize? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &ref) == .success, let ref else { return nil }
        var sz = CGSize.zero
        return AXValueGetValue(unsafeDowncast(ref, to: AXValue.self), .cgSize, &sz) ? sz : nil
    }

    private func setWindowPosition(_ window: AXUIElement, origin: CGPoint) -> Bool {
        var pt = origin
        guard let posVal = AXValueCreate(.cgPoint, &pt) else { return false }
        return AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, posVal) == .success
    }

    private func setWindowFrame(_ window: AXUIElement, origin: CGPoint, size: CGSize, label: String) -> ActionExecutionResult {
        let posOK = setWindowPosition(window, origin: origin)
        var sz = size
        guard let sizeVal = AXValueCreate(.cgSize, &sz) else { return .failure("Failed to create AXSize value.") }
        let sizeOK = AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeVal) == .success
        if posOK || sizeOK {
            return .success(label)
        }
        return .failure("Window does not permit Accessibility repositioning/resizing.")
    }
}

public struct MediaControlAction: TrackControlAction {
    public enum Command: Sendable {
        case play
        case pause
        case togglePlayPause
        case nextTrack
        case previousTrack
        case fastForward
        case rewind
    }

    private static let nxPlayPause: Int32 = 16
    private static let nxNext: Int32 = 17
    private static let nxPrev: Int32 = 18
    private static let nxFast: Int32 = 19
    private static let nxRewind: Int32 = 20

    public let command: Command
    public let metadata: ActionMetadata

    public init(command: Command) {
        self.command = command
        let targetParam = ActionParameterDescriptor(
            key: "targetApp",
            title: "Target Player (Auto / Music / Spotify)",
            kind: .choice,
            defaultValue: "Auto",
            allowedValues: ["Auto", "Music", "Spotify"]
        )
        switch command {
        case .play:
            self.metadata = ActionMetadata(
                actionTypeID: "media.play", displayName: "Play Media",
                description: "Starts playback via target player or system media key.",
                category: .media, systemIconName: "play.fill", parameters: [targetParam]
            )
        case .pause:
            self.metadata = ActionMetadata(
                actionTypeID: "media.pause", displayName: "Pause Media",
                description: "Pauses playback via target player or system media key.",
                category: .media, systemIconName: "pause.fill", parameters: [targetParam]
            )
        case .togglePlayPause:
            self.metadata = ActionMetadata(
                actionTypeID: "media.toggle", displayName: "Play / Pause",
                description: "Toggles media playback using system media key.",
                category: .media, systemIconName: "playpause.fill", parameters: [targetParam]
            )
        case .nextTrack:
            self.metadata = ActionMetadata(
                actionTypeID: "media.next", displayName: "Next Track",
                description: "Skips to the next track.",
                category: .media, systemIconName: "forward.fill", parameters: [targetParam]
            )
        case .previousTrack:
            self.metadata = ActionMetadata(
                actionTypeID: "media.previous", displayName: "Previous Track",
                description: "Returns to the previous track.",
                category: .media, systemIconName: "backward.fill", parameters: [targetParam]
            )
        case .fastForward:
            self.metadata = ActionMetadata(
                actionTypeID: "media.fast_forward", displayName: "Fast Forward",
                description: "Sends fast-forward HID media event.",
                category: .media, systemIconName: "goforward.15"
            )
        case .rewind:
            self.metadata = ActionMetadata(
                actionTypeID: "media.rewind", displayName: "Rewind",
                description: "Sends rewind HID media event.",
                category: .media, systemIconName: "gobackward.15"
            )
        }
    }

    public func availability() -> ActionAvailability { .available }
    public func validate(parameters: [String: String]) throws {}

    public func execute(context: ActionExecutionContext) async -> ActionExecutionResult {
        if context.isDryRun {
            return .success("[Dry Run] \(metadata.displayName)")
        }
        let target = context.parameters["targetApp"] ?? "Auto"
        if target == "Music" || target == "Spotify" {
            let verb: String = switch command {
            case .play: "play"
            case .pause: "pause"
            case .togglePlayPause: "playpause"
            case .nextTrack: "next track"
            case .previousTrack: "previous track"
            case .fastForward, .rewind: ""
            }
            if !verb.isEmpty {
                let script = "tell application \"\(target)\" to \(verb)"
                if let out = try? await SystemActionHelpers.runExecutable(path: "/usr/bin/osascript", arguments: ["-e", script], timeoutSeconds: 4),
                   out.terminationStatus == 0 {
                    return .success("\(target): \(metadata.displayName)")
                }
            }
        }

        let keyType: Int32 = switch command {
        case .play, .pause, .togglePlayPause: Self.nxPlayPause
        case .nextTrack: Self.nxNext
        case .previousTrack: Self.nxPrev
        case .fastForward: Self.nxFast
        case .rewind: Self.nxRewind
        }
        let ok = await MainActor.run {
            SystemActionHelpers.postHIDSpecialKey(keyType)
        }
        return ok ? .success(metadata.displayName) : .failure("Failed to post HID media key.")
    }
}
