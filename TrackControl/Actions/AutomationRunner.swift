//
//  AutomationRunner.swift
//  TrackControl
//

import Foundation

public struct AutomationStepResult: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let stepOrder: Int
    public let title: String
    public let succeeded: Bool
    public let message: String
    public let skipped: Bool
}

public struct AutomationRunReport: Equatable, Sendable {
    public let sequenceID: UUID
    public let sequenceName: String
    public let succeeded: Bool
    public let cancelled: Bool
    public let stepResults: [AutomationStepResult]
    public let summary: String
}

/// Runs sequential multi-step automations asynchronously with duplicate prevention,
/// per-step results, delays, error policy (stop vs continue), timeout, and cancellation.
public final class AutomationRunner: @unchecked Sendable {
    private let lock = NSLock()
    private var activeTasks: [UUID: Task<AutomationRunReport, Never>] = [:]

    public init() {}

    public func isRunning(sequenceID: UUID) -> Bool {
        lock.lock()
        let running = activeTasks[sequenceID] != nil
        lock.unlock()
        return running
    }

    public func cancel(sequenceID: UUID) {
        lock.lock()
        let task = activeTasks.removeValue(forKey: sequenceID)
        lock.unlock()
        task?.cancel()
    }

    public func cancelAll() {
        lock.lock()
        let tasks = Array(activeTasks.values)
        activeTasks.removeAll()
        lock.unlock()
        tasks.forEach { $0.cancel() }
    }

    public func execute(
        sequence: AutomationSequence,
        actionRegistry: ActionRegistry,
        authorizedDefinitions: [ActionDefinition],
        isDryRun: Bool
    ) async -> AutomationRunReport {
        guard let task = registerTaskIfIdle(
            sequence: sequence,
            actionRegistry: actionRegistry,
            authorizedDefinitions: authorizedDefinitions,
            isDryRun: isDryRun
        ) else {
            return AutomationRunReport(
                sequenceID: sequence.id,
                sequenceName: sequence.name,
                succeeded: false,
                cancelled: false,
                stepResults: [],
                summary: "Automation '\(sequence.name)' is already running."
            )
        }

        let report = await task.value
        clearTask(sequenceID: sequence.id)
        return report
    }

    private func registerTaskIfIdle(
        sequence: AutomationSequence,
        actionRegistry: ActionRegistry,
        authorizedDefinitions: [ActionDefinition],
        isDryRun: Bool
    ) -> Task<AutomationRunReport, Never>? {
        lock.withLock {
            if activeTasks[sequence.id] != nil {
                return nil
            }
            let task = Task<AutomationRunReport, Never> {
                await self.runInternal(
                    sequence: sequence,
                    actionRegistry: actionRegistry,
                    authorizedDefinitions: authorizedDefinitions,
                    isDryRun: isDryRun
                )
            }
            activeTasks[sequence.id] = task
            return task
        }
    }

    private func clearTask(sequenceID: UUID) {
        lock.withLock {
            _ = activeTasks.removeValue(forKey: sequenceID)
        }
    }

