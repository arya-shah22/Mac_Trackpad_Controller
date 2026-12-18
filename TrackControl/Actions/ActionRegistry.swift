//
//  ActionRegistry.swift
//  TrackControl
//

import Foundation

public final class ActionRegistry: @unchecked Sendable {
    private let lock = NSLock()
    private var actions: [String: any TrackControlAction] = [:]

    public init(registerDefaults: Bool = true) {
        if registerDefaults {
            registerAllBuiltInActions()
        }
    }

    public func register(_ action: any TrackControlAction) {
        lock.lock()
        actions[action.metadata.actionTypeID] = action
        lock.unlock()
    }

    public func action(for typeID: String) -> (any TrackControlAction)? {
        lock.lock()
        let act = actions[typeID]
        lock.unlock()
        return act
    }

    public func allActions() -> [any TrackControlAction] {
        lock.lock()
        let list = Array(actions.values).sorted {
            if $0.metadata.category.rawValue != $1.metadata.category.rawValue {
                return $0.metadata.category.rawValue < $1.metadata.category.rawValue
            }
            return $0.metadata.displayName < $1.metadata.displayName
        }
        lock.unlock()
        return list
    }

    public func allMetadata() -> [ActionMetadata] {
        allActions().map(\.metadata)
    }

    public func registerAllBuiltInActions() {
        register(DiagnosticLogAction())

        // Audio
        register(AudioAdjustVolumeAction(increase: true))
        register(AudioAdjustVolumeAction(increase: false))
        register(AudioSetVolumeAction())
        register(AudioMuteAction(mode: .mute))
        register(AudioMuteAction(mode: .unmute))
        register(AudioMuteAction(mode: .toggle))
        register(AudioSelectOutputDeviceAction())

        // Display
        register(DisplayBrightnessAdjustAction(increase: true))
        register(DisplayBrightnessAdjustAction(increase: false))
        register(DisplaySetBrightnessAction())
        register(DisplayAppearanceAction(mode: .toggle))
        register(DisplayAppearanceAction(mode: .light))
        register(DisplayAppearanceAction(mode: .dark))
        register(DisplaySleepAction())
        register(KeyboardBacklightAdjustAction(increase: true))
        register(KeyboardBacklightAdjustAction(increase: false))

        // Screenshots
        register(ScreenshotAction(mode: .fullScreen))
        register(ScreenshotAction(mode: .selectedArea))
        register(ScreenshotAction(mode: .activeWindow))
        register(ScreenshotAction(mode: .clipboard))

        // Desktop & Spaces
        register(SpacesAction(mode: .nextDesktop))
        register(SpacesAction(mode: .previousDesktop))
        register(SpacesAction(mode: .missionControl))
        register(SpacesAction(mode: .showDesktop))
        register(SpacesAction(mode: .appWindows))

        // Window Management
        for op in [
            WindowManagementAction.Operation.minimize, .maximize, .restore, .close,
            .move, .resize, .snapLeft, .snapRight, .center, .toggleFullscreen
        ] {
            register(WindowManagementAction(operation: op))
        }

        // Media
        for cmd in [
            MediaControlAction.Command.play, .pause, .togglePlayPause,
            .nextTrack, .previousTrack, .fastForward, .rewind
        ] {
            register(MediaControlAction(command: cmd))
        }

        // Applications
        for mode in [
            ApplicationControlAction.Mode.launch, .activate, .nextApp, .previousApp,
            .hide, .quit, .openFinder, .openTerminal
        ] {
            register(ApplicationControlAction(mode: mode))
        }

        // System
        for cmd in [
            SystemControlAction.Command.lockScreen, .sleepMac, .restart, .shutdown
        ] {
            register(SystemControlAction(command: cmd))
        }

        // Productivity
        for preset in [
            ProductivityShortcutAction.Preset.copy, .paste, .cut, .undo, .redo,
            .selectAll, .insertText, .customShortcut, .shortcutSequence
        ] {
            register(ProductivityShortcutAction(preset: preset))
        }

        // Files & Browser
        for mode in [
            FilesAndBrowserAction.Mode.openFile, .openFolder, .openURL,
            .nextTab, .previousTab, .newTab, .closeTab, .refreshPage, .navigateBack, .navigateForward
        ] {
            register(FilesAndBrowserAction(mode: mode))
        }

        // Presentation
        for mode in [
            PresentationControlAction.Mode.nextSlide, .previousSlide, .startPresentation, .endPresentation
        ] {
            register(PresentationControlAction(mode: mode))
        }

        // Developer & Custom
        for mode in [
            DeveloperCustomAction.Mode.shellScript, .appleScript, .appleShortcut,
            .command, .openProjectFolder, .launchDevTool
        ] {
            register(DeveloperCustomAction(mode: mode))
        }

        // Automation
        register(AutomationSequenceAction())
    }
}

public struct DiagnosticLogAction: TrackControlAction {
    public static let typeID = "diagnostic.log"

    public let metadata = ActionMetadata(
        actionTypeID: DiagnosticLogAction.typeID,
        displayName: "Diagnostic Log Event",
        description: "Logs a recognized gesture event in diagnostic mode without triggering system actions.",
        category: .diagnostic,
        systemIconName: "waveform.path.ecg",
        parameters: [
            ActionParameterDescriptor(
                key: "label",
                title: "Diagnostic Label",
                kind: .text,
                defaultValue: "Gesture Recognized",
                helpText: "Custom label recorded in diagnostic output."
            )
        ],
        requiredPermissions: [],
        supportsContinuousExecution: true,
        safetyClassification: .safe
    )

    public init() {}
    public func availability() -> ActionAvailability { .available }
    public func validate(parameters: [String: String]) throws {}

    public func execute(context: ActionExecutionContext) async -> ActionExecutionResult {
        let label = context.parameters["label"] ?? context.mapping?.name ?? "Diagnostic Gesture"
        let gestureName = context.event?.gestureType.displayName ?? "Manual Test"
        return .success("\(label): \(gestureName)")
    }
}
