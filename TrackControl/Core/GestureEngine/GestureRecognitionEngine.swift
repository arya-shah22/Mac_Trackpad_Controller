//
//  GestureRecognitionEngine.swift
//  TrackControl
//

import Foundation

public struct GestureDisambiguationHints: Equatable, Sendable {
    public var expectsDoubleTap: Bool
    public var expectsTripleTap: Bool
    public var expectsDoubleClick: Bool
    public var expectsTripleClick: Bool
    public var expectsLongPressOrHold: Bool

    public init(
        expectsDoubleTap: Bool = false,
        expectsTripleTap: Bool = false,
        expectsDoubleClick: Bool = false,
        expectsTripleClick: Bool = false,
        expectsLongPressOrHold: Bool = false
    ) {
        self.expectsDoubleTap = expectsDoubleTap
        self.expectsTripleTap = expectsTripleTap
        self.expectsDoubleClick = expectsDoubleClick
        self.expectsTripleClick = expectsTripleClick
        self.expectsLongPressOrHold = expectsLongPressOrHold
    }
}

public final class GestureRecognitionEngine: @unchecked Sendable {
    private let zoneEngine: ZoneEngine
    private let lock = NSLock()

    public private(set) var lifecycleState: GestureLifecycleState = .idle

    // Session tracking
    private var initialPositions: [Int32: NormalizedPoint] = [:]
    private var sessionStartTimestamp: TimeInterval = 0
    private var sessionStartPoint: NormalizedPoint = .zero
    private var sessionLastPoint: NormalizedPoint = .zero
    private var sessionZone: TrackpadZone?
    private var sessionCurrentZone: TrackpadZone?
    private var sessionPeakFingerCount: Int = 0
    private var sessionModifiers: KeyboardModifierMask = []
    private var sessionMovedBeyondTolerance: Bool = false
    private var sessionHoldRecognized: Bool = false
    private var sessionSwipeRecognized: Bool = false
    private var sessionContinuousLastEmit: TimeInterval = 0
    private var sessionContinuousLastPoint: NormalizedPoint = .zero
    private var sessionWasClicked: Bool = false
    private var sessionClickStartPoint: NormalizedPoint = .zero
    private var sessionPeakPressure: Double = 0
    private var sessionActiveParameters: GestureRecognitionParameters = GestureRecognitionParameters()
    private var sessionSimulated: Bool = false

    // Pending multi-tap / multi-click disambiguation state
    private struct PendingSequence {
        var count: Int
        var isClick: Bool
        var lastEndTimestamp: TimeInterval
        var zone: TrackpadZone
        var fingerCount: Int
        var modifiers: KeyboardModifierMask
        var point: NormalizedPoint
        var parameters: GestureRecognitionParameters
        var hints: GestureDisambiguationHints
        var pressure: Double
        var isSimulated: Bool
        var deadline: TimeInterval
    }
    private var pendingSequence: PendingSequence?

    // Cooldown tracking keyed by signature
    private struct CooldownKey: Hashable {
        let zoneID: UUID
        let gestureType: GestureType
        let fingerCount: Int
        let modifiers: KeyboardModifierMask
    }
    private var lastTriggerTimes: [CooldownKey: TimeInterval] = [:]

    public init(zoneEngine: ZoneEngine = ZoneEngine()) {
        self.zoneEngine = zoneEngine
    }

    public func reset() {
        lock.lock()
        defer { lock.unlock() }
        resetSessionLocked()
        pendingSequence = nil
        lifecycleState = .idle
    }

    public func capabilityReport(for hardware: TrackpadHardwareStatus) -> [GestureCapabilityStatus] {
        GestureType.allCases.map { gesture in
            switch gesture {
            case .pinchIn, .pinchOut, .rotateClockwise, .rotateCounterclockwise:
                return GestureCapabilityStatus(
                    gestureType: gesture,
                    isSupported: hardware.isBuiltInTrackpadDetected,
                    reason: "Requires multi-finger raw tracking validation on built-in trackpad."
                )
            case .forceTouch:
                return GestureCapabilityStatus(
                    gestureType: gesture,
                    isSupported: hardware.supportsForceTouch,
                    reason: hardware.supportsForceTouch
                        ? "Supported when Force Touch / pressure data is available."
                        : "Force Touch capability not detected or unavailable in current environment."
                )
            default:
                return GestureCapabilityStatus(
                    gestureType: gesture,
                    isSupported: true,
                    reason: "Supported by TrackControl deterministic state machine."
                )
            }
        }
    }

