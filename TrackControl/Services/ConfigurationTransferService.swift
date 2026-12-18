//
//  ConfigurationTransferService.swift
//  TrackControl
//

import Foundation

public enum ExportScopeKind: String, Codable, CaseIterable, Sendable {
    case completeConfiguration
    case profile
    case selectedMappings
    case customZones
    case automations
    case customPreset
}

public struct TrackControlExportPackage: Codable, Equatable, Sendable {
    public static let currentExportVersion = 1

    public let exportSchemaVersion: Int
    public let exportedAt: Date
    public let appVersion: String
    public let scope: ExportScopeKind
    public var configuration: TrackControlConfiguration?
    public var profiles: [AppProfile]
    public var zones: [TrackpadZone]
    public var mappings: [GestureMapping]
    public var automations: [AutomationSequence]
    public var actionDefinitions: [ActionDefinition]
    public var preset: PresetDefinition?

    public init(
        exportSchemaVersion: Int = TrackControlExportPackage.currentExportVersion,
        exportedAt: Date = Date(),
        appVersion: String = "1.0.0",
        scope: ExportScopeKind,
        configuration: TrackControlConfiguration? = nil,
        profiles: [AppProfile] = [],
        zones: [TrackpadZone] = [],
        mappings: [GestureMapping] = [],
        automations: [AutomationSequence] = [],
        actionDefinitions: [ActionDefinition] = [],
        preset: PresetDefinition? = nil
    ) {
        self.exportSchemaVersion = exportSchemaVersion
        self.exportedAt = exportedAt
        self.appVersion = appVersion
        self.scope = scope
        self.configuration = configuration
        self.profiles = profiles
        self.zones = zones
        self.mappings = mappings
        self.automations = automations
        self.actionDefinitions = actionDefinitions
        self.preset = preset
    }
}

public struct ImportPreviewReport: Equatable, Sendable {
    public let package: TrackControlExportPackage
    public let sanitizedConfiguration: TrackControlConfiguration
    public let duplicateIDsRegenerated: Int
    public let quarantinedScriptOrDisruptiveCount: Int
    public let missingReferenceWarnings: [String]
    public let conflicts: [ConfigurationConflict]
}

public enum ConfigurationTransferError: Error, LocalizedError, Sendable {
    case unsupportedExportVersion(Int)
    case malformedPackage(String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedExportVersion(let v):
            return "Unsupported export package schema version \(v)."
        case .malformedPackage(let msg):
            return msg
        }
    }
}

/// Handles versioned JSON export/import with schema checks, ID collision recovery,
/// missing-reference checks, conflict preview, and strict security quarantine of imported scripts/disruptive actions.
public final class ConfigurationTransferService: Sendable {
    private let zoneEngine = ZoneEngine()
    private let conflictDetector = ConflictDetector()

    private static let quarantinedActionPrefixes = [
        "developer.shell_script",
        "developer.applescript",
        "developer.shortcut",
        "developer.command",
        "system.sleep",
        "system.restart",
        "system.shutdown",
        "system.lock_screen"
    ]

    public init() {}

