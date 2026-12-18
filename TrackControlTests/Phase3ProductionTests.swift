//
//  Phase3ProductionTests.swift
//  TrackControlTests
//

import AppKit
import Foundation
import SwiftUI
import Testing
@testable import TrackControl

@Suite("Phase 3 Production, Automation, Preset, Security & Performance Tests")
struct Phase3ProductionTests {
    @MainActor
    private func makeCoordinator(safeMode: Bool = false) -> (EngineCoordinator, URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("TrackControlP3-\(UUID().uuidString)", isDirectory: true)
        let suite = "TrackControlP3Suite-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let store = ConfigurationStore(directoryURL: dir, userDefaults: defaults)
        let coordinator = EngineCoordinator(configurationStore: store, safeMode: safeMode)
        coordinator.showOnboarding = false
        return (coordinator, dir)
    }

    @Test("AutomationRunner enforces step order, error policies, duplicate-run guard, and cancellation")
    func automationSequenceExecution() async {
        let runner = AutomationRunner()
        let registry = ActionRegistry()

        let step1 = AutomationStep(order: 0, stepType: .action, actionReference: ActionReference(actionTypeID: DiagnosticLogAction.typeID, parameters: ["label": "Step1"]))
        let step2Disabled = AutomationStep(order: 1, isEnabled: false, stepType: .action, actionReference: ActionReference(actionTypeID: DiagnosticLogAction.typeID))
        let step3Failing = AutomationStep(order: 2, stepType: .action, actionReference: ActionReference(actionTypeID: "nonexistent.action"))
        let step4AfterFail = AutomationStep(order: 3, stepType: .action, actionReference: ActionReference(actionTypeID: DiagnosticLogAction.typeID, parameters: ["label": "Step4"]))

        let stopOnFailSeq = AutomationSequence(
            name: "StopPolicy",
            steps: [step1, step2Disabled, step3Failing, step4AfterFail],
            errorPolicy: .stopOnFailure
        )
        let stopReport = await runner.execute(sequence: stopOnFailSeq, actionRegistry: registry, authorizedDefinitions: [], isDryRun: true)
        #expect(stopReport.succeeded == false)
        #expect(stopReport.stepResults.count == 3)
        #expect(stopReport.stepResults[1].skipped == true)

        let continueOnFailSeq = AutomationSequence(
            name: "ContinuePolicy",
            steps: [step1, step2Disabled, step3Failing, step4AfterFail],
            errorPolicy: .continueOnFailure
        )
        let contReport = await runner.execute(sequence: continueOnFailSeq, actionRegistry: registry, authorizedDefinitions: [], isDryRun: true)
        #expect(contReport.succeeded == false)
        #expect(contReport.stepResults.count == 4)
        #expect(contReport.stepResults[3].succeeded == true)

        // Duplicate concurrent execution check + cancellation
        let slowDelay = AutomationSequence(
            name: "SlowCancel",
            steps: [AutomationStep(order: 0, stepType: .delay, delayMilliseconds: 2000)],
            timeoutSeconds: 10
        )
        let firstTask = Task {
            await runner.execute(sequence: slowDelay, actionRegistry: registry, authorizedDefinitions: [], isDryRun: false)
        }
        try? await Task.sleep(for: .milliseconds(40))
        let dupReport = await runner.execute(sequence: slowDelay, actionRegistry: registry, authorizedDefinitions: [], isDryRun: false)
        #expect(dupReport.succeeded == false)
        #expect(dupReport.summary.contains("already running"))

        runner.cancel(sequenceID: slowDelay.id)
        let firstOut = await firstTask.value
        #expect(firstOut.cancelled == true)
    }

