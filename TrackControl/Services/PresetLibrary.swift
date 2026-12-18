//
//  PresetLibrary.swift
//  TrackControl
//

import Foundation

public struct PresetDefinition: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var name: String
    public var summary: String
    public var isBuiltIn: Bool
    public var configuration: TrackControlConfiguration

    public init(
        id: UUID = UUID(),
        name: String,
        summary: String,
        isBuiltIn: Bool,
        configuration: TrackControlConfiguration
    ) {
        self.id = id
        self.name = name
        self.summary = summary
        self.isBuiltIn = isBuiltIn
        self.configuration = configuration
    }
}

public enum PresetApplyMode: String, CaseIterable, Sendable {
    case replace = "Replace Current Configuration"
    case merge = "Merge Into Current Configuration"
}

public final class PresetLibraryService: @unchecked Sendable {
    private let presetsURL: URL
    private let configurationStore: ConfigurationStore

    public init(directoryURL: URL? = nil, configurationStore: ConfigurationStore = ConfigurationStore()) {
        let baseDir: URL
        if let directoryURL {
            baseDir = directoryURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            baseDir = appSupport.appendingPathComponent("TrackControl", isDirectory: true)
        }
        self.presetsURL = baseDir.appendingPathComponent("presets.json")
        self.configurationStore = configurationStore
    }

