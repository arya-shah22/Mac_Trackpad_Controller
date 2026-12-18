# TrackControl — Phase 2: Complete Application and Customization

## 1. Context

Continue developing the existing TrackControl native macOS application.

Phase 1 established the hardware abstraction layer, raw trackpad input engine, zone engine, gesture recognition engine, event interception architecture, configuration models and diagnostic interface.

The objective of Phase 2 is to transform the existing core engine into a complete, functional, fully customizable native macOS application.

Do not recreate the project or replace working core components unnecessarily.

## 2. Mandatory initial analysis

Before modifying code:

- Inspect the entire existing codebase.
- Read README.md and all Phase 1 documentation.
- Review hardware compatibility results.
- Review gesture recognition capabilities.
- Review existing configuration models.
- Review event interception limitations.
- Run existing tests.
- Verify that the current project builds.
- Identify unresolved issues.
- Preserve existing working functionality.

Resolve critical Phase 1 blockers before implementing features that depend on them.

Do not introduce simulated functionality into the production application.

## 3. Product principles

TrackControl must be completely customizable.

No gesture-to-action mapping should be hardcoded.

Default presets are editable configurations, not permanent behavior.

Users must be able to manage the entire application through its graphical interface without modifying source code or opening Terminal.

Maintain:

- Native Swift 6 architecture (`macOS 26.0+` minimum deployment target, verified compatible with `macOS 27.0` / `Xcode 27.0` / `Swift 6.4`).
- Hardened Runtime without App Sandbox (Direct Distribution).
- SwiftUI and AppKit.
- Local-first configuration.
- Offline functionality.
- Modular action implementations.
- Apple Silicon support.
- Built-in MacBook trackpad support only for V1.

## 4. System action execution engine

Implement a modular action registry and execution engine.

Each action should expose:

- Unique action type.
- Display name.
- Description.
- Category.
- Icon.
- Configurable parameters.
- Required permissions.
- Hardware or OS availability.
- Execution result.
- Error information.
- Continuous execution compatibility.
- Safety classification.

Use native public macOS APIs and HID events wherever possible (`CoreAudio` for audio, HID media keys, configurable Mission Control/Spaces shortcuts, `ScreenCaptureKit` or `screencapture`, `AXUIElement` for window management, and `NSWorkspace` for applications). For Display Brightness (`DisplayServices`) and Keyboard Backlight (`CoreBrightness`), use isolated dynamic (`dlopen`/`dlsym`) adapters with automatic fallback to synthetic HID brightness key events (or clear unavailability reporting) when unsupported.

Implement the following action categories.

### Audio controls

- Increase volume.
- Decrease volume.
- Set exact volume.
- Mute.
- Unmute.
- Toggle mute.
- Select available audio output devices.

Use CoreAudio where supported.

Support configurable step sizes and continuous volume adjustment while swiping.

Handle audio devices that do not expose software volume controls.

### Display controls

- Increase brightness.
- Decrease brightness.
- Set brightness.
- Toggle dark mode.
- Set light mode.
- Set dark mode.
- Display sleep.
- Keyboard backlight adjustment where supported.

Clearly document any private API dependency (`DisplayServices` / `CoreBrightness` dynamic adapters and their HID key-event fallback behavior).

### Screenshot controls

- Full-screen screenshot.
- Selected-area screenshot.
- Active-window screenshot.
- Screenshot to clipboard.
- Screenshot to file.
- Configurable save location.
- Optional screenshot filename format.

Use native macOS screenshot mechanisms or ScreenCaptureKit as appropriate.

Handle required permissions.

### Desktop and Spaces controls

- Next desktop.
- Previous desktop.
- Mission Control.
- Show desktop.
- Application windows overview.

Use supported shortcuts or system integration mechanisms.

Do not assume macOS exposes a public direct Spaces-management API.

### Window management

- Minimize active window.
- Maximize or zoom active window.
- Restore window.
- Close window.
- Move window.
- Resize window.
- Snap left.
- Snap right.
- Center window.
- Toggle fullscreen.

Use Accessibility APIs where appropriate.

Handle applications that do not support specific window operations.

### Media controls

- Play.
- Pause.
- Toggle play/pause.
- Next track.
- Previous track.
- Fast-forward and rewind where supported.

