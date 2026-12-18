//
//  NativeEventInterceptor.swift
//  TrackControl
//

import CoreGraphics
import Foundation
import OSLog

public struct InterceptionDecisionContext: Equatable, Sendable {
    public var isEngineActive: Bool
    public var emergencyDisabled: Bool
    public var activeZonePolicy: EventInterceptionPolicy
    public var activeZonePreservesNative: Bool
    public var hasTouchInActiveMappedZone: Bool

    public init(
        isEngineActive: Bool = false,
        emergencyDisabled: Bool = false,
        activeZonePolicy: EventInterceptionPolicy = .passthrough,
        activeZonePreservesNative: Bool = true,
        hasTouchInActiveMappedZone: Bool = false
    ) {
        self.isEngineActive = isEngineActive
        self.emergencyDisabled = emergencyDisabled
        self.activeZonePolicy = activeZonePolicy
        self.activeZonePreservesNative = activeZonePreservesNative
        self.hasTouchInActiveMappedZone = hasTouchInActiveMappedZone
    }

    /// Pure deterministic rule used both by CGEventTap and unit tests:
    /// Zone-entry pre-suppression in Automatic/Exclusive modes, keeping Center/unmapped zones native and failing open.
    public func shouldSuppressPointerEvent(eventType: CGEventType) -> Bool {
        guard isEngineActive, !emergencyDisabled else { return false }
        guard hasTouchInActiveMappedZone, !activeZonePreservesNative else { return false }
        guard activeZonePolicy == .automatic || activeZonePolicy == .exclusive else { return false }

        switch eventType {
        case .mouseMoved,
             .leftMouseDown, .leftMouseUp, .leftMouseDragged,
             .rightMouseDown, .rightMouseUp, .rightMouseDragged,
             .otherMouseDown, .otherMouseUp, .otherMouseDragged,
             .scrollWheel:
            return true
        default:
            return false
        }
    }
}

public struct EventInterceptionStatus: Equatable, Sendable {
    public var isTapInstalled: Bool
    public var isSuppressingCurrently: Bool
    public var suppressedEventCount: Int
    public var timeoutRecoveryCount: Int
    public var isPhysicalMouseDown: Bool
    public var lastError: String?
    public var limitationsSummary: String

    public static let defaultLimitations =
        "CGEventTap can intercept pointer moves, clicks, drags, scroll wheel, and modifier changes when Accessibility/Input Monitoring permissions are granted. System-level multi-finger Dock/WindowServer gestures (Mission Control, App Expose, Launchpad) are handled below CGEventTap and cannot be suppressed post-recognition."
}

public final class NativeEventInterceptor: @unchecked Sendable {
    /// Magic userData tag attached to synthetic CGEvents emitted by TrackControl to prevent recursion.
    public static let syntheticEventUserDataTag: Int64 = 0x5443_544C // "TCTL"

    private var lock = os_unfair_lock_s()
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var context = InterceptionDecisionContext()
    private var physicalButtonPressed = false
    private var suppressedCount = 0
    private var timeoutCount = 0
    private var lastError: String?

    private var onPhysicalClickChanged: (@Sendable (Bool) -> Void)?
    private var onModifiersChanged: (@Sendable (KeyboardModifierMask) -> Void)?
    private var onEmergencyShortcutTriggered: (@Sendable () -> Void)?

    private var emergencyKeyCode: Int64 = 53
    private var emergencyModifiers: KeyboardModifierMask = [.control, .option, .command]

    public init() {}

    deinit {
        stop()
    }

    public func setCallbacks(
        onPhysicalClickChanged: @escaping @Sendable (Bool) -> Void,
        onModifiersChanged: @escaping @Sendable (KeyboardModifierMask) -> Void,
        onEmergencyShortcutTriggered: @escaping @Sendable () -> Void
    ) {
        os_unfair_lock_lock(&lock)
        self.onPhysicalClickChanged = onPhysicalClickChanged
        self.onModifiersChanged = onModifiersChanged
        self.onEmergencyShortcutTriggered = onEmergencyShortcutTriggered
        os_unfair_lock_unlock(&lock)
    }

    public func configureEmergencyShortcut(keyCode: Int, modifiers: KeyboardModifierMask) {
        os_unfair_lock_lock(&lock)
        self.emergencyKeyCode = Int64(keyCode)
        self.emergencyModifiers = modifiers
        os_unfair_lock_unlock(&lock)
    }

    public func updateContext(_ newContext: InterceptionDecisionContext) {
        os_unfair_lock_lock(&lock)
        self.context = newContext
        os_unfair_lock_unlock(&lock)
    }

    public func triggerEmergencyFailOpen() {
        os_unfair_lock_lock(&lock)
        self.context.emergencyDisabled = true
        self.context.hasTouchInActiveMappedZone = false
        os_unfair_lock_unlock(&lock)
    }

