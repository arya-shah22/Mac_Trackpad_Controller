//
//  EngineCoordinator.swift
//  TrackControl
//

import AppKit
import Foundation
import Observation
import OSLog

public enum EngineLifecycleState: String, Sendable {
    case stopped = "Stopped"
    case running = "Running"
    case paused = "Paused"
    case emergencyPaused = "Emergency Paused"
    case hardwareUnavailable = "Hardware Unavailable"
}

public struct DiagnosticEventRecord: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let timestamp: Date
    public let kind: RecordKind
    public let summary: String
    public let zoneName: String
    public let details: String
    public let isSimulated: Bool

    public enum RecordKind: String, Sendable {
        case gesture
        case physicalClick
        case action
        case system
    }
}

public struct HardwareVerificationChecklist: Equatable, Sendable {
    public var touchDetected: Bool = false
    public var touchCoordinatesValidated: Bool = false
    public var physicalClickDetected: Bool = false
    public var clickedZoneVerified: Bool = false
    public var testedZoneNames: Set<String> = []
    public var lastVerifiedClickZone: String?

    public var isFullyVerified: Bool {
        touchDetected && touchCoordinatesValidated && physicalClickDetected && clickedZoneVerified
    }
}

@MainActor
@Observable
public final class EngineCoordinator {
    // Services & Engines
    public let hardwareProvider: MultitouchHardwareProvider
    public let simulatedProvider: SimulatedTrackpadProvider
    public let zoneEngine: ZoneEngine
    public let gestureEngine: GestureRecognitionEngine
    public let mappingResolver: MappingResolver
    public let actionRegistry: ActionRegistry
    public let eventInterceptor: NativeEventInterceptor
    public let configurationStore: ConfigurationStore
    public let permissionService: PermissionService

    // Observable UI state
    public private(set) var configuration: TrackControlConfiguration
    public private(set) var hardwareStatus: TrackpadHardwareStatus = TrackpadHardwareStatus()
    public private(set) var permissionStatus: PermissionStatus = PermissionStatus()
    public private(set) var interceptionStatus: EventInterceptionStatus = EventInterceptionStatus(
        isTapInstalled: false,
        isSuppressingCurrently: false,
        suppressedEventCount: 0,
        timeoutRecoveryCount: 0,
        isPhysicalMouseDown: false,
        lastError: nil,
        limitationsSummary: EventInterceptionStatus.defaultLimitations
    )
    public private(set) var engineState: EngineLifecycleState = .stopped
    public private(set) var isSimulationMode: Bool = false
    public private(set) var isDryRunMode: Bool = false
    public private(set) var activeProfileResolution: ActiveProfileResolution = ActiveProfileResolution(profile: nil, source: .none)
    public private(set) var foregroundBundleID: String?

    // Live telemetry
    public private(set) var activeContacts: [RawTouchContact] = []
    public private(set) var currentZone: TrackpadZone?
    public private(set) var matchingZones: [TrackpadZone] = []
    public private(set) var activeModifiers: KeyboardModifierMask = []
    public private(set) var isPhysicallyClicked: Bool = false
    public private(set) var lastPhysicalClick: PhysicalClickEvent?
    public private(set) var lastRecognizedGesture: GestureEvent?
    public private(set) var lastActionResult: ActionExecutionResult?
    public private(set) var currentDistance: Double = 0
    public private(set) var currentVelocity: Double = 0
    public private(set) var currentDuration: TimeInterval = 0
    public private(set) var currentPressure: Double = 0
    public private(set) var recentEvents: [DiagnosticEventRecord] = []
    public private(set) var verificationChecklist = HardwareVerificationChecklist()
    public private(set) var configurationNotice: String?

    // Internal processing state
    private var initialFingerPositions: [Int32: NormalizedPoint] = [:]
    private var sessionStartTime: TimeInterval?
    private var sessionStartPoint: NormalizedPoint?
    private var previousClickState: Bool = false
    private var physicalMouseDownFromTap: Bool = false
    private var deadlineTask: Task<Void, Never>?
    private var appObserver: NSObjectProtocol?
    private var lastUIUpdateTimestamp: TimeInterval = 0
    private var simulationClock: TimeInterval = 100.0

