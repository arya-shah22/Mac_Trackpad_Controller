//
//  AudioActions.swift
//  TrackControl
//

import AudioToolbox
import CoreAudio
import Foundation

public enum CoreAudioHelper {
    public static func defaultOutputDeviceID() -> AudioDeviceID? {
        var deviceID = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &deviceID)
        guard status == noErr, deviceID != AudioDeviceID(kAudioObjectUnknown) else { return nil }
        return deviceID
    }

    public static func outputDeviceSupportsSoftwareVolume(_ deviceID: AudioDeviceID) -> Bool {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &addr) else { return false }
        var isSettable: DarwinBoolean = false
        let status = AudioObjectIsPropertySettable(deviceID, &addr, &isSettable)
        return status == noErr && isSettable.boolValue
    }

    public static func getVolume() -> Double? {
        guard let device = defaultOutputDeviceID() else { return nil }
        var volume: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(device, &addr) else { return nil }
        let status = AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &volume)
        guard status == noErr else { return nil }
        return Double(min(max(volume, 0.0), 1.0))
    }

    public static func setVolume(_ value: Double) -> Result<Double, ActionValidationError> {
        guard let device = defaultOutputDeviceID() else {
            return .failure(.invalidParameter("No active audio output device detected."))
        }
        guard outputDeviceSupportsSoftwareVolume(device) else {
            return .failure(.invalidParameter("Current audio output device does not expose software volume controls."))
        }
        var clamped = Float32(min(max(value, 0.0), 1.0))
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectSetPropertyData(device, &addr, 0, nil, UInt32(MemoryLayout<Float32>.size), &clamped)
        guard status == noErr else {
            return .failure(.invalidParameter("CoreAudio failed to set volume (status \(status))."))
        }
        return .success(Double(clamped))
    }

    public static func getMuted() -> Bool? {
        guard let device = defaultOutputDeviceID() else { return nil }
        var muted: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(device, &addr) else { return nil }
        let status = AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &muted)
        return status == noErr ? (muted != 0) : nil
    }

    public static func setMuted(_ mute: Bool) -> Result<Bool, ActionValidationError> {
        guard let device = defaultOutputDeviceID() else {
            return .failure(.invalidParameter("No active audio output device detected."))
        }
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(device, &addr) else {
            return .failure(.invalidParameter("Current audio output device does not support mute control."))
        }
        var val: UInt32 = mute ? 1 : 0
        let status = AudioObjectSetPropertyData(device, &addr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &val)
        guard status == noErr else {
            return .failure(.invalidParameter("CoreAudio failed to set mute state (status \(status))."))
        }
        return .success(mute)
    }

    public static func listOutputDevices() -> [(id: AudioDeviceID, name: String)] {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr,
              size > 0 else { return [] }
        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        var ids = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &ids) == noErr else {
            return []
        }

        var results: [(AudioDeviceID, String)] = []
        for devID in ids {
            var streamAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyStreams,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            )
            var streamSize: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(devID, &streamAddr, 0, nil, &streamSize) == noErr,
                  streamSize > 0 else { continue }

            var nameAddr = AudioObjectPropertyAddress(
                mSelector: kAudioObjectPropertyName,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            var cfName: CFString = "" as CFString
            var nameSize = UInt32(MemoryLayout<CFString>.size)
            let nameOK = withUnsafeMutablePointer(to: &cfName) { ptr in
                AudioObjectGetPropertyData(devID, &nameAddr, 0, nil, &nameSize, ptr) == noErr
            }
            if nameOK {
                results.append((devID, cfName as String))
            }
        }
        return results
    }

    public static func selectOutputDevice(named targetName: String) -> Result<String, ActionValidationError> {
        let devices = listOutputDevices()
        guard let match = devices.first(where: { $0.name.localizedCaseInsensitiveContains(targetName) }) else {
            return .failure(.invalidParameter("No output audio device matching '\(targetName)'."))
        }
        var devID = match.id
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, UInt32(MemoryLayout<AudioDeviceID>.size), &devID)
        guard status == noErr else {
            return .failure(.invalidParameter("Failed to switch default output device (status \(status))."))
        }
        return .success(match.name)
    }
}

public struct AudioAdjustVolumeAction: TrackControlAction {
    public let direction: Double // +1 increase, -1 decrease
    public let metadata: ActionMetadata

    public init(increase: Bool) {
        self.direction = increase ? 1.0 : -1.0
        self.metadata = ActionMetadata(
            actionTypeID: increase ? "audio.volume.up" : "audio.volume.down",
            displayName: increase ? "Increase Volume" : "Decrease Volume",
            description: increase ? "Increases system audio output volume via CoreAudio." : "Decreases system audio output volume via CoreAudio.",
            category: .audio,
            systemIconName: increase ? "speaker.wave.3.fill" : "speaker.wave.1.fill",
            parameters: [
                ActionParameterDescriptor(key: "step", title: "Step Size (0.01–0.25)", kind: .number, defaultValue: "0.06")
            ],
            supportsContinuousExecution: true,
            safetyClassification: .safe
        )
    }

    public func availability() -> ActionAvailability {
        guard let dev = CoreAudioHelper.defaultOutputDeviceID() else {
            return ActionAvailability(isAvailable: false, reason: "No audio output device available.")
        }
        if !CoreAudioHelper.outputDeviceSupportsSoftwareVolume(dev) {
            return ActionAvailability(isAvailable: false, reason: "Output device lacks software volume control.")
        }
        return .available
    }

    public func validate(parameters: [String: String]) throws {
        if let raw = parameters["step"], let val = Double(raw), (val <= 0 || val > 0.5) {
            throw ActionValidationError.invalidParameter("Volume step must be between 0.01 and 0.5.")
        }
    }