    public func builtInPresets() -> [PresetDefinition] {
        let zones = ZoneEngine.makeDefaultZones()
        let pID = ConfigurationStore.globalDefaultProfileID
        let global = AppProfile(id: pID, name: "Global Default", isEnabled: true, isGlobalDefault: true)
        let cont = ContinuousSettings(isEnabled: true, stepSize: 0.05, movementThreshold: 0.025, rateLimitSeconds: 0.05)

        // 1. Default
        let defaultCfg = configurationStore.defaultConfiguration()

        // 2. Developer
        let devMappings = [
            GestureMapping(name: "Top-Left Open Terminal", zoneID: ZoneEngine.topLeftID, gestureType: .doubleTap, actionReference: ActionReference(actionTypeID: "app.open_terminal"), profileID: pID),
            GestureMapping(name: "Top-Right Snap Right", zoneID: ZoneEngine.topRightID, gestureType: .doubleTap, actionReference: ActionReference(actionTypeID: "window.snap_right"), profileID: pID),
            GestureMapping(name: "Top-Left Snap Left", zoneID: ZoneEngine.topLeftID, gestureType: .singleClick, actionReference: ActionReference(actionTypeID: "window.snap_left"), profileID: pID),
            GestureMapping(name: "Top Edge Previous Tab", zoneID: ZoneEngine.topEdgeID, gestureType: .pressAndSwipeLeft, actionReference: ActionReference(actionTypeID: "browser.previous_tab"), profileID: pID),
            GestureMapping(name: "Top Edge Next Tab", zoneID: ZoneEngine.topEdgeID, gestureType: .pressAndSwipeRight, actionReference: ActionReference(actionTypeID: "browser.next_tab"), profileID: pID),
            GestureMapping(name: "Right Edge Volume Up", zoneID: ZoneEngine.rightEdgeID, gestureType: .pressAndSwipeUp, actionReference: ActionReference(actionTypeID: "audio.volume.up"), profileID: pID, continuousSettings: cont),
            GestureMapping(name: "Right Edge Volume Down", zoneID: ZoneEngine.rightEdgeID, gestureType: .pressAndSwipeDown, actionReference: ActionReference(actionTypeID: "audio.volume.down"), profileID: pID, continuousSettings: cont),
            GestureMapping(name: "Left Edge Copy", zoneID: ZoneEngine.leftEdgeID, gestureType: .doubleTap, actionReference: ActionReference(actionTypeID: "productivity.copy"), profileID: pID),
            GestureMapping(name: "Bottom Edge Paste", zoneID: ZoneEngine.bottomEdgeID, gestureType: .doubleTap, actionReference: ActionReference(actionTypeID: "productivity.paste"), profileID: pID)
        ]

        // 3. Productivity
        let prodMappings = [
            GestureMapping(name: "Top-Left Maximize Window", zoneID: ZoneEngine.topLeftID, gestureType: .doubleTap, actionReference: ActionReference(actionTypeID: "window.maximize"), profileID: pID),
            GestureMapping(name: "Top-Right Center Window", zoneID: ZoneEngine.topRightID, gestureType: .doubleTap, actionReference: ActionReference(actionTypeID: "window.center"), profileID: pID),
            GestureMapping(name: "Left Edge Snap Left", zoneID: ZoneEngine.leftEdgeID, gestureType: .doubleTap, actionReference: ActionReference(actionTypeID: "window.snap_left"), profileID: pID),
            GestureMapping(name: "Right Edge Snap Right", zoneID: ZoneEngine.rightEdgeID, gestureType: .doubleTap, actionReference: ActionReference(actionTypeID: "window.snap_right"), profileID: pID),
            GestureMapping(name: "Top Edge Mission Control", zoneID: ZoneEngine.topEdgeID, gestureType: .doubleTap, actionReference: ActionReference(actionTypeID: "spaces.mission_control"), profileID: pID),
            GestureMapping(name: "Bottom Edge Show Desktop", zoneID: ZoneEngine.bottomEdgeID, gestureType: .doubleTap, actionReference: ActionReference(actionTypeID: "spaces.show_desktop"), profileID: pID),
            GestureMapping(name: "Bottom-Left Undo", zoneID: ZoneEngine.bottomLeftID, gestureType: .doubleTap, actionReference: ActionReference(actionTypeID: "productivity.undo"), profileID: pID),
            GestureMapping(name: "Bottom-Right Redo", zoneID: ZoneEngine.bottomRightID, gestureType: .doubleTap, actionReference: ActionReference(actionTypeID: "productivity.redo"), profileID: pID)
        ]

        // 4. Presentation
        let presMappings = [
            GestureMapping(name: "Right Edge Next Slide", zoneID: ZoneEngine.rightEdgeID, gestureType: .singleTap, actionReference: ActionReference(actionTypeID: "presentation.next_slide"), profileID: pID),
            GestureMapping(name: "Left Edge Previous Slide", zoneID: ZoneEngine.leftEdgeID, gestureType: .singleTap, actionReference: ActionReference(actionTypeID: "presentation.previous_slide"), profileID: pID),
            GestureMapping(name: "Top-Right Start Presentation", zoneID: ZoneEngine.topRightID, gestureType: .doubleTap, actionReference: ActionReference(actionTypeID: "presentation.start"), profileID: pID),
            GestureMapping(name: "Top-Left End Presentation", zoneID: ZoneEngine.topLeftID, gestureType: .doubleTap, actionReference: ActionReference(actionTypeID: "presentation.end"), profileID: pID),
            GestureMapping(name: "Right Edge Volume Up", zoneID: ZoneEngine.rightEdgeID, gestureType: .pressAndSwipeUp, actionReference: ActionReference(actionTypeID: "audio.volume.up"), profileID: pID, continuousSettings: cont),
            GestureMapping(name: "Right Edge Volume Down", zoneID: ZoneEngine.rightEdgeID, gestureType: .pressAndSwipeDown, actionReference: ActionReference(actionTypeID: "audio.volume.down"), profileID: pID, continuousSettings: cont)
        ]

        // 5. Media
        let mediaMappings = [
            GestureMapping(name: "Top Edge Play / Pause", zoneID: ZoneEngine.topEdgeID, gestureType: .doubleTap, actionReference: ActionReference(actionTypeID: "media.toggle"), profileID: pID),
            GestureMapping(name: "Top Edge Next Track", zoneID: ZoneEngine.topEdgeID, gestureType: .pressAndSwipeRight, actionReference: ActionReference(actionTypeID: "media.next"), profileID: pID),
            GestureMapping(name: "Top Edge Previous Track", zoneID: ZoneEngine.topEdgeID, gestureType: .pressAndSwipeLeft, actionReference: ActionReference(actionTypeID: "media.previous"), profileID: pID),
            GestureMapping(name: "Right Edge Volume Up", zoneID: ZoneEngine.rightEdgeID, gestureType: .pressAndSwipeUp, actionReference: ActionReference(actionTypeID: "audio.volume.up"), profileID: pID, continuousSettings: cont),
            GestureMapping(name: "Right Edge Volume Down", zoneID: ZoneEngine.rightEdgeID, gestureType: .pressAndSwipeDown, actionReference: ActionReference(actionTypeID: "audio.volume.down"), profileID: pID, continuousSettings: cont),
            GestureMapping(name: "Bottom-Right Toggle Mute", zoneID: ZoneEngine.bottomRightID, gestureType: .doubleTap, actionReference: ActionReference(actionTypeID: "audio.mute.toggle"), profileID: pID),
            GestureMapping(name: "Top-Right Toggle Fullscreen", zoneID: ZoneEngine.topRightID, gestureType: .doubleTap, actionReference: ActionReference(actionTypeID: "window.fullscreen"), profileID: pID)
        ]

        // 6. Minimal
        let minimalMappings = [
            GestureMapping(name: "Right Edge Volume Up", zoneID: ZoneEngine.rightEdgeID, gestureType: .pressAndSwipeUp, actionReference: ActionReference(actionTypeID: "audio.volume.up"), profileID: pID, continuousSettings: cont),
            GestureMapping(name: "Right Edge Volume Down", zoneID: ZoneEngine.rightEdgeID, gestureType: .pressAndSwipeDown, actionReference: ActionReference(actionTypeID: "audio.volume.down"), profileID: pID, continuousSettings: cont),
            GestureMapping(name: "Left Edge Brightness Up", zoneID: ZoneEngine.leftEdgeID, gestureType: .pressAndSwipeUp, actionReference: ActionReference(actionTypeID: "display.brightness.up"), profileID: pID, continuousSettings: cont),
            GestureMapping(name: "Left Edge Brightness Down", zoneID: ZoneEngine.leftEdgeID, gestureType: .pressAndSwipeDown, actionReference: ActionReference(actionTypeID: "display.brightness.down"), profileID: pID, continuousSettings: cont)
        ]

        // 7. Empty Configuration
        let emptyCfg = TrackControlConfiguration(zones: zones, mappings: [], profiles: [global])

        return [
            PresetDefinition(
                id: UUID(uuidString: "30000000-0000-4000-8000-000000000001")!,
                name: "Default",
                summary: "Balanced 9-zone preset with volume, brightness, media, screenshots, and Spaces (disruptive actions disabled).",
                isBuiltIn: true,
                configuration: defaultCfg
            ),
            PresetDefinition(
                id: UUID(uuidString: "30000000-0000-4000-8000-000000000002")!,
                name: "Developer",
                summary: "Terminal launch, window snapping, browser tabs, copy/paste, and continuous volume.",
                isBuiltIn: true,
                configuration: TrackControlConfiguration(zones: zones, mappings: devMappings, profiles: [global])
            ),
            PresetDefinition(
                id: UUID(uuidString: "30000000-0000-4000-8000-000000000003")!,
                name: "Productivity",
                summary: "Window snapping, maximize/center, Mission Control, Show Desktop, and Undo/Redo.",
                isBuiltIn: true,
                configuration: TrackControlConfiguration(zones: zones, mappings: prodMappings, profiles: [global])
            ),
            PresetDefinition(
                id: UUID(uuidString: "30000000-0000-4000-8000-000000000004")!,
                name: "Presentation",
                summary: "One-tap next/previous slide on side edges, start/end slideshow in top corners, and volume control.",
                isBuiltIn: true,
                configuration: TrackControlConfiguration(zones: zones, mappings: presMappings, profiles: [global])
            ),
            PresetDefinition(
                id: UUID(uuidString: "30000000-0000-4000-8000-000000000005")!,
                name: "Media",
                summary: "Play/pause, next/previous track, continuous volume, mute toggle, and fullscreen.",
                isBuiltIn: true,
                configuration: TrackControlConfiguration(zones: zones, mappings: mediaMappings, profiles: [global])
            ),
            PresetDefinition(
                id: UUID(uuidString: "30000000-0000-4000-8000-000000000006")!,
                name: "Minimal",
                summary: "Lightweight edge volume and brightness sliders only; everything else left native.",
                isBuiltIn: true,
                configuration: TrackControlConfiguration(zones: zones, mappings: minimalMappings, profiles: [global])
            ),
            PresetDefinition(
                id: UUID(uuidString: "30000000-0000-4000-8000-000000000007")!,
                name: "Empty Configuration",
                summary: "Clean 9-zone grid with zero gesture mappings so you can configure from scratch.",
                isBuiltIn: true,
                configuration: emptyCfg
            )
        ]
    }

