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

public struct InstalledAppSummary: Identifiable, Hashable, Sendable {
    public var id: String { bundleIdentifier }
    public let name: String
    public let bundleIdentifier: String
    public let url: URL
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
    public let automationRunner: AutomationRunner
    public let continuousExecutor: ContinuousActionExecutor
    public let conflictDetector: ConflictDetector
    public let presetLibrary: PresetLibraryService
    public let transferService: ConfigurationTransferService
    public let feedbackService: FeedbackService
    public let eventInterceptor: NativeEventInterceptor
    public let configurationStore: ConfigurationStore
    public let permissionService: PermissionService
    public let launchAtLoginService: LaunchAtLoginService

    // Observable UI state
    public private(set) var configuration: TrackControlConfiguration
    public private(set) var customPresets: [PresetDefinition] = []
    public private(set) var isSafeMode: Bool = false
    public var isLiveUIActive: Bool = true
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
    public var isDryRunMode: Bool = false
    public private(set) var activeProfileResolution: ActiveProfileResolution = ActiveProfileResolution(profile: nil, source: .none)
    public private(set) var foregroundBundleID: String?
    public private(set) var detectedConflicts: [ConfigurationConflict] = []
    public private(set) var installedApplications: [InstalledAppSummary] = []

    // Undo / Redo stacks
    private var undoStack: [TrackControlConfiguration] = []
    private var redoStack: [TrackControlConfiguration] = []
    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    // Live telemetry
    public private(set) var activeContacts: [RawTouchContact] = []
    public private(set) var currentZone: TrackpadZone?
    public private(set) var matchingZones: [TrackpadZone] = []
    public private(set) var gestureLifecycleState: GestureLifecycleState = .idle
    public private(set) var activeModifiers: KeyboardModifierMask = []
    public private(set) var isPhysicallyClicked: Bool = false
    public private(set) var lastPhysicalClick: PhysicalClickEvent?
    public private(set) var lastRecognizedGesture: GestureEvent?
    public private(set) var lastResolvedMappingName: String?
    public private(set) var lastActionResult: ActionExecutionResult?
    public private(set) var currentDistance: Double = 0
    public private(set) var currentVelocity: Double = 0
    public private(set) var currentDuration: TimeInterval = 0
    public private(set) var currentPressure: Double = 0
    public private(set) var recentEvents: [DiagnosticEventRecord] = []
    public private(set) var verificationChecklist = HardwareVerificationChecklist()
    public private(set) var configurationNotice: String?

    // UI navigation & lifecycle hooks
    public var showOnboarding: Bool = false
    public var onWindowVisibilityPolicyUpdate: (() -> Void)?

    // Internal processing state
    private var initialFingerPositions: [Int32: NormalizedPoint] = [:]
    private var sessionStartTime: TimeInterval?
    private var sessionStartPoint: NormalizedPoint?
    private var previousClickState: Bool = false
    private var physicalMouseDownFromTap: Bool = false
    private var deadlineTask: Task<Void, Never>?
    private var appObserver: NSObjectProtocol?
    private var lockObserver: NSObjectProtocol?
    private var unlockObserver: NSObjectProtocol?
    private var lastUIUpdateTimestamp: TimeInterval = 0
    private var simulationClock: TimeInterval = 100.0

    public init(
        configurationStore: ConfigurationStore = ConfigurationStore(),
        actionRegistry: ActionRegistry = ActionRegistry(),
        safeMode: Bool = false
    ) {
        self.hardwareProvider = MultitouchHardwareProvider()
        self.simulatedProvider = SimulatedTrackpadProvider()
        self.zoneEngine = ZoneEngine()
        self.gestureEngine = GestureRecognitionEngine(zoneEngine: zoneEngine)
        self.mappingResolver = MappingResolver()
        self.actionRegistry = actionRegistry
        self.automationRunner = AutomationRunner()
        self.continuousExecutor = ContinuousActionExecutor()
        self.conflictDetector = ConflictDetector()
        self.presetLibrary = PresetLibraryService(configurationStore: configurationStore)
        self.transferService = ConfigurationTransferService()
        self.feedbackService = FeedbackService()
        self.eventInterceptor = NativeEventInterceptor()
        self.configurationStore = configurationStore
        self.permissionService = PermissionService()
        self.launchAtLoginService = LaunchAtLoginService()
        self.isSafeMode = safeMode

        let outcome = configurationStore.load()
        self.configuration = outcome.configuration
        self.customPresets = presetLibrary.loadCustomPresets()
        self.configurationNotice = safeMode
            ? "Safe Mode active: gesture recognition and event interception are suspended."
            : outcome.noticeMessage
        self.showOnboarding = !outcome.configuration.globalSettings.hasCompletedOnboarding && !safeMode

        configureCallbacks()
        refreshEnvironmentStatus()
        updateActiveProfile()
        recomputeConflicts()
        observeForegroundApp()
        observeScreenLock()
        applyAppearancePreference()
    }

