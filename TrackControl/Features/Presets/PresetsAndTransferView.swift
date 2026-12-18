//
//  PresetsAndTransferView.swift
//  TrackControl
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

public struct PresetsAndTransferView: View {
    @Bindable var coordinator: EngineCoordinator
    @State private var selectedPresetID: UUID?
    @State private var applyMode: PresetApplyMode = .replace
    @State private var newPresetName = ""
    @State private var newPresetSummary = ""
    @State private var renameInput = ""
    @State private var importMode: PresetApplyMode = .merge
    @State private var importPreview: ImportPreviewReport?
    @State private var transferStatusMessage: String?

    public init(coordinator: EngineCoordinator) {
        self.coordinator = coordinator
    }

    private var presets: [PresetDefinition] {
        coordinator.allPresets()
    }

    private var selectedPreset: PresetDefinition? {
        presets.first { $0.id == selectedPresetID } ?? presets.first
    }

    public var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Presets & Backup")
                        .font(.title2.weight(.semibold))
                    Spacer()
                    Button("Export JSON") { exportConfiguration() }
                    Button("Import JSON") { importConfiguration() }
                        .buttonStyle(.borderedProminent)
                }

                if let transferStatusMessage {
                    Text(transferStatusMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .controlBackgroundColor)))
                }

                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(presets) { preset in
                            let isSel = (preset.id == selectedPreset?.id)
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(preset.name).font(.subheadline.weight(.medium))
                                        Text(preset.isBuiltIn ? "BUILT-IN" : "CUSTOM")
                                            .font(.system(size: 9, weight: .bold))
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .background(Capsule().fill(Color.secondary.opacity(0.2)))
                                    }
                                    Text("\(preset.configuration.zones.count) zones • \(preset.configuration.mappings.count) mappings")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                            .padding(10)
                            .background(RoundedRectangle(cornerRadius: 8).fill(isSel ? Color.accentColor.opacity(0.15) : Color(nsColor: .controlBackgroundColor)))
                            .contentShape(Rectangle())
                            .onTapGesture {
                                selectedPresetID = preset.id
                                renameInput = preset.name
                            }
                        }
                    }
                }

                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    Text("Save Current Configuration as Preset")
                        .font(.caption.weight(.semibold))
                    HStack {
                        TextField("Preset Name", text: $newPresetName)
                            .textFieldStyle(.roundedBorder)
                        Button("Save") {
                            coordinator.saveCurrentAsCustomPreset(name: newPresetName, summary: newPresetSummary)
                            newPresetName = ""
                            newPresetSummary = ""
                        }
                        .disabled(newPresetName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
            .padding(16)
            .frame(minWidth: 370, maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            presetInspector
                .frame(width: 360)
                .padding(16)
        }
        .sheet(item: Binding(
            get: { importPreview.map { ImportPreviewBox(report: $0) } },
            set: { if $0 == nil { importPreview = nil } }
        )) { box in
            importPreviewSheet(box.report)
        }
        .onAppear {
            if selectedPresetID == nil {
                selectedPresetID = presets.first?.id
            }
        }
    }

    @ViewBuilder
    private var presetInspector: some View {
        if let preset = selectedPreset {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(preset.name)
                        .font(.headline)
                    Text(preset.summary)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    Divider()
                    LabeledContent("Zones", value: "\(preset.configuration.zones.count)")
                    LabeledContent("Gesture Mappings", value: "\(preset.configuration.mappings.count)")
                    LabeledContent("Profiles", value: "\(preset.configuration.profiles.count)")

                    Picker("Apply Mode", selection: $applyMode) {
                        ForEach(PresetApplyMode.allCases, id: \.self) { m in
                            Text(m.rawValue).tag(m)
                        }
                    }
                    .pickerStyle(.radioGroup)

                    Text(applyMode == .replace
                         ? "Replace backs up your current settings first and can be reversed with Undo."
                         : "Merge adds new zones and mappings while keeping your existing configuration.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Button("Apply '\(preset.name)'") {
                        coordinator.applyPreset(preset, mode: applyMode)
                        transferStatusMessage = "Applied '\(preset.name)' (\(applyMode.rawValue))."
                    }
                    .buttonStyle(.borderedProminent)

                    Divider()
                    HStack {
                        Button("Duplicate as Custom") {
                            let copy = PresetDefinition(
                                name: "\(preset.name) Custom",
                                summary: preset.summary,
                                isBuiltIn: false,
                                configuration: preset.configuration
                            )
                            coordinator.saveCurrentAsCustomPreset(name: copy.name, summary: copy.summary)
                        }
                        if !preset.isBuiltIn {
                            Spacer()
                            Button("Delete", role: .destructive) {
                                coordinator.deleteCustomPreset(id: preset.id)
                                selectedPresetID = presets.first?.id
                            }
                        }
                    }

                    if !preset.isBuiltIn {
                        HStack {
                            TextField("Rename", text: $renameInput)
                                .textFieldStyle(.roundedBorder)
                            Button("Rename") {
                                coordinator.renameCustomPreset(id: preset.id, newName: renameInput)
                            }
                        }
                    }

                    Divider()
                    Text("Preview Mappings")
                        .font(.subheadline.weight(.medium))
                    ForEach(preset.configuration.mappings.prefix(10)) { m in
                        Text("• \(m.name) (\(m.gestureType.displayName)\(m.isEnabled ? "" : ", disabled"))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func importPreviewSheet(_ report: ImportPreviewReport) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Import Configuration Preview")
                .font(.title3.weight(.semibold))

            LabeledContent("Zones", value: "\(report.sanitizedConfiguration.zones.count)")
            LabeledContent("Mappings", value: "\(report.sanitizedConfiguration.mappings.count)")
            LabeledContent("Automations", value: "\(report.sanitizedConfiguration.automations.count)")
            LabeledContent("Duplicate IDs Regenerated", value: "\(report.duplicateIDsRegenerated)")
            LabeledContent("Quarantined Scripts / Disruptive", value: "\(report.quarantinedScriptOrDisruptiveCount)")

            if report.quarantinedScriptOrDisruptiveCount > 0 {
                Text("Security notice: Imported shell scripts, AppleScripts, Shortcuts, and disruptive system actions are kept disabled until you explicitly review and enable them.")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            ForEach(report.missingReferenceWarnings, id: \.self) { warn in
                Text("• \(warn)").font(.caption).foregroundStyle(.orange)
            }

            HStack {
                Spacer()
                Button("Cancel") { importPreview = nil }
                Button("Confirm Import") {
                    coordinator.applyImportPreview(report)
                    transferStatusMessage = "Configuration imported cleanly."
                    importPreview = nil
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 480)
    }

    private func exportConfiguration() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "TrackControl-Backup.json"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                let pkg = coordinator.transferService.makeCompleteExport(from: coordinator.configuration)
                let data = try coordinator.transferService.encodeExportPackage(pkg)
                try data.write(to: url, options: [.atomic])
                transferStatusMessage = "Exported configuration to \(url.lastPathComponent)."
            } catch {
                transferStatusMessage = "Export failed: \(error.localizedDescription)"
            }
        }
    }

    private func importConfiguration() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            do {
                let data = try Data(contentsOf: url)
                let preview = try coordinator.transferService.previewImport(
                    data: data,
                    into: coordinator.configuration,
                    mode: importMode,
                    actionRegistry: coordinator.actionRegistry,
                    hardwareStatus: coordinator.hardwareStatus,
                    permissionStatus: coordinator.permissionStatus
                )
                importPreview = preview
            } catch {
                transferStatusMessage = "Import rejected: \(error.localizedDescription)"
            }
        }
    }
}

private struct ImportPreviewBox: Identifiable {
    let id = UUID()
    let report: ImportPreviewReport
}
