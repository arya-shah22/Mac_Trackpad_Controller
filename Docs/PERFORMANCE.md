# TrackControl Performance & Efficiency

## Architectural Efficiency

- **Zero Idle Polling:** `GestureRecognitionEngine` schedules a one-shot async deadline task only while a tap-disambiguation or hold timer is actively pending (`nextPendingDeadline() != nil`). When no fingers are touching the trackpad, zero recognition timers run.
- **Lightweight Hardware Callback:** `MultitouchBridgeC.c` copies immutable contact structs directly without heap-allocating Objective-C collections inside the callback thread.
- **UI Update Throttling:**
  - Live telemetry UI updates in `EngineCoordinator` are throttled to <= 60 Hz during continuous movement.
  - When all application windows are closed (Adaptive menu-bar-only mode), `isLiveUIActive` is set to `false` so SwiftUI view models skip unnecessary contact-array telemetry updates.

## Measured Automated Benchmark

Executed inside `Phase3ProductionTests.recognitionProcessingPerformance` on Apple Silicon `arm64` (`macOS 27.0`):
- **Workload:** 10,000 sequential `RawTrackpadFrame` updates processed through `ZoneEngine` + `GestureRecognitionEngine` + `MappingResolver` (emitting 1,000 recognized gestures).
- **Measured Total Time:** `0.0737 seconds`
- **Measured Average Processing Time:** `0.00737 ms/frame` (vs `< 50 ms` target).

## Pending Live Instruments Measurements

Xcode Instruments Time Profiler, Allocations, and Energy Log measurements in a live GUI hardware session with active finger tracking are **Pending** user execution:
1. Open `TrackControl.xcodeproj` -> **Product -> Profile (`⌘I`)** -> Release build.
2. Run **Time Profiler** and **Allocations** while resting idle (60 s) and performing rapid continuous edge swipes (60 s).
3. Verify idle CPU `< 1%`, idle memory `< 50 MB`, and zero sustained heap growth across repeated gesture sessions.
