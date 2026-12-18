//
//  GestureManagerView.swift
//  TrackControl
//

import SwiftUI

public struct GestureManagerView: View {
    @Bindable var coordinator: EngineCoordinator
    @State private var searchText = ""
    @State private var filterZoneID: UUID?
    @State private var filterCategory: GestureCategory?
    @State private var filterProfileID: UUID?
    @State private var filterActionID: String = ""
    @State private var selectedMappingID: UUID?

    public init(coordinator: EngineCoordinator) {
        self.coordinator = coordinator
    }

    private var filteredMappings: [GestureMapping] {
        coordinator.configuration.mappings.filter { m in
            if let z = filterZoneID, m.zoneID != z { return false }
            if let cat = filterCategory, m.gestureType.category != cat { return false }
            if let prof = filterProfileID, m.profileID != prof { return false }
            if !filterActionID.isEmpty, m.actionReference.actionTypeID != filterActionID { return false }
            if !searchText.isEmpty {
                let q = searchText.lowercased()
                let actionName = coordinator.actionRegistry.action(for: m.actionReference.actionTypeID)?.metadata.displayName.lowercased() ?? ""
                let zoneName = coordinator.configuration.zones.first(where: { $0.id == m.zoneID })?.name.lowercased() ?? ""
                return m.name.lowercased().contains(q)
                    || m.gestureType.displayName.lowercased().contains(q)
                    || actionName.contains(q)
                    || zoneName.contains(q)
            }
            return true
        }
    }

    private var selectedMapping: GestureMapping? {
        filteredMappings.first { $0.id == selectedMappingID } ?? filteredMappings.first
    }

