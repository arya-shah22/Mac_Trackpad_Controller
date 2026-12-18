//
//  TrackpadEditorView.swift
//  TrackControl
//

import SwiftUI

public struct TrackpadEditorView: View {
    @Bindable var coordinator: EngineCoordinator
    @State private var selectedZoneID: UUID?
    @State private var isDrawMode = false
    @State private var drawOrigin: NormalizedPoint?
    @State private var drawCurrent: NormalizedPoint?
    @State private var draggingZoneStart: TrackpadZone?
    @State private var resizingZoneStart: TrackpadZone?
    @State private var validationMessage: String?

    public init(coordinator: EngineCoordinator) {
        self.coordinator = coordinator
    }

    private var selectedZone: TrackpadZone? {
        coordinator.configuration.zones.first { $0.id == selectedZoneID }
            ?? coordinator.configuration.zones.first
    }

    public var body: some View {
        HStack(spacing: 0) {
            // Canvas side
            VStack(alignment: .leading, spacing: 12) {
                toolbarHeader
                editorCanvas
                overlapSummaryBar
            }
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            Divider()

            // Zone Inspector
            zoneInspector
                .frame(width: 320)
                .padding(16)
        }
        .onAppear {
            if selectedZoneID == nil {
                selectedZoneID = coordinator.configuration.zones.first?.id
            }
        }
    }

