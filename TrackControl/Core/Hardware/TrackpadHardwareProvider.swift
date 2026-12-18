//
//  TrackpadHardwareProvider.swift
//  TrackControl
//

import AppKit
import Foundation
import OSLog

public protocol TrackpadHardwareProviding: AnyObject, Sendable {
    func probeHardware() -> TrackpadHardwareStatus
    func start(onFrame: @escaping @Sendable (RawTrackpadFrame) -> Void) throws
    func stop()
    func pause()
    func resume()
}

public enum TrackpadHardwareError: Error, LocalizedError, Sendable {
    case frameworkUnavailable(String)
    case startFailed(String)

    public var errorDescription: String? {
        switch self {
        case .frameworkUnavailable(let msg): return msg
        case .startFailed(let msg): return msg
        }
    }
}

/// Thread-safe singleton bridge for C callback routing without capture-context crashes.
private final class MultitouchCallbackRouter: @unchecked Sendable {
    static let shared = MultitouchCallbackRouter()
    private let lock = NSLock()
    private var handler: (@Sendable (RawTrackpadFrame) -> Void)?
    private var isPaused: Bool = false

    func setHandler(_ handler: (@Sendable (RawTrackpadFrame) -> Void)?) {
        lock.lock()
        self.handler = handler
        lock.unlock()
    }

    func setPaused(_ paused: Bool) {
        lock.lock()
        self.isPaused = paused
        lock.unlock()
    }

    func handleCFrame(
        deviceID: UInt64,
        contactsPtr: UnsafePointer<MTContactStruct>?,
        count: Int32,
        timestamp: Double,
        frame: Int32
    ) {
        lock.lock()
        let activeHandler = self.isPaused ? nil : self.handler
        lock.unlock()
        guard let activeHandler else { return }

        var contacts: [RawTouchContact] = []
        if count > 0, let contactsPtr {
            contacts.reserveCapacity(Int(count))
            for idx in 0..<Int(count) {
                let c = contactsPtr[idx]
                // MultitouchSupport normalized coordinates use bottom-left Y (0=bottom, 1=top).
                // Convert to TrackControl's documented top-left origin (0=top, 1=bottom).
                let normPos = NormalizedPoint(
                    x: Double(c.normalizedVector.position.x),
                    y: 1.0 - Double(c.normalizedVector.position.y)
                ).clamped()
                let normVel = NormalizedVector(
                    dx: Double(c.normalizedVector.velocity.x),
                    dy: -Double(c.normalizedVector.velocity.y)
                )
                let phase = Self.mapTouchPhase(c.state)
                let isActive = (c.state >= 1 && c.state <= 6)
                let rawPressure = max(0.0, min(Double(c.zTotal) / 2.5, 1.0))

                contacts.append(
                    RawTouchContact(
                        fingerID: c.fingerID,
                        pathIndex: c.pathIndex,
                        position: normPos,
                        velocity: normVel,
                        phase: phase,
                        pressure: rawPressure,
                        majorAxis: Double(c.majorAxis),
                        minorAxis: Double(c.minorAxis),
                        angleRadians: Double(c.angle),
                        isActive: isActive
                    )
                )
            }
        }

        let maxP = contacts.map(\.pressure).max() ?? 0.0
        let rawFrame = RawTrackpadFrame(
            frameNumber: frame,
            timestamp: timestamp > 0 ? timestamp : ProcessInfo.processInfo.systemUptime,
            deviceID: deviceID,
            contacts: contacts,
            isPhysicallyClicked: false,
            clickLocation: nil,
            forceStage: 0,
            maxPressure: maxP,
            isSimulated: false
        )
        activeHandler(rawFrame)
    }

    private static func mapTouchPhase(_ state: UInt32) -> RawTouchPhase {
        switch state {
        case 1, 2, 3: return .began
        case 4: return .moved
        case 5, 6: return .ended
        case 7: return .cancelled
        default: return .stationary
        }
    }
}

private let mtSwiftFrameTrampoline: MTSwiftFrameHandler = { deviceID, contacts, count, timestamp, frame in
    MultitouchCallbackRouter.shared.handleCFrame(
        deviceID: deviceID,
        contactsPtr: contacts,
        count: count,
        timestamp: timestamp,
        frame: frame
    )
}

