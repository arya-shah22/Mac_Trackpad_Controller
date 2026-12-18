//
//  OverviewView.swift
//  TrackControl
//

import SwiftUI

public struct OverviewView: View {
    @Bindable var coordinator: EngineCoordinator
    public let onNavigate: (SidebarSection) -> Void

    public init(coordinator: EngineCoordinator, onNavigate: @escaping (SidebarSection) -> Void) {
        self.coordinator = coordinator
        self.onNavigate = onNavigate
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                headerRow
                statusCardsRow
                HStack(alignment: .top, spacing: 18) {
                    interactiveTrackpadCard
                    activityCard
                }
            }
            .padding(22)
        }
    }

    private var headerRow: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Overview")
                    .font(.title2.weight(.semibold))
                Text("Active profile: \(coordinator.activeProfileResolution.profile?.name ?? "None") (\(coordinator.activeProfileResolution.source.rawValue))")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            HStack(spacing: 8) {
                Button("Run Setup Check") {
                    coordinator.showOnboarding = true
                }
                Button("Test in Live Monitor") {
                    onNavigate(.liveMonitor)
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    private var statusCardsRow: some View {
        let enabledCount = coordinator.configuration.mappings.filter(\.isEnabled).count
        return HStack(alignment: .top, spacing: 12) {
            summaryBox(
                title: "Gesture Engine",
                value: coordinator.engineState.rawValue,
                subtitle: coordinator.isSimulationMode ? "Simulation input active" : "Native event-driven engine",
                statusOK: coordinator.engineState == .running
            )
            summaryBox(
                title: "Built-In Trackpad",
                value: coordinator.hardwareStatus.isBuiltInTrackpadDetected ? "Connected" : "Pending Access",
                subtitle: coordinator.hardwareStatus.statusMessage,
                statusOK: coordinator.hardwareStatus.isBuiltInTrackpadDetected
            )
            summaryBox(
                title: "Permissions",
                value: coordinator.permissionStatus.allCorePermissionsGranted ? "All Core Granted" : "Review Needed",
                subtitle: "AX: \(coordinator.permissionStatus.accessibilityGranted ? "On" : "Off") • Input: \(coordinator.permissionStatus.inputMonitoringGranted ? "On" : "Off")",
                statusOK: coordinator.permissionStatus.allCorePermissionsGranted
            )
            let zoneCount = coordinator.configuration.zones.filter(\.isEnabled).count
            let profCount = coordinator.configuration.profiles.count
            summaryBox(
                title: "Mappings",
                value: "\(enabledCount) Enabled",
                subtitle: "\(zoneCount) active zone\(zoneCount == 1 ? "" : "s") • \(profCount) profile\(profCount == 1 ? "" : "s")",
                statusOK: enabledCount > 0
            )
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func summaryBox(title: String, value: String, subtitle: String, statusOK: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Circle()
                    .fill(statusOK ? Color.green : Color.orange)
                    .frame(width: 8, height: 8)
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            Text(value)
                .font(.headline)
                .lineLimit(1)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.2)))
    }

    private var interactiveTrackpadCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Interactive Trackpad Overview")
                    .font(.headline)
                Spacer()
                if let click = coordinator.lastPhysicalClick {
                    Text("Last Click: \(click.zoneName)")
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.accentColor.opacity(0.15)))
                }
            }

            TrackpadCanvasView(
                zones: coordinator.configuration.zones,
                contacts: coordinator.activeContacts,
                currentZoneID: coordinator.currentZone?.id,
                lastPhysicalClick: coordinator.lastPhysicalClick,
                isPhysicallyClickedNow: coordinator.isPhysicallyClicked,
                onSelectZone: { _ in onNavigate(.trackpadEditor) }
            )

            HStack {
                Text("Click any zone to customize it in Trackpad Editor.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Edit Zones") { onNavigate(.trackpadEditor) }
                    .controlSize(.small)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.secondary.opacity(0.2)))
    }

    private var activityCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Recent Gesture Activity")
                    .font(.headline)
                Spacer()
                Button("Monitor") { onNavigate(.liveMonitor) }
                    .controlSize(.small)
            }

            if coordinator.recentEvents.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("No recent gesture activity.")
                        .font(.subheadline.weight(.medium))
                    Text("Touch or click the built-in trackpad, or enable Simulation Mode in Live Monitor to test mappings.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 20)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(coordinator.recentEvents.prefix(7)) { item in
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(item.summary)
                                    .font(.caption.weight(.medium))
                                Text(item.details)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(item.zoneName)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Divider()
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(width: 310, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.secondary.opacity(0.2)))
    }
}
