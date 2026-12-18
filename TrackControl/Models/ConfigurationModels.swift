//
//  ConfigurationModels.swift
//  TrackControl
//

import Foundation

public enum EventInterceptionPolicy: String, Codable, CaseIterable, Sendable {
    case automatic
    case exclusive
    case passthrough
    case disabled

    public var displayName: String {
        switch self {
        case .automatic: return "Automatic (Zone Pre-Suppression)"
        case .exclusive: return "Exclusive"
        case .passthrough: return "Passthrough"
        case .disabled: return "Disabled"
        }
    }
}

public struct ContinuousSettings: Codable, Equatable, Hashable, Sendable {
    public var isEnabled: Bool
    public var stepSize: Double
    public var movementThreshold: Double
    public var rateLimitSeconds: TimeInterval

    public init(
        isEnabled: Bool = false,
        stepSize: Double = 0.04,
        movementThreshold: Double = 0.025,
        rateLimitSeconds: TimeInterval = 0.05
    ) {
        self.isEnabled = isEnabled
        self.stepSize = stepSize
        self.movementThreshold = movementThreshold
        self.rateLimitSeconds = rateLimitSeconds
    }
}

public struct FeedbackPreferences: Codable, Equatable, Hashable, Sendable {
    public var visualOverlayEnabled: Bool
    public var hapticEnabled: Bool
    public var soundEnabled: Bool

    public init(
        visualOverlayEnabled: Bool = true,
        hapticEnabled: Bool = true,
        soundEnabled: Bool = false
    ) {
        self.visualOverlayEnabled = visualOverlayEnabled
        self.hapticEnabled = hapticEnabled
        self.soundEnabled = soundEnabled
    }
}

public struct ActionReference: Codable, Equatable, Hashable, Sendable {
    public var actionTypeID: String
    public var parameters: [String: String]
    public var automationSequenceID: UUID?

    public init(
        actionTypeID: String,
        parameters: [String: String] = [:],
        automationSequenceID: UUID? = nil
    ) {
        self.actionTypeID = actionTypeID
        self.parameters = parameters
        self.automationSequenceID = automationSequenceID
    }
}

public struct ApplicationScope: Codable, Equatable, Hashable, Sendable {
    public var bundleIdentifiers: [String]
    public var mode: ScopeMode

    public enum ScopeMode: String, Codable, Sendable {
        case global
        case includeOnly
        case exclude
    }

    public init(bundleIdentifiers: [String] = [], mode: ScopeMode = .global) {
        self.bundleIdentifiers = bundleIdentifiers
        self.mode = mode
    }
}

public struct GestureMapping: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let id: UUID
    public var name: String
    public var zoneID: UUID
    public var gestureType: GestureType
    public var fingerCount: Int
    public var modifiers: KeyboardModifierMask
    public var parameters: GestureRecognitionParameters
    public var actionReference: ActionReference
    public var isEnabled: Bool
    public var priority: Int
    public var profileID: UUID
    public var applicationScope: ApplicationScope
    public var cooldown: TimeInterval
    public var continuousSettings: ContinuousSettings
    public var interceptionPolicy: EventInterceptionPolicy
    public var feedbackPreferences: FeedbackPreferences

    public init(
        id: UUID = UUID(),
        name: String,
        zoneID: UUID,
        gestureType: GestureType,
        fingerCount: Int = 1,
        modifiers: KeyboardModifierMask = [],
        parameters: GestureRecognitionParameters = GestureRecognitionParameters(),
        actionReference: ActionReference,
        isEnabled: Bool = true,
        priority: Int = 100,
        profileID: UUID,
        applicationScope: ApplicationScope = ApplicationScope(),
        cooldown: TimeInterval = 0.2,
        continuousSettings: ContinuousSettings = ContinuousSettings(),
        interceptionPolicy: EventInterceptionPolicy = .automatic,
        feedbackPreferences: FeedbackPreferences = FeedbackPreferences()
    ) {
        self.id = id
        self.name = name
        self.zoneID = zoneID
        self.gestureType = gestureType
        self.fingerCount = fingerCount
        self.modifiers = modifiers
        self.parameters = parameters
        self.actionReference = actionReference
        self.isEnabled = isEnabled
        self.priority = priority
        self.profileID = profileID
        self.applicationScope = applicationScope
        self.cooldown = cooldown
        self.continuousSettings = continuousSettings
        self.interceptionPolicy = interceptionPolicy
        self.feedbackPreferences = feedbackPreferences
    }
}

