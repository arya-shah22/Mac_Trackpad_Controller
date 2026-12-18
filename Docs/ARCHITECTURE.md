# TrackControl Architecture

## Module Overview

- **`TrackControl/App/`**
  - `TrackControlApp.swift`: Entry point supporting Safe Mode launch (`--safe-mode` or holding Option at launch).
  - `AppShellView.swift`: Native `NavigationSplitView` across 11 sections (*Overview, Trackpad Editor, Gesture Manager, Action Library, Automations, Presets & Backup, Profiles, Live Monitor, Conflict Manager, Settings, About*).
  - `MenuBarController.swift`: AppKit `NSStatusItem` + `TrackControlAppDelegate` implementing Adaptive Dock/Menu Bar mode (Dock + Menu Bar while windows are open; Menu Bar only when closed) and clean listener teardown on quit.
- **`TrackControl/Core/MultitouchBridge/`** (`MultitouchBridgeC.h`, `MultitouchBridgeC.c`)
  - Dynamic `dlopen`/`dlsym` loader for `MultitouchSupport.framework`, `_Static_assert`-verified 96-byte `MTContactStruct` offsets, mutex-guarded start/stop.
- **`TrackControl/Core/Hardware/`** (`TrackpadHardwareProvider.swift`)
  - Protocol-isolated `MultitouchHardwareProvider` (with bottom-left-to-top-left `Y` conversion and sleep/wake/screen-sleep handling) plus explicitly labeled `SimulatedTrackpadProvider`.
- **`TrackControl/Core/ZoneEngine/`** (`ZoneEngine.swift`)
  - 9 default zones, boundary validation, deterministic overlap resolution (`priority` -> smallest `area` -> `UUID`), and chord-centroid + resting-thumb guard.
- **`TrackControl/Core/GestureEngine/`** (`GestureRecognitionEngine.swift`, `MappingResolver.swift`)
  - Zero-polling deterministic gesture state machine (`idle` -> `touchBegan` -> `candidateDetected` -> `tracking` -> `recognized` -> `completed`/`cancelled`) and 3-tier profile resolver (`Manual Override` > `Foreground App` > `Global Default`).
- **`TrackControl/Core/EventEngine/`** (`NativeEventInterceptor.swift`)
  - `CGEventTap` with zone-entry pre-suppression in `Automatic`/`Exclusive`, Center/Passthrough preservation, synthetic recursion tag (`0x5443544C`), timeout recovery, and fail-open emergency disable.
- **`TrackControl/Actions/`**
  - Modular 12-category `TrackControlAction` implementations, `ActionRegistry`, `ContinuousActionExecutor`, and `AutomationRunner`.
- **`TrackControl/Services/`**
  - `ConfigurationStore` (atomic JSON + backup + schema migration + corruption quarantine), `PresetLibraryService` (7 built-in + custom presets), `ConfigurationTransferService` (versioned JSON import/export with security quarantine), `ConflictDetector`, `FeedbackService` (non-focusing HUD + best-effort AppKit haptics + subtle sounds), `PermissionService`, `LaunchAtLoginService` (`SMAppService`).
