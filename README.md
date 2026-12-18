# TrackControl

Native macOS utility (Apple Silicon ARM64, macOS 26.0+) that transforms physical regions ("zones") of a MacBook's built-in trackpad into customizable gesture triggers and system automations.

## Technology Stack

- **Language & Frameworks:** Swift 6, SwiftUI, AppKit, C interoperability, CoreGraphics (`CGEventTap`), CoreAudio, ScreenCaptureKit, ApplicationServices (`AXUIElement`), OSLog, Swift Testing / XCTest.
- **Private Frameworks (Isolated):** `MultitouchSupport.framework` (loaded dynamically via `dlopen`/`dlsym`), `DisplayServices.framework` & `CoreBrightness.framework` (dynamic adapters with HID key-event fallback in Phase 2).
- **Distribution Posture:** Hardened Runtime without App Sandbox (Direct Distribution `.app` / `.dmg`).
- **Coordinate System:** Top-left origin normalized `[0.0, 1.0]` (0.0 = top/left, 1.0 = bottom/right).

## Current Build Status

- Phase 1 Core Engine, C Bridge, Zone Engine, Deterministic Gesture Engine, `CGEventTap` Interception, Atomic JSON Persistence, and Live Diagnostic UI are implemented and verified with 16/16 unit tests.
- See [Docs/PHASE_1_REPORT.md](Docs/PHASE_1_REPORT.md) and [Docs/HARDWARE_COMPATIBILITY.md](Docs/HARDWARE_COMPATIBILITY.md) for current build instructions and hardware verification status.

## Building & Testing

Open `TrackControl.xcodeproj` in Xcode (26.0+ / 27.0) and build the `TrackControl` scheme for `My Mac (Apple Silicon)`, or run:

```bash
xcodebuild build -project TrackControl.xcodeproj -scheme TrackControl -destination "platform=macOS,arch=arm64"
```