    @Test("PresetLibrary exposes all 7 valid presets and supports replace, merge, and custom preset persistence")
    @MainActor
    func presetLibraryOperations() throws {
        let (coordinator, dir) = makeCoordinator()
        defer { try? FileManager.default.removeItem(at: dir) }

        let builtIns = coordinator.presetLibrary.builtInPresets()
        #expect(builtIns.count == 7)
        let names = Set(builtIns.map(\.name))
        #expect(names == ["Default", "Developer", "Productivity", "Presentation", "Media", "Minimal", "Empty Configuration"])

        for preset in builtIns {
            try coordinator.configurationStore.validate(preset.configuration)
        }

        let minimal = builtIns.first { $0.name == "Minimal" }!
        coordinator.applyPreset(minimal, mode: .replace)
        #expect(coordinator.configuration.mappings.count == 4)

        let dev = builtIns.first { $0.name == "Developer" }!
        coordinator.applyPreset(dev, mode: .merge)
        #expect(coordinator.configuration.mappings.count == 13)

        coordinator.saveCurrentAsCustomPreset(name: "My Custom Setup", summary: "Test")
        #expect(coordinator.customPresets.count == 1)
        coordinator.renameCustomPreset(id: coordinator.customPresets[0].id, newName: "Renamed Setup")
        #expect(coordinator.customPresets[0].name == "Renamed Setup")

        coordinator.undo()
        #expect(coordinator.configuration.mappings.count == 4)
    }

