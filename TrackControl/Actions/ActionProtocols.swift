//
//  ActionProtocols.swift
//  TrackControl
//

import Foundation

public enum ActionCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case diagnostic
    case audio
    case display
    case screenshot
    case spaces
    case windowManagement
    case media
    case application
    case system
    case productivity
    case filesAndBrowser
    case presentation
    case developer
    case automation

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .diagnostic: return "Diagnostic"
        case .audio: return "Audio"
        case .display: return "Display"
        case .screenshot: return "Screenshots"
        case .spaces: return "Desktop & Spaces"
        case .windowManagement: return "Window Management"
        case .media: return "Media"
        case .application: return "Applications"
        case .system: return "System"
        case .productivity: return "Productivity"
        case .filesAndBrowser: return "Files & Browser"
        case .presentation: return "Presentation"
        case .developer: return "Developer & Scripts"
        case .automation: return "Automations"
        }
    }
}

public enum ActionSafetyClassification: String, Codable, Sendable {
    case safe
    case caution
    case disruptive
}

public enum ActionPermission: String, Codable, CaseIterable, Sendable {
    case none
    case accessibility
    case inputMonitoring
    case screenRecording
    case automation
    case userScriptAuthorization
}

public struct ActionParameterDescriptor: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String { key }
    public let key: String
    public let title: String
    public let kind: ParameterKind
    public let defaultValue: String
    public let allowedValues: [String]
    public let helpText: String

    public enum ParameterKind: String, Codable, Sendable {
        case text
        case number
        case boolean
        case choice
        case filePath
        case bundleID
        case script
    }

    public init(
        key: String,
        title: String,
        kind: ParameterKind,
        defaultValue: String = "",
        allowedValues: [String] = [],
        helpText: String = ""
    ) {
        self.key = key
        self.title = title
        self.kind = kind
        self.defaultValue = defaultValue
        self.allowedValues = allowedValues
        self.helpText = helpText
    }
}

public struct ActionAvailability: Equatable, Sendable {
    public let isAvailable: Bool
    public let reason: String

    public static let available = ActionAvailability(isAvailable: true, reason: "Available")

    public init(isAvailable: Bool, reason: String) {
        self.isAvailable = isAvailable
        self.reason = reason
    }
}

public struct ActionMetadata: Identifiable, Sendable {
    public var id: String { actionTypeID }
    public let actionTypeID: String
    public let displayName: String
    public let description: String
    public let category: ActionCategory
    public let systemIconName: String
    public let parameters: [ActionParameterDescriptor]
    public let requiredPermissions: [ActionPermission]
    public let supportsContinuousExecution: Bool
    public let safetyClassification: ActionSafetyClassification

    public init(
        actionTypeID: String,
        displayName: String,
        description: String,
        category: ActionCategory,
        systemIconName: String,
        parameters: [ActionParameterDescriptor] = [],
        requiredPermissions: [ActionPermission] = [],
        supportsContinuousExecution: Bool = false,
        safetyClassification: ActionSafetyClassification = .safe
    ) {
        self.actionTypeID = actionTypeID
        self.displayName = displayName
        self.description = description
        self.category = category
        self.systemIconName = systemIconName
        self.parameters = parameters
        self.requiredPermissions = requiredPermissions
        self.supportsContinuousExecution = supportsContinuousExecution
        self.safetyClassification = safetyClassification
    }
}

public struct ActionExecutionContext: Sendable {
    public let event: GestureEvent?
    public let mapping: GestureMapping?
    public let parameters: [String: String]
    public let isDryRun: Bool
    public let isContinuousStep: Bool
    public let continuousDelta: Double
    public let stepSize: Double
    public let isAuthorizedForScripts: Bool

    public init(
        event: GestureEvent? = nil,
        mapping: GestureMapping? = nil,
        parameters: [String: String] = [:],
        isDryRun: Bool = false,
        isContinuousStep: Bool = false,
        continuousDelta: Double = 0.0,
        stepSize: Double = 0.04,
        isAuthorizedForScripts: Bool = false
    ) {
        self.event = event
        self.mapping = mapping
        self.parameters = parameters
        self.isDryRun = isDryRun
        self.isContinuousStep = isContinuousStep
        self.continuousDelta = continuousDelta
        self.stepSize = stepSize
        self.isAuthorizedForScripts = isAuthorizedForScripts
    }
}

public struct ActionExecutionResult: Equatable, Sendable {
    public let succeeded: Bool
    public let message: String
    public let displayValue: Double?
    public let errorCode: String?

    public init(
        succeeded: Bool,
        message: String,
        displayValue: Double? = nil,
        errorCode: String? = nil
    ) {
        self.succeeded = succeeded
        self.message = message
        self.displayValue = displayValue
        self.errorCode = errorCode
    }

    public static func success(_ message: String, value: Double? = nil) -> ActionExecutionResult {
        ActionExecutionResult(succeeded: true, message: message, displayValue: value, errorCode: nil)
    }

    public static func failure(_ message: String, code: String = "execution_failed") -> ActionExecutionResult {
        ActionExecutionResult(succeeded: false, message: message, displayValue: nil, errorCode: code)
    }
}

public protocol TrackControlAction: Sendable {
    var metadata: ActionMetadata { get }
    func availability() -> ActionAvailability
    func validate(parameters: [String: String]) throws
    func execute(context: ActionExecutionContext) async -> ActionExecutionResult
}

public enum ActionValidationError: Error, LocalizedError, Sendable {
    case invalidParameter(String)
    case missingParameter(String)
    case unauthorized(String)

    public var errorDescription: String? {
        switch self {
        case .invalidParameter(let msg), .missingParameter(let msg), .unauthorized(let msg):
            return msg
        }
    }
}