    public var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                headerAndFilters
                mappingList
            }
            .padding(16)
            .frame(minWidth: 360, maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            mappingInspector
                .frame(width: 360)
                .padding(16)
        }
        .onAppear {
            if selectedMappingID == nil {
                selectedMappingID = coordinator.configuration.mappings.first?.id
            }
        }
    }

    private var headerAndFilters: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Gesture Manager")
                    .font(.title2.weight(.semibold))
                Spacer()
                Button {
                    createNewMapping()
                } label: {
                    Label("New Gesture", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
            }

            TextField("Search gestures, zones, or actions...", text: $searchText)
                .textFieldStyle(.roundedBorder)

            HStack(spacing: 8) {
                Picker("Zone", selection: $filterZoneID) {
                    Text("All Zones").tag(UUID?.none)
                    ForEach(coordinator.configuration.zones) { z in
                        Text(z.name).tag(UUID?.some(z.id))
                    }
                }
                .labelsHidden()

                Picker("Category", selection: $filterCategory) {
                    Text("All Types").tag(GestureCategory?.none)
                    ForEach(GestureCategory.allCases, id: \.self) { cat in
                        Text(cat.rawValue.capitalized).tag(GestureCategory?.some(cat))
                    }
                }
                .labelsHidden()

                Picker("Action", selection: $filterActionID) {
                    Text("All Actions").tag("")
                    ForEach(coordinator.actionRegistry.allMetadata()) { meta in
                        Text(meta.displayName).tag(meta.actionTypeID)
                    }
                }
                .labelsHidden()

                Picker("Profile", selection: $filterProfileID) {
                    Text("All Profiles").tag(UUID?.none)
                    ForEach(coordinator.configuration.profiles) { prof in
                        Text(prof.name).tag(UUID?.some(prof.id))
                    }
                }
                .labelsHidden()
            }
        }
    }

    private var mappingList: some View {
        ScrollView {
            LazyVStack(spacing: 6) {
                if filteredMappings.isEmpty {
                    ContentUnavailableView(
                        "No Matching Gestures",
                        systemImage: "hand.tap",
                        description: Text("Adjust your search/filters or click New Gesture to create one.")
                    )
                    .padding(.top, 40)
                } else {
                    ForEach(filteredMappings) { mapping in
                        let zoneName = coordinator.configuration.zones.first(where: { $0.id == mapping.zoneID })?.name ?? "Unknown Zone"
                        let actionName = coordinator.actionRegistry.action(for: mapping.actionReference.actionTypeID)?.metadata.displayName ?? mapping.actionReference.actionTypeID
                        let isSelected = (mapping.id == selectedMapping?.id)

                        HStack {
                            Toggle("", isOn: Binding(
                                get: { mapping.isEnabled },
                                set: { val in updateMapping(mapping.id) { $0.isEnabled = val } }
                            ))
                            .labelsHidden()

                            VStack(alignment: .leading, spacing: 2) {
                                Text(mapping.name)
                                    .font(.subheadline.weight(.medium))
                                Text("\(zoneName) • \(mapping.gestureType.displayName) (\(mapping.fingerCount)F) → \(actionName)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("P\(mapping.priority)")
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                        }
                        .padding(8)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(isSelected ? Color.accentColor.opacity(0.16) : Color(nsColor: .controlBackgroundColor))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(isSelected ? Color.accentColor : Color.secondary.opacity(0.18))
                        )
                        .contentShape(Rectangle())
                        .onTapGesture {
                            selectedMappingID = mapping.id
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var mappingInspector: some View {
        if let m = selectedMapping {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Gesture Editor")
                            .font(.headline)
                        Spacer()
                        Button("Duplicate") { duplicateMapping(m) }
                            .controlSize(.small)
                        Button("Delete", role: .destructive) {
                            let id = m.id
                            coordinator.mutateConfiguration { $0.mappings.removeAll { $0.id == id } }
                            selectedMappingID = coordinator.configuration.mappings.first?.id
                        }
                        .controlSize(.small)
                    }

                    TextField("Name", text: Binding(
                        get: { m.name },
                        set: { val in updateMapping(m.id) { $0.name = val } }
                    ))
                    .textFieldStyle(.roundedBorder)

                    Picker("Trackpad Zone", selection: Binding(
                        get: { m.zoneID },
                        set: { val in updateMapping(m.id) { $0.zoneID = val } }
                    )) {
                        ForEach(coordinator.configuration.zones) { z in
                            Text(z.name).tag(z.id)
                        }
                    }

                    Picker("Gesture Type", selection: Binding(
                        get: { m.gestureType },
                        set: { val in updateMapping(m.id) { $0.gestureType = val } }
                    )) {
                        ForEach(GestureType.allCases) { g in
                            Text(g.displayName).tag(g)
                        }
                    }

                    Stepper("Fingers: \(m.fingerCount)", value: Binding(
                        get: { m.fingerCount },
                        set: { val in updateMapping(m.id) { $0.fingerCount = val } }
                    ), in: 1...5)

                    modifierToggles(for: m)

                    Picker("Assigned Action", selection: Binding(
                        get: { m.actionReference.actionTypeID },
                        set: { val in updateMapping(m.id) { $0.actionReference.actionTypeID = val } }
                    )) {
                        ForEach(coordinator.actionRegistry.allMetadata()) { meta in
                            Text("\(meta.category.displayName): \(meta.displayName)").tag(meta.actionTypeID)
                        }
                    }

                    // Dynamic action parameters for selected action
                    if m.actionReference.actionTypeID == AutomationSequenceAction.typeID {
                        Picker("Automation Sequence", selection: Binding(
                            get: { m.actionReference.automationSequenceID ?? UUID(uuidString: m.actionReference.parameters["sequenceID"] ?? "") },
                            set: { seqID in
                                updateMapping(m.id) {
                                    $0.actionReference.automationSequenceID = seqID
                                    $0.actionReference.parameters["sequenceID"] = seqID?.uuidString ?? ""
                                }
                            }
                        )) {
                            Text("Select Automation...").tag(UUID?.none)
                            ForEach(coordinator.configuration.automations) { seq in
                                Text(seq.name).tag(UUID?.some(seq.id))
                            }
                        }
                    } else if let actionMeta = coordinator.actionRegistry.action(for: m.actionReference.actionTypeID)?.metadata,
                              !actionMeta.parameters.isEmpty {
                        ForEach(actionMeta.parameters) { param in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(param.title)
                                    .font(.caption.weight(.medium))
                                TextField(param.defaultValue, text: Binding(
                                    get: { m.actionReference.parameters[param.key] ?? param.defaultValue },
                                    set: { val in updateMapping(m.id) { $0.actionReference.parameters[param.key] = val } }
                                ))
                                .textFieldStyle(.roundedBorder)
                            }
                        }
                    }

                    Picker("Profile", selection: Binding(
                        get: { m.profileID },
                        set: { val in updateMapping(m.id) { $0.profileID = val } }
                    )) {
                        ForEach(coordinator.configuration.profiles) { p in
                            Text(p.name).tag(p.id)
                        }
                    }

                    Picker("Interception Policy", selection: Binding(
                        get: { m.interceptionPolicy },
                        set: { val in updateMapping(m.id) { $0.interceptionPolicy = val } }
                    )) {
                        ForEach(EventInterceptionPolicy.allCases, id: \.self) { pol in
                            Text(pol.displayName).tag(pol)
                        }
                    }

                    Stepper("Priority: \(m.priority)", value: Binding(
                        get: { m.priority },
                        set: { val in updateMapping(m.id) { $0.priority = val } }
                    ), in: 1...500)

                    Divider()
                    Text("Recognition & Timing")
                        .font(.subheadline.weight(.medium))

                    sliderRow("Sensitivity", value: m.parameters.sensitivity, range: 0.4...2.0) { val in
                        updateMapping(m.id) { $0.parameters.sensitivity = val }
                    }
                    sliderRow("Cooldown (s)", value: m.cooldown, range: 0.0...2.0) { val in
                        updateMapping(m.id) { $0.cooldown = val }
                    }

                    // Contextual fields relevant ONLY to selected gesture category
                    if m.gestureType.category == .tap || m.gestureType.category == .physicalClick {
                        sliderRow("Tap Max Dur (s)", value: m.parameters.maxTapDuration, range: 0.1...0.5) { val in
                            updateMapping(m.id) { $0.parameters.maxTapDuration = val }
                        }
                        if m.gestureType == .doubleTap || m.gestureType == .doubleClick {
                            sliderRow("Double Interval", value: m.parameters.doubleTapInterval, range: 0.15...0.6) { val in
                                updateMapping(m.id) { $0.parameters.doubleTapInterval = val }
                            }
                        }
                    }

                    if m.gestureType.category == .hold {
                        sliderRow("Hold Duration (s)", value: m.parameters.longPressDuration, range: 0.25...1.5) { val in
                            updateMapping(m.id) { $0.parameters.longPressDuration = val }
                        }
                    }

                    if m.gestureType.supportsContinuousExecution {
                        sliderRow("Swipe Distance", value: m.parameters.minSwipeDistance, range: 0.03...0.30) { val in
                            updateMapping(m.id) { $0.parameters.minSwipeDistance = val }
                        }
                        Toggle("Continuous Execution While Moving", isOn: Binding(
                            get: { m.continuousSettings.isEnabled },
                            set: { val in updateMapping(m.id) { $0.continuousSettings.isEnabled = val } }
                        ))
                    }

                    Divider()
                    Toggle("Visual HUD Feedback", isOn: Binding(
                        get: { m.feedbackPreferences.visualOverlayEnabled },
                        set: { val in updateMapping(m.id) { $0.feedbackPreferences.visualOverlayEnabled = val } }
                    ))
                    Toggle("Sound Confirmation", isOn: Binding(
                        get: { m.feedbackPreferences.soundEnabled },
                        set: { val in updateMapping(m.id) { $0.feedbackPreferences.soundEnabled = val } }
                    ))
                }
            }
        } else {
            Text("Select a gesture mapping to configure.")
                .foregroundStyle(.secondary)
        }
    }

    private func modifierToggles(for mapping: GestureMapping) -> some View {
        HStack(spacing: 8) {
            Text("Modifiers:")
                .font(.caption)
                .foregroundStyle(.secondary)
            modChip("⌘", mask: .command, mapping: mapping)
            modChip("⌥", mask: .option, mapping: mapping)
            modChip("⌃", mask: .control, mapping: mapping)
            modChip("⇧", mask: .shift, mapping: mapping)
        }
    }

    private func modChip(_ title: String, mask: KeyboardModifierMask, mapping: GestureMapping) -> some View {
        Toggle(title, isOn: Binding(
            get: { mapping.modifiers.contains(mask) },
            set: { on in
                updateMapping(mapping.id) { m in
                    if on { m.modifiers.insert(mask) } else { m.modifiers.remove(mask) }
                }
            }
        ))
        .toggleStyle(.button)
        .controlSize(.small)
    }

    private func sliderRow(_ title: String, value: Double, range: ClosedRange<Double>, onChange: @escaping (Double) -> Void) -> some View {
        HStack {
            Text(title)
                .font(.caption)
                .frame(width: 95, alignment: .leading)
            Slider(value: Binding(get: { value }, set: onChange), in: range)
            Text(String(format: "%.2f", value))
                .font(.caption.monospacedDigit())
                .frame(width: 38, alignment: .trailing)
        }
    }

    private func createNewMapping() {
        guard let zoneID = filterZoneID ?? coordinator.configuration.zones.first?.id,
              let profileID = filterProfileID ?? coordinator.configuration.profiles.first?.id else { return }
        let new = GestureMapping(
            name: "New Gesture",
            zoneID: zoneID,
            gestureType: .doubleTap,
            fingerCount: 1,
            actionReference: ActionReference(actionTypeID: "audio.mute.toggle"),
            profileID: profileID
        )
        if coordinator.mutateConfiguration({ $0.mappings.append(new) }) {
            selectedMappingID = new.id
        }
    }

    private func duplicateMapping(_ source: GestureMapping) {
        let copy = GestureMapping(
            name: "\(source.name) Copy",
            zoneID: source.zoneID,
            gestureType: source.gestureType,
            fingerCount: source.fingerCount,
            modifiers: source.modifiers,
            parameters: source.parameters,
            actionReference: source.actionReference,
            isEnabled: false, // Disabled initially to avoid immediate duplicate conflict
            priority: source.priority,
            profileID: source.profileID,
            applicationScope: source.applicationScope,
            cooldown: source.cooldown,
            continuousSettings: source.continuousSettings,
            interceptionPolicy: source.interceptionPolicy,
            feedbackPreferences: source.feedbackPreferences
        )
        if coordinator.mutateConfiguration({ $0.mappings.append(copy) }) {
            selectedMappingID = copy.id
        }
    }

    private func updateMapping(_ id: UUID, _ mutate: (inout GestureMapping) -> Void) {
        coordinator.mutateConfiguration { cfg in
            if let idx = cfg.mappings.firstIndex(where: { $0.id == id }) {
                mutate(&cfg.mappings[idx])
            }
        }
    }
}
