//
//  ProfilesView.swift
//  TrackControl
//

import SwiftUI

public struct ProfilesView: View {
    @Bindable var coordinator: EngineCoordinator
    @State private var selectedProfileID: UUID?
    @State private var customBundleInput = ""

    public init(coordinator: EngineCoordinator) {
        self.coordinator = coordinator
    }

    private var selectedProfile: AppProfile? {
        coordinator.configuration.profiles.first { $0.id == selectedProfileID }
            ?? coordinator.configuration.profiles.first
    }

    public var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Profiles")
                        .font(.title2.weight(.semibold))
                    Spacer()
                    Button("New Profile") {
                        let p = AppProfile(name: "App Profile \(coordinator.configuration.profiles.count)")
                        if coordinator.mutateConfiguration({ $0.profiles.append(p) }) {
                            selectedProfileID = p.id
                        }
                    }
                    .buttonStyle(.borderedProminent)
                }

                activeResolutionBanner

                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(coordinator.configuration.profiles) { profile in
                            let isActive = (coordinator.activeProfileResolution.profile?.id == profile.id)
                            let isSel = (profile.id == selectedProfile?.id)
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(profile.name).font(.subheadline.weight(.medium))
                                        if profile.isGlobalDefault {
                                            Text("DEFAULT")
                                                .font(.system(size: 9, weight: .bold))
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1)
                                                .background(Capsule().fill(Color.secondary.opacity(0.2)))
                                        }
                                        if isActive {
                                            Text("ACTIVE")
                                                .font(.system(size: 9, weight: .bold))
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1)
                                                .background(Capsule().fill(Color.green.opacity(0.25)))
                                                .foregroundStyle(.green)
                                        }
                                    }
                                    Text(profile.bundleIdentifiers.isEmpty ? "No app bundle IDs assigned" : profile.bundleIdentifiers.joined(separator: ", "))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Toggle("", isOn: Binding(
                                    get: { profile.isEnabled },
                                    set: { val in updateProfile(profile.id) { $0.isEnabled = val } }
                                ))
                                .labelsHidden()
                            }
                            .padding(10)
                            .background(RoundedRectangle(cornerRadius: 8).fill(isSel ? Color.accentColor.opacity(0.15) : Color(nsColor: .controlBackgroundColor)))
                            .contentShape(Rectangle())
                            .onTapGesture { selectedProfileID = profile.id }
                        }
                    }
                }
            }
            .padding(16)
            .frame(minWidth: 360, maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            profileInspector
                .frame(width: 360)
                .padding(16)
        }
        .onAppear {
            if selectedProfileID == nil {
                selectedProfileID = coordinator.configuration.profiles.first?.id
            }
            coordinator.refreshInstalledApplications()
        }
    }

    private var activeResolutionBanner: some View {
        HStack {
            Text("Resolved Active Profile: \(coordinator.activeProfileResolution.profile?.name ?? "None") (\(coordinator.activeProfileResolution.source.rawValue))")
                .font(.caption)
            Spacer()
            Text("Manual Override:")
                .font(.caption)
                .foregroundStyle(.secondary)
            Picker("Manual Override", selection: Binding(
                get: { coordinator.configuration.globalSettings.manualProfileOverrideID },
                set: { id in coordinator.mutateConfiguration(recordUndo: false) { $0.globalSettings.manualProfileOverrideID = id } }
            )) {
                Text("Automatic").tag(UUID?.none)
                ForEach(coordinator.configuration.profiles.filter(\.isEnabled)) { p in
                    Text(p.name).tag(UUID?.some(p.id))
                }
            }
            .labelsHidden()
            .frame(width: 150)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
    }

    @ViewBuilder
    private var profileInspector: some View {
        if let profile = selectedProfile {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Profile Details")
                        .font(.headline)

                    TextField("Profile Name", text: Binding(
                        get: { profile.name },
                        set: { val in updateProfile(profile.id) { $0.name = val } }
                    ))
                    .textFieldStyle(.roundedBorder)

                    HStack {
                        Button("Duplicate") {
                            let copy = AppProfile(
                                name: "\(profile.name) Copy",
                                isEnabled: profile.isEnabled,
                                isGlobalDefault: false,
                                bundleIdentifiers: profile.bundleIdentifiers
                            )
                            if coordinator.mutateConfiguration({ $0.profiles.append(copy) }) {
                                selectedProfileID = copy.id
                            }
                        }
                        Spacer()
                        Button("Delete", role: .destructive) {
                            let id = profile.id
                            coordinator.mutateConfiguration { cfg in
                                cfg.profiles.removeAll { $0.id == id }
                                cfg.mappings.removeAll { $0.profileID == id }
                            }
                            selectedProfileID = coordinator.configuration.profiles.first?.id
                        }
                        .disabled(profile.isGlobalDefault)
                    }

                    if !profile.isGlobalDefault {
                        Divider()
                        Text("Associated Applications")
                            .font(.subheadline.weight(.medium))

                        HStack {
                            TextField("Bundle ID (e.g. com.apple.Safari)", text: $customBundleInput)
                                .textFieldStyle(.roundedBorder)
                            Button("Add") {
                                let bid = customBundleInput.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !bid.isEmpty else { return }
                                updateProfile(profile.id) {
                                    if !$0.bundleIdentifiers.contains(bid) { $0.bundleIdentifiers.append(bid) }
                                }
                                customBundleInput = ""
                            }
                        }

                        if !coordinator.installedApplications.isEmpty {
                            Menu("Add Installed Application") {
                                ForEach(coordinator.installedApplications) { app in
                                    Button("\(app.name) (\(app.bundleIdentifier))") {
                                        updateProfile(profile.id) {
                                            if !$0.bundleIdentifiers.contains(app.bundleIdentifier) {
                                                $0.bundleIdentifiers.append(app.bundleIdentifier)
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        ForEach(profile.bundleIdentifiers, id: \.self) { bid in
                            HStack {
                                Text(bid).font(.caption.monospaced())
                                Spacer()
                                Button {
                                    updateProfile(profile.id) { $0.bundleIdentifiers.removeAll { $0 == bid } }
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        }
    }

    private func updateProfile(_ id: UUID, _ mutate: (inout AppProfile) -> Void) {
        coordinator.mutateConfiguration { cfg in
            if let idx = cfg.profiles.firstIndex(where: { $0.id == id }) {
                mutate(&cfg.profiles[idx])
            }
        }
    }
}