    /// Processes one raw trackpad frame and returns any recognized/updated gesture events.
    public func process(
        frame: RawTrackpadFrame,
        zones: [TrackpadZone],
        modifiers: KeyboardModifierMask = [],
        preferences: DevicePreferences = DevicePreferences(),
        parameters: GestureRecognitionParameters = GestureRecognitionParameters(),
        hintsProvider: (TrackpadZone, Int, KeyboardModifierMask) -> GestureDisambiguationHints = { _, _, _ in GestureDisambiguationHints() }
    ) -> [GestureEvent] {
        lock.lock()
        defer { lock.unlock() }

        var emitted: [GestureEvent] = []
        let now = frame.timestamp

        // 1. Flush any expired pending tap/click sequence before processing a new frame
        if let pending = pendingSequence, now >= pending.deadline {
            if let flushed = flushPendingSequenceLocked(pending, at: pending.deadline) {
                emitted.append(flushed)
            }
            pendingSequence = nil
        }

        let activeContacts = frame.activeContacts
        let hasActiveContacts = !activeContacts.isEmpty

        if hasActiveContacts {
            for contact in activeContacts where initialPositions[contact.fingerID] == nil {
                initialPositions[contact.fingerID] = contact.position
            }
            let activeIDs = Set(activeContacts.map(\.fingerID))
            initialPositions = initialPositions.filter { activeIDs.contains($0.key) }

            let resolved = zoneEngine.resolveContacts(
                activeContacts,
                initialPositions: initialPositions,
                in: zones,
                preferences: preferences
            )
            let effectiveContacts = activeContacts.filter { !resolved.ignoredThumbFingerIDs.contains($0.fingerID) }
            let effectiveFingerCount = max(effectiveContacts.count, activeContacts.count - resolved.ignoredThumbFingerIDs.count)
            let currentPoint = resolved.resolvedPoint ?? activeContacts[0].position
            sessionCurrentZone = resolved.primaryZone
            sessionPeakPressure = max(sessionPeakPressure, frame.maxPressure)

            if lifecycleState == .idle || lifecycleState == .completed || lifecycleState == .cancelled {
                guard let startZone = resolved.primaryZone else {
                    return emitted
                }
                // Check if this contact continues a pending tap/click sequence or cancels an incompatible one
                if let pending = pendingSequence {
                    let sameZone = pending.zone.id == startZone.id
                    let sameMod = pending.modifiers == modifiers
                    let closeEnough = pending.point.distance(to: currentPoint) <= (parameters.movementTolerance * 2.5)
                    if !sameZone || !sameMod || !closeEnough {
                        if let flushed = flushPendingSequenceLocked(pending, at: now) {
                            emitted.append(flushed)
                        }
                        pendingSequence = nil
                    }
                }

                // Transition to TouchBegan
                sessionStartTimestamp = now
                sessionStartPoint = currentPoint
                sessionLastPoint = currentPoint
                sessionZone = startZone
                sessionPeakFingerCount = max(1, effectiveFingerCount)
                sessionModifiers = modifiers
                sessionMovedBeyondTolerance = false
                sessionHoldRecognized = false
                sessionSwipeRecognized = false
                sessionContinuousLastEmit = now
                sessionContinuousLastPoint = currentPoint
                sessionWasClicked = frame.isPhysicallyClicked
                sessionClickStartPoint = frame.clickLocation ?? currentPoint
                sessionActiveParameters = parameters
                sessionSimulated = frame.isSimulated
                lifecycleState = .touchBegan
                return emitted
            }

            // Active session update
            guard let startZone = sessionZone else {
                resetSessionLocked()
                lifecycleState = .idle
                return emitted
            }

            let elapsed = max(0, now - sessionStartTimestamp)
            if elapsed <= preferences.chordWindowSeconds {
                if effectiveFingerCount > sessionPeakFingerCount {
                    sessionPeakFingerCount = effectiveFingerCount
                    // Re-anchor origin when additional fingers land within the chord window
                    sessionStartPoint = currentPoint
                    sessionMovedBeyondTolerance = false
                }
            } else if effectiveFingerCount < sessionPeakFingerCount && !sessionSwipeRecognized && !sessionMovedBeyondTolerance {
                // Finger count dropped mid-chord without finishing all contacts; handled on full lift
            }

            // Physical click state transition mid-touch
            if frame.isPhysicallyClicked && !sessionWasClicked {
                sessionWasClicked = true
                sessionClickStartPoint = frame.clickLocation ?? currentPoint
            }

            let displacement = sessionStartPoint.distance(to: currentPoint)
            let effTolerance = sessionActiveParameters.movementTolerance / max(sessionActiveParameters.sensitivity, 0.25)
            if displacement > effTolerance {
                sessionMovedBeyondTolerance = true
            }

            // Hold / Long press detection (when stationary)
            if !sessionMovedBeyondTolerance && !sessionHoldRecognized && !sessionSwipeRecognized {
                if elapsed >= sessionActiveParameters.longPressDuration {
                    sessionHoldRecognized = true
                    lifecycleState = .recognized
                    // Cancel any pending tap sequence so long press never triggers double-tap
                    pendingSequence = nil
                    let holdType: GestureType = sessionWasClicked ? .clickAndHold : .longPress
                    if let evt = makeIfNotOnCooldownLocked(
                        gestureType: holdType,
                        fingerCount: sessionPeakFingerCount,
                        modifiers: sessionModifiers,
                        startZone: startZone,
                        currentZone: sessionCurrentZone,
                        startPoint: sessionStartPoint,
                        currentPoint: currentPoint,
                        delta: .zero,
                        distance: displacement,
                        velocity: 0,
                        duration: elapsed,
                        isClick: sessionWasClicked,
                        pressure: sessionPeakPressure,
                        state: .recognized,
                        isContinuous: false,
                        timestamp: now,
                        cooldown: sessionActiveParameters.cooldown,
                        isSimulated: sessionSimulated
                    ) {
                        emitted.append(evt)
                    }
                    return emitted
                }
                lifecycleState = .candidateDetected
            }

            // Directional swipe / press-and-swipe detection
            if sessionMovedBeyondTolerance && !sessionHoldRecognized {
                lifecycleState = .tracking
                let minSwipe = sessionActiveParameters.minSwipeDistance / max(sessionActiveParameters.sensitivity, 0.25)
                let origin = sessionWasClicked ? sessionClickStartPoint : sessionStartPoint
                let dx = currentPoint.x - origin.x
                let dy = currentPoint.y - origin.y
                let dist = (dx * dx + dy * dy).squareRoot()

                if !sessionSwipeRecognized && dist >= minSwipe {
                    if let swipeType = classifyDirection(
                        dx: dx,
                        dy: dy,
                        isPressed: sessionWasClicked,
                        toleranceDeg: sessionActiveParameters.directionToleranceDegrees
                    ) {
                        sessionSwipeRecognized = true
                        pendingSequence = nil
                        lifecycleState = .recognized
                        sessionContinuousLastEmit = now
                        sessionContinuousLastPoint = currentPoint
                        let vel = elapsed > 0 ? dist / elapsed : 0
                        if let evt = makeIfNotOnCooldownLocked(
                            gestureType: swipeType,
                            fingerCount: sessionPeakFingerCount,
                            modifiers: sessionModifiers,
                            startZone: startZone,
                            currentZone: sessionCurrentZone,
                            startPoint: origin,
                            currentPoint: currentPoint,
                            delta: NormalizedVector(dx: dx, dy: dy),
                            distance: dist,
                            velocity: vel,
                            duration: elapsed,
                            isClick: sessionWasClicked,
                            pressure: sessionPeakPressure,
                            state: .recognized,
                            isContinuous: false,
                            timestamp: now,
                            cooldown: sessionActiveParameters.cooldown,
                            isSimulated: sessionSimulated
                        ) {
                            emitted.append(evt)
                        }
                    }
                } else if sessionSwipeRecognized {
                    // Emit continuous updates while finger continues dragging
                    let stepInterval = sessionActiveParameters.continuousInterval
                    if (now - sessionContinuousLastEmit) >= stepInterval {
                        let stepDx = currentPoint.x - sessionContinuousLastPoint.x
                        let stepDy = currentPoint.y - sessionContinuousLastPoint.y
                        let stepDist = (stepDx * stepDx + stepDy * stepDy).squareRoot()
                        if stepDist >= 0.005,
                           let swipeType = classifyDirection(
                               dx: dx,
                               dy: dy,
                               isPressed: sessionWasClicked,
                               toleranceDeg: sessionActiveParameters.directionToleranceDegrees
                           ) {
                            sessionContinuousLastEmit = now
                            sessionContinuousLastPoint = currentPoint
                            let vel = elapsed > 0 ? dist / elapsed : 0
                            emitted.append(
                                GestureEvent(
                                    gestureType: swipeType,
                                    fingerCount: sessionPeakFingerCount,
                                    modifiers: sessionModifiers,
                                    startingZoneID: startZone.id,
                                    startingZoneName: startZone.name,
                                    currentZoneID: sessionCurrentZone?.id,
                                    startPoint: origin,
                                    currentPoint: currentPoint,
                                    delta: NormalizedVector(dx: stepDx, dy: stepDy),
                                    cumulativeDistance: dist,
                                    velocity: vel,
                                    duration: elapsed,
                                    isPhysicalClick: sessionWasClicked,
                                    pressure: sessionPeakPressure,
                                    state: .tracking,
                                    isContinuousUpdate: true,
                                    timestamp: now,
                                    isSimulated: sessionSimulated
                                )
                            )
                        }
                    }
                }
            }

            sessionLastPoint = currentPoint
            return emitted
        }

        // All contacts ended (liftoff)
        initialPositions.removeAll()
        guard let startZone = sessionZone,
              lifecycleState != .idle && lifecycleState != .completed && lifecycleState != .cancelled else {
            lifecycleState = .idle
            return emitted
        }

        let elapsed = max(0, now - sessionStartTimestamp)
        defer {
            resetSessionLocked()
            lifecycleState = .idle
        }

        if sessionSwipeRecognized || sessionHoldRecognized {
            lifecycleState = .completed
            return emitted
        }

        // Check tap or physical click
        if !sessionMovedBeyondTolerance && elapsed <= sessionActiveParameters.maxTapDuration {
            let hints = hintsProvider(startZone, sessionPeakFingerCount, sessionModifiers)
            let isClick = sessionWasClicked

            if let existing = pendingSequence,
               existing.zone.id == startZone.id,
               existing.fingerCount == sessionPeakFingerCount,
               existing.modifiers == sessionModifiers,
               existing.isClick == isClick {
                let nextCount = existing.count + 1
                let maxWindow = isClick
                    ? (nextCount == 2 && hints.expectsTripleClick ? sessionActiveParameters.tripleTapInterval : 0)
                    : (nextCount == 2 && hints.expectsTripleTap ? sessionActiveParameters.tripleTapInterval : 0)

                if nextCount >= 3 {
                    pendingSequence = nil
                    let gestureType: GestureType = isClick ? .tripleClick : .tripleTap
                    if let evt = makeIfNotOnCooldownLocked(
                        gestureType: gestureType,
                        fingerCount: sessionPeakFingerCount,
                        modifiers: sessionModifiers,
                        startZone: startZone,
                        currentZone: sessionCurrentZone,
                        startPoint: sessionStartPoint,
                        currentPoint: sessionLastPoint,
                        delta: .zero,
                        distance: 0,
                        velocity: 0,
                        duration: elapsed,
                        isClick: isClick,
                        pressure: sessionPeakPressure,
                        state: .recognized,
                        isContinuous: false,
                        timestamp: now,
                        cooldown: sessionActiveParameters.cooldown,
                        isSimulated: sessionSimulated
                    ) {
                        emitted.append(evt)
                    }
                    return emitted
                }

                if maxWindow > 0 {
                    var updated = existing
                    updated.count = nextCount
                    updated.lastEndTimestamp = now
                    updated.deadline = now + maxWindow
                    pendingSequence = updated
                    return emitted
                } else {
                    pendingSequence = nil
                    let gestureType: GestureType = isClick ? .doubleClick : .doubleTap
                    if let evt = makeIfNotOnCooldownLocked(
                        gestureType: gestureType,
                        fingerCount: sessionPeakFingerCount,
                        modifiers: sessionModifiers,
                        startZone: startZone,
                        currentZone: sessionCurrentZone,
                        startPoint: sessionStartPoint,
                        currentPoint: sessionLastPoint,
                        delta: .zero,
                        distance: 0,
                        velocity: 0,
                        duration: elapsed,
                        isClick: isClick,
                        pressure: sessionPeakPressure,
                        state: .recognized,
                        isContinuous: false,
                        timestamp: now,
                        cooldown: sessionActiveParameters.cooldown,
                        isSimulated: sessionSimulated
                    ) {
                        emitted.append(evt)
                    }
                    return emitted
                }
            }

            // First tap/click of potential sequence
            let waitInterval: TimeInterval
            if isClick {
                waitInterval = (hints.expectsDoubleClick || hints.expectsTripleClick) ? sessionActiveParameters.doubleTapInterval : 0
            } else {
                waitInterval = (hints.expectsDoubleTap || hints.expectsTripleTap) ? sessionActiveParameters.doubleTapInterval : 0
            }

            if waitInterval > 0 {
                pendingSequence = PendingSequence(
                    count: 1,
                    isClick: isClick,
                    lastEndTimestamp: now,
                    zone: startZone,
                    fingerCount: sessionPeakFingerCount,
                    modifiers: sessionModifiers,
                    point: sessionLastPoint,
                    parameters: sessionActiveParameters,
                    hints: hints,
                    pressure: sessionPeakPressure,
                    isSimulated: sessionSimulated,
                    deadline: now + waitInterval
                )
            } else {
                let gestureType: GestureType = isClick ? .singleClick : .singleTap
                if let evt = makeIfNotOnCooldownLocked(
                    gestureType: gestureType,
                    fingerCount: sessionPeakFingerCount,
                    modifiers: sessionModifiers,
                    startZone: startZone,
                    currentZone: sessionCurrentZone,
                    startPoint: sessionStartPoint,
                    currentPoint: sessionLastPoint,
                    delta: .zero,
                    distance: 0,
                    velocity: 0,
                    duration: elapsed,
                    isClick: isClick,
                    pressure: sessionPeakPressure,
                    state: .recognized,
                    isContinuous: false,
                    timestamp: now,
                    cooldown: sessionActiveParameters.cooldown,
                    isSimulated: sessionSimulated
                ) {
                    emitted.append(evt)
                }
            }
        } else {
            lifecycleState = .cancelled
        }

        return emitted
    }