    public init(
        configurationStore: ConfigurationStore = ConfigurationStore(),
        actionRegistry: ActionRegistry = ActionRegistry()
    ) {
        self.hardwareProvider = MultitouchHardwareProvider()
        self.simulatedProvider = SimulatedTrackpadProvider()
        self.zoneEngine = ZoneEngine()
        self.gestureEngine = GestureRecognitionEngine(zoneEngine: zoneEngine)
        self.mappingResolver = MappingResolver()
        self.actionRegistry = actionRegistry
        self.eventInterceptor = NativeEventInterceptor()
        self.configurationStore = configurationStore
        self.permissionService = PermissionService()

        let outcome = configurationStore.load()
        self.configuration = outcome.configuration
        self.configurationNotice = outcome.noticeMessage

        configureCallbacks()
        refreshEnvironmentStatus()
        updateActiveProfile()
        observeForegroundApp()
    }

    public func refreshEnvironmentStatus() {
        permissionStatus = permissionService.currentStatus()
        hardwareStatus = isSimulationMode ? simulatedProvider.probeHardware() : hardwareProvider.probeHardware()
        interceptionStatus = eventInterceptor.status()
    }

    public func startEngine() {
        refreshEnvironmentStatus()
        updateActiveProfile()

        eventInterceptor.configureEmergencyShortcut(
            keyCode: configuration.globalSettings.emergencyDisableKeyCode,
            modifiers: configuration.globalSettings.emergencyDisableModifiers
        )
        _ = eventInterceptor.start()

        let provider: any TrackpadHardwareProviding = isSimulationMode ? simulatedProvider : hardwareProvider
        do {
            try provider.start { [weak self] frame in
                if Thread.isMainThread {
                    MainActor.assumeIsolated {
                        self?.handleIncomingFrame(frame)
                    }
                } else {
                    Task { @MainActor [weak self] in
                        self?.handleIncomingFrame(frame)
                    }
                }
            }
            engineState = .running
            configurationNotice = nil
            appendRecord(
                kind: .system,
                summary: isSimulationMode ? "Engine started (Simulation Mode)" : "Engine started (Hardware Mode)",
                zoneName: "-",
                details: hardwareStatus.statusMessage,
                isSimulated: isSimulationMode
            )
        } catch {
            engineState = .hardwareUnavailable
            configurationNotice = error.localizedDescription
            appendRecord(
                kind: .system,
                summary: "Hardware start failed",
                zoneName: "-",
                details: error.localizedDescription,
                isSimulated: false
            )
        }
        refreshEnvironmentStatus()
    }

    public func stopEngine() {
        deadlineTask?.cancel()
        deadlineTask = nil
        hardwareProvider.stop()
        simulatedProvider.stop()
        eventInterceptor.stop()
        gestureEngine.reset()
        resetLiveTelemetry()
        engineState = .stopped
        refreshEnvironmentStatus()
        appendRecord(
            kind: .system,
            summary: "Engine stopped cleanly",
            zoneName: "-",
            details: "All hardware listeners and event taps released.",
            isSimulated: isSimulationMode
        )
    }

    public func pauseEngine() {
        guard engineState == .running else { return }
        if isSimulationMode {
            simulatedProvider.pause()
        } else {
            hardwareProvider.pause()
        }
        eventInterceptor.updateContext(InterceptionDecisionContext(isEngineActive: false))
        gestureEngine.reset()
        engineState = .paused
        refreshEnvironmentStatus()
        appendRecord(kind: .system, summary: "Engine paused", zoneName: "-", details: "Touch recognition suspended.", isSimulated: isSimulationMode)
    }

    public func resumeEngine() {
        guard engineState == .paused || engineState == .emergencyPaused else { return }
        if isSimulationMode {
            simulatedProvider.resume()
        } else {
            hardwareProvider.resume()
        }
        engineState = .running
        refreshEnvironmentStatus()
        appendRecord(kind: .system, summary: "Engine resumed", zoneName: "-", details: "Touch recognition active.", isSimulated: isSimulationMode)
    }

