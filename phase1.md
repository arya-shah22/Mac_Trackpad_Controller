# TrackControl — Phase 1: Core Engine and Hardware Integration

## 1. Project overview

Develop a native macOS application named **TrackControl**.

TrackControl is a fully customizable trackpad gesture automation application that allows users to transform different physical areas of their MacBook's built-in trackpad into programmable controls.

The application must allow users to define custom trackpad zones, configure gestures and assign system actions without modifying source code.

The long-term objective is to build a lightweight, reliable, offline, production-quality macOS application.

This is Phase 1 of a three-phase development process. Focus on establishing a reliable core engine before implementing the complete user interface.

## 2. Target environment

- Hardware: MacBook Air M4.
- Architecture: Apple Silicon ARM64.
- RAM: 16 GB.
- Minimum deployment target: macOS 26.0+ (verified compatible with installed macOS 27.0, Xcode 27.0 and Swift 6.4).
- Input device: MacBook built-in trackpad only.
- External Magic Trackpad, Magic Mouse and third-party input devices are outside the V1 scope.
- Verify the actual installed macOS, Swift and Xcode versions before implementation.

## 3. Mandatory technology stack

- Swift 6.
- SwiftUI.
- AppKit.
- C / Objective-C interoperability where necessary.
- MultitouchSupport.framework for experimental raw trackpad access.
- CoreGraphics and CGEventTap.
- Swift Concurrency and Grand Central Dispatch.
- Swift Observation.
- Codable and local JSON.
- UserDefaults.
- OSLog.
- Swift Testing and XCTest.
- Xcode.
- Git.

Do not introduce Electron, React, Flutter, Python runtime, Node.js, backend servers, external databases or cloud services.

Configure the macOS target with **Hardened Runtime without App Sandbox** for Direct Distribution (`.app` / `.dmg`), since `MultitouchSupport.framework`, `CGEventTap` suppression, Accessibility window control and user-authorized scripts cannot operate inside the App Sandbox.

Prefer native public macOS APIs wherever possible. Isolate all private API dependencies behind replaceable interfaces.

## 4. Initial environment analysis

Before writing implementation code:

- Inspect the existing repository.
- Determine whether an Xcode project already exists.
- Verify Xcode and Swift availability.
- Verify Apple Silicon architecture.
- Inspect the installed macOS version.
- Investigate available trackpad-related frameworks.
- Validate whether MultitouchSupport.framework can expose raw touch coordinates on this machine.
- Identify required Accessibility and Input Monitoring permissions.
- Investigate whether native mouse and gesture events can be intercepted reliably.
- Document all private API dependencies and compatibility risks.

Do not assume undocumented structures, function signatures or framework capabilities are correct without verification.

If hardware access fails, report the actual blocker instead of implementing fake detection.

## 5. Project architecture

Use modular clean architecture, MVVM for presentation and event-driven processing for the core engine.

Organize the project directly at the workspace root (alongside `phase1.md`, `phase2.md` and `phase3.md`, with Git initialized at the root) approximately as follows:

```text
mac_trackpad/
├── TrackControl.xcodeproj
├── phase1.md
├── phase2.md
├── phase3.md
├── TrackControl/
│   ├── App/
│   ├── Core/
│   │   ├── Hardware/
│   │   ├── MultitouchBridge/
│   │   ├── GestureEngine/
│   │   ├── ZoneEngine/
│   │   └── EventEngine/
│   ├── Actions/
│   ├── Models/
│   ├── Services/
│   ├── Features/
│   │   └── LiveMonitor/
│   ├── DesignSystem/
│   ├── Utilities/
│   └── Resources/
├── TrackControlTests/
├── TrackControlUITests/
├── Docs/
└── README.md
```

Adjust the structure if technically necessary, but maintain separation of concerns.

The hardware layer must not depend on the UI.

The gesture engine must not depend directly on individual system actions.

The configuration system must be independent of the hardware implementation.

## 6. Raw trackpad input engine

Implement a hardware abstraction layer capable of detecting, where supported:

- Finger contact start.
- Finger movement.
- Finger contact end.
- Unique finger identifiers.
- Physical trackpad coordinates.
- Normalized X and Y coordinates.
- Number of active fingers.
- Contact duration.
- Movement direction.
- Movement distance.
- Movement velocity.
- Touch timestamps.
- Physical click state (distinct click-down/click-up events with click location and resolved zone attribution).
- Pressure or contact intensity.
- Force Touch information, if reliably accessible.

Normalize coordinates into a consistent 0.0–1.0 coordinate system.

Use a clearly documented coordinate convention, preferably top-left origin for UI consistency.

Implement a safe native bridge for MultitouchSupport.framework.

Requirements:

- Avoid unnecessary unsafe memory operations.
- Validate callback signatures and structure layouts.
- Handle device connection and disconnection safely.
- Prevent duplicate listeners.
- Provide explicit start, stop, pause and resume operations.
- Handle sleep and wake events.
- Detect unsupported hardware gracefully.
- Keep callbacks lightweight.
- Avoid blocking hardware callback threads.
- Ensure thread-safe event delivery.
- Prevent retain cycles and memory leaks.