    /// Evaluates pending hold or tap-disambiguation timers at timestamp `now`.
    public func advanceTime(to now: TimeInterval) -> [GestureEvent] {
        lock.lock()
        defer { lock.unlock() }

        var emitted: [GestureEvent] = []

        if let pending = pendingSequence, now >= pending.deadline {
            if let flushed = flushPendingSequenceLocked(pending, at: pending.deadline) {
                emitted.append(flushed)
            }
            pendingSequence = nil
        }

        if let startZone = sessionZone,
           (lifecycleState == .touchBegan || lifecycleState == .candidateDetected),
           !sessionMovedBeyondTolerance,
           !sessionHoldRecognized {
            let elapsed = now - sessionStartTimestamp
            if elapsed >= sessionActiveParameters.longPressDuration {
                sessionHoldRecognized = true
                lifecycleState = .recognized
                pendingSequence = nil
                let holdType: GestureType = sessionWasClicked ? .clickAndHold : .longPress
                if let evt = makeIfNotOnCooldownLocked(
                    gestureType: holdType,
                    fingerCount: sessionPeakFingerCount,
                    modifiers: sessionModifiers,
                    startZone: startZone,
                    currentZone: sessionCurrentZone,
                    startPoint: sessionStartPoint,
                    currentPoint: sessionLastPoint,
                    delta: .zero,
                    distance: 0,
                    velocity: 0,
                    duration: elapsed,
                    isClick: sessionWasClicked,
                    pressure: sessionPeakPressure,
                    state: .recognized,
                    isContinuous: false,
                    timestamp: now,
                    cooldown: sessionActiveParameters.cooldown,
                    isSimulated: sessionSimulated
                ) {
                    emitted.append(evt)
                }
            }
        }

        return emitted
    }