    public func start() -> Bool {
        os_unfair_lock_lock(&lock)
        if eventTap != nil {
            os_unfair_lock_unlock(&lock)
            return true
        }
        os_unfair_lock_unlock(&lock)

        let mask: CGEventMask =
            (1 << CGEventType.mouseMoved.rawValue) |
            (1 << CGEventType.leftMouseDown.rawValue) |
            (1 << CGEventType.leftMouseUp.rawValue) |
            (1 << CGEventType.leftMouseDragged.rawValue) |
            (1 << CGEventType.rightMouseDown.rawValue) |
            (1 << CGEventType.rightMouseUp.rawValue) |
            (1 << CGEventType.rightMouseDragged.rawValue) |
            (1 << CGEventType.scrollWheel.rawValue) |
            (1 << CGEventType.flagsChanged.rawValue) |
            (1 << CGEventType.keyDown.rawValue)

        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { proxy, type, event, refcon in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                let interceptor = Unmanaged<NativeEventInterceptor>.fromOpaque(refcon).takeUnretainedValue()
                return interceptor.handleCGEvent(proxy: proxy, type: type, event: event)
            },
            userInfo: refcon
        ) else {
            os_unfair_lock_lock(&lock)
            lastError = "Unable to install CGEventTap (Accessibility or Input Monitoring permission required)."
            os_unfair_lock_unlock(&lock)
            TCLog.events.warning("CGEventTap creation failed; running without event suppression")
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        os_unfair_lock_lock(&lock)
        self.eventTap = tap
        self.runLoopSource = source
        self.lastError = nil
        os_unfair_lock_unlock(&lock)
        TCLog.events.info("CGEventTap installed successfully")
        return true
    }

    public func stop() {
        os_unfair_lock_lock(&lock)
        let tap = self.eventTap
        let source = self.runLoopSource
        self.eventTap = nil
        self.runLoopSource = nil
        self.physicalButtonPressed = false
        os_unfair_lock_unlock(&lock)

        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
    }

    public func status() -> EventInterceptionStatus {
        os_unfair_lock_lock(&lock)
        let installed = (eventTap != nil)
        let suppressing = context.shouldSuppressPointerEvent(eventType: .mouseMoved)
        let sCount = suppressedCount
        let tCount = timeoutCount
        let clicked = physicalButtonPressed
        let err = lastError
        os_unfair_lock_unlock(&lock)

        return EventInterceptionStatus(
            isTapInstalled: installed,
            isSuppressingCurrently: suppressing,
            suppressedEventCount: sCount,
            timeoutRecoveryCount: tCount,
            isPhysicalMouseDown: clicked,
            lastError: err,
            limitationsSummary: EventInterceptionStatus.defaultLimitations
        )
    }

    private func handleCGEvent(
        proxy: CGEventTapProxy,
        type: CGEventType,
        event: CGEvent
    ) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            os_unfair_lock_lock(&lock)
            let tap = self.eventTap
            timeoutCount += 1
            let count = timeoutCount
            os_unfair_lock_unlock(&lock)

            if let tap, count <= 10 {
                CGEvent.tapEnable(tap: tap, enable: true)
            } else {
                triggerEmergencyFailOpen()
            }
            return Unmanaged.passUnretained(event)
        }

        // Prevent synthetic event recursion
        if event.getIntegerValueField(.eventSourceUserData) == Self.syntheticEventUserDataTag {
            return Unmanaged.passUnretained(event)
        }

        // Check emergency disable shortcut ONLY (never log or inspect typed text)
        if type == .keyDown {
            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
            let mods = Self.modifiers(from: event.flags)
            os_unfair_lock_lock(&lock)
            let matchEmergency = (keyCode == emergencyKeyCode && mods == emergencyModifiers && !emergencyModifiers.isEmpty)
            let emergencyCB = onEmergencyShortcutTriggered
            os_unfair_lock_unlock(&lock)

            if matchEmergency {
                triggerEmergencyFailOpen()
                emergencyCB?()
                return nil
            }
            return Unmanaged.passUnretained(event)
        }

        if type == .flagsChanged {
            let mods = Self.modifiers(from: event.flags)
            os_unfair_lock_lock(&lock)
            let cb = onModifiersChanged
            os_unfair_lock_unlock(&lock)
            cb?(mods)
            return Unmanaged.passUnretained(event)
        }

        // Track physical mouse click state before checking suppression
        if type == .leftMouseDown || type == .leftMouseUp {
            let down = (type == .leftMouseDown)
            os_unfair_lock_lock(&lock)
            physicalButtonPressed = down
            let cb = onPhysicalClickChanged
            os_unfair_lock_unlock(&lock)
            cb?(down)
        }

        os_unfair_lock_lock(&lock)
        let shouldSuppress = context.shouldSuppressPointerEvent(eventType: type)
        if shouldSuppress {
            suppressedCount += 1
        }
        os_unfair_lock_unlock(&lock)

        return shouldSuppress ? nil : Unmanaged.passUnretained(event)
    }

    public static func modifiers(from flags: CGEventFlags) -> KeyboardModifierMask {
        var mask = KeyboardModifierMask()
        if flags.contains(.maskCommand) { mask.insert(.command) }
        if flags.contains(.maskAlternate) { mask.insert(.option) }
        if flags.contains(.maskControl) { mask.insert(.control) }
        if flags.contains(.maskShift) { mask.insert(.shift) }
        return mask
    }
}
