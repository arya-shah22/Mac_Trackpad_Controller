//
//  LiveDiagnosticView.swift
//  TrackControl
//

import SwiftUI

public struct LiveDiagnosticView: View {
    @Bindable var coordinator: EngineCoordinator

    public init(coordinator: EngineCoordinator) {
        self.coordinator = coordinator
    }

    public var body: some View {
        HStack(spacing: 0) {
            // Left column: Trackpad canvas + hardware verification check
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    headerBanner
                    statusGrid
                    trackpadCanvasSection
                    verificationSection
                }
                .padding(16)
            }
            .frame(minWidth: 520, maxWidth: .infinity)
            .background(Color(nsColor: .windowBackgroundColor))

            Divider()

            // Right column: Live telemetry, simulation controls, and event log
            VStack(alignment: .leading, spacing: 12) {
                telemetryInspector
                Divider()
                simulationControls
                Divider()
                eventLogSection
            }
            .padding(16)
            .frame(width: 340)
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .frame(minWidth: 880, minHeight: 640)
        .onAppear {
            coordinator.refreshEnvironmentStatus()
        }
    }

    private var headerBanner: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("TrackControl Live Monitor")
                    .font(.title2.weight(.semibold))
                Text("Profile: \(coordinator.activeProfileResolution.profile?.name ?? "None") • Lifecycle: \(coordinator.gestureLifecycleState.rawValue)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            HStack(spacing: 8) {
                Toggle("Dry Run", isOn: $coordinator.isDryRunMode)
                    .toggleStyle(.button)
                    .help("Recognize gestures and resolve mappings without executing system actions.")
                if coordinator.engineState == .running {
                    Button("Pause") { coordinator.pauseEngine() }
                    Button("Stop") { coordinator.stopEngine() }
                } else if coordinator.engineState == .paused || coordinator.engineState == .emergencyPaused {
                    Button("Resume") { coordinator.resumeEngine() }
                        .buttonStyle(.borderedProminent)
                    Button("Stop") { coordinator.stopEngine() }
                } else {
                    Button("Start Engine") { coordinator.startEngine() }
                        .buttonStyle(.borderedProminent)
                }
                Button("Emergency Stop") { coordinator.triggerEmergencyDisable() }
                    .tint(.red)
            }
        }
    }

    private var statusGrid: some View {
        HStack(alignment: .top, spacing: 10) {
            statusCard(
                title: "Engine",
                value: coordinator.engineState.rawValue,
                detail: coordinator.isSimulationMode ? "Simulation active" : "Hardware mode",
                ok: coordinator.engineState == .running
            )
            statusCard(
                title: "Hardware",
                value: coordinator.hardwareStatus.isBuiltInTrackpadDetected ? "Built-In Ready" : "Unavailable",
                detail: coordinator.isSimulationMode ? "Simulated trackpad" : coordinator.hardwareStatus.statusMessage,
                ok: coordinator.hardwareStatus.isBuiltInTrackpadDetected
            )
            statusCard(
                title: "Permissions",
                value: coordinator.permissionStatus.allCorePermissionsGranted ? "Granted" : "Action Needed",
                detail: "AX: \(coordinator.permissionStatus.accessibilityGranted ? "Yes" : "No") • Input: \(coordinator.permissionStatus.inputMonitoringGranted ? "Yes" : "No")",
                ok: coordinator.permissionStatus.allCorePermissionsGranted
            )
            statusCard(
                title: "Event Tap",
                value: coordinator.interceptionStatus.isTapInstalled ? "Active" : "Inactive",
                detail: "Suppressed: \(coordinator.interceptionStatus.suppressedEventCount)",
                ok: coordinator.interceptionStatus.isTapInstalled
            )
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func statusCard(title: String, value: String, detail: String, ok: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Circle()
                    .fill(ok ? Color.green : Color.orange)
                    .frame(width: 8, height: 8)
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            Text(value)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
            Text(detail)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.2)))
    }

    private var trackpadCanvasSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Live Trackpad Surface (Top-Left Origin 0.0–1.0)")
                    .font(.headline)
                Spacer()
                if let click = coordinator.lastPhysicalClick {
                    Label(
                        "Clicked: \(click.zoneName) (\(String(format: "%.2f, %.2f", click.location.x, click.location.y)))",
                        systemImage: "cursorarrow.click.2"
                    )
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.accentColor.opacity(0.15)))
                }
            }

            TrackpadCanvasView(
                zones: coordinator.configuration.zones,
                contacts: coordinator.activeContacts,
                currentZoneID: coordinator.currentZone?.id,
                lastPhysicalClick: coordinator.lastPhysicalClick,
                isPhysicallyClickedNow: coordinator.isPhysicallyClicked
            )
            .frame(maxWidth: 520, maxHeight: 310)
        }
    }

    private var verificationSection: some View {
        let check = coordinator.verificationChecklist
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Trackpad Touch & Click Verification Check")
                    .font(.headline)
                Spacer()
                Button("Reset Check") { coordinator.resetVerificationChecklist() }
                    .controlSize(.small)
            }

            HStack(spacing: 16) {
                verifyItem("Touch Detected", done: check.touchDetected)
                verifyItem("Coordinates Valid", done: check.touchCoordinatesValidated)
                verifyItem("Physical Click Detected", done: check.physicalClickDetected)
                verifyItem("Clicked Part Highlighted", done: check.clickedZoneVerified)
            }

            if !check.testedZoneNames.isEmpty {
                Text("Verified Zones: \(check.testedZoneNames.sorted().joined(separator: ", "))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if !coordinator.permissionStatus.allCorePermissionsGranted {
                HStack(spacing: 8) {
                    Button("Request Input Monitoring") {
                        _ = coordinator.permissionService.requestInputMonitoring()
                        coordinator.refreshEnvironmentStatus()
                    }
                    Button("Request Accessibility") {
                        _ = coordinator.permissionService.requestAccessibility()
                        coordinator.refreshEnvironmentStatus()
                    }
                    Button("Open System Settings") {
                        coordinator.permissionService.openSystemSettings(for: .inputMonitoring)
                    }
                }
                .controlSize(.small)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.2)))
    }

    private func verifyItem(_ label: String, done: Bool) -> some View {
        HStack(spacing: 4) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(done ? .green : .secondary)
            Text(label)
                .font(.caption)
        }
    }

    private var telemetryInspector: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Live Telemetry")
                .font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                GridRow {
                    Text("Active Fingers:").foregroundStyle(.secondary)
                    Text("\(coordinator.activeContacts.count)")
                }
                GridRow {
                    Text("Current Zone:").foregroundStyle(.secondary)
                    Text(coordinator.currentZone?.name ?? "None")
                }
                GridRow {
                    Text("Last Clicked Zone:").foregroundStyle(.secondary)
                    Text(coordinator.lastPhysicalClick?.zoneName ?? "None")
                }
                GridRow {
                    Text("Coordinates:").foregroundStyle(.secondary)
                    if let c = coordinator.activeContacts.first {
                        Text(String(format: "(%.3f, %.3f) ID:%d", c.position.x, c.position.y, c.fingerID))
                            .monospacedDigit()
                    } else {
                        Text("-")
                    }
                }
                GridRow {
                    Text("Click / Pressure:").foregroundStyle(.secondary)
                    Text("\(coordinator.isPhysicallyClicked ? "Pressed" : "Touch Only") • \(String(format: "%.2f", coordinator.currentPressure))")
                }
                GridRow {
                    Text("Dist / Vel / Dur:").foregroundStyle(.secondary)
                    Text(String(format: "%.3f / %.2f / %.2fs", coordinator.currentDistance, coordinator.currentVelocity, coordinator.currentDuration))
                        .monospacedDigit()
                }
                GridRow {
                    Text("Last Gesture:").foregroundStyle(.secondary)
                    Text(coordinator.lastRecognizedGesture?.gestureType.displayName ?? "-")
                }
                GridRow {
                    Text("Resolved Mapping:").foregroundStyle(.secondary)
                    Text(coordinator.lastResolvedMappingName ?? "-")
                        .lineLimit(1)
                }
                GridRow {
                    Text("Action Result:").foregroundStyle(.secondary)
                    Text(coordinator.lastActionResult?.message ?? "-")
                        .lineLimit(1)
                }
            }
            .font(.caption)
        }
    }

    private var simulationControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Simulation Test Mode (Non-Hardware)", isOn: Binding(
                get: { coordinator.isSimulationMode },
                set: { coordinator.toggleSimulationMode($0) }
            ))
            .font(.subheadline.weight(.medium))

            if coordinator.isSimulationMode {
                Text("Explicitly labeled test sequences:")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    Button("Double Tap Top-Left") {
                        if let z = coordinator.configuration.zones.first(where: { $0.id == ZoneEngine.topLeftID }) {
                            coordinator.simulateTouchSequence(in: z, doubleTap: true)
                        }
                    }
                    Button("Click Bottom-Right") {
                        if let z = coordinator.configuration.zones.first(where: { $0.id == ZoneEngine.bottomRightID }) {
                            coordinator.simulatePhysicalClick(in: z)
                        }
                    }
                }
                .controlSize(.small)
                HStack(spacing: 6) {
                    Button("Press+Swipe Up (Right Edge)") {
                        if let z = coordinator.configuration.zones.first(where: { $0.id == ZoneEngine.rightEdgeID }) {
                            coordinator.simulatePressAndSwipe(in: z, dy: -0.22)
                        }
                    }
                    Button("Click Center") {
                        if let z = coordinator.configuration.zones.first(where: { $0.id == ZoneEngine.centerID }) {
                            coordinator.simulatePhysicalClick(in: z)
                        }
                    }
                }
                .controlSize(.small)
            }
        }
    }

    private var eventLogSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Recent Events")
                    .font(.headline)
                Spacer()
                Button("Clear") { coordinator.clearDiagnosticLog() }
                    .controlSize(.small)
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    if coordinator.recentEvents.isEmpty {
                        Text("No events captured yet.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.top, 8)
                    } else {
                        ForEach(coordinator.recentEvents) { entry in
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(alignment: .top) {
                                    Text(entry.isSimulated ? "[SIM] \(entry.summary)" : entry.summary)
                                        .font(.caption.weight(.semibold))
                                        .lineLimit(2)
                                    Spacer()
                                    Text(entry.zoneName)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Text(entry.details)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .controlBackgroundColor)))
                        }
                    }
                }
            }
        }
    }
}
