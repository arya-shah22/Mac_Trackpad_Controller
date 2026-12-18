# TrackControl (`Mac_Trackpad_Controller`)

**TrackControl** is a lightweight, offline, native macOS utility written in **Swift 6**, **SwiftUI**, **AppKit**, and **C interoperability** that turns physical rectangular regions ("zones") of a MacBook's built-in trackpad into programmable controls, continuous volume/brightness sliders, application-specific profiles, and multi-step sequential automations.

> **V1 Target Scope:** Apple Silicon (`arm64`) MacBooks running `macOS 26.0+` (verified on `macOS 27.0` / `MacBook Air M4`), built-in trackpad only, 100% offline with zero telemetry or cloud accounts.

---

## Features

- **Visual Zone Engine (`9` Default Zones + Unlimited Custom Zones):** 15% corners and edges with a native-preserving **Center** zone, deterministic overlap precedence (`priority` → smallest `area` → `UUID`), chord-centroid multi-finger tracking, and a resting-thumb guard so resting a thumb on an edge does not freeze Center cursor control.
- **Deterministic Gesture State Machine:** Supports single/double/triple taps, single/double/triple physical clicks, touch-and-hold / long press, 8-direction swipes and press-and-swipes, multi-finger chords, keyboard modifiers, and cooldown/continuous updates.
- **First-Installation Touch & Click Verification:** Built-in 9-step onboarding verifies live touch coordinates and physical clicks on your hardware while highlighting **which exact part/zone of the trackpad** was touched or clicked in real time.
- **12-Category System Action Engine + Continuous Execution:** CoreAudio volume & output switching, display brightness (`DisplayServices` adapter with HID key fallback), Dark Mode, keyboard backlight, `screencapture` screenshots, Spaces/Mission Control shortcuts, Accessibility window management (`AXUIElement`), media controls, app launching/switching, productivity shortcuts, files/browser/presentation controls, and authorization-gated developer scripts.
- **Automation Sequences, 7 Built-In Presets & JSON Backup:** Multi-step sequential automations with delays and error policies, 7 editable presets (*Default, Developer, Productivity, Presentation, Media, Minimal, Empty*), and versioned JSON import/export with automatic security quarantine for imported scripts and disruptive actions.
- **Safety & Adaptive Background Lifecycle:** Zone-entry pre-suppression via `CGEventTap` (fail-open), global **Emergency Disable (`⌃⌥⌘⎋`)**, **Safe Mode** (`--safe-mode` or hold `Option` at launch), disabled-by-default disruptive defaults (*Sleep MacBook*, *Lock Screen*), Adaptive Dock + Menu Bar mode, and `SMAppService` launch at login.

---

## Requirements

- **Mac:** Apple Silicon (`arm64`) MacBook with built-in trackpad
- **macOS:** `macOS 26.0+` (built & validated on `macOS 27.0`, Build `26A428`)
- **Build Tools (to compile from source):** Xcode `26.0+` / `27.0` with Command Line Tools

---

## Complete Setup Guide

### 1. Clone the Repository

```bash
git clone https://github.com/arya-shah22/Mac_Trackpad_Controller.git
cd Mac_Trackpad_Controller
```

### 2. Option A — Test Locally First (Recommended Before Installing)

You can build and test everything locally without copying the app into `/Applications`:

#### Run the Automated Test Suite
```bash
xcodebuild test \
  -project TrackControl.xcodeproj \
  -scheme TrackControl \
  -destination "platform=macOS,arch=arm64" \
  -only-testing:TrackControlTests
```
*(Or open `TrackControl.xcodeproj` in Xcode, pick scheme **TrackControl → My Mac**, press **`⌘U`** to run tests and **`⌘R`** to launch Debug directly.)*

#### Build Standalone `.app` & `.dmg` Locally
```bash
chmod +x Scripts/package_release.sh
./Scripts/package_release.sh
```
This outputs:
- `dist/TrackControl.app` (Release `arm64`, Hardened Runtime, locally ad-hoc signed)
- `dist/TrackControl-1.0.0-arm64.dmg` (checksum-verified installer image)

To test the standalone app before installing:
```bash
open dist/TrackControl.app
```

### 3. Option B — Install Into `/Applications`

1. Open the generated installer image:
   ```bash
   open dist/TrackControl-1.0.0-arm64.dmg
   ```
2. Drag **TrackControl.app** into the **Applications** folder shortcut, then eject the disk image.
3. Launch **TrackControl** from `/Applications`:
   - *First-launch Gatekeeper note (for locally ad-hoc signed builds):* If macOS displays an unverified developer prompt, **Right-click `TrackControl.app` → Open → Open** (or allow in **System Settings → Privacy & Security → Open Anyway**).
4. *(Optional)* In **TrackControl → Settings**, enable **Launch at Login (`SMAppService`)** once installed in `/Applications`.

### 4. First-Run Onboarding & Required Permissions