    /// Returns the next timer deadline needed (nil when completely idle with zero polling).
    public func nextPendingDeadline() -> TimeInterval? {
        lock.lock()
        defer { lock.unlock() }

        var deadlines: [TimeInterval] = []
        if let pending = pendingSequence {
            deadlines.append(pending.deadline)
        }
        if sessionZone != nil,
           (lifecycleState == .touchBegan || lifecycleState == .candidateDetected),
           !sessionMovedBeyondTolerance,
           !sessionHoldRecognized {
            deadlines.append(sessionStartTimestamp + sessionActiveParameters.longPressDuration)
        }
        return deadlines.min()
    }

    private func flushPendingSequenceLocked(_ pending: PendingSequence, at timestamp: TimeInterval) -> GestureEvent? {
        let gestureType: GestureType
        if pending.isClick {
            gestureType = pending.count == 2 ? .doubleClick : .singleClick
        } else {
            gestureType = pending.count == 2 ? .doubleTap : .singleTap
        }
        return makeIfNotOnCooldownLocked(
            gestureType: gestureType,
            fingerCount: pending.fingerCount,
            modifiers: pending.modifiers,
            startZone: pending.zone,
            currentZone: pending.zone,
            startPoint: pending.point,
            currentPoint: pending.point,
            delta: .zero,
            distance: 0,
            velocity: 0,
            duration: 0,
            isClick: pending.isClick,
            pressure: pending.pressure,
            state: .recognized,
            isContinuous: false,
            timestamp: timestamp,
            cooldown: pending.parameters.cooldown,
            isSimulated: pending.isSimulated
        )
    }

