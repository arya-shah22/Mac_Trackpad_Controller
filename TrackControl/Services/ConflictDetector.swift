//
//  ConflictDetector.swift
//  TrackControl
//

import Foundation

public enum ConflictSeverity: String, Codable, Sendable {
    case error
    case warning
    case info
}

public enum ConflictCategory: String, Codable, Sendable {
    case duplicateMapping
    case overlappingZones
    case conflictingPriority
    case ambiguousTapTiming
    case conflictingProfileScope
    case unsupportedGesture
    case missingAction
    case missingPermission
    case nativeGestureConflict
}

public struct ConfigurationConflict: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let severity: ConflictSeverity
    public let category: ConflictCategory
    public let title: String
    public let explanation: String
    public let suggestedFixTitle: String?
    public let affectedMappingIDs: [UUID]
    public let affectedZoneIDs: [UUID]
    public let affectedProfileIDs: [UUID]

    public init(
        id: UUID = UUID(),
        severity: ConflictSeverity,
        category: ConflictCategory,
        title: String,
        explanation: String,
        suggestedFixTitle: String? = nil,
        affectedMappingIDs: [UUID] = [],
        affectedZoneIDs: [UUID] = [],
        affectedProfileIDs: [UUID] = []
    ) {
        self.id = id
        self.severity = severity
        self.category = category
        self.title = title
        self.explanation = explanation
        self.suggestedFixTitle = suggestedFixTitle
        self.affectedMappingIDs = affectedMappingIDs
        self.affectedZoneIDs = affectedZoneIDs
        self.affectedProfileIDs = affectedProfileIDs
    }
}

public final class ConflictDetector: Sendable {
    private let zoneEngine = ZoneEngine()

    public init() {}

