//
//  AppShellView.swift
//  TrackControl
//

import SwiftUI

public enum SidebarSection: String, CaseIterable, Identifiable, Sendable {
    case overview = "Overview"
    case trackpadEditor = "Trackpad Editor"
    case gestureManager = "Gesture Manager"
    case actionLibrary = "Action Library"
    case automations = "Automations"
    case presets = "Presets & Backup"
    case profiles = "Profiles"
    case liveMonitor = "Live Monitor"
    case conflictManager = "Conflict Manager"
    case settings = "Settings"
    case about = "About"

    public var id: String { rawValue }

    public var symbolName: String {
        switch self {
        case .overview: return "square.grid.2x2"
        case .trackpadEditor: return "rectangle.dashed.and.paperclip"
        case .gestureManager: return "hand.tap"
        case .actionLibrary: return "bolt.circle"
        case .automations: return "list.bullet.rectangle.portrait"
        case .presets: return "square.stack.3d.down.right"
        case .profiles: return "person.crop.rectangle.stack"
        case .liveMonitor: return "waveform.path.ecg.rectangle"
        case .conflictManager: return "exclamationmark.triangle"
        case .settings: return "gearshape"
        case .about: return "info.circle"
        }
    }
}

public struct AppShellView: View {
    @Bindable var coordinator: EngineCoordinator
    @Binding var selectedSection: SidebarSection

    public init(coordinator: EngineCoordinator, selectedSection: Binding<SidebarSection>) {
        self.coordinator = coordinator
        self._selectedSection = selectedSection
    }

    public var body: some View {
        NavigationSplitView {
            List(SidebarSection.allCases, selection: $selectedSection) { section in
                HStack {
                    Label(section.rawValue, systemImage: section.symbolName)
                    Spacer()
                    if section == .conflictManager && !coordinator.detectedConflicts.isEmpty {
                        let errorCount = coordinator.detectedConflicts.filter { $0.severity == .error || $0.severity == .warning }.count
                        if errorCount > 0 {
                            Text("\(errorCount)")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Color.orange.opacity(0.2)))
                                .foregroundStyle(.orange)
                        }
                    }
                }
                .tag(section)
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 215, max: 250)
        } detail: {
            VStack(spacing: 0) {
                if coordinator.isSafeMode {
                    HStack {
                        Label("Safe Mode Active — Gesture interception and execution are suspended.", systemImage: "shield.lefthalf.filled")
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        Button("Exit Safe Mode & Enable Engine") {
                            coordinator.exitSafeModeAndStart()
                        }
                        .controlSize(.small)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Color.orange.opacity(0.18))
                }
                detailContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(nsColor: .windowBackgroundColor))
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    if coordinator.canUndo { coordinator.undo() }
                } label: {
                    Label("Undo", systemImage: "arrow.uturn.backward")
                }
                .disabled(!coordinator.canUndo)
                .help("Undo last configuration change")

                Button {
                    if coordinator.canRedo { coordinator.redo() }
                } label: {
                    Label("Redo", systemImage: "arrow.uturn.forward")
                }
                .disabled(!coordinator.canRedo)
                .help("Redo configuration change")

                Divider()

                Toggle(isOn: Binding(
                    get: { coordinator.configuration.globalSettings.isEngineEnabled && coordinator.engineState == .running },
                    set: { coordinator.setGlobalEngineEnabled($0) }
                )) {
                    Text(coordinator.engineState == .running ? "Engine Active" : coordinator.engineState.rawValue)
                }
                .toggleStyle(.switch)
                .controlSize(.small)
            }
        }
        .sheet(isPresented: $coordinator.showOnboarding) {
            OnboardingView(coordinator: coordinator)
        }
        .onAppear {
            coordinator.refreshEnvironmentStatus()
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        switch selectedSection {
        case .overview:
            OverviewView(coordinator: coordinator, onNavigate: { selectedSection = $0 })
        case .trackpadEditor:
            TrackpadEditorView(coordinator: coordinator)
        case .gestureManager:
            GestureManagerView(coordinator: coordinator)
        case .actionLibrary:
            ActionLibraryView(coordinator: coordinator)
        case .automations:
            AutomationBuilderView(coordinator: coordinator)
        case .presets:
            PresetsAndTransferView(coordinator: coordinator)
        case .profiles:
            ProfilesView(coordinator: coordinator)
        case .liveMonitor:
            LiveDiagnosticView(coordinator: coordinator)
        case .conflictManager:
            ConflictManagerView(coordinator: coordinator)
        case .settings:
            SettingsView(coordinator: coordinator)
        case .about:
            AboutView(coordinator: coordinator)
        }
    }
}
