# TrackControl

**TrackControl** is a lightweight, offline, native macOS utility (Apple Silicon `arm64`, macOS 26.0+) that transforms physical regions ("zones") of a MacBook's built-in trackpad into programmable gestures, continuous controls, application-specific profiles, and sequential automations.

## Highlights

- **Native Swift 6 Architecture:** SwiftUI + AppKit + C interoperability (`MultitouchSupport` bridge, `CGEventTap`, `CoreAudio`, `ScreenCaptureKit`/`screencapture`, `AXUIElement`, `SMAppService`), with zero web runtimes or cloud dependencies.
- **Customizable Rectangular Zones:** 9 default zones (15% corners/edges + native Center) with visual draw/drag/resize editing, overlap priority resolution, and resting-thumb guard.
- **First-Installation Touch & Click Verification:** Interactive onboarding verifies raw touch coordinates and physical click detection while visually highlighting which exact part/zone of the trackpad was clicked.
- **12-Category Action Engine & Continuous Execution:** Volume, brightness (via isolated `DisplayServices` adapter with HID fallback), keyboard backlight, screenshots, Spaces, window management, media, app switching, productivity shortcuts, files/browser, presentation, and authorization-gated developer scripts/automations.
- **Presets, Automations, Profiles & Transfer:** 7 built-in editable presets, multi-step sequential automation builder, automatic foreground-app profile switching, versioned JSON export/import with script quarantine, HUD feedback overlays, Safe Mode, and global Emergency Disable (`⌃⌥⌘⎋`).

## Build, Test & Package

```bash
# Build Debug & Unit Tests
xcodebuild build-for-testing -project TrackControl.xcodeproj -scheme TrackControl -destination "platform=macOS,arch=arm64"

# Package Release ARM64 .app and .dmg into dist/
./Scripts/package_release.sh
```

## Documentation

- [User Guide](Docs/USER_GUIDE.md)
- [Architecture](Docs/ARCHITECTURE.md)
- [Hardware Compatibility](Docs/HARDWARE_COMPATIBILITY.md)
- [Gesture Engine](Docs/GESTURE_ENGINE.md)
- [Action Engine](Docs/ACTION_ENGINE.md)
- [Permissions](Docs/PERMISSIONS.md)
- [Security](Docs/SECURITY.md)
- [Performance](Docs/PERFORMANCE.md)
- [Testing](Docs/TESTING.md)
- [Distribution](Docs/DISTRIBUTION.md)
- [Known Limitations](Docs/KNOWN_LIMITATIONS.md)
- [Phase 1 Report](Docs/PHASE_1_REPORT.md) | [Phase 2 Report](Docs/PHASE_2_REPORT.md) | [Phase 3 Final Report](Docs/PHASE_3_REPORT.md)
