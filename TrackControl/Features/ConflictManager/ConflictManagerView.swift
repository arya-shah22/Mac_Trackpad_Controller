//
//  ConflictManagerView.swift
//  TrackControl
//

import SwiftUI

public struct ConflictManagerView: View {
    @Bindable var coordinator: EngineCoordinator

    public init(coordinator: EngineCoordinator) {
        self.coordinator = coordinator
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Conflict Manager")
                        .font(.title2.weight(.semibold))
                    Text("Detects duplicate mappings, priority ties, missing permissions/actions, and native gesture overlaps.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Re-Scan") {
                    coordinator.refreshEnvironmentStatus()
                }
            }

            if coordinator.detectedConflicts.isEmpty {
                ContentUnavailableView(
                    "No Conflicts Detected",
                    systemImage: "checkmark.shield",
                    description: Text("Your zones, gesture mappings, profiles, and permissions are cleanly configured.")
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(coordinator.detectedConflicts) { conflict in
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: iconName(conflict.severity))
                                    .foregroundStyle(color(conflict.severity))
                                    .font(.title3)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(conflict.title)
                                        .font(.subheadline.weight(.semibold))
                                    Text(conflict.explanation)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if let fixTitle = conflict.suggestedFixTitle {
                                    Button(fixTitle) {
                                        coordinator.resolveConflict(conflict)
                                    }
                                    .controlSize(.small)
                                } else if conflict.category == .missingPermission {
                                    Button("Open Settings") {
                                        let kind: PermissionKind = conflict.title.contains("Screen Recording") ? .screenRecording : .accessibility
                                        coordinator.permissionService.openSystemSettings(for: kind)
                                    }
                                    .controlSize(.small)
                                }
                            }
                            .padding(12)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(color(conflict.severity).opacity(0.35)))
                        }
                    }
                }
            }
        }
        .padding(20)
        .onAppear {
            coordinator.refreshEnvironmentStatus()
        }
    }

    private func iconName(_ severity: ConflictSeverity) -> String {
        switch severity {
        case .error: return "xmark.octagon.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .info: return "info.circle.fill"
        }
    }

    private func color(_ severity: ConflictSeverity) -> Color {
        switch severity {
        case .error: return .red
        case .warning: return .orange
        case .info: return .blue
        }
    }
}
