//
//  ZoneEngine.swift
//  TrackControl
//

import Foundation

public final class ZoneEngine: Sendable {
    public static let topLeftID     = UUID(uuidString: "10000000-0000-4000-8000-000000000001")!
    public static let topEdgeID     = UUID(uuidString: "10000000-0000-4000-8000-000000000002")!
    public static let topRightID    = UUID(uuidString: "10000000-0000-4000-8000-000000000003")!
    public static let leftEdgeID    = UUID(uuidString: "10000000-0000-4000-8000-000000000004")!
    public static let centerID      = UUID(uuidString: "10000000-0000-4000-8000-000000000005")!
    public static let rightEdgeID   = UUID(uuidString: "10000000-0000-4000-8000-000000000006")!
    public static let bottomLeftID  = UUID(uuidString: "10000000-0000-4000-8000-000000000007")!
    public static let bottomEdgeID  = UUID(uuidString: "10000000-0000-4000-8000-000000000008")!
    public static let bottomRightID = UUID(uuidString: "10000000-0000-4000-8000-000000000009")!

    public init() {}

    /// Builds the 9 default zones using a non-overlapping 3x3 grid.
    /// Default edge width and corner size = 0.15 (15%).
    public static func makeDefaultZones(edgeWidth: Double = 0.15, cornerSize: Double = 0.15) -> [TrackpadZone] {
        let e = min(max(edgeWidth, 0.05), 0.35)
        let c = min(max(cornerSize, 0.05), 0.35)
        let midW = max(1.0 - 2.0 * c, 0.10)
        let midH = max(1.0 - 2.0 * e, 0.10)

        return [
            TrackpadZone(
                id: topLeftID, name: "Top-Left Corner",
                x: 0.0, y: 0.0, width: c, height: e,
                isEnabled: true, priority: 20, colorHex: "#3B82F6", role: .topLeftCorner
            ),
            TrackpadZone(
                id: topEdgeID, name: "Top Edge",
                x: c, y: 0.0, width: midW, height: e,
                isEnabled: true, priority: 15, colorHex: "#06B6D4", role: .topEdge
            ),
            TrackpadZone(
                id: topRightID, name: "Top-Right Corner",
                x: 1.0 - c, y: 0.0, width: c, height: e,
                isEnabled: true, priority: 20, colorHex: "#8B5CF6", role: .topRightCorner
            ),
            TrackpadZone(
                id: leftEdgeID, name: "Left Edge",
                x: 0.0, y: e, width: c, height: midH,
                isEnabled: true, priority: 15, colorHex: "#F59E0B", role: .leftEdge
            ),
            TrackpadZone(
                id: centerID, name: "Center",
                x: c, y: e, width: midW, height: midH,
                isEnabled: true, priority: 5, colorHex: "#64748B", role: .center,
                preservesNativeBehaviorByDefault: true
            ),
            TrackpadZone(
                id: rightEdgeID, name: "Right Edge",
                x: 1.0 - c, y: e, width: c, height: midH,
                isEnabled: true, priority: 15, colorHex: "#10B981", role: .rightEdge
            ),
            TrackpadZone(
                id: bottomLeftID, name: "Bottom-Left Corner",
                x: 0.0, y: 1.0 - e, width: c, height: e,
                isEnabled: true, priority: 20, colorHex: "#EF4444", role: .bottomLeftCorner
            ),
            TrackpadZone(
                id: bottomEdgeID, name: "Bottom Edge",
                x: c, y: 1.0 - e, width: midW, height: e,
                isEnabled: true, priority: 15, colorHex: "#EC4899", role: .bottomEdge
            ),
            TrackpadZone(
                id: bottomRightID, name: "Bottom-Right Corner",
                x: 1.0 - c, y: 1.0 - e, width: c, height: e,
                isEnabled: true, priority: 20, colorHex: "#F97316", role: .bottomRightCorner
            )
        ]
    }

