//
//  TrackpadModels.swift
//  TrackControl
//

import Foundation

/// Normalized 2D coordinate on the trackpad surface.
/// Origin is top-left `(0.0, 0.0)`; bottom-right is `(1.0, 1.0)`.
public struct NormalizedPoint: Codable, Equatable, Hashable, Sendable {
    public var x: Double
    public var y: Double

    public static let zero = NormalizedPoint(x: 0, y: 0)

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public func clamped() -> NormalizedPoint {
        NormalizedPoint(
            x: min(max(x, 0.0), 1.0),
            y: min(max(y, 0.0), 1.0)
        )
    }

    public func distance(to other: NormalizedPoint) -> Double {
        let dx = other.x - x
        let dy = other.y - y
        return (dx * dx + dy * dy).squareRoot()
    }
}

public struct NormalizedVector: Codable, Equatable, Hashable, Sendable {
    public var dx: Double
    public var dy: Double

    public static let zero = NormalizedVector(dx: 0, dy: 0)

    public init(dx: Double, dy: Double) {
        self.dx = dx
        self.dy = dy
    }

    public var magnitude: Double {
        (dx * dx + dy * dy).squareRoot()
    }
}

public enum RawTouchPhase: String, Codable, Sendable {
    case began
    case moved
    case stationary
    case ended
    case cancelled
}

public struct RawTouchContact: Codable, Equatable, Sendable, Identifiable {
    public var id: Int32 { fingerID }
    public let fingerID: Int32
    public let pathIndex: Int32
    public let position: NormalizedPoint
    public let velocity: NormalizedVector
    public let phase: RawTouchPhase
    public let pressure: Double
    public let majorAxis: Double
    public let minorAxis: Double
    public let angleRadians: Double
    public let isActive: Bool

    public init(
        fingerID: Int32,
        pathIndex: Int32 = 0,
        position: NormalizedPoint,
        velocity: NormalizedVector = .zero,
        phase: RawTouchPhase,
        pressure: Double = 0.0,
        majorAxis: Double = 0.0,
        minorAxis: Double = 0.0,
        angleRadians: Double = 0.0,
        isActive: Bool = true
    ) {
        self.fingerID = fingerID
        self.pathIndex = pathIndex
        self.position = position.clamped()
        self.velocity = velocity
        self.phase = phase
        self.pressure = pressure
        self.majorAxis = majorAxis
        self.minorAxis = minorAxis
        self.angleRadians = angleRadians
        self.isActive = isActive
    }
}

public struct RawTrackpadFrame: Equatable, Sendable {
    public let frameNumber: Int32
    public let timestamp: TimeInterval
    public let deviceID: UInt64
    public let contacts: [RawTouchContact]
    public let isPhysicallyClicked: Bool
    public let clickLocation: NormalizedPoint?
    public let forceStage: Int
    public let maxPressure: Double
    public let isSimulated: Bool

    public init(
        frameNumber: Int32 = 0,
        timestamp: TimeInterval,
        deviceID: UInt64 = 0,
        contacts: [RawTouchContact],
        isPhysicallyClicked: Bool = false,
        clickLocation: NormalizedPoint? = nil,
        forceStage: Int = 0,
        maxPressure: Double = 0.0,
        isSimulated: Bool = false
    ) {
        self.frameNumber = frameNumber
        self.timestamp = timestamp
        self.deviceID = deviceID
        self.contacts = contacts
        self.isPhysicallyClicked = isPhysicallyClicked
        self.clickLocation = clickLocation?.clamped()
        self.forceStage = forceStage
        self.maxPressure = maxPressure
        self.isSimulated = isSimulated
    }

    public var activeContacts: [RawTouchContact] {
        contacts.filter(\.isActive)
    }
}

public struct PhysicalClickEvent: Equatable, Sendable, Identifiable {
    public let id: UUID
    public let timestamp: TimeInterval
    public let location: NormalizedPoint
    public let fingerCount: Int
    public let zoneID: UUID?
    public let zoneName: String
    public let isClickDown: Bool
    public let isSimulated: Bool

    public init(
        id: UUID = UUID(),
        timestamp: TimeInterval,
        location: NormalizedPoint,
        fingerCount: Int,
        zoneID: UUID?,
        zoneName: String,
        isClickDown: Bool,
        isSimulated: Bool = false
    ) {
        self.id = id
        self.timestamp = timestamp
        self.location = location.clamped()
        self.fingerCount = fingerCount
        self.zoneID = zoneID
        self.zoneName = zoneName
        self.isClickDown = isClickDown
        self.isSimulated = isSimulated
    }
}

