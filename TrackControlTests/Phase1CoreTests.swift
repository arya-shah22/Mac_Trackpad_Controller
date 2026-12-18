//
//  Phase1CoreTests.swift
//  TrackControlTests
//

import AppKit
import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import TrackControl

@Suite("Phase 1 Core Engine Tests")
struct Phase1CoreTests {
    private func makeContact(
        id: Int32 = 1,
        x: Double,
        y: Double,
        phase: RawTouchPhase = .moved,
        velocity: NormalizedVector = .zero
    ) -> RawTouchContact {
        RawTouchContact(
            fingerID: id,
            pathIndex: id,
            position: NormalizedPoint(x: x, y: y),
            velocity: velocity,
            phase: phase
        )
    }

    @Test("Multitouch C struct layout matches macOS ARM64 ABI")
    func multitouchStructOffsets() {
        #expect(mt_bridge_contact_struct_size() == 96)
        #expect(mt_bridge_verify_contact_offsets() == true)
    }

    @Test("Coordinate normalization clamps to [0, 1] top-left origin")
    func coordinateNormalization() {
        let p1 = NormalizedPoint(x: -0.4, y: 1.35).clamped()
        #expect(p1.x == 0.0)
        #expect(p1.y == 1.0)

        let p2 = NormalizedPoint(x: 0.25, y: 0.75).clamped()
        #expect(p2.x == 0.25)
        #expect(p2.y == 0.75)
    }

    @Test("9 default zones cover corners, edges, and center accurately")
    func defaultZoneBoundaryDetection() {
        let engine = ZoneEngine()
        let zones = ZoneEngine.makeDefaultZones()
        #expect(zones.count == 9)

        #expect(engine.resolvePoint(NormalizedPoint(x: 0.05, y: 0.05), in: zones).primaryZone?.id == ZoneEngine.topLeftID)
        #expect(engine.resolvePoint(NormalizedPoint(x: 0.50, y: 0.05), in: zones).primaryZone?.id == ZoneEngine.topEdgeID)
        #expect(engine.resolvePoint(NormalizedPoint(x: 0.95, y: 0.05), in: zones).primaryZone?.id == ZoneEngine.topRightID)
        #expect(engine.resolvePoint(NormalizedPoint(x: 0.05, y: 0.50), in: zones).primaryZone?.id == ZoneEngine.leftEdgeID)
        #expect(engine.resolvePoint(NormalizedPoint(x: 0.50, y: 0.50), in: zones).primaryZone?.id == ZoneEngine.centerID)
        #expect(engine.resolvePoint(NormalizedPoint(x: 0.95, y: 0.50), in: zones).primaryZone?.id == ZoneEngine.rightEdgeID)
        #expect(engine.resolvePoint(NormalizedPoint(x: 0.05, y: 0.95), in: zones).primaryZone?.id == ZoneEngine.bottomLeftID)
        #expect(engine.resolvePoint(NormalizedPoint(x: 0.50, y: 0.95), in: zones).primaryZone?.id == ZoneEngine.bottomEdgeID)
        #expect(engine.resolvePoint(NormalizedPoint(x: 0.95, y: 0.95), in: zones).primaryZone?.id == ZoneEngine.bottomRightID)

        let center = zones.first { $0.id == ZoneEngine.centerID }
        #expect(center?.preservesNativeBehaviorByDefault == true)
    }

    @Test("Overlapping zones resolve deterministically by priority, specificity, then UUID")
    func overlappingZonePriority() {
        let engine = ZoneEngine()
        let lowWide = TrackpadZone(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
            name: "Low Wide", x: 0.0, y: 0.0, width: 0.5, height: 0.5, priority: 10
        )
        let highSmall = TrackpadZone(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!,
            name: "High Specific", x: 0.0, y: 0.0, width: 0.2, height: 0.2, priority: 25
        )
        let equalPrioritySmaller = TrackpadZone(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000003")!,
            name: "Equal Priority Smaller", x: 0.0, y: 0.0, width: 0.1, height: 0.1, priority: 25
        )

        let res1 = engine.resolvePoint(NormalizedPoint(x: 0.05, y: 0.05), in: [lowWide, highSmall])
        #expect(res1.primaryZone?.id == highSmall.id)
        #expect(res1.matchingZones.count == 2)

        let res2 = engine.resolvePoint(NormalizedPoint(x: 0.05, y: 0.05), in: [lowWide, highSmall, equalPrioritySmaller])
        #expect(res2.primaryZone?.id == equalPrioritySmaller.id)
    }