Provide application-specific media actions where necessary.

### Application controls

- Launch an installed application.
- Activate an application.
- Switch to next application.
- Switch to previous application.
- Hide application.
- Quit application.
- Open Finder.
- Open Terminal.
- Open user-selected applications.

Use bundle identifiers and NSWorkspace where appropriate.

### System controls

- Lock screen.
- Sleep MacBook.
- Restart.
- Shutdown.
- Toggle supported system settings.

Restart, shutdown and similarly disruptive actions must be explicitly enabled by the user and protected by appropriate confirmation or deliberate activation requirements.

Do not require elevated privileges unnecessarily.

### Productivity controls

- Copy.
- Paste.
- Cut.
- Undo.
- Redo.
- Select all.
- Insert predefined text.
- Custom keyboard shortcuts.
- Configurable keyboard shortcut sequences.

Do not store sensitive clipboard content unnecessarily.

### Files and browser controls

- Open files.
- Open folders.
- Open URLs.
- Next browser tab.
- Previous browser tab.
- New tab.
- Close tab.
- Refresh page.
- Navigate backward.
- Navigate forward.

### Presentation controls

- Next slide.
- Previous slide.
- Start presentation.
- End presentation.

Support application-specific shortcuts for compatible presentation applications.

### Developer and custom actions

- Run user-defined shell scripts.
- Run AppleScript.
- Execute Apple Shortcuts.
- Launch configured commands.
- Open project folders.
- Launch development tools.

Custom script execution must require explicit user authorization.

Do not execute imported scripts automatically.

Do not silently run arbitrary shell commands with elevated privileges.

## 5. Continuous action execution

Support gestures that continuously modify a value while the user moves a finger.

Examples:

- Right-edge vertical swipe controls volume.
- Left-edge vertical swipe controls brightness.

Implement:

- Configurable step size.
- Configurable movement threshold.
- Direction-aware adjustment.
- Continuous action rate limiting.
- Minimum and maximum value clamping.
- Smooth updates.
- Immediate cancellation when contact ends.
- Prevention of duplicate execution.

Do not hardcode volume or brightness behavior into the gesture recognition engine.

Continuous execution should be available to any compatible action.

## 6. Default editable preset

Create a default preset with nine predefined zones.

Initial mappings:

| Zone | Gesture | Action |
|---|---|---|
| Top-left | Double tap | Full screenshot |
| Top-right | Double tap | Next desktop |
| Bottom-left | Double tap | Sleep MacBook |
| Bottom-right | Double tap | Lock screen |
| Right edge | Press + swipe up | Increase volume |
| Right edge | Press + swipe down | Decrease volume |
| Left edge | Press + swipe up | Increase brightness |
| Left edge | Press + swipe down | Decrease brightness |
| Left edge | Single tap | Full screenshot |
| Top edge | Press + swipe left | Previous media track |
| Top edge | Press + swipe right | Next media track |
| Top edge | Double tap | Play/pause |
| Bottom edge | Press + swipe left | Previous application |
| Bottom edge | Press + swipe right | Next application |
| Bottom edge | Double tap | Show desktop |

Default edge width: 15%.

Use configurable corner dimensions and zone priorities.

The center zone should retain native behavior by default.

All mappings must be editable, removable and individually enabled or disabled.

Disruptive default actions—specifically `Bottom-left | Double tap | Sleep MacBook` and `Bottom-right | Double tap | Lock screen`, along with any shutdown/restart mappings—must be included in the default preset in a **disabled state (`isEnabled = false`)** until the user explicitly enables them.

## 7. Complete native macOS UI

Develop a professional, clean, native macOS application using SwiftUI and AppKit.

Design requirements:

- Native macOS visual language.
- NavigationSplitView or appropriate native sidebar architecture.
- Standard macOS window controls.
- Native typography.
- Light, dark and system appearance.
- Consistent spacing.
- Clear visual hierarchy.
- Subtle borders and separators.
- Appropriate SF Symbols.
- Responsive window resizing.
- Keyboard accessibility.
- VoiceOver support.
- Clear empty states.
- Clear validation and error messages.

Avoid generic AI-generated dashboard styling.

Avoid excessive gradients, oversized cards, decorative illustrations, excessive rounded containers and unnecessary animations.