public struct AppProfile: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let id: UUID
    public var name: String
    public var isEnabled: Bool
    public var isGlobalDefault: Bool
    public var bundleIdentifiers: [String]
    /// Mapping IDs or gesture signatures explicitly disabled in this profile (prevents fallback to global default).
    public var explicitlyDisabledMappingIDs: [UUID]

    public init(
        id: UUID = UUID(),
        name: String,
        isEnabled: Bool = true,
        isGlobalDefault: Bool = false,
        bundleIdentifiers: [String] = [],
        explicitlyDisabledMappingIDs: [UUID] = []
    ) {
        self.id = id
        self.name = name
        self.isEnabled = isEnabled
        self.isGlobalDefault = isGlobalDefault
        self.bundleIdentifiers = bundleIdentifiers
        self.explicitlyDisabledMappingIDs = explicitlyDisabledMappingIDs
    }
}

public struct ActionDefinition: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let id: UUID
    public var name: String
    public var actionTypeID: String
    public var parameters: [String: String]
    public var isUserAuthorized: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        actionTypeID: String,
        parameters: [String: String] = [:],
        isUserAuthorized: Bool = false
    ) {
        self.id = id
        self.name = name
        self.actionTypeID = actionTypeID
        self.parameters = parameters
        self.isUserAuthorized = isUserAuthorized
    }
}

public struct AutomationStep: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let id: UUID
    public var order: Int
    public var isEnabled: Bool
    public var stepType: StepType
    public var actionReference: ActionReference?
    public var delayMilliseconds: Int

    public enum StepType: String, Codable, Sendable {
        case action
        case delay
    }

    public init(
        id: UUID = UUID(),
        order: Int,
        isEnabled: Bool = true,
        stepType: StepType,
        actionReference: ActionReference? = nil,
        delayMilliseconds: Int = 0
    ) {
        self.id = id
        self.order = order
        self.isEnabled = isEnabled
        self.stepType = stepType
        self.actionReference = actionReference
        self.delayMilliseconds = delayMilliseconds
    }
}

public enum AutomationErrorPolicy: String, Codable, CaseIterable, Sendable {
    case stopOnFailure
    case continueOnFailure
}

public struct AutomationSequence: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let id: UUID
    public var name: String
    public var steps: [AutomationStep]
    public var errorPolicy: AutomationErrorPolicy
    public var timeoutSeconds: TimeInterval

    public init(
        id: UUID = UUID(),
        name: String,
        steps: [AutomationStep] = [],
        errorPolicy: AutomationErrorPolicy = .stopOnFailure,
        timeoutSeconds: TimeInterval = 30.0
    ) {
        self.id = id
        self.name = name
        self.steps = steps
        self.errorPolicy = errorPolicy
        self.timeoutSeconds = timeoutSeconds
    }
}

public enum AppearancePreference: String, Codable, CaseIterable, Sendable {
    case system
    case light
    case dark
}

public struct GlobalSettings: Codable, Equatable, Sendable {
    public var isEngineEnabled: Bool
    public var appearance: AppearancePreference
    public var launchAtLogin: Bool
    /// Adaptive Dock & Menu Bar mode defaults: Dock icon shown when main window open, menu-bar-only when closed.
    public var alwaysShowDockIcon: Bool
    public var showMenuBarIcon: Bool
    public var defaultParameters: GestureRecognitionParameters
    public var feedbackPreferences: FeedbackPreferences
    public var emergencyDisableKeyCode: Int
    public var emergencyDisableModifiers: KeyboardModifierMask
    public var diagnosticLoggingEnabled: Bool
    public var hasCompletedOnboarding: Bool
    public var manualProfileOverrideID: UUID?