Do not modify macOS system files, disable SIP or require root access.

## 7. Trackpad zone engine

Implement a fully data-driven zone system.

Provide nine default zones:

1. Top-left corner.
2. Top edge.
3. Top-right corner.
4. Left edge.
5. Center.
6. Right edge.
7. Bottom-left corner.
8. Bottom edge.
9. Bottom-right corner.

Users must eventually be able to:

- Create unlimited rectangular zones.
- Resize zones.
- Reposition zones.
- Rename zones.
- Delete zones.
- Duplicate zones.
- Enable or disable zones.
- Assign zone priorities.
- Create overlapping zones.
- Reset to default zones.

Store zone boundaries using normalized coordinates.

Each zone should contain:

- Unique identifier.
- Display name.
- X position.
- Y position.
- Width.
- Height.
- Enabled state.
- Priority.
- Optional display color.

Implement deterministic overlap resolution.

Higher-priority matching zones should take precedence. Define and document a stable tie-breaking rule.

Validate boundaries to prevent invalid rectangles.

By default, the central zone must preserve normal trackpad functionality.

Multi-finger zone resolution and resting-thumb handling:

- Use **chord centroid with a resting-thumb guard**: resolve simultaneous multi-finger contacts within a brief chord window using their geometric centroid (or the primary active finger for single-finger touch).
- Ignore stationary edge-resting thumbs/palms when the user is actively moving the pointer in the Center zone so normal mousing is never accidentally frozen.
- A gesture should normally retain its starting zone throughout the gesture lifecycle to prevent unintended action changes when a finger crosses zone boundaries.

## 8. Gesture recognition engine

Implement a modular, extensible gesture recognition engine.

Target the following gesture categories:

### Tap gestures

- Single tap.
- Double tap.
- Triple tap.

### Physical click gestures

- Single click.
- Double click.
- Triple click.

### Hold gestures

- Touch and hold.
- Click and hold.
- Long press.

### Directional gestures

- Swipe up.
- Swipe down.
- Swipe left.
- Swipe right.
- Four diagonal directions.
- Press and swipe in supported directions.

### Multi-finger gestures

- One finger.
- Two fingers.
- Three fingers.
- Four fingers.
- Five fingers, if supported.

### Advanced gestures

- Pinch in.
- Pinch out.
- Clockwise rotation.
- Counterclockwise rotation.
- Force Touch.
- Keyboard modifier combined with a gesture.

Supported keyboard modifiers:

- Command.
- Option.
- Control.
- Shift.
- Combinations of modifiers.

Advanced gestures must only be marked as supported after actual capability validation.

Implement gesture recognition using a deterministic state machine rather than hardcoded action-specific conditions.

Suggested gesture lifecycle:

- Idle.
- Touch began.
- Candidate detected.
- Tracking.
- Recognized.
- Completed.
- Cancelled.

Support configurable recognition parameters:

- Maximum tap duration.
- Double-tap interval.
- Triple-tap interval.
- Long-press duration.
- Minimum swipe distance.
- Direction tolerance.
- Movement tolerance.
- Finger count.
- Pressure threshold, where available.
- Gesture sensitivity.
- Activation cooldown.
- Continuous execution interval.

Handle ambiguous gestures correctly.

For example:

- A single tap must not accidentally execute before a configured double tap is resolved.
- A swipe must not also trigger a tap.
- A long press must not trigger repeated single taps.
- A physical click must be distinguishable from a touch-only tap where technically possible.
- Finger count changes must be handled consistently.

## 9. Gesture mapping architecture

Create a configuration-driven mapping system.

A gesture mapping should contain:

- Unique ID.
- User-defined name.
- Zone ID.
- Gesture type.
- Finger count.
- Keyboard modifiers.
- Recognition parameters.
- Action reference or action sequence.
- Enabled state.
- Priority.
- Profile ID.
- Application scope.
- Cooldown.
- Continuous execution settings.
- Event interception policy.
- Feedback preferences.

Do not hardcode any relationship between a gesture and its action.

The recognition engine should emit standardized gesture events.

A separate mapping resolver should determine which configured action should execute.

Implement action protocols and an action registry interface during this phase. Full system action implementations belong to Phase 2.

## 10. Native event interception

Investigate and implement configurable native event interception using supported macOS mechanisms.

Support these policies:

- Automatic: use **zone-entry pre-suppression** — suppress conflicting pointer movement, clicks and drags as soon as touch starts inside an active mapped zone (with matching modifiers when configured), while keeping Center and unmapped zones 100% native.
- Exclusive: suppress all conflicting native pointer/click/drag behavior inside the mapped zone for the duration of the gesture where supported.
- Passthrough: preserve native behavior while executing the custom action.
- Disabled: do not execute the custom mapping.

Requirements:

