//
//  SystemActionHelpers.swift
//  TrackControl
//

import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import OSLog

/// Safe, non-recursive synthetic HID & keyboard event dispatcher and dynamic framework adapters.
public enum SystemActionHelpers {
    // MARK: - Synthetic Keyboard & HID Keys

    public static func postKeyCombo(keyCode: CGKeyCode, modifiers: KeyboardModifierMask) -> Bool {
        guard let source = CGEventSource(stateID: .hidSystemState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) else {
            return false
        }

        var flags = CGEventFlags()
        if modifiers.contains(.command) { flags.insert(.maskCommand) }
        if modifiers.contains(.option) { flags.insert(.maskAlternate) }
        if modifiers.contains(.control) { flags.insert(.maskControl) }
        if modifiers.contains(.shift) { flags.insert(.maskShift) }

        down.flags = flags
        up.flags = flags
        down.setIntegerValueField(.eventSourceUserData, value: NativeEventInterceptor.syntheticEventUserDataTag)
        up.setIntegerValueField(.eventSourceUserData, value: NativeEventInterceptor.syntheticEventUserDataTag)

        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        return true
    }

    public static func postKeySequence(_ steps: [(keyCode: CGKeyCode, modifiers: KeyboardModifierMask)]) async -> Bool {
        for step in steps {
            guard postKeyCombo(keyCode: step.keyCode, modifiers: step.modifiers) else { return false }
            try? await Task.sleep(for: .milliseconds(35))
        }
        return true
    }

    public static func parseShortcut(_ shortcutString: String) -> (keyCode: CGKeyCode, modifiers: KeyboardModifierMask)? {
        let tokens = shortcutString
            .lowercased()
            .split(separator: "+")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard let keyToken = tokens.last, let code = keyCodeLookup[keyToken] else {
            return nil
        }
        var mods = KeyboardModifierMask()
        for mod in tokens.dropLast() {
            switch mod {
            case "cmd", "command", "⌘": mods.insert(.command)
            case "opt", "option", "alt", "⌥": mods.insert(.option)
            case "ctrl", "control", "⌃": mods.insert(.control)
            case "shift", "⇧": mods.insert(.shift)
            default: return nil
            }
        }
        return (code, mods)
    }