The application should feel like a professional macOS utility rather than a web dashboard.

## 8. Application navigation

Implement these pages:

### Overview

Display:

- Engine status.
- Hardware status.
- Permission status.
- Active profile.
- Number of configured gestures.
- Recent gesture activity.
- Quick enable and disable controls.
- Interactive trackpad overview showing live finger positions and highlighting **which exact part/zone of the trackpad the user touches or physically clicks** in real time.
- Quick access to gesture testing.

### Trackpad Editor

Create a visual trackpad editor.

Users must be able to:

- Select zones.
- Draw new rectangular zones.
- Drag zones.
- Resize zones using handles.
- Rename zones.
- Delete zones.
- Duplicate zones.
- Change zone colors.
- Enable or disable zones.
- Change zone priority.
- View overlapping zones.
- Reset default zones.
- View live finger positions and real-time physical click highlighting showing **which exact part/zone of the trackpad was clicked**.
- Inspect normalized zone coordinates.

Include a zone properties inspector.

Changes should update the configuration immediately after validation.

Implement undo and redo for editing operations.

### Gesture Manager

Provide a searchable, filterable gesture list.

Users must be able to:

- Create gestures.
- Edit gestures.
- Duplicate gestures.
- Delete gestures.
- Enable or disable gestures.
- Change priorities.
- Filter by zone.
- Filter by gesture type.
- Filter by action.
- Filter by profile.

Each gesture editor should support:

- Name.
- Trackpad zone.
- Gesture type.
- Number of fingers.
- Keyboard modifiers.
- Assigned action.
- Action parameters.
- Application scope.
- Profile.
- Sensitivity.
- Cooldown.
- Swipe distance.
- Tap timing.
- Hold duration.
- Continuous execution.
- Event interception policy.
- Feedback preferences.

Only display configuration options relevant to the selected gesture.

### Action Library

Provide a categorized, searchable library of available actions.

Each action should show:

- Name.
- Description.
- Category.
- Supported parameters.
- Required permissions.
- Availability status.

Allow users to create reusable custom actions.

Provide a safe test-action feature.

### Profiles

Implement global and application-specific profiles.

Users must be able to:

- Create profiles.
- Rename profiles.
- Duplicate profiles.
- Delete profiles.
- Enable or disable profiles.
- Associate profiles with installed applications.
- Manually switch profiles.
- Automatically switch profiles based on the foreground application.

Use application bundle identifiers.

Implement deterministic profile resolution.

Recommended precedence:

1. Explicitly selected manual override.
2. Matching application-specific profile.
3. Global default profile.

Clearly indicate the active profile.

Prevent unintended fallback when a matching profile explicitly disables a gesture.

### Live Monitor

Extend the Phase 1 diagnostic interface.

Display:

- Live finger coordinates.
- Finger count.
- Active zones.
- Real-time physical click indicator highlighting **which exact part/zone of the trackpad was clicked** (distinct click pulse at coordinates, highlighted zone border/fill, touch vs click distinction and clicked-zone label).
- Gesture candidates.
- Recognized gestures.
- Resolved mappings.
- Executed actions.
- Action execution results.
- Event interception status.
- Recent diagnostic events.

Provide a testing mode where gestures are recognized but system actions are not executed.

### Conflict Manager

Detect:

- Duplicate gesture mappings.
- Overlapping zones.
- Conflicting priorities.
- Ambiguous single and double taps.
- Conflicting application scopes.
- Unsupported gestures.
- Missing actions.
- Missing permissions.
- Potential native macOS gesture conflicts.

Provide actionable warnings.

Allow users to resolve conflicts without manually editing JSON.

### Settings

Include:

- Global enable or disable.
- Appearance.
- Launch at login.
- Menu bar visibility (override for adaptive mode).
- Dock icon visibility (override for adaptive mode).
- Global sensitivity defaults.
- Feedback preferences.
- Emergency disable shortcut.
- Permission management.
- Diagnostic logging.
- Configuration reset.
- Advanced settings.

### About

Display:

- Application name.
- Version.
- Build number.
- Supported platform.
- Hardware compatibility.
- Privacy information.
- Relevant licenses.

## 9. Onboarding

Implement a first-launch onboarding and trackpad setup experience.