public final class MultitouchHardwareProvider: TrackpadHardwareProviding, @unchecked Sendable {
    private let lock = NSLock()
    private var isListening = false
    private var isPaused = false
    private var lastFrameHandler: (@Sendable (RawTrackpadFrame) -> Void)?
    private var sleepObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?
    private var screenSleepObserver: NSObjectProtocol?
    private var screenWakeObserver: NSObjectProtocol?

    public init() {
        registerPowerObservers()
    }

    deinit {
        stop()
        let nc = NSWorkspace.shared.notificationCenter
        if let sleepObserver { nc.removeObserver(sleepObserver) }
        if let wakeObserver { nc.removeObserver(wakeObserver) }
        if let screenSleepObserver { nc.removeObserver(screenSleepObserver) }
        if let screenWakeObserver { nc.removeObserver(screenWakeObserver) }
    }

    public func probeHardware() -> TrackpadHardwareStatus {
        var devMeta = MTDeviceMetadataC()
        let probe = mt_bridge_probe(&devMeta)
        let errStr = withUnsafePointer(to: probe.errorMessage) { ptr in
            ptr.withMemoryRebound(to: CChar.self, capacity: 256) { String(cString: $0) }
        }

        let validationState: HardwareValidationState
        let message: String
        if !probe.frameworkLoaded || !probe.requiredSymbolsPresent {
            validationState = .unsupportedOrUnavailable
            message = errStr.isEmpty ? "MultitouchSupport.framework unavailable." : errStr
        } else if !probe.hasBuiltInDevice {
            let hasInputMonitoring = CGPreflightListenEventAccess()
            validationState = hasInputMonitoring ? .unsupportedOrUnavailable : .permissionRequired
            message = errStr.isEmpty ? "Built-in trackpad not accessible." : errStr
        } else {
            validationState = .ready
            message = "Built-in trackpad ready."
        }

        lock.lock()
        let listening = isListening
        let paused = isPaused
        lock.unlock()

        return TrackpadHardwareStatus(
            isFrameworkAvailable: probe.frameworkLoaded && probe.requiredSymbolsPresent,
            isBuiltInTrackpadDetected: probe.hasBuiltInDevice,
            isListening: listening,
            isPaused: paused,
            deviceID: devMeta.deviceID,
            familyID: devMeta.familyID,
            surfaceWidthMM: Double(devMeta.surfaceWidthHundredthsMM) / 100.0,
            surfaceHeightMM: Double(devMeta.surfaceHeightHundredthsMM) / 100.0,
            supportsForceTouch: devMeta.supportsForce,
            supportsActuation: devMeta.supportsActuation,
            validationState: validationState,
            statusMessage: message
        )
    }

    public func start(onFrame: @escaping @Sendable (RawTrackpadFrame) -> Void) throws {
        lock.lock()
        lastFrameHandler = onFrame
        if isListening {
            MultitouchCallbackRouter.shared.setHandler(onFrame)
            MultitouchCallbackRouter.shared.setPaused(isPaused)
            lock.unlock()
            return
        }
        lock.unlock()

        MultitouchCallbackRouter.shared.setHandler(onFrame)
        MultitouchCallbackRouter.shared.setPaused(false)

        var devMeta = MTDeviceMetadataC()
        var errBuf = [CChar](repeating: 0, count: 256)
        let started = mt_bridge_start_built_in(mtSwiftFrameTrampoline, &devMeta, &errBuf, errBuf.count)
        if !started {
            let msg = String(cString: errBuf)
            TCLog.hardware.error("Failed to start MultitouchSupport listener: \(msg, privacy: .public)")
            MultitouchCallbackRouter.shared.setHandler(nil)
            throw TrackpadHardwareError.startFailed(msg)
        }

        lock.lock()
        isListening = true
        isPaused = false
        lock.unlock()
        TCLog.hardware.info("Started built-in trackpad listener (deviceID=\(devMeta.deviceID))")
    }