    public func triggerEmergencyDisable() {
        eventInterceptor.triggerEmergencyFailOpen()
        deadlineTask?.cancel()
        deadlineTask = nil
        gestureEngine.reset()
        hardwareProvider.pause()
        simulatedProvider.pause()
        resetLiveTelemetry()
        engineState = .emergencyPaused
        refreshEnvironmentStatus()
        appendRecord(
            kind: .system,
            summary: "Emergency Disable Triggered",
            zoneName: "-",
            details: "Event interception released and normal trackpad restored.",
            isSimulated: isSimulationMode
        )
    }

    public func toggleSimulationMode(_ enabled: Bool) {
        let wasRunning = (engineState == .running)
        stopEngine()
        isSimulationMode = enabled
        verificationChecklist = HardwareVerificationChecklist()
        refreshEnvironmentStatus()
        if wasRunning || enabled {
            startEngine()
        }
    }

    public func clearDiagnosticLog() {
        recentEvents.removeAll()
        lastPhysicalClick = nil
        lastRecognizedGesture = nil
        lastActionResult = nil
    }

    public func resetVerificationChecklist() {
        verificationChecklist = HardwareVerificationChecklist()
    }

    // MARK: - Explicit Simulation Generators (Labeled Simulation Mode Only)

    public func simulateTouchSequence(in zone: TrackpadZone, doubleTap: Bool = false) {
        guard isSimulationMode else { return }
        if engineState != .running { startEngine() }
        let pt = NormalizedPoint(x: zone.x + zone.width * 0.5, y: zone.y + zone.height * 0.5)
        let taps = doubleTap ? 2 : 1
        for i in 0..<taps {
            let t0 = nextSimTime(0.06)
            emitSimContact(point: pt, phase: .began, clicked: false, timestamp: t0)
            let t1 = nextSimTime(0.05)
            emitSimEmpty(clicked: false, timestamp: t1)
            if i == 0 && doubleTap {
                _ = nextSimTime(0.08)
            }
        }
        flushSimDeadlinesIfNeeded()
    }

    public func simulatePhysicalClick(in zone: TrackpadZone) {
        guard isSimulationMode else { return }
        if engineState != .running { startEngine() }
        let pt = NormalizedPoint(x: zone.x + zone.width * 0.5, y: zone.y + zone.height * 0.5)
        let t0 = nextSimTime(0.05)
        emitSimContact(point: pt, phase: .began, clicked: true, timestamp: t0)
        let t1 = nextSimTime(0.07)
        emitSimEmpty(clicked: false, timestamp: t1)
        flushSimDeadlinesIfNeeded()
    }

    public func simulatePressAndSwipe(in zone: TrackpadZone, dy: Double) {
        guard isSimulationMode else { return }
        if engineState != .running { startEngine() }
        let start = NormalizedPoint(x: zone.x + zone.width * 0.5, y: zone.y + zone.height * 0.5)
        let steps = 5
        for step in 0...steps {
            let frac = Double(step) / Double(steps)
            let p = NormalizedPoint(x: start.x, y: start.y + dy * frac).clamped()
            let t = nextSimTime(0.04)
            emitSimContact(point: p, phase: step == 0 ? .began : .moved, clicked: true, timestamp: t)
        }
        let endT = nextSimTime(0.04)
        emitSimEmpty(clicked: false, timestamp: endT)
    }

    private func nextSimTime(_ delta: TimeInterval) -> TimeInterval {
        simulationClock += delta
        return simulationClock
    }

    private func emitSimContact(point: NormalizedPoint, phase: RawTouchPhase, clicked: Bool, timestamp: TimeInterval) {
        let contact = RawTouchContact(
            fingerID: 1,
            pathIndex: 1,
            position: point,
            velocity: .zero,
            phase: phase,
            pressure: clicked ? 0.82 : 0.35,
            majorAxis: 9.0,
            minorAxis: 7.0,
            isActive: true
        )
        let frame = RawTrackpadFrame(
            timestamp: timestamp,
            contacts: [contact],
            isPhysicallyClicked: clicked,
            clickLocation: clicked ? point : nil,
            forceStage: clicked ? 1 : 0,
            maxPressure: contact.pressure,
            isSimulated: true
        )
        simulatedProvider.emit(frame: frame)
    }