Steps:

1. Welcome.
2. Explain the application.
3. Verify hardware compatibility (built-in Apple Silicon trackpad detection).
4. Request necessary permissions.
5. Explain why each permission is required.
6. Choose a preset or start from scratch.
7. Interactive **Trackpad Touch & Click Verification**: render a live visual trackpad inside onboarding and guide the user to touch and physically click across the trackpad (e.g., center, edges and corners) to confirm exact touch coordinates, touch tracking and physical click detection are genuinely working on their hardware, visually highlighting **which exact part/zone of the trackpad was touched or clicked** in real time.
8. Test a safe custom gesture with live visual feedback.
9. Enable the gesture engine.

Do not repeatedly request permissions unnecessarily.

If exact touch or physical click detection fails during setup verification, surface clear permission/hardware troubleshooting steps rather than silently passing setup.

Provide links to relevant System Settings pages where supported.

If permissions are denied, explain affected functionality and allow the user to continue with available features.

## 10. Menu bar and background operation

Implement a native menu bar controller.

Include:

- Engine status.
- Enable or disable gestures.
- Temporarily pause gestures.
- Active profile.
- Quick profile switching.
- Open application.
- Open live monitor.
- Quit application.

Use **Adaptive mode** as the default Dock and menu bar behavior: display both the Dock icon and the menu bar item while the main application window is open, and switch automatically to menu-bar-only when all application windows are closed (with explicit overrides in Settings to always show the Dock icon or adjust menu bar visibility).

Closing the main application window must not stop the gesture engine.

Quitting the application must stop all listeners and restore normal event behavior.

Implement launch at login using SMAppService.

Use a single-process architecture initially unless a separate helper is technically justified.

Do not create unnecessary privileged background daemons.

## 11. Configuration updates

All valid configuration changes must apply immediately.

Do not require an application restart.

Implement:

- Automatic saving.
- Atomic configuration updates.
- Thread-safe engine configuration snapshots.
- Validation before activation.
- Undo and redo where appropriate.
- Recovery from invalid configuration.
- Prevention of partially applied settings.

## 12. Testing

Add tests for:

- Action registration.
- Action parameter validation.
- Action execution error handling.
- Continuous execution.
- Profile resolution.
- Foreground application changes.
- Gesture CRUD.
- Zone CRUD.
- Conflict detection.
- Configuration updates.
- Permission-dependent functionality.
- Menu bar lifecycle and adaptive Dock/menu-bar activation policy switching.
- Onboarding trackpad touch and click verification flow and clicked-zone UI state.
- Disabled-by-default disruptive preset entries (`Sleep MacBook`, `Lock screen`).
- Dynamic `DisplayServices` / `CoreBrightness` adapter fallback to HID key events.
- Engine start and stop.
- Safe action testing.

Test existing Phase 1 functionality again.

Do not execute disruptive system actions during automated testing.

## 13. Documentation

Update existing documentation.

Create:

- Docs/ACTION_ENGINE.md.
- Docs/USER_INTERFACE.md.
- Docs/PROFILE_SYSTEM.md.
- Docs/PERMISSIONS.md.
- Docs/PHASE_2_REPORT.md.

Document implemented actions and unsupported capabilities.

## 14. Phase 2 acceptance criteria

Phase 2 is complete only when:

- The application builds and launches successfully.
- The native macOS UI is functional, including real-time visual highlighting of which part/zone of the trackpad is touched or clicked.
- First-installation onboarding verifies exact live touch detection and physical click detection on the user's trackpad.
- Users can visually create and edit trackpad zones.
- Users can create, edit and delete gesture mappings.
- Users can assign supported system actions.
- Volume and brightness controls work where supported.
- Screenshots work with appropriate permissions.
- Desktop and presentation actions work through validated mechanisms.
- Application-specific profiles function correctly.
- Settings persist after restart.
- Changes apply without restarting the application.
- Menu bar controls work.
- The engine continues running when the main window closes.
- The engine stops safely when the application quits.
- Unsupported features are clearly identified.
- Existing tests continue passing.

Provide a detailed implementation report, actual test results, remaining limitations and manual verification instructions.

Do not proceed to Phase 3 automatically.

Implement the functionality, not just mock interfaces or an implementation plan.