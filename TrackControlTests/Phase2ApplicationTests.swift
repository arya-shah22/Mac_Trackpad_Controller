//
//  Phase2ApplicationTests.swift
//  TrackControlTests
//

import AppKit
import Foundation
import SwiftUI
import Testing
@testable import TrackControl

@Suite("Phase 2 Application, Action Engine & UI Tests")
struct Phase2ApplicationTests {
    @MainActor
    private func makeIsolatedCoordinator() -> (EngineCoordinator, URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("TrackControlP2-\(UUID().uuidString)", isDirectory: true)
        let suite = "TrackControlP2Suite-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let store = ConfigurationStore(directoryURL: dir, userDefaults: defaults)
        let coordinator = EngineCoordinator(configurationStore: store)
        coordinator.showOnboarding = false
        return (coordinator, dir)
    }

    @Test("ActionRegistry registers all 12 Phase 2 categories cleanly")
    func actionRegistryCompleteness() {
        let registry = ActionRegistry()
        let all = registry.allMetadata()
        let categories = Set(all.map(\.category))

        #expect(categories.contains(.audio))
        #expect(categories.contains(.display))
        #expect(categories.contains(.screenshot))
        #expect(categories.contains(.spaces))
        #expect(categories.contains(.windowManagement))
        #expect(categories.contains(.media))
        #expect(categories.contains(.application))
        #expect(categories.contains(.system))
        #expect(categories.contains(.productivity))
        #expect(categories.contains(.filesAndBrowser))
        #expect(categories.contains(.presentation))
        #expect(categories.contains(.developer))
        #expect(all.count >= 55)
    }

    @Test("Action parameter validation rejects invalid inputs")
    func actionParameterValidation() throws {
        let registry = ActionRegistry()
        let setVol = try #require(registry.action(for: "audio.volume.set"))
        #expect(throws: ActionValidationError.self) {
            try setVol.validate(parameters: ["level": "140"])
        }

