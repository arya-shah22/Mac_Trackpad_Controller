//
//  GestureModels.swift
//  TrackControl
//

import Foundation

public enum GestureCategory: String, Codable, CaseIterable, Sendable {
    case tap
    case physicalClick
    case hold
    case directionalSwipe
    case pressAndSwipe
    case advanced
}

public enum GestureType: String, Codable, CaseIterable, Identifiable, Sendable {
    // Taps
    case singleTap
    case doubleTap
    case tripleTap

    // Physical clicks
    case singleClick
    case doubleClick
    case tripleClick

    // Holds
    case touchAndHold
    case clickAndHold
    case longPress

    // Directional swipes (touch)
    case swipeUp
    case swipeDown
    case swipeLeft
    case swipeRight
    case swipeUpLeft
    case swipeUpRight
    case swipeDownLeft
    case swipeDownRight

    // Press and swipe (physical click + directional drag)
    case pressAndSwipeUp
    case pressAndSwipeDown
    case pressAndSwipeLeft
    case pressAndSwipeRight
    case pressAndSwipeUpLeft
    case pressAndSwipeUpRight
    case pressAndSwipeDownLeft
    case pressAndSwipeDownRight

    // Advanced (capability-validated)
    case pinchIn
    case pinchOut
    case rotateClockwise
    case rotateCounterclockwise
    case forceTouch

    public var id: String { rawValue }

    public var category: GestureCategory {
        switch self {
        case .singleTap, .doubleTap, .tripleTap:
            return .tap
        case .singleClick, .doubleClick, .tripleClick:
            return .physicalClick
        case .touchAndHold, .clickAndHold, .longPress:
            return .hold
        case .swipeUp, .swipeDown, .swipeLeft, .swipeRight,
             .swipeUpLeft, .swipeUpRight, .swipeDownLeft, .swipeDownRight:
            return .directionalSwipe
        case .pressAndSwipeUp, .pressAndSwipeDown, .pressAndSwipeLeft, .pressAndSwipeRight,
             .pressAndSwipeUpLeft, .pressAndSwipeUpRight, .pressAndSwipeDownLeft, .pressAndSwipeDownRight:
            return .pressAndSwipe
        case .pinchIn, .pinchOut, .rotateClockwise, .rotateCounterclockwise, .forceTouch:
            return .advanced
        }
    }

    public var displayName: String {
        switch self {
        case .singleTap: return "Single Tap"
        case .doubleTap: return "Double Tap"
        case .tripleTap: return "Triple Tap"
        case .singleClick: return "Single Click"
        case .doubleClick: return "Double Click"
        case .tripleClick: return "Triple Click"
        case .touchAndHold: return "Touch & Hold"
        case .clickAndHold: return "Click & Hold"
        case .longPress: return "Long Press"
        case .swipeUp: return "Swipe Up"
        case .swipeDown: return "Swipe Down"
        case .swipeLeft: return "Swipe Left"
        case .swipeRight: return "Swipe Right"
        case .swipeUpLeft: return "Swipe Up-Left"
        case .swipeUpRight: return "Swipe Up-Right"
        case .swipeDownLeft: return "Swipe Down-Left"
        case .swipeDownRight: return "Swipe Down-Right"
        case .pressAndSwipeUp: return "Press + Swipe Up"
        case .pressAndSwipeDown: return "Press + Swipe Down"
        case .pressAndSwipeLeft: return "Press + Swipe Left"
        case .pressAndSwipeRight: return "Press + Swipe Right"
        case .pressAndSwipeUpLeft: return "Press + Swipe Up-Left"
        case .pressAndSwipeUpRight: return "Press + Swipe Up-Right"
        case .pressAndSwipeDownLeft: return "Press + Swipe Down-Left"
        case .pressAndSwipeDownRight: return "Press + Swipe Down-Right"
        case .pinchIn: return "Pinch In"
        case .pinchOut: return "Pinch Out"
        case .rotateClockwise: return "Rotate Clockwise"
        case .rotateCounterclockwise: return "Rotate Counterclockwise"
        case .forceTouch: return "Force Touch"
        }
    }

    public var supportsContinuousExecution: Bool {
        switch category {
        case .directionalSwipe, .pressAndSwipe:
            return true
        case .advanced:
            return self == .pinchIn || self == .pinchOut || self == .rotateClockwise || self == .rotateCounterclockwise
        default:
            return false
        }
    }

    public var requiresPhysicalClick: Bool {
        switch category {
        case .physicalClick, .pressAndSwipe:
            return true
        case .hold:
            return self == .clickAndHold
        default:
            return false
        }
    }
}

