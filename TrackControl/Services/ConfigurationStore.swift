//
//  ConfigurationStore.swift
//  TrackControl
//

import Foundation
import OSLog

public struct ConfigurationLoadOutcome: Sendable {
    public let configuration: TrackControlConfiguration
    public let recoveredFromCorruption: Bool
    public let migratedFromVersion: Int?
    public let noticeMessage: String?
}

public enum ConfigurationError: Error, LocalizedError, Sendable {
    case invalidConfiguration(String)
    case unsupportedSchemaVersion(Int)

    public var errorDescription: String? {
        switch self {
        case .invalidConfiguration(let msg): return msg
        case .unsupportedSchemaVersion(let v): return "Unsupported configuration schema version \(v)."
        }
    }
}

public final class ConfigurationStore: @unchecked Sendable {
    public static let globalDefaultProfileID = UUID(uuidString: "20000000-0000-4000-8000-000000000001")!

    private let directoryURL: URL
    private let configURL: URL
    private let backupURL: URL
    private let userDefaults: UserDefaults
    private let zoneEngine: ZoneEngine
    private let fileManager = FileManager.default
    private let lock = NSLock()

    public init(directoryURL: URL? = nil, userDefaults: UserDefaults = .standard) {
        let baseDir: URL
        if let directoryURL {
            baseDir = directoryURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            baseDir = appSupport.appendingPathComponent("TrackControl", isDirectory: true)
        }
        self.directoryURL = baseDir
        self.configURL = baseDir.appendingPathComponent("config.json")
        self.backupURL = baseDir.appendingPathComponent("config.backup.json")
        self.userDefaults = userDefaults
        self.zoneEngine = ZoneEngine()
    }

    public func defaultConfiguration() -> TrackControlConfiguration {
        let zones = ZoneEngine.makeDefaultZones(edgeWidth: 0.15, cornerSize: 0.15)
        let globalProfile = AppProfile(
            id: Self.globalDefaultProfileID,
            name: "Global Default",
            isEnabled: true,
            isGlobalDefault: true
        )
        let pID = Self.globalDefaultProfileID
        let continuous = ContinuousSettings(isEnabled: true, stepSize: 0.05, movementThreshold: 0.025, rateLimitSeconds: 0.05)

        let mappings: [GestureMapping] = [
            GestureMapping(
                name: "Top-Left Full Screenshot",
                zoneID: ZoneEngine.topLeftID, gestureType: .doubleTap,
                actionReference: ActionReference(actionTypeID: "screenshot.full"),
                isEnabled: true, profileID: pID, interceptionPolicy: .automatic
            ),
            GestureMapping(
                name: "Top-Right Next Desktop",
                zoneID: ZoneEngine.topRightID, gestureType: .doubleTap,
                actionReference: ActionReference(actionTypeID: "spaces.next"),
                isEnabled: true, profileID: pID, interceptionPolicy: .automatic
            ),
            // Disruptive defaults shipped disabled until explicitly enabled by the user
            GestureMapping(
                name: "Bottom-Left Sleep MacBook",
                zoneID: ZoneEngine.bottomLeftID, gestureType: .doubleTap,
                actionReference: ActionReference(actionTypeID: "system.sleep", parameters: ["confirmDisruptive": "true"]),
                isEnabled: false, profileID: pID, interceptionPolicy: .automatic
            ),
            GestureMapping(
                name: "Bottom-Right Lock Screen",
                zoneID: ZoneEngine.bottomRightID, gestureType: .doubleTap,
                actionReference: ActionReference(actionTypeID: "system.lock_screen", parameters: ["confirmDisruptive": "true"]),
                isEnabled: false, profileID: pID, interceptionPolicy: .automatic
            ),
            GestureMapping(
                name: "Right Edge Volume Up",
                zoneID: ZoneEngine.rightEdgeID, gestureType: .pressAndSwipeUp,
                actionReference: ActionReference(actionTypeID: "audio.volume.up"),
                isEnabled: true, profileID: pID, continuousSettings: continuous, interceptionPolicy: .automatic
            ),
            GestureMapping(
                name: "Right Edge Volume Down",
                zoneID: ZoneEngine.rightEdgeID, gestureType: .pressAndSwipeDown,
                actionReference: ActionReference(actionTypeID: "audio.volume.down"),
                isEnabled: true, profileID: pID, continuousSettings: continuous, interceptionPolicy: .automatic
            ),
            GestureMapping(
                name: "Left Edge Brightness Up",
                zoneID: ZoneEngine.leftEdgeID, gestureType: .pressAndSwipeUp,
                actionReference: ActionReference(actionTypeID: "display.brightness.up"),
                isEnabled: true, profileID: pID, continuousSettings: continuous, interceptionPolicy: .automatic
            ),
            GestureMapping(
                name: "Left Edge Brightness Down",
                zoneID: ZoneEngine.leftEdgeID, gestureType: .pressAndSwipeDown,
                actionReference: ActionReference(actionTypeID: "display.brightness.down"),
                isEnabled: true, profileID: pID, continuousSettings: continuous, interceptionPolicy: .automatic
            ),
            GestureMapping(
                name: "Left Edge Quick Screenshot",
                zoneID: ZoneEngine.leftEdgeID, gestureType: .singleTap,
                actionReference: ActionReference(actionTypeID: "screenshot.full"),
                isEnabled: true, profileID: pID, interceptionPolicy: .automatic
            ),
            GestureMapping(
                name: "Top Edge Previous Track",
                zoneID: ZoneEngine.topEdgeID, gestureType: .pressAndSwipeLeft,
                actionReference: ActionReference(actionTypeID: "media.previous"),
                isEnabled: true, profileID: pID, interceptionPolicy: .automatic
            ),
            GestureMapping(
                name: "Top Edge Next Track",
                zoneID: ZoneEngine.topEdgeID, gestureType: .pressAndSwipeRight,
                actionReference: ActionReference(actionTypeID: "media.next"),
                isEnabled: true, profileID: pID, interceptionPolicy: .automatic
            ),
            GestureMapping(
                name: "Top Edge Play / Pause",
                zoneID: ZoneEngine.topEdgeID, gestureType: .doubleTap,
                actionReference: ActionReference(actionTypeID: "media.toggle"),
                isEnabled: true, profileID: pID, interceptionPolicy: .automatic
            ),
            GestureMapping(
                name: "Bottom Edge Previous App",
                zoneID: ZoneEngine.bottomEdgeID, gestureType: .pressAndSwipeLeft,
                actionReference: ActionReference(actionTypeID: "app.previous"),
                isEnabled: true, profileID: pID, interceptionPolicy: .automatic
            ),
            GestureMapping(
                name: "Bottom Edge Next App",
                zoneID: ZoneEngine.bottomEdgeID, gestureType: .pressAndSwipeRight,
                actionReference: ActionReference(actionTypeID: "app.next"),
                isEnabled: true, profileID: pID, interceptionPolicy: .automatic
            ),
            GestureMapping(
                name: "Bottom Edge Show Desktop",
                zoneID: ZoneEngine.bottomEdgeID, gestureType: .doubleTap,
                actionReference: ActionReference(actionTypeID: "spaces.show_desktop"),
                isEnabled: true, profileID: pID, interceptionPolicy: .automatic
            )
        ]

        return TrackControlConfiguration(
            schemaVersion: TrackControlConfiguration.currentSchemaVersion,
            zones: zones,
            mappings: mappings,
            profiles: [globalProfile]
        )
    }