    @Test("Configuration Import/Export quarantines imported scripts & disruptive actions and regenerates duplicate IDs")
    @MainActor
    func importExportSecurityQuarantine() throws {
        let (coordinator, dir) = makeCoordinator()
        defer { try? FileManager.default.removeItem(at: dir) }

        var exportedConfig = coordinator.configuration
        let scriptMapping = GestureMapping(
            name: "Imported Shell Script",
            zoneID: ZoneEngine.topLeftID,
            gestureType: .tripleTap,
            actionReference: ActionReference(actionTypeID: "developer.shell_script", parameters: ["script": "rm -rf /tmp/fake", "authorized": "true"]),
            isEnabled: true,
            profileID: ConfigurationStore.globalDefaultProfileID
        )
        let customDef = ActionDefinition(
            name: "Auth Script",
            actionTypeID: "developer.applescript",
            parameters: ["script": "beep"],
            isUserAuthorized: true
        )
        let scriptAuto = AutomationSequence(
            name: "Imported Script Auto",
            steps: [
                AutomationStep(order: 0, isEnabled: true, stepType: .action, actionReference: ActionReference(actionTypeID: "developer.shell_script", parameters: ["script": "echo pwn", "authorized": "true"]))
            ]
        )
        exportedConfig.mappings.append(scriptMapping)
        exportedConfig.actionDefinitions.append(customDef)
        exportedConfig.automations.append(scriptAuto)

        let pkg = coordinator.transferService.makeCompleteExport(from: exportedConfig)
        let jsonData = try coordinator.transferService.encodeExportPackage(pkg)

        let report = try coordinator.transferService.previewImport(
            data: jsonData,
            into: coordinator.configuration,
            mode: .merge,
            actionRegistry: coordinator.actionRegistry,
            hardwareStatus: coordinator.hardwareStatus,
            permissionStatus: coordinator.permissionStatus
        )

        #expect(report.duplicateIDsRegenerated > 0)
        #expect(report.quarantinedScriptOrDisruptiveCount >= 3)

        // All imported scripts, automation script steps, & custom action definitions MUST be disabled and unauthorized
        let importedScripts = report.sanitizedConfiguration.mappings.filter { $0.actionReference.actionTypeID == "developer.shell_script" }
        #expect(importedScripts.allSatisfy { !$0.isEnabled && $0.actionReference.parameters["authorized"] == "false" })
        #expect(report.sanitizedConfiguration.actionDefinitions.allSatisfy { !$0.isUserAuthorized })
        let importedAutoSteps = report.sanitizedConfiguration.automations.flatMap(\.steps)
        #expect(importedAutoSteps.allSatisfy { !$0.isEnabled && $0.actionReference?.parameters["authorized"] != "true" })

        // Reject malformed or unsupported JSON cleanly
        #expect(throws: ConfigurationTransferError.self) {
            _ = try coordinator.transferService.previewImport(
                data: Data("{\"bad\":1}".utf8),
                into: coordinator.configuration,
                mode: .merge,
                actionRegistry: coordinator.actionRegistry,
                hardwareStatus: coordinator.hardwareStatus,
                permissionStatus: coordinator.permissionStatus
            )
        }
    }

    @Test("Safe Mode, Emergency Disable, and Last Valid Backup recovery restore normal trackpad safely")
    @MainActor
    func emergencyAndSafeModeRecovery() throws {
        let (coordinator, dir) = makeCoordinator(safeMode: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        #expect(coordinator.isSafeMode == true)
        coordinator.startEngine()
        #expect(coordinator.engineState == .paused)

        coordinator.exitSafeModeAndStart()
        #expect(coordinator.isSafeMode == false)

        coordinator.toggleSimulationMode(true)
        #expect(coordinator.engineState == .running)

        coordinator.triggerEmergencyDisable()
        #expect(coordinator.engineState == .emergencyPaused)
        #expect(coordinator.interceptionStatus.isSuppressingCurrently == false)

        // Verify backup recovery restores last known valid config
        #expect(coordinator.mutateConfiguration { $0.globalSettings.diagnosticLoggingEnabled = true })
        coordinator.restoreLastKnownValidBackup()
        #expect(coordinator.configuration.globalSettings.diagnosticLoggingEnabled == true)
    }

    @Test("Processing latency meets <50ms target across 10,000 raw trackpad frames")
    func recognitionProcessingPerformance() {
        let zoneEngine = ZoneEngine()
        let zones = ZoneEngine.makeDefaultZones()
        let gestureEngine = GestureRecognitionEngine(zoneEngine: zoneEngine)
        let resolver = MappingResolver()
        let config = ConfigurationStore(directoryURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)).defaultConfiguration()
        let profile = config.profiles.first

        let start = CFAbsoluteTimeGetCurrent()
        var totalEvents = 0
        for i in 0..<10_000 {
            let t = Double(i) * 0.008
            let isDown = (i % 20) < 12
            let contacts: [RawTouchContact] = isDown
                ? [RawTouchContact(fingerID: 1, position: NormalizedPoint(x: 0.92, y: 0.50 - Double(i % 12) * 0.02), phase: .moved)]
                : []
            let frame = RawTrackpadFrame(frameNumber: Int32(i), timestamp: t, contacts: contacts, isPhysicallyClicked: isDown)
            let events = gestureEngine.process(frame: frame, zones: zones) { zone, fingers, mods in
                resolver.disambiguationHints(for: zone, fingerCount: fingers, modifiers: mods, configuration: config, activeProfile: profile, foregroundBundleID: nil)
            }
            for ev in events {
                _ = resolver.resolveMapping(for: ev, configuration: config, activeProfile: profile, foregroundBundleID: nil)
                totalEvents += 1
            }
        }
        let elapsedSeconds = CFAbsoluteTimeGetCurrent() - start
        let perFrameMs = (elapsedSeconds / 10_000.0) * 1000.0
        print("PERFORMANCE_BENCHMARK: 10000 frames in \(String(format: "%.4f", elapsedSeconds))s (\(String(format: "%.5f", perFrameMs)) ms/frame), events=\(totalEvents)")
        #expect(perFrameMs < 5.0)
    }

    @Test("Capture Phase 3 UI screenshots for Automations, Presets & Backup, and polished Trackpad Editor")
    @MainActor
    func phase3UIScreenshots() throws {
        let (coordinator, dir) = makeCoordinator()
        defer { try? FileManager.default.removeItem(at: dir) }

        coordinator.toggleSimulationMode(true)
        if let tl = coordinator.configuration.zones.first(where: { $0.id == ZoneEngine.topLeftID }) {
            coordinator.simulatePhysicalClick(in: tl)
        }
        let sampleSeq = AutomationSequence(
            name: "Morning Dev Workspace",
            steps: [
                AutomationStep(order: 0, stepType: .action, actionReference: ActionReference(actionTypeID: "app.launch", parameters: ["bundleID": "com.microsoft.VSCode"])),
                AutomationStep(order: 1, stepType: .delay, delayMilliseconds: 500),
                AutomationStep(order: 2, stepType: .action, actionReference: ActionReference(actionTypeID: "app.open_terminal"))
            ]
        )
        coordinator.mutateConfiguration { $0.automations.append(sampleSeq) }

        let outDir = URL(fileURLWithPath: "/Users/aryashah/.gemini/antigravity/brain/9bd2d31e-1616-4f02-86d7-de898c2326f5/scratch")
        let views: [(String, AnyView, CGSize)] = [
            ("phase3_automations", AnyView(AutomationBuilderView(coordinator: coordinator)), CGSize(width: 960, height: 660)),
            ("phase3_presets", AnyView(PresetsAndTransferView(coordinator: coordinator)), CGSize(width: 940, height: 660)),
            ("phase3_editor_fixed", AnyView(TrackpadEditorView(coordinator: coordinator)), CGSize(width: 960, height: 660))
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
    }
}