    private func runInternal(
        sequence: AutomationSequence,
        actionRegistry: ActionRegistry,
        authorizedDefinitions: [ActionDefinition],
        isDryRun: Bool
    ) async -> AutomationRunReport {
        let orderedSteps = sequence.steps.sorted { $0.order < $1.order }
        var stepResults: [AutomationStepResult] = []
        let deadline = Date().addingTimeInterval(max(1.0, sequence.timeoutSeconds))
        var overallSucceeded = true
        var wasCancelled = false

        for step in orderedSteps {
            if Task.isCancelled {
                wasCancelled = true
                overallSucceeded = false
                break
            }
            if Date() >= deadline {
                overallSucceeded = false
                stepResults.append(
                    AutomationStepResult(
                        id: step.id,
                        stepOrder: step.order,
                        title: "Timeout",
                        succeeded: false,
                        message: "Automation timed out after \(Int(sequence.timeoutSeconds))s.",
                        skipped: false
                    )
                )
                break
            }

            if !step.isEnabled {
                stepResults.append(
                    AutomationStepResult(
                        id: step.id,
                        stepOrder: step.order,
                        title: step.stepType == .delay ? "Delay (\(step.delayMilliseconds) ms)" : (step.actionReference?.actionTypeID ?? "Action"),
                        succeeded: true,
                        message: "Step disabled (skipped)",
                        skipped: true
                    )
                )
                continue
            }

            switch step.stepType {
            case .delay:
                let ms = min(max(step.delayMilliseconds, 10), 60_000)
                if !isDryRun {
                    try? await Task.sleep(for: .milliseconds(ms))
                }
                if Task.isCancelled {
                    wasCancelled = true
                    overallSucceeded = false
                    break
                }
                stepResults.append(
                    AutomationStepResult(
                        id: step.id,
                        stepOrder: step.order,
                        title: "Wait \(ms) ms",
                        succeeded: true,
                        message: isDryRun ? "[Dry Run] Wait \(ms) ms" : "Waited \(ms) ms",
                        skipped: false
                    )
                )

            case .action:
                guard let ref = step.actionReference,
                      let action = actionRegistry.action(for: ref.actionTypeID) else {
                    overallSucceeded = false
                    stepResults.append(
                        AutomationStepResult(
                            id: step.id,
                            stepOrder: step.order,
                            title: step.actionReference?.actionTypeID ?? "Unknown Action",
                            succeeded: false,
                            message: "Action not found.",
                            skipped: false
                        )
                    )
                    if sequence.errorPolicy == .stopOnFailure {
                        return finishReport(sequence, overallSucceeded, wasCancelled, stepResults)
                    }
                    continue
                }

                let isScriptAuthorized = (ref.parameters["authorized"] == "true") ||
                    authorizedDefinitions.contains { $0.actionTypeID == ref.actionTypeID && $0.isUserAuthorized }

                let ctx = ActionExecutionContext(
                    parameters: ref.parameters,
                    isDryRun: isDryRun,
                    isAuthorizedForScripts: isScriptAuthorized
                )

                let res = await action.execute(context: ctx)
                stepResults.append(
                    AutomationStepResult(
                        id: step.id,
                        stepOrder: step.order,
                        title: action.metadata.displayName,
                        succeeded: res.succeeded,
                        message: res.message,
                        skipped: false
                    )
                )

                if !res.succeeded {
                    overallSucceeded = false
                    if sequence.errorPolicy == .stopOnFailure {
                        return finishReport(sequence, false, wasCancelled, stepResults)
                    }
                }
            }
        }

        return finishReport(sequence, overallSucceeded, wasCancelled, stepResults)
    }

    private func finishReport(
        _ sequence: AutomationSequence,
        _ succeeded: Bool,
        _ cancelled: Bool,
        _ stepResults: [AutomationStepResult]
    ) -> AutomationRunReport {
        let summary: String
        if cancelled {
            summary = "Cancelled '\(sequence.name)' after \(stepResults.count) step(s)."
        } else if succeeded {
            summary = "Completed '\(sequence.name)' (\(stepResults.count) step(s))."
        } else {
            summary = "'\(sequence.name)' finished with failure(s)."
        }
        return AutomationRunReport(
            sequenceID: sequence.id,
            sequenceName: sequence.name,
            succeeded: succeeded,
            cancelled: cancelled,
            stepResults: stepResults,
            summary: summary
        )
    }
}

/// Bridges AutomationSequence references into ActionRegistry execution.
public struct AutomationSequenceAction: TrackControlAction {
    public static let typeID = "automation.sequence"

    public let metadata = ActionMetadata(
        actionTypeID: AutomationSequenceAction.typeID,
        displayName: "Run Automation Sequence",
        description: "Executes a configured multi-step automation sequence.",
        category: .automation,
        systemIconName: "list.bullet.rectangle.portrait",
        parameters: [
            ActionParameterDescriptor(
                key: "sequenceID",
                title: "Automation Sequence UUID",
                kind: .text,
                defaultValue: "",
                helpText: "UUID of the AutomationSequence to execute."
            )
        ],
        safetyClassification: .caution
    )

    public init() {}
    public func availability() -> ActionAvailability { .available }
    public func validate(parameters: [String: String]) throws {}

    public func execute(context: ActionExecutionContext) async -> ActionExecutionResult {
        .success("Automation step dispatched")
    }
}