public struct KeyboardModifierMask: OptionSet, Codable, Hashable, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static let command = KeyboardModifierMask(rawValue: 1 << 0)
    public static let option  = KeyboardModifierMask(rawValue: 1 << 1)
    public static let control = KeyboardModifierMask(rawValue: 1 << 2)
    public static let shift   = KeyboardModifierMask(rawValue: 1 << 3)

    public var displayString: String {
        var parts: [String] = []
        if contains(.control) { parts.append("⌃") }
        if contains(.option) { parts.append("⌥") }
        if contains(.shift) { parts.append("⇧") }
        if contains(.command) { parts.append("⌘") }
        return parts.isEmpty ? "None" : parts.joined()
    }
}

public struct GestureRecognitionParameters: Codable, Equatable, Hashable, Sendable {
    public var maxTapDuration: TimeInterval
    public var doubleTapInterval: TimeInterval
    public var tripleTapInterval: TimeInterval
    public var longPressDuration: TimeInterval
    public var minSwipeDistance: Double
    public var directionToleranceDegrees: Double
    public var movementTolerance: Double
    public var pressureThreshold: Double
    public var sensitivity: Double
    public var cooldown: TimeInterval
    public var continuousInterval: TimeInterval

    public init(
        maxTapDuration: TimeInterval = 0.24,
        doubleTapInterval: TimeInterval = 0.32,
        tripleTapInterval: TimeInterval = 0.36,
        longPressDuration: TimeInterval = 0.50,
        minSwipeDistance: Double = 0.08,
        directionToleranceDegrees: Double = 22.5,
        movementTolerance: Double = 0.03,
        pressureThreshold: Double = 0.65,
        sensitivity: Double = 1.0,
        cooldown: TimeInterval = 0.15,
        continuousInterval: TimeInterval = 0.05
    ) {
        self.maxTapDuration = maxTapDuration
        self.doubleTapInterval = doubleTapInterval
        self.tripleTapInterval = tripleTapInterval
        self.longPressDuration = longPressDuration
        self.minSwipeDistance = minSwipeDistance
        self.directionToleranceDegrees = directionToleranceDegrees
        self.movementTolerance = movementTolerance
        self.pressureThreshold = pressureThreshold
        self.sensitivity = sensitivity
        self.cooldown = cooldown
        self.continuousInterval = continuousInterval
    }
}

public enum GestureLifecycleState: String, Codable, Sendable {
    case idle
    case touchBegan
    case candidateDetected
    case tracking
    case recognized
    case completed
    case cancelled
}

public struct GestureEvent: Equatable, Identifiable, Sendable {
    public let id: UUID
    public let gestureType: GestureType
    public let fingerCount: Int
    public let modifiers: KeyboardModifierMask
    public let startingZoneID: UUID
    public let startingZoneName: String
    public let currentZoneID: UUID?
    public let startPoint: NormalizedPoint
    public let currentPoint: NormalizedPoint
    public let delta: NormalizedVector
    public let cumulativeDistance: Double
    public let velocity: Double
    public let duration: TimeInterval
    public let isPhysicalClick: Bool
    public let pressure: Double
    public let state: GestureLifecycleState
    public let isContinuousUpdate: Bool
    public let timestamp: TimeInterval
    public let isSimulated: Bool

    public init(
        id: UUID = UUID(),
        gestureType: GestureType,
        fingerCount: Int,
        modifiers: KeyboardModifierMask = [],
        startingZoneID: UUID,
        startingZoneName: String,
        currentZoneID: UUID?,
        startPoint: NormalizedPoint,
        currentPoint: NormalizedPoint,
        delta: NormalizedVector,
        cumulativeDistance: Double,
        velocity: Double,
        duration: TimeInterval,
        isPhysicalClick: Bool,
        pressure: Double,
        state: GestureLifecycleState,
        isContinuousUpdate: Bool = false,
        timestamp: TimeInterval,
        isSimulated: Bool = false
    ) {
        self.id = id
        self.gestureType = gestureType
        self.fingerCount = fingerCount
        self.modifiers = modifiers
        self.startingZoneID = startingZoneID
        self.startingZoneName = startingZoneName
        self.currentZoneID = currentZoneID
        self.startPoint = startPoint
        self.currentPoint = currentPoint
        self.delta = delta
        self.cumulativeDistance = cumulativeDistance
        self.velocity = velocity
        self.duration = duration
        self.isPhysicalClick = isPhysicalClick
        self.pressure = pressure
        self.state = state
        self.isContinuousUpdate = isContinuousUpdate
        self.timestamp = timestamp
        self.isSimulated = isSimulated
    }
}

public struct GestureCapabilityStatus: Equatable, Sendable {
    public let gestureType: GestureType
    public let isSupported: Bool
    public let reason: String
}
