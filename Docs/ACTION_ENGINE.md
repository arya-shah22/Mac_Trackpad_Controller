# TrackControl Action Engine (Phase 2)

## Architecture

`ActionRegistry` registers modular `TrackControlAction` implementations across 13 categories (Diagnostic + 12 Phase 2 system categories). Each action exposes:
- `actionTypeID`, `displayName`, `description`, `category`, `systemIconName`
- Typed `ActionParameterDescriptor` definitions and pre-execution `validate(parameters:)`
- Runtime `availability()` diagnostics
- `requiredPermissions` (`accessibility`, `inputMonitoring`, `screenRecording`, `automation`, `userScriptAuthorization`)
- `supportsContinuousExecution` and `safetyClassification` (`safe`, `caution`, `disruptive`)

## Implemented Categories & APIs

1. **Audio (`CoreAudio` / `AudioToolbox`):** Increase/decrease/set volume, mute/unmute/toggle, select output device by name. Handles devices lacking software volume controls cleanly.
2. **Display:** Brightness up/down/set via isolated `DisplayServices` dynamic bridge with automatic fallback to synthetic HID brightness keys; Dark/Light/Toggle appearance; `pmset displaysleepnow`; keyboard backlight via isolated `CoreBrightness` `KeyboardBrightnessClient` adapter.
3. **Screenshots:** Full screen, selected area, active window, and clipboard capture via `/usr/sbin/screencapture` with configurable folder, filename prefix, and Screen Recording permission diagnostics.
4. **Desktop & Spaces:** Next/previous desktop (`⌃→` / `⌃←`), Mission Control (`/System/Applications/Mission Control.app`), Show Desktop (`F11`), Application Windows (`⌃↓`). Note: macOS exposes no public direct Spaces API.
5. **Window Management (`AXUIElement`):** Minimize, maximize, restore, close, move, resize, snap left/right, center, toggle fullscreen, gracefully reporting unsupported apps.
6. **Media:** Play, pause, toggle, next, previous, fast-forward, rewind via HID media keys plus optional Music/Spotify AppleScript targeting.
7. **Applications (`NSWorkspace`):** Launch/activate by bundle ID, next/previous app cycling, hide, quit (blocks terminating TrackControl itself), open Finder, open Terminal.
8. **System:** Lock screen (`⌃⌘Q`), sleep (`pmset sleepnow`), restart, shutdown. Disruptive actions (`sleep`, `restart`, `shutdown`, `lockScreen` in defaults) require explicit enablement/confirmation.
9. **Productivity:** Copy, paste, cut, undo, redo, select all, insert predefined text, custom shortcut, shortcut sequence (never stores clipboard content).
10. **Files & Browser:** Open file, open folder, open validated `http`/`https` URL, browser tab & history shortcuts.
11. **Presentation:** Next/previous slide, start/end slideshow (Keynote, PowerPoint, Preview).
12. **Developer & Custom:** Shell script, AppleScript, Apple Shortcut (`/usr/bin/shortcuts run`), explicit executable+args command, open project folder, launch dev tools. Arbitrary script/command execution requires explicit user authorization (`isAuthorizedForScripts`).

## Continuous Execution

`ContinuousActionExecutor` implements movement threshold accumulation, rate limiting (`rateLimitSeconds`), direction polarity, step clamping (`0.01...0.5`), and immediate session cancellation on contact liftoff or emergency disable.