    public func validate(zone: TrackpadZone) throws {
        let trimmed = zone.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            throw ZoneValidationError("Zone name must not be empty.")
        }
        guard zone.x.isFinite, zone.y.isFinite, zone.width.isFinite, zone.height.isFinite else {
            throw ZoneValidationError("Zone coordinates must be finite numbers.")
        }
        if zone.x < 0.0 || zone.x >= 1.0 || zone.y < 0.0 || zone.y >= 1.0 {
            throw ZoneValidationError("Zone origin (x, y) must be within [0.0, 1.0).")
        }
        if zone.width < 0.02 || zone.height < 0.02 {
            throw ZoneValidationError("Zone width and height must each be at least 0.02 (2%).")
        }
        if zone.x + zone.width > 1.0001 || zone.y + zone.height > 1.0001 {
            throw ZoneValidationError("Zone extends outside normalized trackpad bounds [0.0, 1.0].")
        }
    }

    public func validateAll(_ zones: [TrackpadZone]) throws {
        var seenIDs = Set<UUID>()
        for zone in zones {
            if !seenIDs.insert(zone.id).inserted {
                throw ZoneValidationError("Duplicate zone identifier detected: \(zone.id.uuidString).")
            }
            try validate(zone: zone)
        }
    }

    /// Deterministic overlap resolution:
    /// 1. Higher `priority` wins.
    /// 2. Smaller `area` (`width * height`) wins as specificity tie-breaker.
    /// 3. Lexicographically smaller `id.uuidString` wins as stable tie-breaker.
    public func resolvePoint(_ point: NormalizedPoint, in zones: [TrackpadZone]) -> ZoneResolutionResult {
        let clamped = point.clamped()
        let matches = zones
            .filter { $0.isEnabled && $0.contains(clamped) }
            .sorted { lhs, rhs in
                if lhs.priority != rhs.priority {
                    return lhs.priority > rhs.priority
                }
                if abs(lhs.area - rhs.area) > 1e-9 {
                    return lhs.area < rhs.area
                }
                return lhs.id.uuidString < rhs.id.uuidString
            }

        return ZoneResolutionResult(
            primaryZone: matches.first,
            matchingZones: matches,
            resolvedPoint: clamped
        )
    }

    /// Resolves active touch contacts using chord centroid + stationary resting-thumb guard.
    public func resolveContacts(
        _ contacts: [RawTouchContact],
        initialPositions: [Int32: NormalizedPoint],
        in zones: [TrackpadZone],
        preferences: DevicePreferences = DevicePreferences()
    ) -> ZoneResolutionResult {
        let active = contacts.filter(\.isActive)
        guard !active.isEmpty else {
            return ZoneResolutionResult(primaryZone: nil, matchingZones: [], resolvedPoint: nil)
        }

        var filtered = active
        var ignoredThumbs = Set<Int32>()

        if preferences.restingThumbGuardEnabled && active.count >= 2 {
            // Check if at least one finger is moving inside a Center/native zone
            let hasActiveCenterFinger = active.contains { contact in
                let zone = resolvePoint(contact.position, in: zones).primaryZone
                let isCenter = (zone?.role == .center) || (zone?.preservesNativeBehaviorByDefault == true)
                let initial = initialPositions[contact.fingerID] ?? contact.position
                let moved = initial.distance(to: contact.position) >= preferences.restingThumbMaxDisplacement
                let movingNow = contact.velocity.magnitude > 0.05
                return isCenter && (moved || movingNow)
            }

            if hasActiveCenterFinger {
                let candidates = active.filter { contact in
                    let zone = resolvePoint(contact.position, in: zones).primaryZone
                    let isEdgeOrCorner = (zone?.role != .center) && (zone?.preservesNativeBehaviorByDefault != true)
                    let initial = initialPositions[contact.fingerID] ?? contact.position
                    let displacement = initial.distance(to: contact.position)
                    let isStationary = displacement < preferences.restingThumbMaxDisplacement && contact.velocity.magnitude < 0.05
                    if isEdgeOrCorner && isStationary {
                        ignoredThumbs.insert(contact.fingerID)
                        return false
                    }
                    return true
                }
                if !candidates.isEmpty {
                    filtered = candidates
                }
            }
        }

        let avgX = filtered.reduce(0.0) { $0 + $1.position.x } / Double(filtered.count)
        let avgY = filtered.reduce(0.0) { $0 + $1.position.y } / Double(filtered.count)
        let centroid = NormalizedPoint(x: avgX, y: avgY).clamped()
        let result = resolvePoint(centroid, in: zones)

        return ZoneResolutionResult(
            primaryZone: result.primaryZone,
            matchingZones: result.matchingZones,
            resolvedPoint: centroid,
            ignoredThumbFingerIDs: ignoredThumbs
        )
    }

    public func overlappingZonePairs(in zones: [TrackpadZone]) -> [(TrackpadZone, TrackpadZone)] {
        let enabled = zones.filter(\.isEnabled)
        var pairs: [(TrackpadZone, TrackpadZone)] = []
        guard enabled.count >= 2 else { return pairs }
        for i in 0..<(enabled.count - 1) {
            for j in (i + 1)..<enabled.count {
                if rectanglesOverlap(enabled[i], enabled[j]) {
                    pairs.append((enabled[i], enabled[j]))
                }
            }
        }
        return pairs
    }

    private func rectanglesOverlap(_ a: TrackpadZone, _ b: TrackpadZone) -> Bool {
        let eps = 1e-6
        let xOverlap = (a.x + eps) < (b.x + b.width) && (b.x + eps) < (a.x + a.width)
        let yOverlap = (a.y + eps) < (b.y + b.height) && (b.y + eps) < (a.y + a.height)
        return xOverlap && yOverlap
    }
}