    public func encodeExportPackage(_ package: TrackControlExportPackage) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(package)
    }

    public func makeCompleteExport(from config: TrackControlConfiguration) -> TrackControlExportPackage {
        TrackControlExportPackage(
            scope: .completeConfiguration,
            configuration: config,
            profiles: config.profiles,
            zones: config.zones,
            mappings: config.mappings,
            automations: config.automations,
            actionDefinitions: config.actionDefinitions
        )
    }

    public func previewImport(
        data: Data,
        into current: TrackControlConfiguration,
        mode: PresetApplyMode,
        actionRegistry: ActionRegistry,
        hardwareStatus: TrackpadHardwareStatus,
        permissionStatus: PermissionStatus
    ) throws -> ImportPreviewReport {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let pkg: TrackControlExportPackage
        do {
            pkg = try decoder.decode(TrackControlExportPackage.self, from: data)
        } catch {
            throw ConfigurationTransferError.malformedPackage("Invalid TrackControl JSON package: \(error.localizedDescription)")
        }

        if pkg.exportSchemaVersion <= 0 || pkg.exportSchemaVersion > TrackControlExportPackage.currentExportVersion {
            throw ConfigurationTransferError.unsupportedExportVersion(pkg.exportSchemaVersion)
        }

        let incomingZones = pkg.configuration?.zones ?? pkg.zones
        let incomingProfiles = pkg.configuration?.profiles ?? pkg.profiles
        let incomingMappings = pkg.configuration?.mappings ?? pkg.mappings
        let incomingAutomations = pkg.configuration?.automations ?? pkg.automations
        let incomingDefs = pkg.configuration?.actionDefinitions ?? pkg.actionDefinitions

        for z in incomingZones {
            try zoneEngine.validate(zone: z)
        }

        var missingWarnings: [String] = []
        var dupCount = 0
        var quarantineCount = 0
        var importedOrReplacedMappingIDs = Set<UUID>()

        var resultConfig: TrackControlConfiguration
        if mode == .replace, var full = pkg.configuration {
            if !full.profiles.contains(where: \.isGlobalDefault) {
                full.profiles.insert(
                    AppProfile(id: ConfigurationStore.globalDefaultProfileID, name: "Global Default", isEnabled: true, isGlobalDefault: true),
                    at: 0
                )
            }
            importedOrReplacedMappingIDs = Set(full.mappings.map(\.id))
            resultConfig = full
        } else {
            resultConfig = current
            var existingZoneIDs = Set(resultConfig.zones.map(\.id))
            var zoneRemap: [UUID: UUID] = [:]
            for z in incomingZones {
                if existingZoneIDs.contains(z.id) {
                    if resultConfig.zones.contains(where: { $0.id == z.id && $0.name == z.name }) {
                        zoneRemap[z.id] = z.id
                    } else {
                        let newID = UUID()
                        dupCount += 1
                        zoneRemap[z.id] = newID
                        resultConfig.zones.append(
                            TrackpadZone(
                                id: newID, name: "\(z.name) (Imported)",
                                x: z.x, y: z.y, width: z.width, height: z.height,
                                isEnabled: z.isEnabled, priority: z.priority, colorHex: z.colorHex, role: z.role
                            )
                        )
                        existingZoneIDs.insert(newID)
                    }
                } else {
                    zoneRemap[z.id] = z.id
                    resultConfig.zones.append(z)
                    existingZoneIDs.insert(z.id)
                }
            }

            var existingProfIDs = Set(resultConfig.profiles.map(\.id))
            var profRemap: [UUID: UUID] = [:]
            for p in incomingProfiles {
                if existingProfIDs.contains(p.id) {
                    profRemap[p.id] = p.id
                } else {
                    var copy = p
                    copy.isGlobalDefault = false
                    profRemap[p.id] = copy.id
                    resultConfig.profiles.append(copy)
                    existingProfIDs.insert(copy.id)
                }
            }

            let existingMapIDs = Set(resultConfig.mappings.map(\.id))
            for m in incomingMappings {
                let targetZoneID = zoneRemap[m.zoneID] ?? m.zoneID
                let targetProfID = profRemap[m.profileID] ?? (resultConfig.profiles.first(where: \.isGlobalDefault)?.id ?? m.profileID)
                if !existingZoneIDs.contains(targetZoneID) {
                    missingWarnings.append("Imported mapping '\(m.name)' references missing zone \(m.zoneID.uuidString) (skipped).")
                    continue
                }
                let finalID: UUID
                if existingMapIDs.contains(m.id) {
                    finalID = UUID()
                    dupCount += 1
                } else {
                    finalID = m.id
                }
                let copy = GestureMapping(
                    id: finalID, name: m.name, zoneID: targetZoneID, gestureType: m.gestureType,
                    fingerCount: m.fingerCount, modifiers: m.modifiers, parameters: m.parameters,
                    actionReference: m.actionReference, isEnabled: m.isEnabled, priority: m.priority,
                    profileID: targetProfID, applicationScope: m.applicationScope, cooldown: m.cooldown,
                    continuousSettings: m.continuousSettings, interceptionPolicy: m.interceptionPolicy,
                    feedbackPreferences: m.feedbackPreferences
                )
                resultConfig.mappings.append(copy)
                importedOrReplacedMappingIDs.insert(finalID)
            }

            let existingAutoIDs = Set(resultConfig.automations.map(\.id))
            for a in incomingAutomations {
                let finalID = existingAutoIDs.contains(a.id) ? UUID() : a.id
                if finalID != a.id { dupCount += 1 }
                resultConfig.automations.append(
                    AutomationSequence(id: finalID, name: a.name, steps: a.steps, errorPolicy: a.errorPolicy, timeoutSeconds: a.timeoutSeconds)
                )
            }

            for d in incomingDefs {
                if d.isUserAuthorized {
                    quarantineCount += 1
                }
                resultConfig.actionDefinitions.append(
                    ActionDefinition(name: d.name, actionTypeID: d.actionTypeID, parameters: d.parameters, isUserAuthorized: false)
                )
            }
        }

        // Security quarantine: NEVER allow imported scripts, automation script steps, or disruptive mappings to auto-run
        if mode == .replace {
            for idx in resultConfig.actionDefinitions.indices where resultConfig.actionDefinitions[idx].isUserAuthorized {
                resultConfig.actionDefinitions[idx].isUserAuthorized = false
                quarantineCount += 1
            }
        }

        for idx in resultConfig.mappings.indices {
            let m = resultConfig.mappings[idx]
            if importedOrReplacedMappingIDs.contains(m.id) && Self.quarantinedActionPrefixes.contains(m.actionReference.actionTypeID) {
                if resultConfig.mappings[idx].isEnabled || resultConfig.mappings[idx].actionReference.parameters["authorized"] == "true" {
                    resultConfig.mappings[idx].isEnabled = false
                    resultConfig.mappings[idx].actionReference.parameters["authorized"] = "false"
                    quarantineCount += 1
                }
            }
        }

        let importedAutoIDs = Set(incomingAutomations.map(\.id))
        for aIdx in resultConfig.automations.indices {
            let isTargetAuto = (mode == .replace) || importedAutoIDs.contains(resultConfig.automations[aIdx].id) || (aIdx >= current.automations.count)
            guard isTargetAuto else { continue }
            for sIdx in resultConfig.automations[aIdx].steps.indices {
                if let ref = resultConfig.automations[aIdx].steps[sIdx].actionReference,
                   Self.quarantinedActionPrefixes.contains(ref.actionTypeID) {
                    if resultConfig.automations[aIdx].steps[sIdx].isEnabled || ref.parameters["authorized"] == "true" {
                        resultConfig.automations[aIdx].steps[sIdx].isEnabled = false
                        resultConfig.automations[aIdx].steps[sIdx].actionReference?.parameters["authorized"] = "false"
                        quarantineCount += 1
                    }
                }
            }
        }

        let conflicts = conflictDetector.detect(
            configuration: resultConfig,
            actionRegistry: actionRegistry,
            hardwareStatus: hardwareStatus,
            permissionStatus: permissionStatus
        )

        return ImportPreviewReport(
            package: pkg,
            sanitizedConfiguration: resultConfig,
            duplicateIDsRegenerated: dupCount,
            quarantinedScriptOrDisruptiveCount: quarantineCount,
            missingReferenceWarnings: missingWarnings,
            conflicts: conflicts
        )
    }
}