        let shortcut = try #require(registry.action(for: "productivity.shortcut"))
        #expect(throws: ActionValidationError.self) {
            try shortcut.validate(parameters: ["shortcut": "invalid+notakey"])
        }
        try shortcut.validate(parameters: ["shortcut": "cmd+shift+z"])

        let openURL = try #require(registry.action(for: "files.open_url"))
        #expect(throws: ActionValidationError.self) {
            try openURL.validate(parameters: ["url": "file:///etc/passwd"])
        }
        try openURL.validate(parameters: ["url": "https://example.com"])

        let script = try #require(registry.action(for: "developer.shell_script"))
        #expect(throws: ActionValidationError.self) {
            try script.validate(parameters: ["script": "   "])
        }
    }

    @Test("Disruptive system actions and unauthorized scripts are blocked safely")
    @MainActor
    func disruptiveAndScriptSafeguards() async {
        let (coordinator, dir) = makeIsolatedCoordinator()
        defer { try? FileManager.default.removeItem(at: dir) }

        let sleepRes = await coordinator.testAction(actionTypeID: "system.sleep", parameters: [:], allowDisruptive: false)
        #expect(sleepRes.succeeded == false)

        let shutdownRes = await coordinator.testAction(actionTypeID: "system.shutdown", parameters: [:], allowDisruptive: false)
        #expect(shutdownRes.succeeded == false)

        let scriptAction = coordinator.actionRegistry.action(for: "developer.shell_script")!
        let unauthorizedScript = await scriptAction.execute(
            context: ActionExecutionContext(parameters: ["script": "echo hi"], isDryRun: false, isAuthorizedForScripts: false)
        )
        #expect(unauthorizedScript.succeeded == false)
        #expect(unauthorizedScript.errorCode == "script_unauthorized")

        // Dry-run mode safely simulates without triggering system commands
        coordinator.isDryRunMode = true
        let dryRunSleep = await coordinator.testAction(actionTypeID: "system.sleep", parameters: ["confirmDisruptive": "true"], allowDisruptive: true)
        #expect(dryRunSleep.succeeded == true)
        #expect(dryRunSleep.message.contains("Dry Run"))
    }

    @Test("Default 9-zone preset ships all 15 mappings with disruptive defaults disabled")
    func defaultPresetSafety() {
        let store = ConfigurationStore(directoryURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let config = store.defaultConfiguration()
        #expect(config.zones.count == 9)
        #expect(config.mappings.count == 15)

        let sleepMapping = config.mappings.first { $0.actionReference.actionTypeID == "system.sleep" }
        let lockMapping = config.mappings.first { $0.actionReference.actionTypeID == "system.lock_screen" }
        #expect(sleepMapping?.isEnabled == false)
        #expect(lockMapping?.isEnabled == false)
        #expect(config.zones.first { $0.id == ZoneEngine.centerID }?.preservesNativeBehaviorByDefault == true)
    }

    @Test("Continuous execution executor enforces threshold and rate limits")
    func continuousActionExecutor() {
        let executor = ContinuousActionExecutor()
        let mapping = GestureMapping(
            name: "Vol", zoneID: ZoneEngine.rightEdgeID, gestureType: .pressAndSwipeUp,
            actionReference: ActionReference(actionTypeID: "audio.volume.up"),
            profileID: ConfigurationStore.globalDefaultProfileID,
            continuousSettings: ContinuousSettings(isEnabled: true, stepSize: 0.05, movementThreshold: 0.03, rateLimitSeconds: 0.10)
        )

        let makeEvt = { (t: TimeInterval, dy: Double) in
            GestureEvent(
                gestureType: .pressAndSwipeUp, fingerCount: 1,
                startingZoneID: ZoneEngine.rightEdgeID, startingZoneName: "Right Edge",
                currentZoneID: ZoneEngine.rightEdgeID,
                startPoint: NormalizedPoint(x: 0.92, y: 0.5),
                currentPoint: NormalizedPoint(x: 0.92, y: 0.4),
                delta: NormalizedVector(dx: 0, dy: dy),
                cumulativeDistance: 0.1, velocity: 0.5, duration: 0.2,
                isPhysicalClick: true, pressure: 0.8, state: .tracking,
                isContinuousUpdate: true, timestamp: t
            )
        }

        // Tiny move below 0.03 threshold -> accumulated, not emitted
        #expect(executor.evaluateStep(mapping: mapping, event: makeEvt(1.0, -0.01)).executed == false)
        // Crosses threshold -> emits
        #expect(executor.evaluateStep(mapping: mapping, event: makeEvt(1.05, -0.025)).executed == true)
        // Immediately within 0.10s rate limit -> skipped
        #expect(executor.evaluateStep(mapping: mapping, event: makeEvt(1.08, -0.05)).executed == false)
        // After rate limit -> executes
        #expect(executor.evaluateStep(mapping: mapping, event: makeEvt(1.20, -0.05)).executed == true)
    }

    @Test("Zone CRUD, Undo/Redo, and Conflict detection & resolution work deterministically")
    @MainActor
    func crudUndoRedoAndConflicts() {
        let (coordinator, dir) = makeIsolatedCoordinator()
        defer { try? FileManager.default.removeItem(at: dir) }

        let initialZoneCount = coordinator.configuration.zones.count
        let customA = TrackpadZone(name: "Custom A", x: 0.2, y: 0.2, width: 0.3, height: 0.3, priority: 25)
        let customB = TrackpadZone(name: "Custom B", x: 0.2, y: 0.2, width: 0.3, height: 0.3, priority: 25)
        #expect(coordinator.mutateConfiguration {
            $0.zones.append(customA)
            $0.zones.append(customB)
        })
        #expect(coordinator.configuration.zones.count == initialZoneCount + 2)
        #expect(coordinator.canUndo == true)

        // Equal priority + overlapping area conflict detected
        let overlapConflict = coordinator.detectedConflicts.first { $0.category == .conflictingPriority }
        #expect(overlapConflict != nil)
        if let overlapConflict {
            coordinator.resolveConflict(overlapConflict)
        }
        #expect(coordinator.detectedConflicts.contains(where: { $0.category == .conflictingPriority }) == false)

        // Undo restores state cleanly
        coordinator.undo()
        coordinator.undo()
        #expect(coordinator.configuration.zones.count == initialZoneCount)
        #expect(coordinator.canRedo == true)
        coordinator.redo()
        #expect(coordinator.configuration.zones.count == initialZoneCount + 2)
    }

    @Test("Engine start/stop, MenuBarController adaptive policy, and Phase 2 UI screenshots")
    @MainActor
    func phase2UIScreenshotsAndLifecycle() throws {
        let (coordinator, dir) = makeIsolatedCoordinator()
        defer { try? FileManager.default.removeItem(at: dir) }

        let menuBar = MenuBarController()
        menuBar.attach(coordinator: coordinator) { _ in }
        menuBar.updateActivationPolicy()

        coordinator.toggleSimulationMode(true)
        if let topLeft = coordinator.configuration.zones.first(where: { $0.id == ZoneEngine.topLeftID }) {
            coordinator.simulatePhysicalClick(in: topLeft)
        }

        // Capture screenshots of key Phase 2 views to inspect layout, contrast, and click highlighting
        let outDir = URL(fileURLWithPath: "/Users/aryashah/.gemini/antigravity/brain/9bd2d31e-1616-4f02-86d7-de898c2326f5/scratch")
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        let views: [(String, AnyView, CGSize)] = [
            ("phase2_overview", AnyView(OverviewView(coordinator: coordinator, onNavigate: { _ in })), CGSize(width: 920, height: 660)),
            ("phase2_editor", AnyView(TrackpadEditorView(coordinator: coordinator)), CGSize(width: 960, height: 660)),
            ("phase2_gestures", AnyView(GestureManagerView(coordinator: coordinator)), CGSize(width: 920, height: 660)),
            ("phase2_actions", AnyView(ActionLibraryView(coordinator: coordinator)), CGSize(width: 920, height: 660)),
            ("phase2_profiles", AnyView(ProfilesView(coordinator: coordinator)), CGSize(width: 920, height: 660)),
            ("phase2_conflicts", AnyView(ConflictManagerView(coordinator: coordinator)), CGSize(width: 820, height: 620)),
            ("phase2_onboarding", AnyView(OnboardingView(coordinator: coordinator)), CGSize(width: 720, height: 560)),
            ("phase2_onboarding_verify", AnyView(OnboardingView(coordinator: coordinator, initialStep: 6)), CGSize(width: 720, height: 560))
        ]

        for (name, content, size) in views {
            let wrapped = content
                .frame(width: size.width, height: size.height)
                .background(Color(nsColor: .windowBackgroundColor))
                .environment(\.colorScheme, .dark)
            let hosting = NSHostingView(rootView: wrapped)
            hosting.appearance = NSAppearance(named: .darkAqua)
            hosting.frame = NSRect(origin: .zero, size: size)
            hosting.layoutSubtreeIfNeeded()
            let rep = try #require(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
            hosting.cacheDisplay(in: hosting.bounds, to: rep)
            let png = try #require(rep.representation(using: .png, properties: [:]))
            #expect(png.count > 4000)
            try png.write(to: outDir.appendingPathComponent("\(name).png"))
        }

        coordinator.stopEngine()
        #expect(coordinator.engineState == .stopped)
    }
}
