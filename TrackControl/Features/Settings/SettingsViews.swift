//
//  SettingsViews.swift
//  TrackControl
//

import SwiftUI

public struct SettingsView: View {
    @Bindable var coordinator: EngineCoordinator
    @State private var launchError: String?
    @State private var confirmResetAlert = false

    public init(coordinator: EngineCoordinator) {
        self.coordinator = coordinator
    }

    public var body: some View {
        Form {
            Section("Engine & Presence") {
                Toggle("Enable Gesture Engine", isOn: Binding(
                    get: { coordinator.configuration.globalSettings.isEngineEnabled },
                    set: { coordinator.setGlobalEngineEnabled($0) }
                ))

                Picker("Appearance", selection: Binding(
                    get: { coordinator.configuration.globalSettings.appearance },
                    set: { val in coordinator.mutateConfiguration(recordUndo: false) { $0.globalSettings.appearance = val } }
                )) {
                    Text("System").tag(AppearancePreference.system)
                    Text("Light").tag(AppearancePreference.light)
                    Text("Dark").tag(AppearancePreference.dark)
                }

                Toggle("Launch at Login (SMAppService)", isOn: Binding(
                    get: { coordinator.configuration.globalSettings.launchAtLogin },
                    set: { val in
                        switch coordinator.launchAtLoginService.setEnabled(val) {
                        case .success(let actual):
                            coordinator.mutateConfiguration(recordUndo: false) { $0.globalSettings.launchAtLogin = actual }
                            launchError = nil
                        case .failure(let err):
                            launchError = err.localizedDescription
                        }
                    }
                ))
                if let launchError {
                    Text(launchError).font(.caption).foregroundStyle(.orange)
                }

                Toggle("Show Menu Bar Icon", isOn: Binding(
                    get: { coordinator.configuration.globalSettings.showMenuBarIcon },
                    set: { val in coordinator.mutateConfiguration(recordUndo: false) { $0.globalSettings.showMenuBarIcon = val } }
                ))

                Toggle("Always Show Dock Icon (Disable Adaptive Menu-Bar-Only Mode)", isOn: Binding(
                    get: { coordinator.configuration.globalSettings.alwaysShowDockIcon },
                    set: { val in coordinator.mutateConfiguration(recordUndo: false) { $0.globalSettings.alwaysShowDockIcon = val } }
                ))
            }

            Section("Recognition & Feedback Defaults") {
                HStack {
                    Text("Global Sensitivity")
                    Slider(value: Binding(
                        get: { coordinator.configuration.globalSettings.defaultParameters.sensitivity },
                        set: { val in coordinator.mutateConfiguration { $0.globalSettings.defaultParameters.sensitivity = val } }
                    ), in: 0.4...2.0)
                    Text(String(format: "%.2f", coordinator.configuration.globalSettings.defaultParameters.sensitivity))
                        .monospacedDigit()
                }

                Toggle("Resting-Thumb Guard (Keep Center Cursor Responsive)", isOn: Binding(
                    get: { coordinator.configuration.devicePreferences.restingThumbGuardEnabled },
                    set: { val in coordinator.mutateConfiguration { $0.devicePreferences.restingThumbGuardEnabled = val } }
                ))

                Toggle("Visual HUD Feedback", isOn: Binding(
                    get: { coordinator.configuration.globalSettings.feedbackPreferences.visualOverlayEnabled },
                    set: { val in coordinator.mutateConfiguration(recordUndo: false) { $0.globalSettings.feedbackPreferences.visualOverlayEnabled = val } }
                ))

                Toggle("Haptic Feedback (When Supported)", isOn: Binding(
                    get: { coordinator.configuration.globalSettings.feedbackPreferences.hapticEnabled },
                    set: { val in coordinator.mutateConfiguration(recordUndo: false) { $0.globalSettings.feedbackPreferences.hapticEnabled = val } }
                ))

                Toggle("Sound Confirmation", isOn: Binding(
                    get: { coordinator.configuration.globalSettings.feedbackPreferences.soundEnabled },
                    set: { val in coordinator.mutateConfiguration(recordUndo: false) { $0.globalSettings.feedbackPreferences.soundEnabled = val } }
                ))
            }

            Section("Emergency Disable & Permissions") {
                HStack {
                    Text("Emergency Disable Shortcut")
                    Spacer()
                    Text("\(coordinator.configuration.globalSettings.emergencyDisableModifiers.displayString)⎋")
                        .font(.body.monospaced())
                    Button("Trigger Now") {
                        coordinator.triggerEmergencyDisable()
                    }
                }

                ForEach(PermissionKind.allCases) { kind in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(kind.title).font(.subheadline.weight(.medium))
                            Text(kind.explanation).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Open Settings") {
                            coordinator.permissionService.openSystemSettings(for: kind)
                        }
                    }
                }
            }

