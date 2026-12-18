//
//  OnboardingView.swift
//  TrackControl
//

import SwiftUI

public struct OnboardingView: View {
    @Bindable var coordinator: EngineCoordinator
    @State private var currentStep = 0
    @State private var chosenPresetMode: PresetChoice = .defaultNineZone
    @State private var safeTestResult: String?

    public enum PresetChoice: String, CaseIterable {
        case defaultNineZone = "Default 9-Zone Editable Preset"
        case scratch = "Start From Scratch (Empty Mappings)"
    }

    public init(coordinator: EngineCoordinator, initialStep: Int = 0) {
        self.coordinator = coordinator
        self._currentStep = State(initialValue: initialStep)
    }

    private let stepTitles = [
        "Welcome",
        "How TrackControl Works",
        "Hardware Check",
        "Permissions",
        "Permission Impact",
        "Choose Starting Preset",
        "Trackpad Touch & Click Verification",
        "Safe Gesture Test",
        "Ready to Enable"
    ]

    public var body: some View {
        VStack(spacing: 0) {
            // Top step indicator
            HStack {
                Text("Step \(currentStep + 1) of \(stepTitles.count): \(stepTitles[currentStep])")
                    .font(.headline)
                Spacer()
                ProgressView(value: Double(currentStep + 1), total: Double(stepTitles.count))
                    .frame(width: 160)
            }
            .padding(16)
            .background(Color(nsColor: .controlBackgroundColor))

            Divider()

            // Step content
            ScrollView {
                stepContent
                    .padding(24)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Divider()

            // Footer controls
            HStack {
                if currentStep > 0 {
                    Button("Back") { currentStep -= 1 }
                }
                Spacer()
                Button("Skip Setup") {
                    coordinator.completeOnboarding(startEngineNow: false)
                }
                .foregroundStyle(.secondary)

                if currentStep < stepTitles.count - 1 {
                    Button("Continue") {
                        advanceStep()
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    Button("Enable Gesture Engine & Finish") {
                        coordinator.completeOnboarding(startEngineNow: true)
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(16)
        }
        .frame(width: 720, height: 560)
        .onAppear {
            coordinator.refreshEnvironmentStatus()
        }
    }

    @ViewBuilder
    private var stepContent: some View {
        switch currentStep {
        case 0:
            VStack(alignment: .leading, spacing: 12) {
                Text("Welcome to TrackControl")
                    .font(.title.weight(.semibold))
                Text("Turn corners and edges of your MacBook's built-in trackpad into reliable shortcuts, continuous volume/brightness sliders, and app-specific controls—completely offline.")
                    .foregroundStyle(.secondary)
            }

        case 1:
            VStack(alignment: .leading, spacing: 12) {
                Text("Zones, Gestures & Native Center")
                    .font(.title2.weight(.semibold))
                Text("• Your trackpad is divided into customizable rectangular zones (4 corners, 4 edges, and Center).\n• By default, the Center zone preserves normal cursor movement, scrolling, and clicks.\n• Disruptive defaults like Sleep MacBook and Lock Screen ship disabled until you explicitly opt in.")
                    .foregroundStyle(.secondary)
            }

        case 2:
            VStack(alignment: .leading, spacing: 12) {
                Text("Built-In Trackpad Compatibility Check")
                    .font(.title2.weight(.semibold))
                HStack {
                    Image(systemName: coordinator.hardwareStatus.isBuiltInTrackpadDetected ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(coordinator.hardwareStatus.isBuiltInTrackpadDetected ? .green : .orange)
                    Text(coordinator.hardwareStatus.statusMessage)
                }
                LabeledContent("Architecture", value: "Apple Silicon (arm64)")
                LabeledContent("MultitouchSupport Framework", value: coordinator.hardwareStatus.isFrameworkAvailable ? "Loaded" : "Unavailable")
                Button("Re-Check Hardware") { coordinator.refreshEnvironmentStatus() }
            }

        case 3:
            VStack(alignment: .leading, spacing: 12) {
                Text("Required macOS Permissions")
                    .font(.title2.weight(.semibold))
                ForEach(PermissionKind.allCases) { kind in
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(kind.title).font(.headline)
                            Text(kind.explanation).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Grant / Settings") {
                            switch kind {
                            case .accessibility: _ = coordinator.permissionService.requestAccessibility()
                            case .inputMonitoring: _ = coordinator.permissionService.requestInputMonitoring()
                            case .screenRecording: _ = coordinator.permissionService.requestScreenRecording()
                            case .automation: coordinator.permissionService.openSystemSettings(for: .automation)
                            }
                            coordinator.refreshEnvironmentStatus()
                        }
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
                }
            }

        case 4:
            VStack(alignment: .leading, spacing: 12) {
                Text("Permission Status & Feature Availability")
                    .font(.title2.weight(.semibold))
                Text("You can continue even if optional permissions are denied—only dependent features are restricted:")
                    .foregroundStyle(.secondary)
                LabeledContent("Accessibility (Event Interception & Windows)", value: coordinator.permissionStatus.accessibilityGranted ? "Granted" : "Denied — Window/Suppression limited")
                LabeledContent("Input Monitoring (Raw Trackpad Coordinates)", value: coordinator.permissionStatus.inputMonitoringGranted ? "Granted" : "Denied — Hardware touches unavailable")
                LabeledContent("Screen Recording (Screenshots)", value: coordinator.permissionStatus.screenRecordingGranted ? "Granted" : "Prompted on first screenshot")
            }

        case 5:
            VStack(alignment: .leading, spacing: 12) {
                Text("Choose Your Starting Preset")
                    .font(.title2.weight(.semibold))
                Picker("Preset", selection: $chosenPresetMode) {
                    ForEach(PresetChoice.allCases, id: \.self) { choice in
                        Text(choice.rawValue).tag(choice)
                    }
                }
                .pickerStyle(.radioGroup)
                Text("All presets are ordinary editable JSON configuration—nothing is hardcoded.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

        case 6:
            // Step 7: Interactive Trackpad Touch & Click Verification UI
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Verify Exact Trackpad Touch & Click")
                            .font(.title2.weight(.semibold))
                        Text("Touch and physically click corners, edges, and Center on your trackpad. The highlighted part shows exactly where macOS & TrackControl detected your touch and click.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let click = coordinator.lastPhysicalClick {
                        Text("Clicked: \(click.zoneName)")
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color.accentColor.opacity(0.18)))
                    }
                }

                TrackpadCanvasView(
                    zones: coordinator.configuration.zones,
                    contacts: coordinator.activeContacts,
                    currentZoneID: coordinator.currentZone?.id,
                    lastPhysicalClick: coordinator.lastPhysicalClick,
                    isPhysicallyClickedNow: coordinator.isPhysicallyClicked
                )
                .frame(maxHeight: 240)

                let check = coordinator.verificationChecklist
                HStack(spacing: 14) {
                    verifyBadge("Touch Detected", ok: check.touchDetected)
                    verifyBadge("Coordinates Valid", ok: check.touchCoordinatesValidated)
                    verifyBadge("Physical Click", ok: check.physicalClickDetected)
                    verifyBadge("Clicked Part Highlighted", ok: check.clickedZoneVerified)
                }

                if !coordinator.hardwareStatus.isBuiltInTrackpadDetected {
                    HStack {
                        Text("Hardware not accessible in current session. You can test the verification pipeline via Simulation Mode or grant Input Monitoring in System Settings.")
                            .font(.caption)
                            .foregroundStyle(.orange)
                        Spacer()
                        Button("Try Simulation Check") {
                            coordinator.toggleSimulationMode(true)
                            if let tl = coordinator.configuration.zones.first(where: { $0.id == ZoneEngine.topLeftID }) {
                                coordinator.simulatePhysicalClick(in: tl)
                            }
                        }
                        .controlSize(.small)
                    }
                }
            }
            .onAppear {
                if coordinator.engineState != .running && coordinator.hardwareStatus.isBuiltInTrackpadDetected {
                    coordinator.startEngine()
                }
            }

        case 7:
            VStack(alignment: .leading, spacing: 12) {
                Text("Test a Safe Custom Gesture")
                    .font(.title2.weight(.semibold))
                Text("Run a safe diagnostic test action to verify the recognition and action pipeline before enabling live controls.")
                    .foregroundStyle(.secondary)
                Button("Run Safe Diagnostic Gesture Action") {
                    Task {
                        let res = await coordinator.testAction(
                            actionTypeID: DiagnosticLogAction.typeID,
                            parameters: ["label": "Onboarding Verification"],
                            allowDisruptive: false
                        )
                        safeTestResult = res.message
                    }
                }
                .buttonStyle(.borderedProminent)
                if let safeTestResult {
                    Label(safeTestResult, systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
            }

        default:
            VStack(alignment: .leading, spacing: 12) {
                Text("Ready to Start")
                    .font(.title2.weight(.semibold))
                Text("TrackControl runs quietly in your menu bar when you close this window, and stops cleanly when you quit. Remember your Emergency Disable shortcut (\(coordinator.configuration.globalSettings.emergencyDisableModifiers.displayString)⎋) immediately restores normal trackpad behavior anytime.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func verifyBadge(_ text: String, ok: Bool) -> some View {
        HStack(spacing: 4) {
            Image(systemName: ok ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(ok ? .green : .secondary)
            Text(text).font(.caption)
        }
    }

    private func advanceStep() {
        if currentStep == 5 {
            if chosenPresetMode == .defaultNineZone {
                coordinator.restoreFactoryConfiguration()
            } else {
                coordinator.applyStartFromScratchConfiguration()
            }
        }
        if currentStep == 6 && coordinator.isSimulationMode {
            // Return to real hardware mode before finishing onboarding
            coordinator.toggleSimulationMode(false)
        }
        currentStep += 1
    }
}
