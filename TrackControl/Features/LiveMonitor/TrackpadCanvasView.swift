//
//  TrackpadCanvasView.swift
//  TrackControl
//

import SwiftUI

/// Interactive trackpad surface visualizing configured zones, real-time finger contacts,
/// and distinct visual physical-click highlights showing which part/zone of the trackpad was clicked.
public struct TrackpadCanvasView: View {
    public let zones: [TrackpadZone]
    public let contacts: [RawTouchContact]
    public let currentZoneID: UUID?
    public let lastPhysicalClick: PhysicalClickEvent?
    public let isPhysicallyClickedNow: Bool
    public let selectedZoneID: UUID?
    public let onSelectZone: ((TrackpadZone) -> Void)?

    public init(
        zones: [TrackpadZone],
        contacts: [RawTouchContact] = [],
        currentZoneID: UUID? = nil,
        lastPhysicalClick: PhysicalClickEvent? = nil,
        isPhysicallyClickedNow: Bool = false,
        selectedZoneID: UUID? = nil,
        onSelectZone: ((TrackpadZone) -> Void)? = nil
    ) {
        self.zones = zones
        self.contacts = contacts
        self.currentZoneID = currentZoneID
        self.lastPhysicalClick = lastPhysicalClick
        self.isPhysicallyClickedNow = isPhysicallyClickedNow
        self.selectedZoneID = selectedZoneID
        self.onSelectZone = onSelectZone
    }

    public var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height

            ZStack(alignment: .topLeading) {
                // Physical trackpad surface container
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(
                                isPhysicallyClickedNow ? Color.accentColor : Color.secondary.opacity(0.35),
                                lineWidth: isPhysicallyClickedNow ? 2.5 : 1.25
                            )
                    )

                // Zone overlays sorted lowest priority first so higher priority renders on top
                ForEach(zones.sorted(by: { $0.priority < $1.priority })) { zone in
                    let isTouched = (zone.id == currentZoneID)
                    let isClickedZone = (lastPhysicalClick?.zoneID == zone.id)
                    let isSelected = (zone.id == selectedZoneID)
                    let baseColor = colorForZone(zone)

                    let rectW = max(8, zone.width * w)
                    let rectH = max(8, zone.height * h)
                    let rectX = zone.x * w
                    let rectY = zone.y * h

                    ZStack {
                        Rectangle()
                            .fill(fillColor(base: baseColor, isEnabled: zone.isEnabled, isTouched: isTouched, isClicked: isClickedZone))
                        Rectangle()
                            .strokeBorder(
                                borderColor(base: baseColor, isSelected: isSelected, isTouched: isTouched, isClicked: isClickedZone),
                                style: StrokeStyle(
                                    lineWidth: (isClickedZone || isSelected) ? 2.2 : (isTouched ? 1.8 : 0.8),
                                    dash: zone.isEnabled ? [] : [4, 3]
                                )
                            )

                        VStack(spacing: 2) {
                            Text(zone.name)
                                .font(.system(size: min(11, max(8.0, rectH * 0.21)), weight: (isTouched || isClickedZone) ? .semibold : .medium))
                                .foregroundStyle(zone.isEnabled ? Color.primary : Color.secondary)
                                .lineLimit(2)
                                .minimumScaleFactor(0.7)
                                .multilineTextAlignment(.center)
                            if isClickedZone {
                                Text("CLICKED")
                                    .font(.system(size: 7.5, weight: .bold))
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 1)
                                    .background(Capsule().fill(Color.accentColor))
                                    .foregroundStyle(.white)
                            }
                        }
                        .padding(3)
                        .background(
                            RoundedRectangle(cornerRadius: 4)
                                .fill(Color(nsColor: .controlBackgroundColor).opacity(isClickedZone ? 0.72 : 0.0))
                        )
                    }
                    .frame(width: rectW, height: rectH)
                    .offset(x: rectX, y: rectY)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        onSelectZone?(zone)
                    }
                    .zIndex(isClickedZone ? 2 : 0)
                    .accessibilityLabel("\(zone.name)\(isClickedZone ? ", last clicked" : "")\(isTouched ? ", active touch" : "")")
                }

                // Last physical click ring at exact normalized coordinates (subtle ring at perimeter so labels stay readable)
                if let click = lastPhysicalClick {
                    let cx = click.location.x * w
                    let cy = click.location.y * h
                    ZStack {
                        Circle()
                            .stroke(Color.accentColor.opacity(0.55), lineWidth: 1.8)
                            .frame(width: 24, height: 24)
                        Circle()
                            .fill(Color.accentColor.opacity(0.12))
                            .frame(width: 16, height: 16)
                    }
                    .position(x: cx, y: cy)
                    .zIndex(1)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }

                // Live finger contact dots
                ForEach(contacts) { contact in
                    let px = contact.position.x * w
                    let py = contact.position.y * h
                    ZStack {
                        Circle()
                            .fill(isPhysicallyClickedNow ? Color.orange.opacity(0.32) : Color.teal.opacity(0.28))
                            .frame(width: 32, height: 32)
                        Circle()
                            .strokeBorder(isPhysicallyClickedNow ? Color.orange : Color.teal, lineWidth: 2)
                            .frame(width: 22, height: 22)
                        Text("\(contact.fingerID)")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(.primary)
                    }
                    .position(x: px, y: py)
                    .allowsHitTesting(false)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .aspectRatio(1.6, contentMode: .fit)
    }

    private func fillColor(base: Color, isEnabled: Bool, isTouched: Bool, isClicked: Bool) -> Color {
        if !isEnabled { return Color.secondary.opacity(0.05) }
        if isClicked { return Color.accentColor.opacity(0.26) }
        if isTouched { return base.opacity(0.22) }
        return base.opacity(0.08)
    }

    private func borderColor(base: Color, isSelected: Bool, isTouched: Bool, isClicked: Bool) -> Color {
        if isClicked { return Color.accentColor }
        if isSelected { return Color.primary }
        if isTouched { return base }
        return Color.secondary.opacity(0.28)
    }

    private func colorForZone(_ zone: TrackpadZone) -> Color {
        if zone.preservesNativeBehaviorByDefault { return .gray }
        switch zone.role {
        case .topLeftCorner, .topRightCorner, .bottomLeftCorner, .bottomRightCorner:
            return .blue
        case .leftEdge, .rightEdge:
            return .teal
        case .topEdge, .bottomEdge:
            return .indigo
        case .center:
            return .gray
        case .custom:
            return .purple
        }
    }
}