            Section("Diagnostics & Reset") {
                Toggle("Enable Diagnostic Logging", isOn: Binding(
                    get: { coordinator.configuration.globalSettings.diagnosticLoggingEnabled },
                    set: { val in coordinator.mutateConfiguration(recordUndo: false) { $0.globalSettings.diagnosticLoggingEnabled = val } }
                ))

                HStack {
                    Button("Open Setup Wizard") {
                        coordinator.showOnboarding = true
                    }
                    Button("Restore Last Valid Backup") {
                        coordinator.restoreLastKnownValidBackup()
                    }
                    Button(coordinator.isSafeMode ? "Exit Safe Mode" : "Enter Safe Mode") {
                        if coordinator.isSafeMode {
                            coordinator.exitSafeModeAndStart()
                        } else {
                            coordinator.enterSafeMode()
                        }
                    }
                    Spacer()
                    Button("Reset All Settings & Mappings", role: .destructive) {
                        confirmResetAlert = true
                    }
                }
            }
        }
        .formStyle(.grouped)
        .padding()
        .alert("Reset Configuration?", isPresented: $confirmResetAlert) {
            Button("Cancel", role: .cancel) {}
            Button("Restore Factory Defaults", role: .destructive) {
                coordinator.restoreFactoryConfiguration()
            }
        } message: {
            Text("All custom zones, gesture mappings, and profiles will be replaced with the default editable preset.")
        }
    }
}

public struct AboutView: View {
    @Bindable var coordinator: EngineCoordinator

    public init(coordinator: EngineCoordinator) {
        self.coordinator = coordinator
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    Image(systemName: "rectangle.and.hand.point.up.left.filled")
                        .font(.system(size: 40))
                        .foregroundStyle(Color.accentColor)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("TrackControl")
                            .font(.title.weight(.semibold))
                        Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0") (Build \(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"))")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }

                GroupBox("Platform & Hardware Compatibility") {
                    VStack(alignment: .leading, spacing: 6) {
                        LabeledContent("Supported Architecture", value: "Apple Silicon (arm64)")
                        LabeledContent("Minimum OS", value: "macOS 26.0+")
                        LabeledContent("Supported Input Device", value: "Built-in MacBook Trackpad (V1)")
                        LabeledContent("Hardware Detection", value: coordinator.hardwareStatus.statusMessage)
                        LabeledContent("Distribution Mode", value: "Direct Distribution (Hardened Runtime, Non-Sandboxed)")
                    }
                    .padding(6)
                }

                GroupBox("Privacy & Offline Guarantees") {
                    Text("TrackControl runs 100% locally and offline. No network connections, user accounts, cloud storage, telemetry, or typed-keystroke collection exist. All configuration is stored atomically in your user Application Support directory.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(6)
                }

                GroupBox("Private API Transparency") {
                    Text("Raw built-in trackpad contact access uses an isolated dynamic wrapper around Apple's private MultitouchSupport.framework. Display brightness and keyboard backlight use isolated dynamic adapters (DisplayServices / CoreBrightness) with automatic public HID key-event fallback.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(6)
                }
            }
            .padding(24)
            .frame(maxWidth: 680, alignment: .leading)
        }
    }
}