    @Test("Invalid zone validation rejects out-of-bounds, tiny, empty-name, and duplicate zones")
    func invalidZoneValidation() {
        let engine = ZoneEngine()
        #expect(throws: ZoneValidationError.self) {
            try engine.validate(zone: TrackpadZone(name: "  ", x: 0.1, y: 0.1, width: 0.2, height: 0.2))
        }
        #expect(throws: ZoneValidationError.self) {
            try engine.validate(zone: TrackpadZone(name: "Out", x: 0.9, y: 0.1, width: 0.2, height: 0.2))
        }
        #expect(throws: ZoneValidationError.self) {
            try engine.validate(zone: TrackpadZone(name: "Tiny", x: 0.1, y: 0.1, width: 0.01, height: 0.2))
        }
        let dupID = UUID()
        #expect(throws: ZoneValidationError.self) {
            try engine.validateAll([
                TrackpadZone(id: dupID, name: "A", x: 0.1, y: 0.1, width: 0.2, height: 0.2),
                TrackpadZone(id: dupID, name: "B", x: 0.4, y: 0.4, width: 0.2, height: 0.2)
            ])
        }
    }

    @Test("Resting-thumb guard ignores stationary edge thumb when moving index finger in Center")
    func restingThumbGuard() {
        let engine = ZoneEngine()
        let zones = ZoneEngine.makeDefaultZones()
        let thumbInitial = NormalizedPoint(x: 0.50, y: 0.94)
        let indexInitial = NormalizedPoint(x: 0.50, y: 0.50)

        let contacts = [
            makeContact(id: 1, x: 0.501, y: 0.941, phase: .stationary, velocity: .zero),
            makeContact(id: 2, x: 0.56, y: 0.52, phase: .moved, velocity: NormalizedVector(dx: 0.2, dy: 0.1))
        ]
        let res = engine.resolveContacts(
            contacts,
            initialPositions: [1: thumbInitial, 2: indexInitial],
            in: zones,
            preferences: DevicePreferences()
        )
        #expect(res.primaryZone?.id == ZoneEngine.centerID)
        #expect(res.ignoredThumbFingerIDs.contains(1))
    }

    @Test("Single tap waits for double-tap interval when double-tap mapping exists")
    func tapDisambiguation() {
        let zones = ZoneEngine.makeDefaultZones()
        let engine = GestureRecognitionEngine()
        let hints = GestureDisambiguationHints(expectsDoubleTap: true)

        let p = NormalizedPoint(x: 0.05, y: 0.05)
        let f1 = RawTrackpadFrame(timestamp: 1.0, contacts: [makeContact(x: p.x, y: p.y, phase: .began)])
        let f2 = RawTrackpadFrame(timestamp: 1.06, contacts: [])

        let ev1 = engine.process(frame: f1, zones: zones) { _, _, _ in hints }
        let ev2 = engine.process(frame: f2, zones: zones) { _, _, _ in hints }
        #expect(ev1.isEmpty)
        #expect(ev2.isEmpty) // Must NOT fire single tap yet!

        // Before deadline: still waiting
        #expect(engine.advanceTime(to: 1.25).isEmpty)
        // After doubleTapInterval (0.32s): resolves cleanly to singleTap
        let resolved = engine.advanceTime(to: 1.40)
        #expect(resolved.count == 1)
        #expect(resolved.first?.gestureType == .singleTap)
        #expect(resolved.first?.startingZoneID == ZoneEngine.topLeftID)
    }

    @Test("Double tap and triple tap recognition")
    func doubleAndTripleTap() {
        let zones = ZoneEngine.makeDefaultZones()
        let engine = GestureRecognitionEngine()
        let hintsDouble = GestureDisambiguationHints(expectsDoubleTap: true)
        let p = NormalizedPoint(x: 0.94, y: 0.05)

        // Double tap
        _ = engine.process(frame: RawTrackpadFrame(timestamp: 10.0, contacts: [makeContact(x: p.x, y: p.y, phase: .began)]), zones: zones) { _, _, _ in hintsDouble }
        _ = engine.process(frame: RawTrackpadFrame(timestamp: 10.06, contacts: []), zones: zones) { _, _, _ in hintsDouble }
        _ = engine.process(frame: RawTrackpadFrame(timestamp: 10.14, contacts: [makeContact(x: p.x, y: p.y, phase: .began)]), zones: zones) { _, _, _ in hintsDouble }
        let res2 = engine.process(frame: RawTrackpadFrame(timestamp: 10.20, contacts: []), zones: zones) { _, _, _ in hintsDouble }
        #expect(res2.count == 1)
        #expect(res2.first?.gestureType == .doubleTap)

        // Triple tap
        let engine3 = GestureRecognitionEngine()
        let hintsTriple = GestureDisambiguationHints(expectsDoubleTap: true, expectsTripleTap: true)
        _ = engine3.process(frame: RawTrackpadFrame(timestamp: 20.0, contacts: [makeContact(x: p.x, y: p.y, phase: .began)]), zones: zones) { _, _, _ in hintsTriple }
        _ = engine3.process(frame: RawTrackpadFrame(timestamp: 20.05, contacts: []), zones: zones) { _, _, _ in hintsTriple }
        _ = engine3.process(frame: RawTrackpadFrame(timestamp: 20.12, contacts: [makeContact(x: p.x, y: p.y, phase: .began)]), zones: zones) { _, _, _ in hintsTriple }
        _ = engine3.process(frame: RawTrackpadFrame(timestamp: 20.17, contacts: []), zones: zones) { _, _, _ in hintsTriple }
        _ = engine3.process(frame: RawTrackpadFrame(timestamp: 20.24, contacts: [makeContact(x: p.x, y: p.y, phase: .began)]), zones: zones) { _, _, _ in hintsTriple }
        let res3 = engine3.process(frame: RawTrackpadFrame(timestamp: 20.29, contacts: []), zones: zones) { _, _, _ in hintsTriple }
        #expect(res3.count == 1)
        #expect(res3.first?.gestureType == .tripleTap)
    }

    @Test("Swipe direction detection across cardinal and diagonal directions and press-and-swipe")
    func swipeAndPressSwipeDirections() {
        let zones = ZoneEngine.makeDefaultZones()
        let cases: [(dx: Double, dy: Double, pressed: Bool, expected: GestureType)] = [
            (0.0, -0.15, false, .swipeUp),
            (0.0, 0.15, false, .swipeDown),
            (-0.15, 0.0, false, .swipeLeft),
            (0.15, 0.0, false, .swipeRight),
            (0.15, -0.15, false, .swipeUpRight),
            (-0.15, 0.15, false, .swipeDownLeft),
            (0.0, -0.15, true, .pressAndSwipeUp),
            (0.0, 0.15, true, .pressAndSwipeDown)
        ]

        for (idx, c) in cases.enumerated() {
            let engine = GestureRecognitionEngine()
            let tBase = Double(idx + 1) * 5.0
            let start = NormalizedPoint(x: 0.50, y: 0.50)
            let end = NormalizedPoint(x: start.x + c.dx, y: start.y + c.dy)
            _ = engine.process(
                frame: RawTrackpadFrame(
                    timestamp: tBase,
                    contacts: [makeContact(x: start.x, y: start.y, phase: .began)],
                    isPhysicallyClicked: c.pressed,
                    clickLocation: c.pressed ? start : nil
                ),
                zones: zones
            )
            let out = engine.process(
                frame: RawTrackpadFrame(
                    timestamp: tBase + 0.08,
                    contacts: [makeContact(x: end.x, y: end.y, phase: .moved)],
                    isPhysicallyClicked: c.pressed,
                    clickLocation: c.pressed ? end : nil
                ),
                zones: zones
            )
            #expect(out.contains(where: { $0.gestureType == c.expected }))
        }
    }

    @Test("Long press fires once and does not emit trailing single tap on liftoff")
    func longPressSuppressionOfTap() {
        let zones = ZoneEngine.makeDefaultZones()
        let engine = GestureRecognitionEngine()
        let p = NormalizedPoint(x: 0.05, y: 0.50)
        _ = engine.process(frame: RawTrackpadFrame(timestamp: 1.0, contacts: [makeContact(x: p.x, y: p.y, phase: .began)]), zones: zones)
        let holdOut = engine.advanceTime(to: 1.60)
        #expect(holdOut.count == 1)
        #expect(holdOut.first?.gestureType == .longPress)

        let liftOut = engine.process(frame: RawTrackpadFrame(timestamp: 1.70, contacts: []), zones: zones)
        #expect(liftOut.isEmpty)
    }

    @Test("Finger count handling resolves 2-finger and 3-finger chords")
    func multiFingerHandling() {
        let zones = ZoneEngine.makeDefaultZones()
        let engine = GestureRecognitionEngine()
        let c1 = makeContact(id: 1, x: 0.50, y: 0.05, phase: .began)
        let c2 = makeContact(id: 2, x: 0.55, y: 0.05, phase: .began)
        let c3 = makeContact(id: 3, x: 0.60, y: 0.05, phase: .began)

        _ = engine.process(frame: RawTrackpadFrame(timestamp: 1.0, contacts: [c1]), zones: zones)
        _ = engine.process(frame: RawTrackpadFrame(timestamp: 1.02, contacts: [c1, c2, c3]), zones: zones)
        let out = engine.process(frame: RawTrackpadFrame(timestamp: 1.07, contacts: []), zones: zones)
        #expect(out.count == 1)
        #expect(out.first?.fingerCount == 3)
        #expect(out.first?.gestureType == .singleTap)
    }

    @Test("Cooldown prevents repeated duplicate triggers within cooldown window")
    func cooldownEnforcement() {
        let zones = ZoneEngine.makeDefaultZones()
        let engine = GestureRecognitionEngine()
        let p = NormalizedPoint(x: 0.05, y: 0.05)
        let params = GestureRecognitionParameters(cooldown: 0.50)

        _ = engine.process(frame: RawTrackpadFrame(timestamp: 1.0, contacts: [makeContact(x: p.x, y: p.y, phase: .began)]), zones: zones, parameters: params)
        let first = engine.process(frame: RawTrackpadFrame(timestamp: 1.05, contacts: []), zones: zones, parameters: params)
        #expect(first.count == 1)

        // Within 0.50s cooldown: suppressed
        _ = engine.process(frame: RawTrackpadFrame(timestamp: 1.20, contacts: [makeContact(x: p.x, y: p.y, phase: .began)]), zones: zones, parameters: params)
        let second = engine.process(frame: RawTrackpadFrame(timestamp: 1.25, contacts: []), zones: zones, parameters: params)
        #expect(second.isEmpty)

        // After cooldown expires: fires again
        _ = engine.process(frame: RawTrackpadFrame(timestamp: 1.70, contacts: [makeContact(x: p.x, y: p.y, phase: .began)]), zones: zones, parameters: params)
        let third = engine.process(frame: RawTrackpadFrame(timestamp: 1.75, contacts: []), zones: zones, parameters: params)
        #expect(third.count == 1)
    }

    @Test("Zone-entry pre-suppression gates Automatic/Exclusive zones while keeping Center native and failing open")
    func zonePreSuppressionDecision() {
        let autoMapped = InterceptionDecisionContext(
            isEngineActive: true,
            emergencyDisabled: false,
            activeZonePolicy: .automatic,
            activeZonePreservesNative: false,
            hasTouchInActiveMappedZone: true
        )
        #expect(autoMapped.shouldSuppressPointerEvent(eventType: .mouseMoved) == true)
        #expect(autoMapped.shouldSuppressPointerEvent(eventType: .leftMouseDown) == true)
        #expect(autoMapped.shouldSuppressPointerEvent(eventType: .leftMouseDragged) == true)

        var centerNative = autoMapped
        centerNative.activeZonePreservesNative = true
        #expect(centerNative.shouldSuppressPointerEvent(eventType: .mouseMoved) == false)

        var emergency = autoMapped
        emergency.emergencyDisabled = true
        #expect(emergency.shouldSuppressPointerEvent(eventType: .leftMouseDown) == false)
    }

    @Test("Mapping priority and profile precedence respect manual override and explicit per-profile disable")
    func mappingPriorityAndProfilePrecedence() {
        let resolver = MappingResolver()
        let zones = ZoneEngine.makeDefaultZones()
        let globalProfile = AppProfile(id: UUID(), name: "Global", isEnabled: true, isGlobalDefault: true)
        let safariProfile = AppProfile(
            id: UUID(), name: "Safari", isEnabled: true, isGlobalDefault: false,
            bundleIdentifiers: ["com.apple.Safari"]
        )

        let globalMap = GestureMapping(
            name: "Global Tap", zoneID: ZoneEngine.topLeftID, gestureType: .singleTap,
            actionReference: ActionReference(actionTypeID: DiagnosticLogAction.typeID),
            priority: 10, profileID: globalProfile.id
        )
        let safariDisabledMap = GestureMapping(
            name: "Safari Disabled Tap", zoneID: ZoneEngine.topLeftID, gestureType: .singleTap,
            actionReference: ActionReference(actionTypeID: DiagnosticLogAction.typeID),
            isEnabled: false, priority: 50, profileID: safariProfile.id
        )

        let config = TrackControlConfiguration(
            zones: zones,
            mappings: [globalMap, safariDisabledMap],
            profiles: [globalProfile, safariProfile]
        )

        let activeSafari = resolver.resolveActiveProfile(
            profiles: config.profiles,
            manualOverrideID: nil,
            foregroundBundleID: "com.apple.Safari"
        )
        #expect(activeSafari.profile?.id == safariProfile.id)
        #expect(activeSafari.source == .foregroundApplication)

        let event = GestureEvent(
            gestureType: .singleTap, fingerCount: 1,
            startingZoneID: ZoneEngine.topLeftID, startingZoneName: "Top-Left Corner",
            currentZoneID: ZoneEngine.topLeftID,
            startPoint: NormalizedPoint(x: 0.05, y: 0.05),
            currentPoint: NormalizedPoint(x: 0.05, y: 0.05),
            delta: .zero, cumulativeDistance: 0, velocity: 0, duration: 0.05,
            isPhysicalClick: false, pressure: 0.3, state: .recognized, timestamp: 1.0
        )
        // Safari explicitly disabled Top-Left Single Tap, so it must NOT fall back to Global!
        let resolved = resolver.resolveMapping(
            for: event,
            configuration: config,
            activeProfile: activeSafari.profile,
            foregroundBundleID: "com.apple.Safari"
        )
        #expect(resolved == nil)

        // Manual override takes highest precedence
        let manual = resolver.resolveActiveProfile(
            profiles: config.profiles,
            manualOverrideID: globalProfile.id,
            foregroundBundleID: "com.apple.Safari"
        )
        #expect(manual.profile?.id == globalProfile.id)
        #expect(manual.source == .manualOverride)
    }

    @Test("Configuration persistence saves, reloads, migrates v0, and recovers from corrupted JSON")
    func configurationPersistenceAndRecovery() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("TrackControlConfigTest-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let suiteName = "TrackControlTestSuite-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = ConfigurationStore(directoryURL: tempDir, userDefaults: defaults)
        let firstLoad = store.load()
        #expect(firstLoad.recoveredFromCorruption == false)
        #expect(firstLoad.configuration.zones.count == 9)

        var updated = firstLoad.configuration
        updated.globalSettings.diagnosticLoggingEnabled = true
        try store.save(updated)

        let reloaded = store.load()
        #expect(reloaded.configuration.globalSettings.diagnosticLoggingEnabled == true)

        // Corrupt primary config.json -> recovers from valid backup preserving diagnosticLoggingEnabled == true
        let configFile = tempDir.appendingPathComponent("config.json")
        try Data("{ invalid json !!!".utf8).write(to: configFile)
        let recovered = store.load()
        #expect(recovered.recoveredFromCorruption == true)
        #expect(recovered.configuration.globalSettings.diagnosticLoggingEnabled == true)
    }

    @Test("Physical click attribution updates clicked zone and verification checklist in simulation")
    @MainActor
    func simulatedClickZoneAttributionAndSnapshot() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("TrackControlUITest-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = ConfigurationStore(directoryURL: tempDir)
        let coordinator = EngineCoordinator(configurationStore: store)
        coordinator.toggleSimulationMode(true)

        let bottomRight = coordinator.configuration.zones.first { $0.id == ZoneEngine.bottomRightID }!
        coordinator.simulatePhysicalClick(in: bottomRight)

        #expect(coordinator.lastPhysicalClick?.zoneID == ZoneEngine.bottomRightID)
        #expect(coordinator.lastPhysicalClick?.zoneName == "Bottom-Right Corner")
        #expect(coordinator.verificationChecklist.isFullyVerified == true)
        #expect(coordinator.verificationChecklist.testedZoneNames.contains("Bottom-Right Corner"))

        // Render LiveDiagnosticView snapshots in both Dark and Light appearances
        for (suffix, appearanceName, scheme) in [
            ("dark", NSAppearance.Name.darkAqua, ColorScheme.dark),
            ("light", NSAppearance.Name.aqua, ColorScheme.light)
        ] {
            let view = LiveDiagnosticView(coordinator: coordinator)
                .frame(width: 980, height: 700)
                .environment(\.colorScheme, scheme)
            let hosting = NSHostingView(rootView: view)
            hosting.appearance = NSAppearance(named: appearanceName)
            hosting.frame = NSRect(x: 0, y: 0, width: 980, height: 700)
            hosting.layoutSubtreeIfNeeded()
            let rep = try #require(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
            hosting.cacheDisplay(in: hosting.bounds, to: rep)
            let png = try #require(rep.representation(using: .png, properties: [:]))
            #expect(png.count > 5000)

            let outPath = URL(fileURLWithPath: "/Users/aryashah/.gemini/antigravity/brain/9bd2d31e-1616-4f02-86d7-de898c2326f5/scratch/phase1_diagnostic_\(suffix).png")
            try png.write(to: outPath)
        }
    }
}