    private func emitSimEmpty(clicked: Bool, timestamp: TimeInterval) {
        let frame = RawTrackpadFrame(
            timestamp: timestamp,
            contacts: [],
            isPhysicallyClicked: clicked,
            clickLocation: nil,
            forceStage: 0,
            maxPressure: 0,
            isSimulated: true
        )
        simulatedProvider.emit(frame: frame)
    }

    private func flushSimDeadlinesIfNeeded() {
        if let deadline = gestureEngine.nextPendingDeadline() {
            simulationClock = max(simulationClock, deadline + 0.01)
            let flushed = gestureEngine.advanceTime(to: simulationClock)
            handleRecognizedEvents(flushed)
        }
    }

    // MARK: - Core Pipeline

    private func configureCallbacks() {
        eventInterceptor.setCallbacks(
            onPhysicalClickChanged: { [weak self] clicked in
                Task { @MainActor [weak self] in
                    self?.physicalMouseDownFromTap = clicked
                    self?.isPhysicallyClicked = clicked
                }
            },
            onModifiersChanged: { [weak self] mods in
                Task { @MainActor [weak self] in
                    self?.activeModifiers = mods
                }
            },
            onEmergencyShortcutTriggered: { [weak self] in
                Task { @MainActor [weak self] in
                    self?.triggerEmergencyDisable()
                }
            }
        )
    }