    public func load() -> ConfigurationLoadOutcome {
        lock.lock()
        defer { lock.unlock() }

        ensureDirectoryExists()

        if !fileManager.fileExists(atPath: configURL.path) {
            let defaults = defaultConfiguration()
            try? writeAtomically(defaults, updateBackup: true)
            return ConfigurationLoadOutcome(
                configuration: defaults,
                recoveredFromCorruption: false,
                migratedFromVersion: nil,
                noticeMessage: nil
            )
        }

        do {
            let data = try Data(contentsOf: configURL)
            let (decoded, migratedFrom) = try decodeAndMigrate(data)
            try validate(decoded)
            if migratedFrom != nil {
                try? writeAtomically(decoded, updateBackup: true)
            }
            return ConfigurationLoadOutcome(
                configuration: decoded,
                recoveredFromCorruption: false,
                migratedFromVersion: migratedFrom,
                noticeMessage: migratedFrom.map { "Migrated configuration from schema v\($0) to v\(TrackControlConfiguration.currentSchemaVersion)." }
            )
        } catch {
            TCLog.config.error("Configuration load failed: \(error.localizedDescription, privacy: .public)")
            quarantineCorruptFile()

            if fileManager.fileExists(atPath: backupURL.path),
               let backupData = try? Data(contentsOf: backupURL),
               let (backupConfig, _) = try? decodeAndMigrate(backupData),
               (try? validate(backupConfig)) != nil {
                try? writeAtomically(backupConfig, updateBackup: false)
                return ConfigurationLoadOutcome(
                    configuration: backupConfig,
                    recoveredFromCorruption: true,
                    migratedFromVersion: nil,
                    noticeMessage: "Configuration file was invalid and restored from last valid backup."
                )
            }

            let defaults = defaultConfiguration()
            try? writeAtomically(defaults, updateBackup: true)
            return ConfigurationLoadOutcome(
                configuration: defaults,
                recoveredFromCorruption: true,
                migratedFromVersion: nil,
                noticeMessage: "Configuration file was invalid; restored default configuration."
            )
        }
    }