- Preserve normal cursor movement and scrolling outside recognized custom gestures.
- Preserve native macOS gestures wherever possible.
- Do not permanently consume normal input events.
- Avoid unwanted text selection, dragging or clicking during custom gestures.
- Avoid recursive interception of synthetic events.
- Recover safely if the event tap is disabled or times out.
- Fail open when the engine encounters an error.
- Provide an emergency disable mechanism.

Explicitly investigate the limitations of suppressing events after gesture recognition.

Do not claim that CGEventTap can suppress every native trackpad gesture. Document which event categories can actually be intercepted.

## 11. Configuration and persistence

Implement versioned local configuration storage using Codable and JSON.

Include:

- Schema version.
- Zones.
- Gesture mappings.
- Gesture parameters.
- Profiles.
- Action definitions.
- Global settings.
- Device preferences.

Use atomic file writes and configuration validation.

Store persistent application configuration in the appropriate macOS Application Support directory.

Use UserDefaults for lightweight application preferences.

Implement:

- Load configuration.
- Save configuration.
- Restore defaults.
- Validate configuration.
- Basic schema migration.
- Recovery from invalid configuration.

No database or cloud storage is required.

## 12. Live trackpad diagnostic interface

Create a minimal functional SwiftUI diagnostic application for validating the engine.

The interface should display:

- Hardware connection status.
- Permission status.
- Engine status.
- Interactive trackpad representation.
- Real-time finger contact positions.
- Real-time visual highlight showing **which exact part/zone of the trackpad is currently touched or physically clicked** (distinct click pulse/indicator at the contact location, highlighted active zone boundary/fill and clicked-zone label).
- Clear visual distinction between touch-only contact and physical click events.
- Finger identifiers.
- Active finger count.
- Current X and Y coordinates.
- Current zone (and last clicked zone).
- Gesture recognition results.
- Movement distance.
- Movement velocity.
- Contact duration.
- Click and pressure information where supported.
- Recent gesture and click events.
- Built-in **Trackpad Hardware Verification Check** to test and confirm that exact touch coordinates and physical click location detection work reliably on the user's built-in trackpad.
- Start, stop and pause controls.
- Clear diagnostic log button.

The diagnostic interface must use real hardware events.

Mock events may only be used in explicitly labeled test or simulation mode.

Do not spend significant time polishing the complete application UI during this phase.

## 13. Testing requirements

Implement unit tests covering:

- Coordinate normalization.
- Zone boundary detection.
- Overlapping zone priority.
- Invalid zone validation.
- Multi-finger chord-centroid resolution and resting-thumb guard.
- Zone-entry pre-suppression gating vs passthrough/Center preservation.
- Physical click-zone attribution (touch vs click distinction).
- Tap recognition.
- Double-tap recognition.
- Triple-tap recognition.
- Swipe direction detection.
- Long-press recognition.
- Gesture cancellation.
- Finger count handling.
- Cooldown behavior.
- Mapping priority.
- Configuration serialization.
- Configuration recovery.

Use recorded or synthetic touch-event sequences for deterministic engine tests.

Clearly distinguish simulated tests from actual hardware validation.

## 14. Performance and safety

Engineering targets:

- Idle CPU usage below 1%.
- Idle memory usage below 50 MB where practical.
- Processing latency below 50 ms after gesture recognition.
- Minimal battery impact.
- No network dependency.
- No unnecessary polling.

These are targets, not assumed results.

Avoid logging raw touch events continuously during normal background operation.

Do not capture or store typed text.

## 15. Documentation and completion report

Create:

- README.md.
- Docs/ARCHITECTURE.md.
- Docs/HARDWARE_COMPATIBILITY.md.
- Docs/GESTURE_ENGINE.md.
- Docs/PHASE_1_REPORT.md.

At completion, provide:

1. Implementation summary.
2. Actual project structure.
3. Frameworks and APIs used.
4. Build and launch instructions.
5. Hardware compatibility results.
6. Required permissions.
7. Implemented gestures.
8. Unsupported or partially supported gestures.
9. Native event interception limitations.
10. Unit test results.
11. Known bugs and unresolved blockers.
12. Recommended manual hardware tests.
13. Readiness assessment for Phase 2.

## 16. Phase 1 acceptance criteria

Phase 1 is complete only when:

- The native Xcode project builds successfully.
- The diagnostic application launches.
- Real trackpad input is detected on the target hardware.
- Finger positions and physically clicked trackpad parts/zones are displayed accurately in real time.
- Configurable zones are detected correctly.
- Basic gestures are recognized reliably.
- Gesture mappings are data-driven.
- Configuration persists across application restarts.
- Normal trackpad functionality remains usable.
- The engine can be stopped safely.
- Automated tests pass or failures are explicitly documented.

If actual hardware validation cannot be performed in the coding environment, mark it as pending and provide exact instructions for the user to perform it.

Do not proceed to Phase 2 automatically.

Implement the Phase 1 functionality, not merely an implementation plan.