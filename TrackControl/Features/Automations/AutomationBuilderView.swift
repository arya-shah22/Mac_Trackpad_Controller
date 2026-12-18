//
//  AutomationBuilderView.swift
//  TrackControl
//

import SwiftUI

public struct AutomationBuilderView: View {
    @Bindable var coordinator: EngineCoordinator
    @State private var selectedSequenceID: UUID?
    @State private var lastRunReport: AutomationRunReport?
    @State private var isTesting = false

    public init(coordinator: EngineCoordinator) {
        self.coordinator = coordinator
    }

    private var selectedSequence: AutomationSequence? {
        coordinator.configuration.automations.first { $0.id == selectedSequenceID }
            ?? coordinator.configuration.automations.first
    }

    public var body: some View {
        HStack(spacing: 0) {
            // Left list of automation sequences
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Automations")
                        .font(.title2.weight(.semibold))
                    Spacer()
                    Button {
                        createNewSequence()
                    } label: {
                        Label("New", systemImage: "plus")
                    }
                    .buttonStyle(.borderedProminent)
                }

                ScrollView {
                    LazyVStack(spacing: 6) {
                        if coordinator.configuration.automations.isEmpty {
                            ContentUnavailableView(
                                "No Automations Yet",
                                systemImage: "list.bullet.rectangle.portrait",
                                description: Text("Create sequential action chains with delays and assign them to any gesture.")
                            )
                            .padding(.top, 40)
                        } else {
                            ForEach(coordinator.configuration.automations) { seq in
                                let isSel = (seq.id == selectedSequence?.id)
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(seq.name)
                                            .font(.subheadline.weight(.medium))
                                        Text("\(seq.steps.count) step(s) • \(seq.errorPolicy == .stopOnFailure ? "Stop on failure" : "Continue on failure")")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                }
                                .padding(10)
                                .background(RoundedRectangle(cornerRadius: 8).fill(isSel ? Color.accentColor.opacity(0.15) : Color(nsColor: .controlBackgroundColor)))
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    selectedSequenceID = seq.id
                                    lastRunReport = nil
                                }
                            }
                        }
                    }
                }
            }
            .padding(16)
            .frame(width: 290)

            Divider()

            // Right sequence step editor
            sequenceEditor
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(18)
        }
        .onAppear {
            if selectedSequenceID == nil {
                selectedSequenceID = coordinator.configuration.automations.first?.id
            }
        }
    }

    @ViewBuilder
    private var sequenceEditor: some View {
        if let seq = selectedSequence {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    TextField("Automation Name", text: Binding(
                        get: { seq.name },
                        set: { val in updateSequence(seq.id) { $0.name = val } }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .font(.headline)

                    Button("Duplicate") { duplicateSequence(seq) }
                    Button("Delete", role: .destructive) {
                        let id = seq.id
                        coordinator.mutateConfiguration { $0.automations.removeAll { $0.id == id } }
                        selectedSequenceID = coordinator.configuration.automations.first?.id
                    }
                }

                HStack(spacing: 14) {
                    Picker("Error Handling", selection: Binding(
                        get: { seq.errorPolicy },
                        set: { val in updateSequence(seq.id) { $0.errorPolicy = val } }
                    )) {
                        Text("Stop on Failure").tag(AutomationErrorPolicy.stopOnFailure)
                        Text("Continue on Failure").tag(AutomationErrorPolicy.continueOnFailure)
                    }
                    .frame(width: 250)

                    Stepper("Timeout: \(Int(seq.timeoutSeconds))s", value: Binding(
                        get: { seq.timeoutSeconds },
                        set: { val in updateSequence(seq.id) { $0.timeoutSeconds = val } }
                    ), in: 2...120, step: 5)

                    Spacer()

                    if isTesting {
                        Button("Cancel Run") {
                            coordinator.automationRunner.cancel(sequenceID: seq.id)
                            isTesting = false
                        }
                        .tint(.red)
                    } else {
                        Button("Test Safely (Dry Run)") {
                            isTesting = true
                            Task {
                                lastRunReport = await coordinator.runAutomationSequence(seq, dryRun: true)
                                isTesting = false
                            }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }

                HStack(spacing: 8) {
                    Button {
                        addActionStep(to: seq.id)
                    } label: {
                        Label("Add Action Step", systemImage: "bolt.badge.plus")
                    }
                    Button {
                        addDelayStep(to: seq.id)
                    } label: {
                        Label("Add Delay", systemImage: "clock")
                    }
                }

                ScrollView {
                    LazyVStack(spacing: 8) {
                        let sorted = seq.steps.sorted { $0.order < $1.order }
                        ForEach(Array(sorted.enumerated()), id: \.element.id) { idx, step in
                            stepCard(seqID: seq.id, step: step, index: idx, totalCount: sorted.count)
                        }
                    }
                }

                if let report = lastRunReport {
                    VStack(alignment: .leading, spacing: 4) {
                        Label(report.summary, systemImage: report.succeeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(report.succeeded ? .green : .orange)
                        ForEach(report.stepResults) { res in
                            Text("• Step \(res.stepOrder + 1) (\(res.title)): \(res.message)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
                }
            }
        } else {
            ContentUnavailableView(
                "Select or Create an Automation",
                systemImage: "list.bullet.rectangle.portrait",
                description: Text("Automations execute multiple actions and delays sequentially without branching or loops.")
            )
        }
    }

    private func stepCard(seqID: UUID, step: AutomationStep, index: Int, totalCount: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Toggle("", isOn: Binding(
                    get: { step.isEnabled },
                    set: { val in updateStep(seqID: seqID, stepID: step.id) { $0.isEnabled = val } }
                ))
                .labelsHidden()

                Text("Step \(index + 1)")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)

                if step.stepType == .delay {
                    Label("Delay (ms):", systemImage: "clock")
                        .font(.subheadline)
                    TextField("500", value: Binding(
                        get: { step.delayMilliseconds },
                        set: { val in updateStep(seqID: seqID, stepID: step.id) { $0.delayMilliseconds = max(10, val) } }
                    ), format: .number)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 90)
                } else {
                    Picker("Action", selection: Binding(
                        get: { step.actionReference?.actionTypeID ?? "app.open_terminal" },
                        set: { val in
                            updateStep(seqID: seqID, stepID: step.id) {
                                var ref = $0.actionReference ?? ActionReference(actionTypeID: val)
                                ref.actionTypeID = val
                                $0.actionReference = ref
                            }
                        }
                    )) {
                        ForEach(coordinator.actionRegistry.allMetadata().filter { $0.actionTypeID != AutomationSequenceAction.typeID }) { meta in
                            Text("\(meta.category.displayName): \(meta.displayName)").tag(meta.actionTypeID)
                        }
                    }
                    .labelsHidden()
                }

                Spacer()

                Button { moveStep(seqID: seqID, from: index, direction: -1) } label: { Image(systemName: "arrow.up") }
                    .disabled(index == 0)
                Button { moveStep(seqID: seqID, from: index, direction: 1) } label: { Image(systemName: "arrow.down") }
                    .disabled(index == totalCount - 1)
                Button { duplicateStep(seqID: seqID, step: step) } label: { Image(systemName: "doc.on.doc") }
                Button(role: .destructive) {
                    updateSequence(seqID) { seq in
                        seq.steps.removeAll { $0.id == step.id }
                        for i in seq.steps.indices { seq.steps[i].order = i }
                    }
                } label: { Image(systemName: "trash") }
            }

            if step.stepType == .action,
               let typeID = step.actionReference?.actionTypeID,
               let meta = coordinator.actionRegistry.action(for: typeID)?.metadata,
               !meta.parameters.isEmpty {
                HStack(spacing: 10) {
                    ForEach(meta.parameters) { param in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(param.title).font(.caption2).foregroundStyle(.secondary)
                            TextField(param.defaultValue, text: Binding(
                                get: { step.actionReference?.parameters[param.key] ?? param.defaultValue },
                                set: { val in
                                    updateStep(seqID: seqID, stepID: step.id) {
                                        var ref = $0.actionReference ?? ActionReference(actionTypeID: typeID)
                                        ref.parameters[param.key] = val
                                        $0.actionReference = ref
                                    }
                                }
                            ))
                            .textFieldStyle(.roundedBorder)
                        }
                    }
                }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.2)))
    }

    private func createNewSequence() {
        let seq = AutomationSequence(
            name: "Developer Workspace Setup",
            steps: [
                AutomationStep(order: 0, stepType: .action, actionReference: ActionReference(actionTypeID: "app.launch", parameters: ["bundleID": "com.microsoft.VSCode"])),
                AutomationStep(order: 1, stepType: .delay, delayMilliseconds: 500),
                AutomationStep(order: 2, stepType: .action, actionReference: ActionReference(actionTypeID: "app.open_terminal"))
            ]
        )
        if coordinator.mutateConfiguration({ $0.automations.append(seq) }) {
            selectedSequenceID = seq.id
        }
    }

    private func duplicateSequence(_ seq: AutomationSequence) {
        let copy = AutomationSequence(name: "\(seq.name) Copy", steps: seq.steps, errorPolicy: seq.errorPolicy, timeoutSeconds: seq.timeoutSeconds)
        if coordinator.mutateConfiguration({ $0.automations.append(copy) }) {
            selectedSequenceID = copy.id
        }
    }

    private func addActionStep(to seqID: UUID) {
        updateSequence(seqID) { seq in
            let nextOrder = (seq.steps.map(\.order).max() ?? -1) + 1
            seq.steps.append(AutomationStep(order: nextOrder, stepType: .action, actionReference: ActionReference(actionTypeID: "app.open_finder")))
        }
    }

    private func addDelayStep(to seqID: UUID) {
        updateSequence(seqID) { seq in
            let nextOrder = (seq.steps.map(\.order).max() ?? -1) + 1
            seq.steps.append(AutomationStep(order: nextOrder, stepType: .delay, delayMilliseconds: 500))
        }
    }

    private func duplicateStep(seqID: UUID, step: AutomationStep) {
        updateSequence(seqID) { seq in
            let nextOrder = (seq.steps.map(\.order).max() ?? -1) + 1
            seq.steps.append(
                AutomationStep(order: nextOrder, isEnabled: step.isEnabled, stepType: step.stepType, actionReference: step.actionReference, delayMilliseconds: step.delayMilliseconds)
            )
        }
    }

    private func moveStep(seqID: UUID, from index: Int, direction: Int) {
        updateSequence(seqID) { seq in
            var sorted = seq.steps.sorted { $0.order < $1.order }
            let target = index + direction
            guard sorted.indices.contains(index), sorted.indices.contains(target) else { return }
            sorted.swapAt(index, target)
            for i in sorted.indices { sorted[i].order = i }
            seq.steps = sorted
        }
    }

    private func updateSequence(_ id: UUID, _ mutate: (inout AutomationSequence) -> Void) {
        coordinator.mutateConfiguration { cfg in
            if let idx = cfg.automations.firstIndex(where: { $0.id == id }) {
                mutate(&cfg.automations[idx])
            }
        }
    }

    private func updateStep(seqID: UUID, stepID: UUID, _ mutate: (inout AutomationStep) -> Void) {
        updateSequence(seqID) { seq in
            if let idx = seq.steps.firstIndex(where: { $0.id == stepID }) {
                mutate(&seq.steps[idx])
            }
        }
    }
}
