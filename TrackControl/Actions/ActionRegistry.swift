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
            registerPhase1DiagnosticActions()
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

    public func registerPhase1DiagnosticActions() {
        register(DiagnosticLogAction())
    }
}

public struct DiagnosticLogAction: TrackControlAction {
    public static let typeID = "diagnostic.log"

    public let metadata = ActionMetadata(
        actionTypeID: DiagnosticLogAction.typeID,
        displayName: "Diagnostic Log Event",
        description: "Logs a recognized gesture event in Phase 1 diagnostic mode without triggering system actions.",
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