    public init(
        isEngineEnabled: Bool = true,
        appearance: AppearancePreference = .system,
        launchAtLogin: Bool = false,
        alwaysShowDockIcon: Bool = false,
        showMenuBarIcon: Bool = true,
        defaultParameters: GestureRecognitionParameters = GestureRecognitionParameters(),
        feedbackPreferences: FeedbackPreferences = FeedbackPreferences(),
        emergencyDisableKeyCode: Int = 53, // Escape
        emergencyDisableModifiers: KeyboardModifierMask = [.control, .option, .command],
        diagnosticLoggingEnabled: Bool = false,
        hasCompletedOnboarding: Bool = false,
        manualProfileOverrideID: UUID? = nil
    ) {
        self.isEngineEnabled = isEngineEnabled
        self.appearance = appearance
        self.launchAtLogin = launchAtLogin
        self.alwaysShowDockIcon = alwaysShowDockIcon
        self.showMenuBarIcon = showMenuBarIcon
        self.defaultParameters = defaultParameters
        self.feedbackPreferences = feedbackPreferences
        self.emergencyDisableKeyCode = emergencyDisableKeyCode
        self.emergencyDisableModifiers = emergencyDisableModifiers
        self.diagnosticLoggingEnabled = diagnosticLoggingEnabled
        self.hasCompletedOnboarding = hasCompletedOnboarding
        self.manualProfileOverrideID = manualProfileOverrideID
    }
}

public struct DevicePreferences: Codable, Equatable, Sendable {
    public var builtInTrackpadOnly: Bool
    public var edgeWidthNormalized: Double
    public var cornerSizeNormalized: Double
    public var chordWindowSeconds: TimeInterval
    public var restingThumbGuardEnabled: Bool
    public var restingThumbMaxDisplacement: Double

    public init(
        builtInTrackpadOnly: Bool = true,
        edgeWidthNormalized: Double = 0.15,
        cornerSizeNormalized: Double = 0.15,
        chordWindowSeconds: TimeInterval = 0.035,
        restingThumbGuardEnabled: Bool = true,
        restingThumbMaxDisplacement: Double = 0.015
    ) {
        self.builtInTrackpadOnly = builtInTrackpadOnly
        self.edgeWidthNormalized = edgeWidthNormalized
        self.cornerSizeNormalized = cornerSizeNormalized
        self.chordWindowSeconds = chordWindowSeconds
        self.restingThumbGuardEnabled = restingThumbGuardEnabled
        self.restingThumbMaxDisplacement = restingThumbMaxDisplacement
    }
}

public struct TrackControlConfiguration: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var zones: [TrackpadZone]
    public var mappings: [GestureMapping]
    public var profiles: [AppProfile]
    public var actionDefinitions: [ActionDefinition]
    public var automations: [AutomationSequence]
    public var globalSettings: GlobalSettings
    public var devicePreferences: DevicePreferences

    public init(
        schemaVersion: Int = TrackControlConfiguration.currentSchemaVersion,
        zones: [TrackpadZone],
        mappings: [GestureMapping],
        profiles: [AppProfile],
        actionDefinitions: [ActionDefinition] = [],
        automations: [AutomationSequence] = [],
        globalSettings: GlobalSettings = GlobalSettings(),
        devicePreferences: DevicePreferences = DevicePreferences()
    ) {
        self.schemaVersion = schemaVersion
        self.zones = zones
        self.mappings = mappings
        self.profiles = profiles
        self.actionDefinitions = actionDefinitions
        self.automations = automations
        self.globalSettings = globalSettings
        self.devicePreferences = devicePreferences
    }
}