    public func save(_ configuration: TrackControlConfiguration) throws {
        lock.lock()
        defer { lock.unlock() }
        try validate(configuration)
        ensureDirectoryExists()
        try writeAtomically(configuration, updateBackup: true)
        syncLightweightPreferences(configuration.globalSettings)
    }

    public func restoreDefaults() throws -> TrackControlConfiguration {
        let defaults = defaultConfiguration()
        try save(defaults)
        return defaults
    }

    public func restoreLastKnownValidBackup() throws -> TrackControlConfiguration {
        lock.lock()
        defer { lock.unlock() }
        guard fileManager.fileExists(atPath: backupURL.path) else {
            throw ConfigurationError.invalidConfiguration("No backup configuration found yet.")
        }
        let data = try Data(contentsOf: backupURL)
        let (decoded, _) = try decodeAndMigrate(data)
        try validate(decoded)
        try writeAtomically(decoded, updateBackup: false)
        return decoded
    }

    public func validate(_ configuration: TrackControlConfiguration) throws {
        if configuration.schemaVersion <= 0 || configuration.schemaVersion > TrackControlConfiguration.currentSchemaVersion {
            throw ConfigurationError.unsupportedSchemaVersion(configuration.schemaVersion)
        }
        try zoneEngine.validateAll(configuration.zones)

        var profileIDs = Set<UUID>()
        for profile in configuration.profiles {
            if !profileIDs.insert(profile.id).inserted {
                throw ConfigurationError.invalidConfiguration("Duplicate profile ID: \(profile.id.uuidString)")
            }
        }
        if !configuration.profiles.contains(where: \.isGlobalDefault) {
            throw ConfigurationError.invalidConfiguration("Configuration must include a global default profile.")
        }

        let zoneIDs = Set(configuration.zones.map(\.id))
        var mappingIDs = Set<UUID>()
        for mapping in configuration.mappings {
            if !mappingIDs.insert(mapping.id).inserted {
                throw ConfigurationError.invalidConfiguration("Duplicate mapping ID: \(mapping.id.uuidString)")
            }
            if !zoneIDs.contains(mapping.zoneID) {
                throw ConfigurationError.invalidConfiguration("Mapping '\(mapping.name)' references missing zone ID.")
            }
            if !profileIDs.contains(mapping.profileID) {
                throw ConfigurationError.invalidConfiguration("Mapping '\(mapping.name)' references missing profile ID.")
            }
            if mapping.fingerCount < 1 || mapping.fingerCount > 5 {
                throw ConfigurationError.invalidConfiguration("Mapping '\(mapping.name)' has invalid finger count \(mapping.fingerCount).")
            }
        }
    }

    private func decodeAndMigrate(_ data: Data) throws -> (TrackControlConfiguration, Int?) {
        let decoder = JSONDecoder()
        if let rawObj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let version = rawObj["schemaVersion"] as? Int,
           version == 0 {
            // Basic v0 -> v1 schema migration: bump schemaVersion and fill defaults
            var mutable = rawObj
            mutable["schemaVersion"] = TrackControlConfiguration.currentSchemaVersion
            let migratedData = try JSONSerialization.data(withJSONObject: mutable)
            let decoded = try decoder.decode(TrackControlConfiguration.self, from: migratedData)
            return (decoded, 0)
        }
        let decoded = try decoder.decode(TrackControlConfiguration.self, from: data)
        return (decoded, nil)
    }

    private func writeAtomically(_ configuration: TrackControlConfiguration, updateBackup: Bool) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(configuration)

        try data.write(to: configURL, options: [.atomic])
        if updateBackup {
            try? data.write(to: backupURL, options: [.atomic])
        }
    }

    private func ensureDirectoryExists() {
        if !fileManager.fileExists(atPath: directoryURL.path) {
            try? fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        }
    }

    private func quarantineCorruptFile() {
        let stamp = Int(Date().timeIntervalSince1970)
        let quarantineURL = directoryURL.appendingPathComponent("config.corrupt-\(stamp).json")
        try? fileManager.moveItem(at: configURL, to: quarantineURL)
    }

    private func syncLightweightPreferences(_ settings: GlobalSettings) {
        userDefaults.set(settings.isEngineEnabled, forKey: "TrackControl.isEngineEnabled")
        userDefaults.set(settings.appearance.rawValue, forKey: "TrackControl.appearance")
        userDefaults.set(settings.hasCompletedOnboarding, forKey: "TrackControl.hasCompletedOnboarding")
    }
}
