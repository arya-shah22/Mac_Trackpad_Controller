//
//  MappingResolver.swift
//  TrackControl
//

import Foundation

public struct ActiveProfileResolution: Equatable, Sendable {
    public let profile: AppProfile?
    public let source: ResolutionSource

    public enum ResolutionSource: String, Equatable, Sendable {
        case manualOverride
        case foregroundApplication
        case globalDefault
        case none
    }
}

public final class MappingResolver: Sendable {
    public init() {}

    /// Deterministic profile precedence:
    /// 1. Explicitly selected manual override (if enabled & exists).
    /// 2. Matching enabled application-specific profile matching foreground bundle identifier.
    /// 3. Enabled global default profile.
    public func resolveActiveProfile(
        profiles: [AppProfile],
        manualOverrideID: UUID?,
        foregroundBundleID: String?
    ) -> ActiveProfileResolution {
        if let manualID = manualOverrideID,
           let manual = profiles.first(where: { $0.id == manualID && $0.isEnabled }) {
            return ActiveProfileResolution(profile: manual, source: .manualOverride)
        }

        if let bundleID = foregroundBundleID, !bundleID.isEmpty,
           let appProfile = profiles.first(where: {
               $0.isEnabled && !$0.isGlobalDefault && $0.bundleIdentifiers.contains(bundleID)
           }) {
            return ActiveProfileResolution(profile: appProfile, source: .foregroundApplication)
        }

        if let global = profiles.first(where: { $0.isEnabled && $0.isGlobalDefault }) {
            return ActiveProfileResolution(profile: global, source: .globalDefault)
        }

        return ActiveProfileResolution(profile: nil, source: .none)
    }

    public func disambiguationHints(
        for zone: TrackpadZone,
        fingerCount: Int,
        modifiers: KeyboardModifierMask,
        configuration: TrackControlConfiguration,
        activeProfile: AppProfile?,
        foregroundBundleID: String?
    ) -> GestureDisambiguationHints {
        let relevant = candidateMappings(
            zoneID: zone.id,
            fingerCount: fingerCount,
            modifiers: modifiers,
            configuration: configuration,
            activeProfile: activeProfile,
            foregroundBundleID: foregroundBundleID
        )
        let types = Set(relevant.map(\.gestureType))
        return GestureDisambiguationHints(
            expectsDoubleTap: types.contains(.doubleTap),
            expectsTripleTap: types.contains(.tripleTap),
            expectsDoubleClick: types.contains(.doubleClick),
            expectsTripleClick: types.contains(.tripleClick),
            expectsLongPressOrHold: types.contains(.longPress) || types.contains(.touchAndHold) || types.contains(.clickAndHold)
        )
    }