    private var toolbarHeader: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Trackpad Editor")
                    .font(.title2.weight(.semibold))
                Text("Select, draw, drag, or resize rectangular zones. Live touch and physical click regions update immediately.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            HStack(spacing: 8) {
                Toggle(isOn: $isDrawMode) {
                    Label("Draw Zone", systemImage: "rectangle.badge.plus")
                }
                .toggleStyle(.button)

                Button("Reset Defaults") {
                    coordinator.resetAllZonesToDefault()
                    selectedZoneID = coordinator.configuration.zones.first?.id
                }
            }
        }
    }

    private var editorCanvas: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height

            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Color.secondary.opacity(0.35), lineWidth: 1.5)
                    )

                // Existing zones
                ForEach(coordinator.configuration.zones.sorted(by: { $0.priority < $1.priority })) { zone in
                    let isSelected = (zone.id == selectedZone?.id)
                    let isClicked = (coordinator.lastPhysicalClick?.zoneID == zone.id)
                    let isTouched = (coordinator.currentZone?.id == zone.id)
                    let zw = max(12, zone.width * w)
                    let zh = max(12, zone.height * h)
                    let zx = zone.x * w
                    let zy = zone.y * h

                    ZStack(alignment: .bottomTrailing) {
                        Rectangle()
                            .fill(zoneFill(zone: zone, isSelected: isSelected, isClicked: isClicked, isTouched: isTouched))
                        Rectangle()
                            .strokeBorder(
                                isSelected ? Color.accentColor : (isClicked ? Color.orange : Color.secondary.opacity(0.4)),
                                style: StrokeStyle(lineWidth: isSelected ? 2.4 : 1.0, dash: zone.isEnabled ? [] : [4, 3])
                            )

                        VStack(spacing: 2) {
                            Text(zone.name)
                                .font(.caption.weight(isSelected ? .semibold : .medium))
                                .lineLimit(2)
                                .minimumScaleFactor(0.7)
                                .multilineTextAlignment(.center)
                            Text("P\(zone.priority)")
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        .padding(4)
                        .background(
                            RoundedRectangle(cornerRadius: 4)
                                .fill(Color(nsColor: .controlBackgroundColor).opacity(isClicked ? 0.72 : 0.0))
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(4)

                        // Bottom-right resize handle on selected zone
                        if isSelected && !isDrawMode {
                            Circle()
                                .fill(Color.accentColor)
                                .frame(width: 12, height: 12)
                                .padding(3)
                                .gesture(
                                    DragGesture()
                                        .onChanged { value in
                                            if resizingZoneStart == nil { resizingZoneStart = zone }
                                            guard let base = resizingZoneStart else { return }
                                            let newW = min(max(0.05, base.width + value.translation.width / w), 1.0 - base.x)
                                            let newH = min(max(0.05, base.height + value.translation.height / h), 1.0 - base.y)
                                            updateZoneBounds(id: base.id, x: base.x, y: base.y, width: newW, height: newH, commitUndo: false)
                                        }
                                        .onEnded { _ in
                                            resizingZoneStart = nil
                                        }
                                )
                        }
                    }
                    .frame(width: zw, height: zh)
                    .offset(x: zx, y: zy)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        selectedZoneID = zone.id
                    }
                    .zIndex(isClicked ? 2 : 0)
                    .gesture(
                        DragGesture()
                            .onChanged { value in
                                guard !isDrawMode else { return }
                                selectedZoneID = zone.id
                                if draggingZoneStart == nil { draggingZoneStart = zone }
                                guard let base = draggingZoneStart else { return }
                                let newX = min(max(0.0, base.x + value.translation.width / w), 1.0 - base.width)
                                let newY = min(max(0.0, base.y + value.translation.height / h), 1.0 - base.height)
                                updateZoneBounds(id: base.id, x: newX, y: newY, width: base.width, height: base.height, commitUndo: false)
                            }
                            .onEnded { _ in
                                draggingZoneStart = nil
                            }
                    )
                }

                // Live finger indicators & click marker (rendered cleanly behind clicked zone labels)
                if let click = coordinator.lastPhysicalClick {
                    Circle()
                        .stroke(Color.accentColor.opacity(0.65), lineWidth: 1.8)
                        .frame(width: 22, height: 22)
                        .position(x: click.location.x * w, y: click.location.y * h)
                        .zIndex(0.5)
                        .allowsHitTesting(false)
                }
                ForEach(coordinator.activeContacts) { c in
                    Circle()
                        .fill(Color.teal.opacity(0.6))
                        .frame(width: 18, height: 18)
                        .position(x: c.position.x * w, y: c.position.y * h)
                        .allowsHitTesting(false)
                }

                // Drawing preview overlay
                if isDrawMode {
                    Color.clear
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 2)
                                .onChanged { value in
                                    let p = NormalizedPoint(x: value.location.x / w, y: value.location.y / h).clamped()
                                    if drawOrigin == nil {
                                        drawOrigin = NormalizedPoint(x: value.startLocation.x / w, y: value.startLocation.y / h).clamped()
                                    }
                                    drawCurrent = p
                                }
                                .onEnded { _ in
                                    if let a = drawOrigin, let b = drawCurrent {
                                        let rx = min(a.x, b.x)
                                        let ry = min(a.y, b.y)
                                        let rw = max(0.05, abs(b.x - a.x))
                                        let rh = max(0.05, abs(b.y - a.y))
                                        let newZone = TrackpadZone(
                                            name: "Custom Zone \(coordinator.configuration.zones.count + 1)",
                                            x: min(rx, 0.95),
                                            y: min(ry, 0.95),
                                            width: min(rw, 1.0 - min(rx, 0.95)),
                                            height: min(rh, 1.0 - min(ry, 0.95)),
                                            priority: 25,
                                            role: .custom
                                        )
                                        if coordinator.mutateConfiguration({ $0.zones.append(newZone) }) {
                                            selectedZoneID = newZone.id
                                            validationMessage = nil
                                        }
                                    }
                                    drawOrigin = nil
                                    drawCurrent = nil
                                    isDrawMode = false
                                }
                        )

                    if let a = drawOrigin, let b = drawCurrent {
                        let rx = min(a.x, b.x) * w
                        let ry = min(a.y, b.y) * h
                        let rw = abs(b.x - a.x) * w
                        let rh = abs(b.y - a.y) * h
                        Rectangle()
                            .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [5, 3]))
                            .background(Color.accentColor.opacity(0.15))
                            .frame(width: rw, height: rh)
                            .offset(x: rx, y: ry)
                            .allowsHitTesting(false)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .aspectRatio(1.6, contentMode: .fit)
        .frame(maxWidth: 640)
    }

    private var overlapSummaryBar: some View {
        let overlaps = coordinator.zoneEngine.overlappingZonePairs(in: coordinator.configuration.zones)
        return HStack {
            if overlaps.isEmpty {
                Label("No overlapping zones detected.", systemImage: "checkmark.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Label("\(overlaps.count) overlapping zone pair(s) — resolved by highest priority, then smallest area.", systemImage: "square.on.square")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            Spacer()
            if let click = coordinator.lastPhysicalClick {
                Text("Clicked: \(click.zoneName)")
                    .font(.caption.weight(.medium))
            }
        }
    }

    @ViewBuilder
    private var zoneInspector: some View {
        if let zone = selectedZone {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Zone Inspector")
                        .font(.headline)

                    if let validationMessage {
                        Text(validationMessage)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }

                    TextField("Name", text: Binding(
                        get: { zone.name },
                        set: { newVal in
                            updateZone(zone.id) { $0.name = newVal }
                        }
                    ))
                    .textFieldStyle(.roundedBorder)

                    Toggle("Zone Enabled", isOn: Binding(
                        get: { zone.isEnabled },
                        set: { val in updateZone(zone.id) { $0.isEnabled = val } }
                    ))

                    Stepper("Priority: \(zone.priority)", value: Binding(
                        get: { zone.priority },
                        set: { val in updateZone(zone.id) { $0.priority = val } }
                    ), in: 1...100)

                    Toggle("Preserve Native Trackpad Default", isOn: Binding(
                        get: { zone.preservesNativeBehaviorByDefault },
                        set: { val in updateZone(zone.id) { $0.preservesNativeBehaviorByDefault = val } }
                    ))

                    Divider()
                    Text("Normalized Coordinates (0.0–1.0)")
                        .font(.subheadline.weight(.medium))

                    coordRow("X", value: zone.x) { val in
                        updateZoneBounds(id: zone.id, x: val, y: zone.y, width: min(zone.width, 1.0 - val), height: zone.height, commitUndo: true)
                    }
                    coordRow("Y", value: zone.y) { val in
                        updateZoneBounds(id: zone.id, x: zone.x, y: val, width: zone.width, height: min(zone.height, 1.0 - val), commitUndo: true)
                    }
                    coordRow("Width", value: zone.width, minVal: 0.02, maxVal: 1.0 - zone.x) { val in
                        updateZoneBounds(id: zone.id, x: zone.x, y: zone.y, width: val, height: zone.height, commitUndo: true)
                    }
                    coordRow("Height", value: zone.height, minVal: 0.02, maxVal: 1.0 - zone.y) { val in
                        updateZoneBounds(id: zone.id, x: zone.x, y: zone.y, width: zone.width, height: val, commitUndo: true)
                    }

                    Divider()
                    HStack {
                        Button("Duplicate") {
                            let copy = TrackpadZone(
                                name: "\(zone.name) Copy",
                                x: min(zone.x + 0.04, 1.0 - zone.width),
                                y: min(zone.y + 0.04, 1.0 - zone.height),
                                width: zone.width,
                                height: zone.height,
                                isEnabled: zone.isEnabled,
                                priority: zone.priority + 1,
                                colorHex: zone.colorHex,
                                role: .custom
                            )
                            if coordinator.mutateConfiguration({ $0.zones.append(copy) }) {
                                selectedZoneID = copy.id
                            }
                        }
                        Spacer()
                        Button("Delete", role: .destructive) {
                            let target = zone.id
                            coordinator.mutateConfiguration { cfg in
                                cfg.zones.removeAll { $0.id == target }
                                cfg.mappings.removeAll { $0.zoneID == target }
                            }
                            selectedZoneID = coordinator.configuration.zones.first?.id
                        }
                        .disabled(coordinator.configuration.zones.count <= 1)
                    }
                }
            }
        } else {
            Text("Select a zone to inspect.")
                .foregroundStyle(.secondary)
        }
    }

    private func coordRow(_ label: String, value: Double, minVal: Double = 0.0, maxVal: Double = 0.98, onChange: @escaping (Double) -> Void) -> some View {
        HStack {
            Text(label)
                .font(.caption)
                .frame(width: 44, alignment: .leading)
            Slider(value: Binding(
                get: { value },
                set: { onChange($0) }
            ), in: minVal...max(minVal + 0.01, maxVal))
            Text(String(format: "%.2f", value))
                .font(.caption.monospacedDigit())
                .frame(width: 36, alignment: .trailing)
        }
    }

    private func zoneFill(zone: TrackpadZone, isSelected: Bool, isClicked: Bool, isTouched: Bool) -> Color {
        if !zone.isEnabled { return Color.secondary.opacity(0.06) }
        if isClicked { return Color.orange.opacity(0.24) }
        if isSelected { return Color.accentColor.opacity(0.22) }
        if isTouched { return Color.teal.opacity(0.20) }
        return zone.preservesNativeBehaviorByDefault ? Color.gray.opacity(0.08) : Color.blue.opacity(0.09)
    }

    private func updateZone(_ id: UUID, _ mutate: (inout TrackpadZone) -> Void) {
        let ok = coordinator.mutateConfiguration { cfg in
            if let idx = cfg.zones.firstIndex(where: { $0.id == id }) {
                mutate(&cfg.zones[idx])
            }
        }
        validationMessage = ok ? nil : coordinator.configurationNotice
    }

    private func updateZoneBounds(id: UUID, x: Double, y: Double, width: Double, height: Double, commitUndo: Bool) {
        let ok = coordinator.mutateConfiguration(recordUndo: commitUndo) { cfg in
            if let idx = cfg.zones.firstIndex(where: { $0.id == id }) {
                cfg.zones[idx].x = x
                cfg.zones[idx].y = y
                cfg.zones[idx].width = width
                cfg.zones[idx].height = height
            }
        }
        validationMessage = ok ? nil : coordinator.configurationNotice
    }
}