    @MainActor
    deinit {
        if let appObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(appObserver)
        }
        if let lockObserver {
            DistributedNotificationCenter.default().removeObserver(lockObserver)
        }
        if let unlockObserver {
            DistributedNotificationCenter.default().removeObserver(unlockObserver)
        }
        deadlineTask?.cancel()
        automationRunner.cancelAll()
    }

    // MARK: - Environment & Lifecycle

    public func refreshEnvironmentStatus() {
        permissionStatus = permissionService.currentStatus()
        hardwareStatus = isSimulationMode ? simulatedProvider.probeHardware() : hardwareProvider.probeHardware()
        interceptionStatus = eventInterceptor.status()
        recomputeConflicts()
    }

    public func refreshInstalledApplications() {
        let roots = [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            URL(fileURLWithPath: "/System/Applications", isDirectory: true),
            URL(fileURLWithPath: "/System/Applications/Utilities", isDirectory: true)
        ]
        var seen = Set<String>()
        var found: [InstalledAppSummary] = []
        for root in roots {
            guard let contents = try? FileManager.default.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ) else { continue }
            for url in contents where url.pathExtension == "app" {
                guard let bundle = Bundle(url: url),
                      let bid = bundle.bundleIdentifier,
                      seen.insert(bid).inserted else { continue }
                let name = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                    ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
                    ?? url.deletingPathExtension().lastPathComponent
                found.append(InstalledAppSummary(name: name, bundleIdentifier: bid, url: url))
            }
        }
        installedApplications = found.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public func startEngine() {
        refreshEnvironmentStatus()
        updateActiveProfile()
        guard !isSafeMode else {
            engineState = .paused
            configurationNotice = "Safe Mode is active. Exit Safe Mode to enable gestures."
            return
        }
        guard configuration.globalSettings.isEngineEnabled else {
            engineState = .stopped
            return
        }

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
        continuousExecutor.cancelAll()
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
        continuousExecutor.cancelAll()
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
        if !configuration.globalSettings.isEngineEnabled {
            mutateConfiguration(recordUndo: false) { $0.globalSettings.isEngineEnabled = true }
        }
        if isSimulationMode {
            simulatedProvider.resume()
        } else {
            hardwareProvider.resume()
        }
        engineState = .running
        refreshEnvironmentStatus()
        appendRecord(kind: .system, summary: "Engine resumed", zoneName: "-", details: "Touch recognition active.", isSimulated: isSimulationMode)
    }

    public func setGlobalEngineEnabled(_ enabled: Bool) {
        mutateConfiguration(recordUndo: false) { $0.globalSettings.isEngineEnabled = enabled }
        if enabled {
            startEngine()
        } else {
            stopEngine()
        }
    }

    public func triggerEmergencyDisable() {
        eventInterceptor.triggerEmergencyFailOpen()
        deadlineTask?.cancel()
        deadlineTask = nil
        continuousExecutor.cancelAll()
        automationRunner.cancelAll()
        gestureEngine.reset()
        hardwareProvider.pause()
        simulatedProvider.pause()
        resetLiveTelemetry()
        engineState = .emergencyPaused
        refreshEnvironmentStatus()
        feedbackService.emitFeedback(
            payload: FeedbackOverlayPayload(
                title: "Emergency Disable",
                subtitle: "Normal trackpad behavior restored",
                symbolName: "hand.raised.slash.fill",
                isError: true
            ),
            preferences: configuration.globalSettings.feedbackPreferences
        )
        appendRecord(
            kind: .system,
            summary: "Emergency Disable Triggered",
            zoneName: "-",
            details: "Event interception released and normal trackpad restored.",
            isSimulated: isSimulationMode
        )
    }

    public func exitSafeModeAndStart() {
        isSafeMode = false
        setGlobalEngineEnabled(true)
    }

    public func enterSafeMode() {
        isSafeMode = true
        stopEngine()
        engineState = .paused
        configurationNotice = "Safe Mode active: gesture recognition and interception suspended."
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
        lastResolvedMappingName = nil
        lastActionResult = nil
    }

    public func resetVerificationChecklist() {
        verificationChecklist = HardwareVerificationChecklist()
    }

    // MARK: - Atomic Configuration Mutations + Undo/Redo

    @discardableResult
    public func mutateConfiguration(recordUndo: Bool = true, _ transform: (inout TrackControlConfiguration) -> Void) -> Bool {
        var candidate = configuration
        transform(&candidate)
        do {
            try configurationStore.save(candidate)
            if recordUndo {
                undoStack.append(configuration)
                if undoStack.count > 40 { undoStack.removeFirst() }
                redoStack.removeAll()
            }
            configuration = candidate
            configurationNotice = nil
            updateActiveProfile()
            recomputeConflicts()
            applyAppearancePreference()
            eventInterceptor.configureEmergencyShortcut(
                keyCode: configuration.globalSettings.emergencyDisableKeyCode,
                modifiers: configuration.globalSettings.emergencyDisableModifiers
            )
            onWindowVisibilityPolicyUpdate?()
            return true
        } catch {
            configurationNotice = error.localizedDescription
            return false
        }
    }

    public func undo() {
        guard let previous = undoStack.popLast() else { return }
        do {
            try configurationStore.save(previous)
            redoStack.append(configuration)
            configuration = previous
            configurationNotice = nil
            updateActiveProfile()
            recomputeConflicts()
            applyAppearancePreference()
        } catch {
            configurationNotice = error.localizedDescription
        }
    }

    public func redo() {
        guard let next = redoStack.popLast() else { return }
        do {
            try configurationStore.save(next)
            undoStack.append(configuration)
            configuration = next
            configurationNotice = nil
            updateActiveProfile()
            recomputeConflicts()
            applyAppearancePreference()
        } catch {
            configurationNotice = error.localizedDescription
        }
    }

    public func resetAllZonesToDefault() {
        mutateConfiguration { cfg in
            let defaultZones = ZoneEngine.makeDefaultZones(
                edgeWidth: cfg.devicePreferences.edgeWidthNormalized,
                cornerSize: cfg.devicePreferences.cornerSizeNormalized
            )
            // Keep existing custom zones that don't clash, or replace with 9 defaults cleanly
            cfg.zones = defaultZones
            let validZoneIDs = Set(defaultZones.map(\.id))
            cfg.mappings.removeAll { !validZoneIDs.contains($0.zoneID) }
        }
    }

    public func restoreFactoryConfiguration() {
        do {
            let defaults = try configurationStore.restoreDefaults()
            undoStack.append(configuration)
            redoStack.removeAll()
            configuration = defaults
            configurationNotice = "Restored factory default configuration."
            updateActiveProfile()
            recomputeConflicts()
            applyAppearancePreference()
        } catch {
            configurationNotice = error.localizedDescription
        }
    }

    public func restoreLastKnownValidBackup() {
        do {
            let restored = try configurationStore.restoreLastKnownValidBackup()
            undoStack.append(configuration)
            redoStack.removeAll()
            configuration = restored
            configurationNotice = "Restored last known valid backup configuration."
            updateActiveProfile()
            recomputeConflicts()
            applyAppearancePreference()
        } catch {
            configurationNotice = error.localizedDescription
        }
    }

    public func allPresets() -> [PresetDefinition] {
        presetLibrary.builtInPresets() + customPresets
    }

    public func applyPreset(_ preset: PresetDefinition, mode: PresetApplyMode) {
        if mode == .replace {
            // Backup automatically before full replacement
            try? configurationStore.save(configuration)
            mutateConfiguration { cfg in
                var next = preset.configuration
                next.globalSettings = cfg.globalSettings
                cfg = next
            }
        } else {
            mutateConfiguration { cfg in
                cfg = presetLibrary.merge(presetConfig: preset.configuration, into: cfg)
            }
        }
        configurationNotice = "Applied preset '\(preset.name)' (\(mode.rawValue))."
    }

    public func saveCurrentAsCustomPreset(name: String, summary: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let preset = PresetDefinition(
            name: trimmed,
            summary: summary.isEmpty ? "Custom user preset" : summary,
            isBuiltIn: false,
            configuration: configuration
        )
        customPresets.append(preset)
        try? presetLibrary.saveCustomPresets(customPresets)
    }

    public func renameCustomPreset(id: UUID, newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let idx = customPresets.firstIndex(where: { $0.id == id }) else { return }
        customPresets[idx].name = trimmed
        try? presetLibrary.saveCustomPresets(customPresets)
    }

    public func deleteCustomPreset(id: UUID) {
        customPresets.removeAll { $0.id == id }
        try? presetLibrary.saveCustomPresets(customPresets)
    }

    public func applyImportPreview(_ report: ImportPreviewReport) {
        try? configurationStore.save(configuration)
        _ = mutateConfiguration { cfg in
            cfg = report.sanitizedConfiguration
        }
        configurationNotice = "Imported configuration (\(report.quarantinedScriptOrDisruptiveCount) script/disruptive item(s) quarantined disabled)."
    }

    public func runAutomationSequence(_ sequence: AutomationSequence, dryRun: Bool? = nil) async -> AutomationRunReport {
        let report = await automationRunner.execute(
            sequence: sequence,
            actionRegistry: actionRegistry,
            authorizedDefinitions: configuration.actionDefinitions,
            isDryRun: dryRun ?? isDryRunMode
        )
        lastActionResult = report.succeeded ? .success(report.summary) : .failure(report.summary)
        appendRecord(
            kind: .action,
            summary: report.summary,
            zoneName: "Automation",
            details: "\(report.stepResults.count) step(s)",
            isSimulated: dryRun ?? isDryRunMode
        )
        return report
    }

    public func applyStartFromScratchConfiguration() {
        mutateConfiguration { cfg in
            cfg.zones = ZoneEngine.makeDefaultZones()
            cfg.mappings = []
        }
    }

    public func completeOnboarding(startEngineNow: Bool) {
        mutateConfiguration(recordUndo: false) { $0.globalSettings.hasCompletedOnboarding = true }
        showOnboarding = false
        if startEngineNow {
            setGlobalEngineEnabled(true)
        }
    }

    public func recomputeConflicts() {
        detectedConflicts = conflictDetector.detect(
            configuration: configuration,
            actionRegistry: actionRegistry,
            hardwareStatus: hardwareStatus,
            permissionStatus: permissionStatus
        )
    }

    public func resolveConflict(_ conflict: ConfigurationConflict) {
        switch conflict.category {
        case .conflictingPriority where conflict.affectedZoneIDs.count == 2:
            let targetID = conflict.affectedZoneIDs[0]
            mutateConfiguration { cfg in
                if let idx = cfg.zones.firstIndex(where: { $0.id == targetID }) {
                    cfg.zones[idx].priority += 5
                }
            }
        case .duplicateMapping where conflict.affectedMappingIDs.count >= 2:
            let toDisable = Set(conflict.affectedMappingIDs.dropFirst())
            mutateConfiguration { cfg in
                for i in cfg.mappings.indices where toDisable.contains(cfg.mappings[i].id) {
                    cfg.mappings[i].isEnabled = false
                }
            }
        case .nativeGestureConflict where !conflict.affectedMappingIDs.isEmpty:
            let ids = Set(conflict.affectedMappingIDs)
            mutateConfiguration { cfg in
                for i in cfg.mappings.indices where ids.contains(cfg.mappings[i].id) {
                    cfg.mappings[i].interceptionPolicy = .passthrough
                }
            }
        case .unsupportedGesture, .missingAction:
            let ids = Set(conflict.affectedMappingIDs)
            mutateConfiguration { cfg in
                for i in cfg.mappings.indices where ids.contains(cfg.mappings[i].id) {
                    cfg.mappings[i].isEnabled = false
                }
            }
        default:
            break
        }
    }

    public func applyAppearancePreference() {
        switch configuration.globalSettings.appearance {
        case .system:
            NSApp?.appearance = nil
        case .light:
            NSApp?.appearance = NSAppearance(named: .aqua)
        case .dark:
            NSApp?.appearance = NSAppearance(named: .darkAqua)
        }
    }

    // MARK: - Safe Action Testing

    public func testAction(
        actionTypeID: String,
        parameters: [String: String],
        allowDisruptive: Bool = false,
        isScriptAuthorized: Bool = false
    ) async -> ActionExecutionResult {
        guard let action = actionRegistry.action(for: actionTypeID) else {
            return .failure("Action '\(actionTypeID)' not found.")
        }
        if action.metadata.safetyClassification == .disruptive && !allowDisruptive {
            return .failure("Disruptive actions require explicit confirmation before testing.")
        }
        do {
            try action.validate(parameters: parameters)
        } catch {
            return .failure(error.localizedDescription)
        }
        let ctx = ActionExecutionContext(
            parameters: parameters,
            isDryRun: isDryRunMode,
            isAuthorizedForScripts: isScriptAuthorized
        )
        let res = await action.execute(context: ctx)
        lastActionResult = res
        appendRecord(kind: .action, summary: res.message, zoneName: "Action Library", details: actionTypeID, isSimulated: isDryRunMode)
        return res
    }

    // MARK: - Explicit Simulation Generators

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
        let previousProfileID = activeProfileResolution.profile?.id
        activeProfileResolution = mappingResolver.resolveActiveProfile(
            profiles: configuration.profiles,
            manualOverrideID: configuration.globalSettings.manualProfileOverrideID,
            foregroundBundleID: foregroundBundleID
        )
        if let newProfile = activeProfileResolution.profile,
           previousProfileID != nil,
           previousProfileID != newProfile.id {
            feedbackService.emitFeedback(
                payload: FeedbackOverlayPayload(
                    title: "Profile: \(newProfile.name)",
                    subtitle: activeProfileResolution.source == .manualOverride ? "Manual override" : "App-specific profile",
                    symbolName: "person.crop.rectangle.stack"
                ),
                preferences: configuration.globalSettings.feedbackPreferences
            )
        }
    }

    private func observeScreenLock() {
        let dnc = DistributedNotificationCenter.default()
        lockObserver = dnc.addObserver(forName: NSNotification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.continuousExecutor.cancelAll()
                self.automationRunner.cancelAll()
                self.eventInterceptor.updateContext(InterceptionDecisionContext(isEngineActive: false))
                self.hardwareProvider.pause()
            }
        }
        unlockObserver = dnc.addObserver(forName: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.refreshEnvironmentStatus()
                if self.configuration.globalSettings.isEngineEnabled && !self.isSafeMode && self.engineState == .running {
                    self.hardwareProvider.resume()
                }
            }
        }
    }

    private func handleIncomingFrame(_ rawFrame: RawTrackpadFrame) {
        guard engineState == .running else { return }

        let mergedClick = rawFrame.isPhysicallyClicked || (!rawFrame.isSimulated && physicalMouseDownFromTap)
        let active = rawFrame.activeContacts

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
            continuousExecutor.cancelAll()
            eventInterceptor.updateContext(
                InterceptionDecisionContext(isEngineActive: true, emergencyDisabled: false)
            )
        }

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

        let nowWall = ProcessInfo.processInfo.systemUptime
        let shouldPushUI = isLiveUIActive && (active.isEmpty || mergedClick || (nowWall - lastUIUpdateTimestamp) >= (1.0 / 60.0))
        if shouldPushUI {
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
        } else if active.isEmpty && !activeContacts.isEmpty {
            activeContacts = []
        }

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
        gestureLifecycleState = gestureEngine.lifecycleState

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
            self.gestureLifecycleState = self.gestureEngine.lifecycleState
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
                lastResolvedMappingName = mapping.name
                executeResolvedMapping(mapping, for: event)
            }
        }
    }

    private func executeResolvedMapping(_ mapping: GestureMapping, for event: GestureEvent) {
        var stepSize = mapping.continuousSettings.stepSize
        if event.isContinuousUpdate {
            let outcome = continuousExecutor.evaluateStep(mapping: mapping, event: event)
            guard outcome.executed else { return }
            stepSize = outcome.adjustedDelta
        }

        if isDryRunMode {
            let res = ActionExecutionResult.success("[Dry Run] Matched '\(mapping.name)' -> \(mapping.actionReference.actionTypeID)")
            lastActionResult = res
            appendRecord(kind: .action, summary: res.message, zoneName: event.startingZoneName, details: mapping.actionReference.actionTypeID, isSimulated: event.isSimulated)
            return
        }

        if mapping.actionReference.actionTypeID == AutomationSequenceAction.typeID {
            let seqID = mapping.actionReference.automationSequenceID
                ?? UUID(uuidString: mapping.actionReference.parameters["sequenceID"] ?? "")
            guard let seqID, let seq = configuration.automations.first(where: { $0.id == seqID }) else {
                let res = ActionExecutionResult.failure("Automation sequence not found.", code: "missing_automation")
                lastActionResult = res
                appendRecord(kind: .action, summary: res.message, zoneName: event.startingZoneName, details: mapping.name, isSimulated: event.isSimulated)
                return
            }
            Task {
                let report = await self.runAutomationSequence(seq, dryRun: self.isDryRunMode)
                let combinedPrefs = self.mergedFeedbackPreferences(for: mapping)
                self.feedbackService.emitFeedback(
                    payload: FeedbackOverlayPayload(
                        title: seq.name,
                        subtitle: report.summary,
                        symbolName: report.succeeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
                        isError: !report.succeeded
                    ),
                    preferences: combinedPrefs
                )
            }
            return
        }

        guard let action = actionRegistry.action(for: mapping.actionReference.actionTypeID) else {
            let res = ActionExecutionResult.failure("Action '\(mapping.actionReference.actionTypeID)' not registered", code: "missing_action")
            lastActionResult = res
            appendRecord(kind: .action, summary: res.message, zoneName: event.startingZoneName, details: mapping.name, isSimulated: event.isSimulated)
            return
        }

        let isScriptAuthorized = (mapping.actionReference.parameters["authorized"] == "true") ||
            configuration.actionDefinitions.contains {
                $0.actionTypeID == mapping.actionReference.actionTypeID && $0.isUserAuthorized
            }

        let context = ActionExecutionContext(
            event: event,
            mapping: mapping,
            parameters: mapping.actionReference.parameters,
            isDryRun: isDryRunMode,
            isContinuousStep: event.isContinuousUpdate,
            continuousDelta: stepSize,
            stepSize: stepSize,
            isAuthorizedForScripts: isScriptAuthorized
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
            let combinedPrefs = self.mergedFeedbackPreferences(for: mapping)
            let symbol = action.metadata.systemIconName
            self.feedbackService.emitFeedback(
                payload: FeedbackOverlayPayload(
                    title: action.metadata.displayName,
                    subtitle: result.message,
                    symbolName: symbol,
                    progressValue: result.displayValue,
                    isError: !result.succeeded
                ),
                preferences: combinedPrefs
            )
        }
    }

    private func mergedFeedbackPreferences(for mapping: GestureMapping) -> FeedbackPreferences {
        let g = configuration.globalSettings.feedbackPreferences
        let m = mapping.feedbackPreferences
        return FeedbackPreferences(
            visualOverlayEnabled: g.visualOverlayEnabled && m.visualOverlayEnabled,
            hapticEnabled: g.hapticEnabled && m.hapticEnabled,
            soundEnabled: g.soundEnabled && m.soundEnabled
        )
    }

    private func resetLiveTelemetry() {
        activeContacts = []
        currentZone = nil
        matchingZones = []
        gestureLifecycleState = .idle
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