    public func resolveMapping(
        for event: GestureEvent,
        configuration: TrackControlConfiguration,
        activeProfile: AppProfile?,
        foregroundBundleID: String?
    ) -> GestureMapping? {
        let candidates = candidateMappings(
            zoneID: event.startingZoneID,
            fingerCount: event.fingerCount,
            modifiers: event.modifiers,
            configuration: configuration,
            activeProfile: activeProfile,
            foregroundBundleID: foregroundBundleID
        ).filter { $0.gestureType == event.gestureType }

        // Deterministic sort: highest priority, profile-specific before global, lexicographic UUID tie-breaker
        return candidates.sorted { lhs, rhs in
            if lhs.priority != rhs.priority {
                return lhs.priority > rhs.priority
            }
            let lhsIsAppSpecific = (lhs.profileID == activeProfile?.id && activeProfile?.isGlobalDefault == false)
            let rhsIsAppSpecific = (rhs.profileID == activeProfile?.id && activeProfile?.isGlobalDefault == false)
            if lhsIsAppSpecific != rhsIsAppSpecific {
                return lhsIsAppSpecific
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }.first
    }

    public func interceptionPolicyForTouchStart(
        zone: TrackpadZone,
        modifiers: KeyboardModifierMask,
        configuration: TrackControlConfiguration,
        activeProfile: AppProfile?,
        foregroundBundleID: String?
    ) -> EventInterceptionPolicy {
        if zone.preservesNativeBehaviorByDefault {
            // Only suppress Center if user explicitly created an enabled non-passthrough mapping in Center
            let centerOverrides = candidateMappingsAnyFinger(
                zoneID: zone.id,
                modifiers: modifiers,
                configuration: configuration,
                activeProfile: activeProfile,
                foregroundBundleID: foregroundBundleID
            ).filter { $0.interceptionPolicy != .passthrough && $0.interceptionPolicy != .disabled }
            return centerOverrides.first?.interceptionPolicy ?? .passthrough
        }

        let active = candidateMappingsAnyFinger(
            zoneID: zone.id,
            modifiers: modifiers,
            configuration: configuration,
            activeProfile: activeProfile,
            foregroundBundleID: foregroundBundleID
        ).filter { $0.interceptionPolicy != .disabled }

        if active.contains(where: { $0.interceptionPolicy == .exclusive }) {
            return .exclusive
        }
        if active.contains(where: { $0.interceptionPolicy == .automatic }) {
            return .automatic
        }
        return .passthrough
    }

    private func candidateMappings(
        zoneID: UUID,
        fingerCount: Int,
        modifiers: KeyboardModifierMask,
        configuration: TrackControlConfiguration,
        activeProfile: AppProfile?,
        foregroundBundleID: String?
    ) -> [GestureMapping] {
        candidateMappingsAnyFinger(
            zoneID: zoneID,
            modifiers: modifiers,
            configuration: configuration,
            activeProfile: activeProfile,
            foregroundBundleID: foregroundBundleID
        ).filter { $0.fingerCount == fingerCount }
    }

    private func candidateMappingsAnyFinger(
        zoneID: UUID,
        modifiers: KeyboardModifierMask,
        configuration: TrackControlConfiguration,
        activeProfile: AppProfile?,
        foregroundBundleID: String?
    ) -> [GestureMapping] {
        let globalProfileID = configuration.profiles.first(where: \.isGlobalDefault)?.id
        let disabledInActive = Set(activeProfile?.explicitlyDisabledMappingIDs ?? [])

        // Prevent unintended fallback to global when an app-specific profile explicitly disables a mapping or overrides the signature
        let activeProfileMappings = configuration.mappings.filter { mapping in
            mapping.profileID == activeProfile?.id
        }
        let explicitlyDisabledSignaturesInActive = Set(
            activeProfileMappings
                .filter { !$0.isEnabled }
                .map { SignatureKey(zoneID: $0.zoneID, gestureType: $0.gestureType, fingerCount: $0.fingerCount, modifiers: $0.modifiers) }
        )

        return configuration.mappings.filter { mapping in
            guard mapping.isEnabled else { return false }
            guard mapping.zoneID == zoneID else { return false }
            guard mapping.modifiers == modifiers else { return false }
            guard mapping.interceptionPolicy != .disabled else { return false }
            guard !disabledInActive.contains(mapping.id) else { return false }

            let inActiveProfile = (mapping.profileID == activeProfile?.id)
            let inGlobalFallback = (activeProfile?.isGlobalDefault == false && mapping.profileID == globalProfileID)
            if inGlobalFallback {
                let sig = SignatureKey(
                    zoneID: mapping.zoneID,
                    gestureType: mapping.gestureType,
                    fingerCount: mapping.fingerCount,
                    modifiers: mapping.modifiers
                )
                if explicitlyDisabledSignaturesInActive.contains(sig) {
                    return false
                }
            }
            guard inActiveProfile || inGlobalFallback else { return false }

            switch mapping.applicationScope.mode {
            case .global:
                return true
            case .includeOnly:
                guard let bundle = foregroundBundleID else { return false }
                return mapping.applicationScope.bundleIdentifiers.contains(bundle)
            case .exclude:
                guard let bundle = foregroundBundleID else { return true }
                return !mapping.applicationScope.bundleIdentifiers.contains(bundle)
            }
        }
    }

    private struct SignatureKey: Hashable {
        let zoneID: UUID
        let gestureType: GestureType
        let fingerCount: Int
        let modifiers: KeyboardModifierMask
    }
}