public enum HardwareValidationState: String, Codable, Sendable {
    case unknown
    case ready
    case permissionRequired
    case unsupportedOrUnavailable
    case failed
}

public struct TrackpadHardwareStatus: Equatable, Sendable {
    public var isFrameworkAvailable: Bool
    public var isBuiltInTrackpadDetected: Bool
    public var isListening: Bool
    public var isPaused: Bool
    public var deviceID: UInt64
    public var familyID: Int32
    public var surfaceWidthMM: Double
    public var surfaceHeightMM: Double
    public var supportsForceTouch: Bool
    public var supportsActuation: Bool
    public var validationState: HardwareValidationState
    public var statusMessage: String

    public init(
        isFrameworkAvailable: Bool = false,
        isBuiltInTrackpadDetected: Bool = false,
        isListening: Bool = false,
        isPaused: Bool = false,
        deviceID: UInt64 = 0,
        familyID: Int32 = 0,
        surfaceWidthMM: Double = 0,
        surfaceHeightMM: Double = 0,
        supportsForceTouch: Bool = false,
        supportsActuation: Bool = false,
        validationState: HardwareValidationState = .unknown,
        statusMessage: String = "Not probed yet"
    ) {
        self.isFrameworkAvailable = isFrameworkAvailable
        self.isBuiltInTrackpadDetected = isBuiltInTrackpadDetected
        self.isListening = isListening
        self.isPaused = isPaused
        self.deviceID = deviceID
        self.familyID = familyID
        self.surfaceWidthMM = surfaceWidthMM
        self.surfaceHeightMM = surfaceHeightMM
        self.supportsForceTouch = supportsForceTouch
        self.supportsActuation = supportsActuation
        self.validationState = validationState
        self.statusMessage = statusMessage
    }
}

public enum ZoneRole: String, Codable, CaseIterable, Sendable {
    case topLeftCorner
    case topEdge
    case topRightCorner
    case leftEdge
    case center
    case rightEdge
    case bottomLeftCorner
    case bottomEdge
    case bottomRightCorner
    case custom
}

public struct TrackpadZone: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let id: UUID
    public var name: String
    /// Top-left X in 0.0...1.0
    public var x: Double
    /// Top-left Y in 0.0...1.0
    public var y: Double
    public var width: Double
    public var height: Double
    public var isEnabled: Bool
    public var priority: Int
    public var colorHex: String?
    public var role: ZoneRole
    public var preservesNativeBehaviorByDefault: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        x: Double,
        y: Double,
        width: Double,
        height: Double,
        isEnabled: Bool = true,
        priority: Int = 10,
        colorHex: String? = nil,
        role: ZoneRole = .custom,
        preservesNativeBehaviorByDefault: Bool = false
    ) {
        self.id = id
        self.name = name
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.isEnabled = isEnabled
        self.priority = priority
        self.colorHex = colorHex
        self.role = role
        self.preservesNativeBehaviorByDefault = preservesNativeBehaviorByDefault
    }

    public var area: Double { width * height }

    public func contains(_ point: NormalizedPoint) -> Bool {
        let epsilon = 1e-9
        let inX = point.x >= (x - epsilon) && point.x <= (x + width + epsilon)
        let inY = point.y >= (y - epsilon) && point.y <= (y + height + epsilon)
        return inX && inY
    }
}

public struct ZoneValidationError: Error, Equatable, LocalizedError, Sendable {
    public let reason: String

    public init(_ reason: String) {
        self.reason = reason
    }

    public var errorDescription: String? { reason }
}

public struct ZoneResolutionResult: Equatable, Sendable {
    public let primaryZone: TrackpadZone?
    public let matchingZones: [TrackpadZone]
    public let resolvedPoint: NormalizedPoint?
    public let ignoredThumbFingerIDs: Set<Int32>

    public init(
        primaryZone: TrackpadZone?,
        matchingZones: [TrackpadZone],
        resolvedPoint: NormalizedPoint?,
        ignoredThumbFingerIDs: Set<Int32> = []
    ) {
        self.primaryZone = primaryZone
        self.matchingZones = matchingZones
        self.resolvedPoint = resolvedPoint
        self.ignoredThumbFingerIDs = ignoredThumbFingerIDs
    }
}