    private func observeForegroundApp() {
        if let front = NSWorkspace.shared.frontmostApplication {
            foregroundBundleID = front.bundleIdentifier
        }
        appObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            Task { @MainActor [weak self] in
                self?.foregroundBundleID = app?.bundleIdentifier
                self?.updateActiveProfile()
            }
        }
    }

    public func updateActiveProfile() {
        activeProfileResolution = mappingResolver.resolveActiveProfile(
            profiles: configuration.profiles,
            manualOverrideID: configuration.globalSettings.manualProfileOverrideID,
            foregroundBundleID: foregroundBundleID
        )
    }

    private func handleIncomingFrame(_ rawFrame: RawTrackpadFrame) {
        guard engineState == .running else { return }

        let mergedClick = rawFrame.isPhysicallyClicked || (!rawFrame.isSimulated && physicalMouseDownFromTap)
        let active = rawFrame.activeContacts

        // Track initial positions for thumb guard + distance/duration telemetry
        for contact in active where initialFingerPositions[contact.fingerID] == nil {
            initialFingerPositions[contact.fingerID] = contact.position
        }
        let activeIDs = Set(active.map(\.fingerID))
        initialFingerPositions = initialFingerPositions.filter { activeIDs.contains($0.key) }

        let resolvedZone = zoneEngine.resolveContacts(
            active,
            initialPositions: initialFingerPositions,
            in: configuration.zones,
            preferences: configuration.devicePreferences
        )

        let clickLoc = rawFrame.clickLocation ?? resolvedZone.resolvedPoint
        let enrichedFrame = RawTrackpadFrame(
            frameNumber: rawFrame.frameNumber,
            timestamp: rawFrame.timestamp,
            deviceID: rawFrame.deviceID,
            contacts: rawFrame.contacts,
            isPhysicallyClicked: mergedClick,
            clickLocation: mergedClick ? clickLoc : nil,
            forceStage: rawFrame.forceStage,
            maxPressure: rawFrame.maxPressure,
            isSimulated: rawFrame.isSimulated
        )

        // Update interception context immediately on zone entry
        if let primary = resolvedZone.primaryZone, !active.isEmpty {
            let policy = mappingResolver.interceptionPolicyForTouchStart(
                zone: primary,
                modifiers: activeModifiers,
                configuration: configuration,
                activeProfile: activeProfileResolution.profile,
                foregroundBundleID: foregroundBundleID
            )
            eventInterceptor.updateContext(
                InterceptionDecisionContext(
                    isEngineActive: true,
                    emergencyDisabled: false,
                    activeZonePolicy: policy,
                    activeZonePreservesNative: primary.preservesNativeBehaviorByDefault && policy == .passthrough,
                    hasTouchInActiveMappedZone: !primary.preservesNativeBehaviorByDefault || policy != .passthrough
                )
            )
        } else if active.isEmpty {
            eventInterceptor.updateContext(
                InterceptionDecisionContext(isEngineActive: true, emergencyDisabled: false)
            )
        }

        // Physical click down/up attribution & verification tracking
        if mergedClick && !previousClickState, let loc = clickLoc {
            let clickedZoneRes = zoneEngine.resolvePoint(loc, in: configuration.zones)
            let zName = clickedZoneRes.primaryZone?.name ?? "Unmapped Area"
            let clickEvent = PhysicalClickEvent(
                timestamp: enrichedFrame.timestamp,
                location: loc,
                fingerCount: max(1, active.count),
                zoneID: clickedZoneRes.primaryZone?.id,
                zoneName: zName,
                isClickDown: true,
                isSimulated: enrichedFrame.isSimulated
            )
            lastPhysicalClick = clickEvent
            verificationChecklist.physicalClickDetected = true
            if clickedZoneRes.primaryZone != nil {
                verificationChecklist.clickedZoneVerified = true
                verificationChecklist.lastVerifiedClickZone = zName
                verificationChecklist.testedZoneNames.insert(zName)
            }
            appendRecord(
                kind: .physicalClick,
                summary: "Physical Click in \(zName)",
                zoneName: zName,
                details: String(format: "Normalized (%.2f, %.2f) • %d finger(s)", loc.x, loc.y, max(1, active.count)),
                isSimulated: enrichedFrame.isSimulated
            )
        }
        previousClickState = mergedClick

        // Update live touch telemetry & verification checklist
        if !active.isEmpty {
            verificationChecklist.touchDetected = true
            if let p = resolvedZone.resolvedPoint, p.x >= 0, p.x <= 1, p.y >= 0, p.y <= 1 {
                verificationChecklist.touchCoordinatesValidated = true
            }
            if let zName = resolvedZone.primaryZone?.name {
                verificationChecklist.testedZoneNames.insert(zName)
            }
            if sessionStartTime == nil {
                sessionStartTime = enrichedFrame.timestamp
                sessionStartPoint = resolvedZone.resolvedPoint
            }
        } else {
            sessionStartTime = nil
            sessionStartPoint = nil
        }

        // Throttle high-frequency UI telemetry slightly to keep CPU low (always update on liftoff or click)
        let nowWall = ProcessInfo.processInfo.systemUptime
        if active.isEmpty || mergedClick || (nowWall - lastUIUpdateTimestamp) >= (1.0 / 60.0) {
            lastUIUpdateTimestamp = nowWall
            activeContacts = active
            currentZone = resolvedZone.primaryZone
            matchingZones = resolvedZone.matchingZones
            isPhysicallyClicked = mergedClick
            currentPressure = enrichedFrame.maxPressure

            if let sTime = sessionStartTime, let sPt = sessionStartPoint, let curPt = resolvedZone.resolvedPoint {
                let dur = max(0, enrichedFrame.timestamp - sTime)
                let dist = sPt.distance(to: curPt)
                currentDuration = dur
                currentDistance = dist
                currentVelocity = dur > 0 ? dist / dur : 0
            } else {
                currentDuration = 0
                currentDistance = 0
                currentVelocity = 0
            }
            interceptionStatus = eventInterceptor.status()
        }

        // Run gesture recognition engine
        let events = gestureEngine.process(
            frame: enrichedFrame,
            zones: configuration.zones,
            modifiers: activeModifiers,
            preferences: configuration.devicePreferences,
            parameters: configuration.globalSettings.defaultParameters
        ) { zone, fingers, mods in
            mappingResolver.disambiguationHints(
                for: zone,
                fingerCount: fingers,
                modifiers: mods,
                configuration: configuration,
                activeProfile: activeProfileResolution.profile,
                foregroundBundleID: foregroundBundleID
            )
        }

        handleRecognizedEvents(events)
        scheduleDeadlineTaskIfNeeded(referenceTimestamp: enrichedFrame.timestamp)
    }

    private func scheduleDeadlineTaskIfNeeded(referenceTimestamp: TimeInterval) {
        deadlineTask?.cancel()
        deadlineTask = nil
        guard let deadline = gestureEngine.nextPendingDeadline() else { return }
        let wait = max(0.005, deadline - referenceTimestamp)
        deadlineTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled, let self else { return }
            let events = self.gestureEngine.advanceTime(to: deadline + 0.001)
            self.handleRecognizedEvents(events)
        }
    }

    private func handleRecognizedEvents(_ events: [GestureEvent]) {
        for event in events {
            lastRecognizedGesture = event
            appendRecord(
                kind: .gesture,
                summary: "\(event.gestureType.displayName) (\(event.fingerCount)F)",
                zoneName: event.startingZoneName,
                details: String(format: "dist=%.3f dur=%.2fs click=%@", event.cumulativeDistance, event.duration, event.isPhysicalClick ? "yes" : "no"),
                isSimulated: event.isSimulated
            )

            if let mapping = mappingResolver.resolveMapping(
                for: event,
                configuration: configuration,
                activeProfile: activeProfileResolution.profile,
                foregroundBundleID: foregroundBundleID
            ) {
                executeResolvedMapping(mapping, for: event)
            }
        }
    }

    private func executeResolvedMapping(_ mapping: GestureMapping, for event: GestureEvent) {
        if isDryRunMode {
            let res = ActionExecutionResult.success("[Dry Run] Matched '\(mapping.name)' -> \(mapping.actionReference.actionTypeID)")
            lastActionResult = res
            appendRecord(kind: .action, summary: res.message, zoneName: event.startingZoneName, details: mapping.actionReference.actionTypeID, isSimulated: event.isSimulated)
            return
        }

        guard let action = actionRegistry.action(for: mapping.actionReference.actionTypeID) else {
            let res = ActionExecutionResult.failure("Action '\(mapping.actionReference.actionTypeID)' not registered", code: "missing_action")
            lastActionResult = res
            appendRecord(kind: .action, summary: res.message, zoneName: event.startingZoneName, details: mapping.name, isSimulated: event.isSimulated)
            return
        }

        let context = ActionExecutionContext(
            event: event,
            mapping: mapping,
            parameters: mapping.actionReference.parameters,
            isDryRun: isDryRunMode,
            isContinuousStep: event.isContinuousUpdate,
            continuousDelta: -event.delta.dy,
            stepSize: mapping.continuousSettings.stepSize,
            isAuthorizedForScripts: false
        )

        Task {
            let result = await action.execute(context: context)
            self.lastActionResult = result
            self.appendRecord(
                kind: .action,
                summary: result.message,
                zoneName: event.startingZoneName,
                details: mapping.name,
                isSimulated: event.isSimulated
            )
        }
    }

    private func resetLiveTelemetry() {
        activeContacts = []
        currentZone = nil
        matchingZones = []
        isPhysicallyClicked = false
        currentDistance = 0
        currentVelocity = 0
        currentDuration = 0
        currentPressure = 0
        initialFingerPositions.removeAll()
    }

    private func appendRecord(
        kind: DiagnosticEventRecord.RecordKind,
        summary: String,
        zoneName: String,
        details: String,
        isSimulated: Bool
    ) {
        let record = DiagnosticEventRecord(
            id: UUID(),
            timestamp: Date(),
            kind: kind,
            summary: summary,
            zoneName: zoneName,
            details: details,
            isSimulated: isSimulated
        )
        recentEvents.insert(record, at: 0)
        if recentEvents.count > 100 {
            recentEvents.removeLast(recentEvents.count - 100)
        }
    }
}