Follow the 9-step Setup Wizard on first launch:
1. Grant **Input Monitoring** (reads raw built-in trackpad coordinates via `MultitouchSupport.framework`).
2. Grant **Accessibility** (intercepts pointer/drag side effects via `CGEventTap`, dispatches shortcuts, and manages windows via `AXUIElement`).
   - *Note:* Quit and reopen TrackControl once after toggling **Input Monitoring** / **Accessibility** if macOS prompts for a relaunch.
3. Grant **Screen Recording** and **Automation** only when using screenshots, Dark Mode toggles, or AppleScript/Shortcuts actions.
4. Complete **Step 7 (Trackpad Touch & Click Verification)**: touch and click corners, edges, and Center on your trackpad to verify the UI highlights each clicked zone accurately before enabling the engine.

---

## Default Editable Preset (9 Zones, 15% Borders)

All mappings live in editable JSON (`~/Library/Application Support/TrackControl/config.json`)—nothing is hardcoded:

| Zone | Gesture | Default Action | Default State |
|---|---|---|---|
| **Top-Left Corner** | Double Tap | Full-Screen Screenshot | Enabled |
| **Top-Right Corner** | Double Tap | Next Desktop (`⌃→`) | Enabled |
| **Bottom-Left Corner** | Double Tap | Sleep MacBook | **Disabled** (opt-in) |
| **Bottom-Right Corner** | Double Tap | Lock Screen | **Disabled** (opt-in) |
| **Right Edge** | Press + Swipe Up / Down | Increase / Decrease Volume (Continuous) | Enabled |
| **Left Edge** | Press + Swipe Up / Down | Increase / Decrease Brightness (Continuous) | Enabled |
| **Left Edge** | Single Tap | Full-Screen Screenshot | Enabled |
| **Top Edge** | Double Tap | Play / Pause | Enabled |
| **Top Edge** | Press + Swipe Left / Right | Previous / Next Media Track | Enabled |
| **Bottom Edge** | Double Tap | Show Desktop | Enabled |
| **Bottom Edge** | Press + Swipe Left / Right | Previous / Next Application | Enabled |
| **Center** | *(All)* | Native macOS trackpad behavior | Native Preserved |

---

## Safety & Emergency Controls

- **Emergency Disable (`⌃⌥⌘⎋`):** Instantly releases `CGEventTap`, cancels active gestures/automations, pauses the engine, and restores normal trackpad behavior.
- **Safe Mode:** Hold **`Option`** while launching TrackControl (or run `open -a TrackControl --args --safe-mode`) to open the UI with gesture recognition disabled.
- **Adaptive Menu Bar:** Closing the window (`⌘W`) hides the Dock icon while keeping TrackControl running in the menu bar; choosing **Quit TrackControl** from the menu bar stops all listeners cleanly.

---

## Uninstallation

1. Click the TrackControl menu bar icon → **Quit TrackControl**.
2. Delete `/Applications/TrackControl.app`.
3. Optionally remove local config and preferences:
   ```bash
   rm -rf ~/Library/Application\ Support/TrackControl
   defaults delete com.trackcontrol.TrackControl 2>/dev/null || true
   ```

---

## Project Structure & Documentation

```text
Mac_Trackpad_Controller/
├── TrackControl.xcodeproj
├── TrackControl/
│   ├── App/                 # App entry point, NavigationSplitView shell, Adaptive MenuBarController
│   ├── Core/
│   │   ├── MultitouchBridge/ # Dynamic dlopen C bridge for MultitouchSupport.framework
│   │   ├── Hardware/         # TrackpadHardwareProviding, coordinate normalization, sleep/wake
│   │   ├── ZoneEngine/       # 9 default zones, validation, overlap priority, thumb guard
│   │   ├── GestureEngine/    # Deterministic state machine & 3-tier MappingResolver
│   │   └── EventEngine/      # CGEventTap zone-entry pre-suppression & fail-open safety
│   ├── Actions/             # 12-category modular actions, ContinuousActionExecutor, AutomationRunner
│   ├── Models/              # Codable configuration, zone, gesture & profile schemas
│   ├── Services/            # Atomic ConfigurationStore, Presets, Import/Export, Conflicts, HUD, Permissions
│   └── Features/            # Overview, TrackpadEditor, GestureManager, ActionLibrary, Automations, Presets, Profiles, LiveMonitor, ConflictManager, Onboarding, Settings
├── TrackControlTests/       # 29 Swift Testing tests across Phases 1–3
├── TrackControlUITests/
├── Scripts/                 # Release packaging script (.app & .dmg)
├── .github/workflows/       # GitHub Actions macOS CI workflow
└── Docs/                    # Technical architecture, security, performance, distribution & phase reports
```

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
- [Changelog](CHANGELOG.md)
- [Phase 1 Report](Docs/PHASE_1_REPORT.md) | [Phase 2 Report](Docs/PHASE_2_REPORT.md) | [Phase 3 Report](Docs/PHASE_3_REPORT.md)
