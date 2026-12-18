# TrackControl User Guide

## Installing TrackControl

1. Open `TrackControl-1.0.0-arm64.dmg`.
2. Drag **TrackControl.app** into your **Applications** folder.
3. On first launch (if unsigned/ad-hoc signed locally), right-click **TrackControl.app** -> **Open** (or allow in **System Settings -> Privacy & Security**).

## First-Installation Trackpad Setup & Verification

When TrackControl launches for the first time, the 9-step Setup Wizard guides you through:
1. **Hardware Compatibility Check:** Confirms an Apple Silicon MacBook built-in trackpad is present.
2. **Permissions:** Explains why **Input Monitoring** (raw touch coordinates), **Accessibility** (event suppression & windows), **Screen Recording** (screenshots), and **Automation** (AppleScript/Shortcuts/Dark Mode) are requested.
3. **Starting Preset:** Choose the editable 9-zone Default preset or start with empty mappings.
4. **Trackpad Touch & Click Verification (Step 7):** Touch and physically click corners, edges, and Center on your trackpad. The visual trackpad highlights **which exact part/zone** you touched and clicked in real time so you know detection and click attribution work properly before enabling the engine.

## Everyday Usage

- **Overview:** Monitor engine status, active profile, and live clicked/touched zones.
- **Trackpad Editor:** Draw new rectangular zones, drag to move, drag the bottom-right handle to resize, adjust priority, or reset defaults. Undo/Redo (`⌘Z` / `⇧⌘Z` toolbar buttons) reverses any change immediately.
- **Gesture Manager:** Filter by zone, gesture type, action, or profile; configure taps, physical clicks, holds, directional swipes, press-and-swipes, modifiers, continuous mode, and interception policy.
- **Automations:** Build sequential action chains (e.g., *Launch VS Code -> Wait 500 ms -> Open Terminal*) and assign them to any gesture.
- **Presets & Backup:** Switch between 7 built-in presets (*Default, Developer, Productivity, Presentation, Media, Minimal, Empty*), save custom presets, or export/import JSON backups.
- **Profiles:** Create app-specific profiles (e.g., Safari, Keynote, Xcode) that activate automatically when that app comes to the foreground.

## Safety & Emergency Controls

- **Emergency Disable (`⌃⌥⌘⎋`):** Immediately suspends TrackControl and restores normal trackpad behavior.
- **Safe Mode:** Hold **Option** while launching TrackControl (or pass `--safe-mode`) to open the UI with gesture recognition disabled.
- **Disruptive Defaults:** Sleep MacBook and Lock Screen ship disabled by default until you explicitly enable them.

## Uninstalling TrackControl

1. Quit TrackControl from the menu bar icon (**Quit TrackControl**).
2. Remove **TrackControl.app** from `/Applications`.
3. Optionally delete stored configuration at `~/Library/Application Support/TrackControl/`.
