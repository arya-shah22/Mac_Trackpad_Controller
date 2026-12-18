# Changelog

## [1.0.0] - 2026-12-18

### Phase 1 — Core Engine & Hardware Integration
- Implemented dynamic `MultitouchSupport.framework` C bridge (`MultitouchBridgeC`) with compile-time verified 96-byte `MTContactStruct` offsets.
- Implemented normalized `0.0–1.0` top-left hardware abstraction, sleep/wake lifecycle handling, and explicit simulation provider.
- Implemented 9-zone `ZoneEngine` with deterministic overlap priority (`priority` -> `area` -> `UUID`), boundary validation, and chord-centroid + resting-thumb guard.
- Implemented zero-polling deterministic `GestureRecognitionEngine` (taps, clicks, holds, 8-way swipes/press-and-swipes, multi-finger, modifiers, cooldowns).
- Implemented `NativeEventInterceptor` (`CGEventTap`) with zone-entry pre-suppression, recursion prevention (`0x5443544C`), timeout recovery, and fail-open behavior.
- Implemented atomic versioned JSON configuration (`ConfigurationStore`) with backup & corruption recovery and Live Diagnostic UI with real-time click-zone highlighting.

### Phase 2 — Complete Application & Customization
- Implemented modular 12-category `ActionRegistry` (`CoreAudio`, `DisplayServices`/`CoreBrightness` isolated bridges with HID fallback, `screencapture`, Spaces, Accessibility window management, media, `NSWorkspace` apps, guarded system controls, productivity, files/browser, presentation, and authorization-gated developer actions).
- Implemented `ContinuousActionExecutor` and 15-mapping editable default preset with disruptive actions (`Sleep MacBook`, `Lock Screen`) disabled by default.
- Implemented full native macOS `NavigationSplitView` UI (*Overview, Trackpad Editor with Undo/Redo, Gesture Manager, Action Library, Profiles, Live Monitor with Dry-Run, Conflict Manager, Settings, About*).
- Implemented 9-step Onboarding with interactive **Trackpad Touch & Click Verification**, `MenuBarController` with Adaptive Dock/Menu Bar mode, and `SMAppService` launch at login.

### Phase 3 — Advanced Features & Production Readiness
- Implemented sequential `AutomationRunner` & `AutomationBuilderView` with delays, step toggles, error policies, duplicate-run prevention, timeouts, and cancellation.
- Implemented 7 built-in presets + custom presets (`PresetLibraryService`), versioned JSON Import/Export (`ConfigurationTransferService`) with security quarantine, and `FeedbackService` non-focusing HUD overlays.
- Implemented Safe Mode (`--safe-mode` / Option key), Emergency Disable (`⌃⌥⌘⎋`), Last Known Valid Backup recovery, screen lock/unlock handling, UI-hidden throttling, multi-resolution `AppIcon`, `Scripts/package_release.sh` (`.app` + `.dmg`), `.github/workflows/ci.yml`, and complete `Docs/` suite.