    public static func typeText(_ text: String) -> Bool {
        guard !text.isEmpty, let source = CGEventSource(stateID: .hidSystemState) else { return false }
        for scalar in text.utf16 {
            var codeUnit = scalar
            guard let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true),
                  let up = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false) else {
                return false
            }
            down.keyboardSetUnicodeString(stringLength: 1, unicodeString: &codeUnit)
            up.keyboardSetUnicodeString(stringLength: 1, unicodeString: &codeUnit)
            down.setIntegerValueField(.eventSourceUserData, value: NativeEventInterceptor.syntheticEventUserDataTag)
            up.setIntegerValueField(.eventSourceUserData, value: NativeEventInterceptor.syntheticEventUserDataTag)
            down.post(tap: .cghidEventTap)
            up.post(tap: .cghidEventTap)
        }
        return true
    }

    /// Posts media/brightness special HID keys (`NX_KEYTYPE_*` from IOKit hidsystem/ev_keymap.h).
    @MainActor
    public static func postHIDSpecialKey(_ nxKeyType: Int32) -> Bool {
        func send(isDown: Bool) -> Bool {
            let flags = NSEvent.ModifierFlags(rawValue: isDown ? 0xA00 : 0xB00)
            let data1 = Int((Int(nxKeyType) << 16) | ((isDown ? 0xA : 0xB) << 8))
            guard let nsEvent = NSEvent.otherEvent(
                with: .systemDefined,
                location: .zero,
                modifierFlags: flags,
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: 0,
                context: nil,
                subtype: 8,
                data1: data1,
                data2: -1
            ), let cg = nsEvent.cgEvent else {
                return false
            }
            cg.setIntegerValueField(.eventSourceUserData, value: NativeEventInterceptor.syntheticEventUserDataTag)
            cg.post(tap: .cghidEventTap)
            return true
        }
        return send(isDown: true) && send(isDown: false)
    }

    public static let keyCodeLookup: [String: CGKeyCode] = [
        "a": 0x00, "s": 0x01, "d": 0x02, "f": 0x03, "h": 0x04, "g": 0x05, "z": 0x06, "x": 0x07,
        "c": 0x08, "v": 0x09, "b": 0x0B, "q": 0x0C, "w": 0x0D, "e": 0x0E, "r": 0x0F, "y": 0x10,
        "t": 0x11, "1": 0x12, "2": 0x13, "3": 0x14, "4": 0x15, "6": 0x16, "5": 0x17, "=": 0x18,
        "9": 0x19, "7": 0x1A, "-": 0x1B, "8": 0x1C, "0": 0x1D, "]": 0x1E, "o": 0x1F, "u": 0x20,
        "[": 0x21, "i": 0x22, "p": 0x23, "return": 0x24, "enter": 0x24, "l": 0x25, "j": 0x26,
        "'": 0x27, "k": 0x28, ";": 0x29, "\\": 0x2A, ",": 0x2B, "/": 0x2C, "n": 0x2D, "m": 0x2E,
        ".": 0x2F, "tab": 0x30, "space": 0x31, "`": 0x32, "delete": 0x33, "backspace": 0x33,
        "escape": 0x35, "esc": 0x35, "f5": 0x60, "f11": 0x67, "left": 0x7B, "right": 0x7C,
        "down": 0x7D, "up": 0x7E
    ]

    // MARK: - Safe Subprocess Execution

    public struct ProcessOutput: Sendable {
        public let terminationStatus: Int32
        public let stdout: String
        public let stderr: String
    }

    public static func runExecutable(
        path: String,
        arguments: [String],
        stdinText: String? = nil,
        timeoutSeconds: TimeInterval = 15.0
    ) async throws -> ProcessOutput {
        guard FileManager.default.isExecutableFile(atPath: path) else {
            throw ActionValidationError.invalidParameter("Executable not found or not executable at '\(path)'.")
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        if let stdinText {
            let stdinPipe = Pipe()
            process.standardInput = stdinPipe
            if let data = stdinText.data(using: .utf8) {
                stdinPipe.fileHandleForWriting.write(data)
            }
            try? stdinPipe.fileHandleForWriting.close()
        }

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let box = ProcessContinuationBox(continuation)

                process.terminationHandler = { proc in
                    let outData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                    let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                    let outStr = String(data: outData, encoding: .utf8) ?? ""
                    let errStr = String(data: errData, encoding: .utf8) ?? ""
                    box.resume(with: .success(ProcessOutput(terminationStatus: proc.terminationStatus, stdout: outStr, stderr: errStr)))
                }

                do {
                    try process.run()
                } catch {
                    box.resume(with: .failure(error))
                    return
                }

                DispatchQueue.global().asyncAfter(deadline: .now() + timeoutSeconds) {
                    if process.isRunning {
                        process.terminate()
                        box.resume(with: .failure(ActionExecutionError.timedOut(timeoutSeconds)))
                    }
                }
            }
        } onCancel: {
            if process.isRunning {
                process.terminate()
            }
        }
    }

    private final class ProcessContinuationBox: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<ProcessOutput, Error>?

        init(_ continuation: CheckedContinuation<ProcessOutput, Error>) {
            self.continuation = continuation
        }

        func resume(with result: Result<ProcessOutput, Error>) {
            lock.lock()
            let cont = continuation
            continuation = nil
            lock.unlock()
            cont?.resume(with: result)
        }
    }

    public enum ActionExecutionError: Error, LocalizedError {
        case timedOut(TimeInterval)

        public var errorDescription: String? {
            switch self {
            case .timedOut(let sec):
                return "Execution timed out after \(Int(sec))s."
            }
        }
    }

    // MARK: - Isolated Dynamic Bridges (DisplayServices & CoreBrightness)

    public final class DisplayServicesBridge: @unchecked Sendable {
        public static let shared = DisplayServicesBridge()

        private typealias CanChangeFn = @convention(c) (CGDirectDisplayID) -> Bool
        private typealias GetBrightnessFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
        private typealias SetBrightnessFn = @convention(c) (CGDirectDisplayID, Float) -> Int32

        private let handle: UnsafeMutableRawPointer?
        private let canChangeFn: CanChangeFn?
        private let getBrightnessFn: GetBrightnessFn?
        private let setBrightnessFn: SetBrightnessFn?

        private init() {
            let h = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
            self.handle = h
            if let h {
                self.canChangeFn = unsafeBitCast(dlsym(h, "DisplayServicesCanChangeBrightness"), to: CanChangeFn?.self)
                self.getBrightnessFn = unsafeBitCast(dlsym(h, "DisplayServicesGetBrightness"), to: GetBrightnessFn?.self)
                self.setBrightnessFn = unsafeBitCast(dlsym(h, "DisplayServicesSetBrightness"), to: SetBrightnessFn?.self)
            } else {
                self.canChangeFn = nil
                self.getBrightnessFn = nil
                self.setBrightnessFn = nil
            }
        }

        public var isDirectControlAvailable: Bool {
            guard let canChangeFn, let getBrightnessFn, let _ = setBrightnessFn else { return false }
            let disp = CGMainDisplayID()
            guard canChangeFn(disp) else { return false }
            var current: Float = 0
            return getBrightnessFn(disp, &current) == 0
        }

        public func getBrightness() -> Double? {
            guard let getBrightnessFn else { return nil }
            var val: Float = 0
            let status = getBrightnessFn(CGMainDisplayID(), &val)
            guard status == 0 else { return nil }
            return Double(min(max(val, 0), 1))
        }

        public func setBrightness(_ value: Double) -> Bool {
            guard let setBrightnessFn, isDirectControlAvailable else { return false }
            let clamped = Float(min(max(value, 0.0), 1.0))
            return setBrightnessFn(CGMainDisplayID(), clamped) == 0
        }
    }

    public final class CoreBrightnessBridge: @unchecked Sendable {
        public static let shared = CoreBrightnessBridge()
        private let handle: UnsafeMutableRawPointer?

        private init() {
            self.handle = dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY)
        }

        public var isAvailable: Bool {
            guard handle != nil, let cls = NSClassFromString("KeyboardBrightnessClient") else { return false }
            return cls.instancesRespond(to: NSSelectorFromString("copyKeyboardBacklightIDs"))
        }

        @MainActor
        public func adjustKeyboardBacklight(delta: Double) -> Result<Double, ActionValidationError> {
            guard let cls = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type else {
                return .failure(.invalidParameter("CoreBrightness KeyboardBrightnessClient unavailable."))
            }
            let client = cls.init()
            let copySel = NSSelectorFromString("copyKeyboardBacklightIDs")
            guard client.responds(to: copySel),
                  let idsUnmanaged = client.perform(copySel)?.takeRetainedValue() as? [NSNumber],
                  let kbID = idsUnmanaged.first else {
                return .failure(.invalidParameter("No built-in keyboard backlight found."))
            }

            let getSel = NSSelectorFromString("brightnessForKeyboard:")
            let setSel = NSSelectorFromString("setBrightness:forKeyboard:")
            guard client.responds(to: getSel), client.responds(to: setSel) else {
                return .failure(.invalidParameter("Keyboard backlight selectors unavailable on this macOS version."))
            }

            typealias GetFn = @convention(c) (AnyObject, Selector, NSNumber) -> Float
            typealias SetFn = @convention(c) (AnyObject, Selector, Float, NSNumber) -> Bool

            let getIMP = client.method(for: getSel)
            let setIMP = client.method(for: setSel)
            let getBrightness = unsafeBitCast(getIMP, to: GetFn.self)
            let setBrightness = unsafeBitCast(setIMP, to: SetFn.self)

            let current = Double(getBrightness(client, getSel, kbID))
            let target = min(max(current + delta, 0.0), 1.0)
            let ok = setBrightness(client, setSel, Float(target), kbID)
            return ok ? .success(target) : .failure(.invalidParameter("Failed to update keyboard backlight level."))
        }
    }
}