    private func makeIfNotOnCooldownLocked(
        gestureType: GestureType,
        fingerCount: Int,
        modifiers: KeyboardModifierMask,
        startZone: TrackpadZone,
        currentZone: TrackpadZone?,
        startPoint: NormalizedPoint,
        currentPoint: NormalizedPoint,
        delta: NormalizedVector,
        distance: Double,
        velocity: Double,
        duration: TimeInterval,
        isClick: Bool,
        pressure: Double,
        state: GestureLifecycleState,
        isContinuous: Bool,
        timestamp: TimeInterval,
        cooldown: TimeInterval,
        isSimulated: Bool
    ) -> GestureEvent? {
        let key = CooldownKey(
            zoneID: startZone.id,
            gestureType: gestureType,
            fingerCount: fingerCount,
            modifiers: modifiers
        )
        if let last = lastTriggerTimes[key], (timestamp - last) < cooldown {
            return nil
        }
        lastTriggerTimes[key] = timestamp
        return GestureEvent(
            gestureType: gestureType,
            fingerCount: fingerCount,
            modifiers: modifiers,
            startingZoneID: startZone.id,
            startingZoneName: startZone.name,
            currentZoneID: currentZone?.id,
            startPoint: startPoint,
            currentPoint: currentPoint,
            delta: delta,
            cumulativeDistance: distance,
            velocity: velocity,
            duration: duration,
            isPhysicalClick: isClick,
            pressure: pressure,
            state: state,
            isContinuousUpdate: isContinuous,
            timestamp: timestamp,
            isSimulated: isSimulated
        )
    }