    public func stop() {
        lock.lock()
        let wasListening = isListening
        isListening = false
        isPaused = false
        lastFrameHandler = nil
        lock.unlock()

        MultitouchCallbackRouter.shared.setHandler(nil)
        MultitouchCallbackRouter.shared.setPaused(false)
        if wasListening || mt_bridge_is_running() {
            mt_bridge_stop()
            TCLog.hardware.info("Stopped built-in trackpad listener")
        }
    }

    public func pause() {
        lock.lock()
        isPaused = true
        lock.unlock()
        MultitouchCallbackRouter.shared.setPaused(true)
    }

    public func resume() {
        lock.lock()
        isPaused = false
        let handler = lastFrameHandler
        let listening = isListening
        lock.unlock()

        MultitouchCallbackRouter.shared.setPaused(false)
        if !listening, let handler {
            try? start(onFrame: handler)
        }
    }

    private func registerPowerObservers() {
        let nc = NSWorkspace.shared.notificationCenter
        sleepObserver = nc.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            TCLog.hardware.info("System going to sleep; stopping multitouch listener cleanly")
            mt_bridge_stop()
            self.lock.lock()
            self.isListening = false
            self.lock.unlock()
        }
        wakeObserver = nc.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.lock.lock()
            let handler = self.lastFrameHandler
            let paused = self.isPaused
            self.lock.unlock()
            guard let handler, !paused else { return }
            TCLog.hardware.info("System woke up; re-attaching built-in trackpad listener")
            try? self.start(onFrame: handler)
        }
        screenSleepObserver = nc.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            MultitouchCallbackRouter.shared.setPaused(true)
        }
        screenWakeObserver = nc.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.lock.lock()
            let paused = self.isPaused
            self.lock.unlock()
            if !paused {
                MultitouchCallbackRouter.shared.setPaused(false)
            }
        }
    }
}

/// Explicitly labeled simulation hardware provider used in diagnostic test mode & automated tests.
public final class SimulatedTrackpadProvider: TrackpadHardwareProviding, @unchecked Sendable {
    private let lock = NSLock()
    private var handler: (@Sendable (RawTrackpadFrame) -> Void)?
    private var isPaused = false
    private var isRunning = false
    private var frameCounter: Int32 = 0

    public init() {}

    public func probeHardware() -> TrackpadHardwareStatus {
        lock.lock()
        let running = isRunning
        let paused = isPaused
        lock.unlock()
        return TrackpadHardwareStatus(
            isFrameworkAvailable: true,
            isBuiltInTrackpadDetected: true,
            isListening: running,
            isPaused: paused,
            deviceID: 0x51A0_0001,
            familyID: 100,
            surfaceWidthMM: 130.0,
            surfaceHeightMM: 80.0,
            supportsForceTouch: true,
            supportsActuation: true,
            validationState: .ready,
            statusMessage: "Simulation Mode Active (Not Real Hardware)"
        )
    }

    public func start(onFrame: @escaping @Sendable (RawTrackpadFrame) -> Void) throws {
        lock.lock()
        handler = onFrame
        isRunning = true
        isPaused = false
        lock.unlock()
    }

    public func stop() {
        lock.lock()
        isRunning = false
        isPaused = false
        handler = nil
        lock.unlock()
    }

    public func pause() {
        lock.lock()
        isPaused = true
        lock.unlock()
    }

    public func resume() {
        lock.lock()
        isPaused = false
        lock.unlock()
    }

    public func emit(frame: RawTrackpadFrame) {
        lock.lock()
        let activeHandler = (isRunning && !isPaused) ? handler : nil
        frameCounter += 1
        let num = frameCounter
        lock.unlock()
        guard let activeHandler else { return }

        let tagged = RawTrackpadFrame(
            frameNumber: frame.frameNumber == 0 ? num : frame.frameNumber,
            timestamp: frame.timestamp,
            deviceID: frame.deviceID == 0 ? 0x51A0_0001 : frame.deviceID,
            contacts: frame.contacts,
            isPhysicallyClicked: frame.isPhysicallyClicked,
            clickLocation: frame.clickLocation,
            forceStage: frame.forceStage,
            maxPressure: frame.maxPressure,
            isSimulated: true
        )
        activeHandler(tagged)
    }
}
