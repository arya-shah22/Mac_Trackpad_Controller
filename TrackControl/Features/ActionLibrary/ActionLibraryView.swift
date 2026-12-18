//
//  ActionLibraryView.swift
//  TrackControl
//

import SwiftUI

public struct ActionLibraryView: View {
    @Bindable var coordinator: EngineCoordinator
    @State private var searchText = ""
    @State private var selectedCategory: ActionCategory?
    @State private var selectedActionID: String?
    @State private var testParams: [String: String] = [:]
    @State private var testResultMessage: String?
    @State private var confirmDisruptiveTest = false

    // Custom reusable action editor state
    @State private var showCustomSheet = false
    @State private var customName = ""
    @State private var customActionTypeID = "developer.shell_script"
    @State private var customParamValue = ""
    @State private var customAuthorized = false

    public init(coordinator: EngineCoordinator) {
        self.coordinator = coordinator
    }

    private var actions: [any TrackControlAction] {
        coordinator.actionRegistry.allActions().filter { act in
            if let cat = selectedCategory, act.metadata.category != cat { return false }
            if !searchText.isEmpty {
                let q = searchText.lowercased()
                return act.metadata.displayName.lowercased().contains(q)
                    || act.metadata.description.lowercased().contains(q)
                    || act.metadata.actionTypeID.lowercased().contains(q)
            }
            return true
        }
    }

    private var selectedAction: (any TrackControlAction)? {
        if let id = selectedActionID, let found = actions.first(where: { $0.metadata.actionTypeID == id }) {
            return found
        }
        return actions.first
    }

    public var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Action Library")
                        .font(.title2.weight(.semibold))
                    Spacer()
                    Button {
                        showCustomSheet = true
                    } label: {
                        Label("New Custom Action", systemImage: "plus")
                    }
                }

                HStack {
                    TextField("Search actions...", text: $searchText)
                        .textFieldStyle(.roundedBorder)
                    Picker("Category", selection: $selectedCategory) {
                        Text("All Categories").tag(ActionCategory?.none)
                        ForEach(ActionCategory.allCases) { cat in
                            Text(cat.displayName).tag(ActionCategory?.some(cat))
                        }
                    }
                    .frame(width: 180)
                }

                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(actions, id: \.metadata.actionTypeID) { action in
                            let meta = action.metadata
                            let avail = action.availability()
                            let isSel = (meta.actionTypeID == selectedAction?.metadata.actionTypeID)
                            HStack {
                                Image(systemName: meta.systemIconName)
                                    .frame(width: 22)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(meta.displayName)
                                        .font(.subheadline.weight(.medium))
                                    Text("\(meta.category.displayName) • \(meta.description)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Circle()
                                    .fill(avail.isAvailable ? Color.green : Color.orange)
                                    .frame(width: 7, height: 7)
                            }
                            .padding(8)
                            .background(
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(isSel ? Color.accentColor.opacity(0.15) : Color(nsColor: .controlBackgroundColor))
                            )
                            .contentShape(Rectangle())
                            .onTapGesture {
                                selectedActionID = meta.actionTypeID
                                testParams = Dictionary(uniqueKeysWithValues: meta.parameters.map { ($0.key, $0.defaultValue) })
                                testResultMessage = nil
                                confirmDisruptiveTest = false
                            }
                        }

                        if !coordinator.configuration.actionDefinitions.isEmpty {
                            Divider().padding(.vertical, 6)
                            Text("Reusable Custom Actions")
                                .font(.headline)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            ForEach(coordinator.configuration.actionDefinitions) { def in
                                HStack {
                                    VStack(alignment: .leading) {
                                        Text(def.name).font(.subheadline.weight(.medium))
                                        Text("\(def.actionTypeID) • Authorized: \(def.isUserAuthorized ? "Yes" : "No")")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button("Delete", role: .destructive) {
                                        coordinator.mutateConfiguration { $0.actionDefinitions.removeAll { $0.id == def.id } }
                                    }
                                    .controlSize(.small)
                                }
                                .padding(8)
                                .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
                            }
                        }
                    }
                }
            }
            .padding(16)
            .frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            inspectorPane
                .frame(width: 340)
                .padding(16)
        }
        .sheet(isPresented: $showCustomSheet) {
            customActionSheet
        }
    }

    @ViewBuilder
    private var inspectorPane: some View {
        if let action = selectedAction {
            let meta = action.metadata
            let avail = action.availability()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Label(meta.displayName, systemImage: meta.systemIconName)
                        .font(.headline)
                    Text(meta.description)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    Divider()
                    LabeledContent("Category", value: meta.category.displayName)
                    LabeledContent("Safety", value: meta.safetyClassification.rawValue.capitalized)
                    LabeledContent("Continuous", value: meta.supportsContinuousExecution ? "Supported" : "Discrete")
                    LabeledContent("Availability", value: avail.isAvailable ? "Ready" : avail.reason)

                    if !meta.requiredPermissions.isEmpty {
                        Text("Required Permissions: \(meta.requiredPermissions.map(\.rawValue).joined(separator: ", "))")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }

                    if !meta.parameters.isEmpty {
                        Divider()
                        Text("Parameters")
                            .font(.subheadline.weight(.medium))
                        ForEach(meta.parameters) { param in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(param.title).font(.caption.weight(.medium))
                                TextField(param.defaultValue, text: Binding(
                                    get: { testParams[param.key] ?? param.defaultValue },
                                    set: { testParams[param.key] = $0 }
                                ))
                                .textFieldStyle(.roundedBorder)
                            }
                        }
                    }

                    Divider()
                    if meta.safetyClassification == .disruptive {
                        Toggle("Explicitly authorize disruptive/script test", isOn: $confirmDisruptiveTest)
                            .font(.caption)
                    }

                    Button("Safe Test Action") {
                        Task {
                            let res = await coordinator.testAction(
                                actionTypeID: meta.actionTypeID,
                                parameters: testParams,
                                allowDisruptive: confirmDisruptiveTest,
                                isScriptAuthorized: confirmDisruptiveTest
                            )
                            testResultMessage = res.message
                        }
                    }
                    .buttonStyle(.borderedProminent)

                    if let testResultMessage {
                        Text(testResultMessage)
                            .font(.caption)
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .controlBackgroundColor)))
                    }
                }
            }
        }
    }

    private var customActionSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Create Reusable Custom Action")
                .font(.headline)
            TextField("Action Name", text: $customName)
                .textFieldStyle(.roundedBorder)
            Picker("Base Action", selection: $customActionTypeID) {
                Text("Shell Script").tag("developer.shell_script")
                Text("AppleScript").tag("developer.applescript")
                Text("Apple Shortcut").tag("developer.shortcut")
                Text("Custom Keyboard Shortcut").tag("productivity.shortcut")
            }
            TextField("Script / Shortcut / Shortcut Name", text: $customParamValue)
                .textFieldStyle(.roundedBorder)
            Toggle("I explicitly authorize executing this custom script/action", isOn: $customAuthorized)
                .font(.caption)
            HStack {
                Spacer()
                Button("Cancel") { showCustomSheet = false }
                Button("Save") {
                    let key = customActionTypeID == "developer.shortcut" ? "shortcutName" : (customActionTypeID == "productivity.shortcut" ? "shortcut" : "script")
                    let def = ActionDefinition(
                        name: customName.isEmpty ? "Custom Action" : customName,
                        actionTypeID: customActionTypeID,
                        parameters: [key: customParamValue],
                        isUserAuthorized: customAuthorized
                    )
                    coordinator.mutateConfiguration { $0.actionDefinitions.append(def) }
                    showCustomSheet = false
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 420)
    }
}