    public func loadCustomPresets() -> [PresetDefinition] {
        guard let data = try? Data(contentsOf: presetsURL),
              let decoded = try? JSONDecoder().decode([PresetDefinition].self, from: data) else {
            return []
        }
        return decoded
    }

    public func saveCustomPresets(_ presets: [PresetDefinition]) throws {
        let dir = presetsURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(presets.filter { !$0.isBuiltIn })
        try data.write(to: presetsURL, options: [.atomic])
    }

    public func merge(presetConfig: TrackControlConfiguration, into current: TrackControlConfiguration) -> TrackControlConfiguration {
        var merged = current
        var existingZoneIDs = Set(merged.zones.map(\.id))
        for zone in presetConfig.zones where !existingZoneIDs.contains(zone.id) {
            merged.zones.append(zone)
            existingZoneIDs.insert(zone.id)
        }

        var existingProfileIDs = Set(merged.profiles.map(\.id))
        for prof in presetConfig.profiles where !existingProfileIDs.contains(prof.id) {
            var copy = prof
            copy.isGlobalDefault = false
            merged.profiles.append(copy)
            existingProfileIDs.insert(copy.id)
        }

        let existingMappingIDs = Set(merged.mappings.map(\.id))
        for mapping in presetConfig.mappings {
            var m = mapping
            if existingMappingIDs.contains(m.id) {
                m = GestureMapping(
                    name: m.name,
                    zoneID: m.zoneID,
                    gestureType: m.gestureType,
                    fingerCount: m.fingerCount,
                    modifiers: m.modifiers,
                    parameters: m.parameters,
                    actionReference: m.actionReference,
                    isEnabled: m.isEnabled,
                    priority: m.priority,
                    profileID: existingProfileIDs.contains(m.profileID) ? m.profileID : (merged.profiles.first(where: \.isGlobalDefault)?.id ?? m.profileID),
                    applicationScope: m.applicationScope,
                    cooldown: m.cooldown,
                    continuousSettings: m.continuousSettings,
                    interceptionPolicy: m.interceptionPolicy,
                    feedbackPreferences: m.feedbackPreferences
                )
            }
            merged.mappings.append(m)
        }
        return merged
    }
}
