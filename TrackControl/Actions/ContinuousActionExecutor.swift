//
//  ContinuousActionExecutor.swift
//  TrackControl
//

import Foundation

public struct ContinuousStepOutcome: Equatable, Sendable {
    public let executed: Bool
    public let polarity: Double
    public let adjustedDelta: Double
    public let reason: String
}

/// Manages rate-limited, movement-thresholded, clamped continuous execution while fingers drag.
public final class ContinuousActionExecutor: @unchecked Sendable {
    private let lock = NSLock()
    private var accumulatedMagnitude: [UUID: Double] = [:]
    private var lastEmissionTime: [UUID: TimeInterval] = [:]
    private var activeSessionIDs = Set<UUID>()

    public init() {}

    public func cancelAll() {
        lock.lock()
        accumulatedMagnitude.removeAll()
        lastEmissionTime.removeAll()
        activeSessionIDs.removeAll()
        lock.unlock()
    }

    public func endSession(for mappingID: UUID) {
        lock.lock()
        accumulatedMagnitude.removeValue(forKey: mappingID)
        lastEmissionTime.removeValue(forKey: mappingID)
        activeSessionIDs.remove(mappingID)
        lock.unlock()
    }

    /// Evaluates a continuous gesture frame against movement threshold & rate limit.
    public func evaluateStep(
        mapping: GestureMapping,
        event: GestureEvent
    ) -> ContinuousStepOutcome {
        guard mapping.continuousSettings.isEnabled, mapping.gestureType.supportsContinuousExecution else {
            return ContinuousStepOutcome(executed: false, polarity: 0, adjustedDelta: 0, reason: "Continuous execution not enabled.")
        }

        let deltaMagnitude: Double = switch event.gestureType {
        case .swipeUp, .pressAndSwipeUp, .swipeDown, .pressAndSwipeDown:
            abs(event.delta.dy)
        case .swipeLeft, .pressAndSwipeLeft, .swipeRight, .pressAndSwipeRight:
            abs(event.delta.dx)
        default:
            event.delta.magnitude
        }

        lock.lock()
        defer { lock.unlock() }

        let now = event.timestamp
        if let lastTime = lastEmissionTime[mapping.id],
           (now - lastTime) < mapping.continuousSettings.rateLimitSeconds {
            accumulatedMagnitude[mapping.id, default: 0] += deltaMagnitude
            return ContinuousStepOutcome(executed: false, polarity: 0, adjustedDelta: 0, reason: "Rate limited")
        }

        let totalAccumulated = accumulatedMagnitude[mapping.id, default: 0] + deltaMagnitude
        let threshold = max(0.005, mapping.continuousSettings.movementThreshold)
        guard totalAccumulated >= threshold || !event.isContinuousUpdate else {
            accumulatedMagnitude[mapping.id] = totalAccumulated
            return ContinuousStepOutcome(executed: false, polarity: 0, adjustedDelta: 0, reason: "Below movement threshold")
        }

        accumulatedMagnitude[mapping.id] = 0
        lastEmissionTime[mapping.id] = now
        activeSessionIDs.insert(mapping.id)

        let step = min(max(mapping.continuousSettings.stepSize, 0.01), 0.5)
        let scaled = min(max(step * max(1.0, totalAccumulated / threshold), step), 0.25)
        return ContinuousStepOutcome(executed: true, polarity: 1.0, adjustedDelta: scaled, reason: "Step ready")
    }
}