    public func execute(context: ActionExecutionContext) async -> ActionExecutionResult {
        let step = Double(context.parameters["step"] ?? "") ?? context.stepSize
        let delta = context.isContinuousStep ? abs(context.continuousDelta) * direction : step * direction
        let current = CoreAudioHelper.getVolume() ?? 0.5
        if context.isDryRun {
            let next = min(max(current + delta, 0.0), 1.0)
            return .success("[Dry Run] Volume -> \(Int((next * 100).rounded()))%", value: next)
        }
        switch CoreAudioHelper.setVolume(current + (delta == 0 ? step * direction : delta)) {
        case .success(let updated):
            return .success("Volume \(Int((updated * 100).rounded()))%", value: updated)
        case .failure(let err):
            return .failure(err.localizedDescription)
        }
    }
}

public struct AudioSetVolumeAction: TrackControlAction {
    public let metadata = ActionMetadata(
        actionTypeID: "audio.volume.set",
        displayName: "Set Exact Volume",
        description: "Sets system audio output volume to an exact percentage (0–100).",
        category: .audio,
        systemIconName: "speaker.wave.2.fill",
        parameters: [
            ActionParameterDescriptor(key: "level", title: "Volume Percentage (0–100)", kind: .number, defaultValue: "50")
        ],
        safetyClassification: .safe
    )

    public init() {}

    public func availability() -> ActionAvailability { AudioAdjustVolumeAction(increase: true).availability() }

    public func validate(parameters: [String: String]) throws {
        guard let raw = parameters["level"], let pct = Double(raw), pct >= 0, pct <= 100 else {
            throw ActionValidationError.invalidParameter("Volume level must be 0–100.")
        }
    }

    public func execute(context: ActionExecutionContext) async -> ActionExecutionResult {
        let pct = Double(context.parameters["level"] ?? "50") ?? 50
        let clamped = min(max(pct / 100.0, 0.0), 1.0)
        if context.isDryRun {
            return .success("[Dry Run] Set Volume -> \(Int(pct))%", value: clamped)
        }
        switch CoreAudioHelper.setVolume(clamped) {
        case .success(let updated):
            return .success("Volume set to \(Int((updated * 100).rounded()))%", value: updated)
        case .failure(let err):
            return .failure(err.localizedDescription)
        }
    }
}

public struct AudioMuteAction: TrackControlAction {
    public enum Mode: Sendable { case mute, unmute, toggle }
    public let mode: Mode
    public let metadata: ActionMetadata

    public init(mode: Mode) {
        self.mode = mode
        switch mode {
        case .mute:
            self.metadata = ActionMetadata(
                actionTypeID: "audio.mute", displayName: "Mute Audio",
                description: "Mutes system audio output.", category: .audio,
                systemIconName: "speaker.slash.fill"
            )
        case .unmute:
            self.metadata = ActionMetadata(
                actionTypeID: "audio.unmute", displayName: "Unmute Audio",
                description: "Unmutes system audio output.", category: .audio,
                systemIconName: "speaker.wave.2.fill"
            )
        case .toggle:
            self.metadata = ActionMetadata(
                actionTypeID: "audio.mute.toggle", displayName: "Toggle Mute",
                description: "Toggles system audio mute state.", category: .audio,
                systemIconName: "speaker.slash.circle.fill"
            )
        }
    }

    public func availability() -> ActionAvailability {
        CoreAudioHelper.getMuted() != nil
            ? .available
            : ActionAvailability(isAvailable: false, reason: "Current output device does not expose mute property.")
    }

    public func validate(parameters: [String: String]) throws {}

    public func execute(context: ActionExecutionContext) async -> ActionExecutionResult {
        let current = CoreAudioHelper.getMuted() ?? false
        let target: Bool = switch mode {
        case .mute: true
        case .unmute: false
        case .toggle: !current
        }
        if context.isDryRun {
            return .success("[Dry Run] Audio \(target ? "Muted" : "Unmuted")")
        }
        switch CoreAudioHelper.setMuted(target) {
        case .success(let isMuted):
            return .success(isMuted ? "Audio Muted" : "Audio Unmuted")
        case .failure(let err):
            return .failure(err.localizedDescription)
        }
    }
}

public struct AudioSelectOutputDeviceAction: TrackControlAction {
    public let metadata = ActionMetadata(
        actionTypeID: "audio.output.select",
        displayName: "Select Audio Output Device",
        description: "Switches the default macOS audio output device by name.",
        category: .audio,
        systemIconName: "airpodsmax",
        parameters: [
            ActionParameterDescriptor(key: "deviceName", title: "Device Name", kind: .text, defaultValue: "MacBook", helpText: "Substring matching an available output device.")
        ]
    )

    public init() {}
    public func availability() -> ActionAvailability {
        CoreAudioHelper.listOutputDevices().isEmpty
            ? ActionAvailability(isAvailable: false, reason: "No CoreAudio output devices listed.")
            : .available
    }

    public func validate(parameters: [String: String]) throws {
        guard let name = parameters["deviceName"], !name.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw ActionValidationError.missingParameter("Audio output device name is required.")
        }
    }

    public func execute(context: ActionExecutionContext) async -> ActionExecutionResult {
        let name = context.parameters["deviceName"] ?? ""
        guard !name.isEmpty else { return .failure("Missing audio deviceName parameter.") }
        if context.isDryRun {
            return .success("[Dry Run] Select Output Device '\(name)'")
        }
        switch CoreAudioHelper.selectOutputDevice(named: name) {
        case .success(let matched):
            return .success("Output switched to \(matched)")
        case .failure(let err):
            return .failure(err.localizedDescription)
        }
    }
}