    private func classifyDirection(
        dx: Double,
        dy: Double,
        isPressed: Bool,
        toleranceDeg: Double
    ) -> GestureType? {
        // Note: Top-left origin: dy < 0 is UP, dy > 0 is DOWN.
        let angleDeg = atan2(dy, dx) * 180.0 / .pi
        // 8 cardinal/diagonal sectors separated by 45 degrees
        let sectors: [(center: Double, touch: GestureType, press: GestureType)] = [
            (0.0,    .swipeRight,     .pressAndSwipeRight),
            (45.0,   .swipeDownRight, .pressAndSwipeDownRight),
            (90.0,   .swipeDown,      .pressAndSwipeDown),
            (135.0,  .swipeDownLeft,  .pressAndSwipeDownLeft),
            (180.0,  .swipeLeft,      .pressAndSwipeLeft),
            (-180.0, .swipeLeft,      .pressAndSwipeLeft),
            (-135.0, .swipeUpLeft,    .pressAndSwipeUpLeft),
            (-90.0,  .swipeUp,        .pressAndSwipeUp),
            (-45.0,  .swipeUpRight,   .pressAndSwipeUpRight)
        ]

        let clampedTol = min(max(toleranceDeg, 5.0), 22.5)
        for sector in sectors {
            var diff = abs(angleDeg - sector.center)
            if diff > 180.0 { diff = 360.0 - diff }
            if diff <= clampedTol {
                return isPressed ? sector.press : sector.touch
            }
        }
        return nil
    }

    private func resetSessionLocked() {
        sessionZone = nil
        sessionCurrentZone = nil
        sessionStartPoint = .zero
        sessionLastPoint = .zero
        sessionPeakFingerCount = 0
        sessionMovedBeyondTolerance = false
        sessionHoldRecognized = false
        sessionSwipeRecognized = false
        sessionWasClicked = false
        sessionPeakPressure = 0
    }
}