    public func detect(
        configuration: TrackControlConfiguration,
        actionRegistry: ActionRegistry,
        hardwareStatus: TrackpadHardwareStatus,
        permissionStatus: PermissionStatus
    ) -> [ConfigurationConflict] {
        var conflicts: [ConfigurationConflict] = []
        let enabledMappings = configuration.mappings.filter(\.isEnabled)
        let zoneMap = Dictionary(uniqueKeysWithValues: configuration.zones.map { ($0.id, $0) })

        // 1. Overlapping zones & priority ambiguity
        for (a, b) in zoneEngine.overlappingZonePairs(in: configuration.zones) {
            if a.priority == b.priority && abs(a.area - b.area) < 1e-6 {
                conflicts.append(
                    ConfigurationConflict(
                        severity: .warning,
                        category: .conflictingPriority,
                        title: "Overlapping Zones with Equal Priority",
                        explanation: "'\(a.name)' and '\(b.name)' overlap with identical priority (\(a.priority)) and area. Raise one zone's priority for explicit precedence.",
                        suggestedFixTitle: "Raise Priority of '\(a.name)'",
                        affectedZoneIDs: [a.id, b.id]
                    )
                )
            } else {
                conflicts.append(
                    ConfigurationConflict(
                        severity: .info,
                        category: .overlappingZones,
                        title: "Overlapping Zones: '\(a.name)' & '\(b.name)'",
                        explanation: "Overlap is deterministically resolved by highest priority (\(a.priority) vs \(b.priority)), then smallest area.",
                        affectedZoneIDs: [a.id, b.id]
                    )
                )
            }
        }

        // 2. Duplicate mappings (same zone, gesture, finger count, modifiers, profile)
        struct DupKey: Hashable {
            let zoneID: UUID
            let gestureType: GestureType
            let fingerCount: Int
            let modifiers: KeyboardModifierMask
            let profileID: UUID
        }
        let grouped = Dictionary(grouping: enabledMappings) {
            DupKey(zoneID: $0.zoneID, gestureType: $0.gestureType, fingerCount: $0.fingerCount, modifiers: $0.modifiers, profileID: $0.profileID)
        }
        for (_, group) in grouped where group.count > 1 {
            let sorted = group.sorted { $0.priority > $1.priority }
            let names = sorted.map(\.name).joined(separator: ", ")
            conflicts.append(
                ConfigurationConflict(
                    severity: .error,
                    category: .duplicateMapping,
                    title: "Duplicate Gesture Mapping (\(sorted[0].gestureType.displayName))",
                    explanation: "Multiple enabled mappings share the exact same zone, gesture, finger count, modifiers, and profile: \(names).",
                    suggestedFixTitle: "Disable Lower-Priority Duplicate",
                    affectedMappingIDs: sorted.map(\.id)
                )
            )
        }

        // 3. Ambiguous Single Tap vs Double Tap / Triple Tap in same zone
        struct TapGroupKey: Hashable {
            let zoneID: UUID
            let fingerCount: Int
            let modifiers: KeyboardModifierMask
            let profileID: UUID
        }
        let tapGroups = Dictionary(grouping: enabledMappings) {
            TapGroupKey(zoneID: $0.zoneID, fingerCount: $0.fingerCount, modifiers: $0.modifiers, profileID: $0.profileID)
        }
        for (_, group) in tapGroups {
            let singles = group.filter { $0.gestureType == .singleTap }
            let doubles = group.filter { $0.gestureType == .doubleTap || $0.gestureType == .tripleTap }
            if let s = singles.first, let d = doubles.first {
                let zName = zoneMap[s.zoneID]?.name ?? "Zone"
                conflicts.append(
                    ConfigurationConflict(
                        severity: .info,
                        category: .ambiguousTapTiming,
                        title: "Single vs Double/Triple Tap Timing in \(zName)",
                        explanation: "'\(s.name)' waits \(Int(s.parameters.doubleTapInterval * 1000)) ms before firing so '\(d.name)' can be distinguished.",
                        affectedMappingIDs: [s.id, d.id]
                    )
                )
            }
        }

        // 4. Conflicting application-specific profiles sharing the same bundle identifier
        var bundleToProfiles: [String: [AppProfile]] = [:]
        for profile in configuration.profiles where profile.isEnabled && !profile.isGlobalDefault {
            for bundle in profile.bundleIdentifiers {
                bundleToProfiles[bundle, default: []].append(profile)
            }
        }
        for (bundle, list) in bundleToProfiles where list.count > 1 {
            conflicts.append(
                ConfigurationConflict(
                    severity: .warning,
                    category: .conflictingProfileScope,
                    title: "Multiple Profiles Target '\(bundle)'",
                    explanation: "Profiles \(list.map(\.name).joined(separator: ", ")) both match '\(bundle)'.",
                    affectedProfileIDs: list.map(\.id)
                )
            )
        }

        // 5. Missing actions, missing permissions, unsupported gestures, and native macOS conflicts
        for mapping in enabledMappings {
            if let z = zoneMap[mapping.zoneID], z.preservesNativeBehaviorByDefault && mapping.interceptionPolicy != .passthrough {
                conflicts.append(
                    ConfigurationConflict(
                        severity: .warning,
                        category: .nativeGestureConflict,
                        title: "Custom Mapping Intercepts Center Zone",
                        explanation: "'\(mapping.name)' intercepts native pointer/gesture behavior inside Center.",
                        suggestedFixTitle: "Set Policy to Passthrough",
                        affectedMappingIDs: [mapping.id]
                    )
                )
            }

            if mapping.fingerCount >= 3 && mapping.gestureType.category == .directionalSwipe {
                conflicts.append(
                    ConfigurationConflict(
                        severity: .info,
                        category: .nativeGestureConflict,
                        title: "Potential macOS Multi-Finger System Gesture Conflict",
                        explanation: "'\(mapping.name)' uses a \(mapping.fingerCount)-finger swipe; macOS Spaces/Mission Control swipes run below CGEventTap and may trigger simultaneously unless disabled in System Settings.",
                        affectedMappingIDs: [mapping.id]
                    )
                )
            }

            if mapping.gestureType == .forceTouch && !hardwareStatus.supportsForceTouch {
                conflicts.append(
                    ConfigurationConflict(
                        severity: .warning,
                        category: .unsupportedGesture,
                        title: "Force Touch Not Supported on Current Hardware",
                        explanation: "'\(mapping.name)' uses Force Touch, which is unavailable or unverified in the current environment.",
                        suggestedFixTitle: "Disable Mapping",
                        affectedMappingIDs: [mapping.id]
                    )
                )
            }

            guard let action = actionRegistry.action(for: mapping.actionReference.actionTypeID) else {
                conflicts.append(
                    ConfigurationConflict(
                        severity: .error,
                        category: .missingAction,
                        title: "Missing Action '\(mapping.actionReference.actionTypeID)'",
                        explanation: "Mapping '\(mapping.name)' references an unregistered action type.",
                        suggestedFixTitle: "Disable Broken Mapping",
                        affectedMappingIDs: [mapping.id]
                    )
                )
                continue
            }

            for perm in action.metadata.requiredPermissions {
                switch perm {
                case .accessibility where !permissionStatus.accessibilityGranted:
                    conflicts.append(
                        ConfigurationConflict(
                            severity: .warning,
                            category: .missingPermission,
                            title: "Accessibility Permission Needed for '\(mapping.name)'",
                            explanation: "Action '\(action.metadata.displayName)' requires Accessibility access in System Settings.",
                            affectedMappingIDs: [mapping.id]
                        )
                    )
                case .screenRecording where !permissionStatus.screenRecordingGranted:
                    conflicts.append(
                        ConfigurationConflict(
                            severity: .warning,
                            category: .missingPermission,
                            title: "Screen Recording Recommended for '\(mapping.name)'",
                            explanation: "Action '\(action.metadata.displayName)' uses Screen Recording permission.",
                            affectedMappingIDs: [mapping.id]
                        )
                    )
                default:
                    break
                }
            }
        }

        return conflicts
    }
}
