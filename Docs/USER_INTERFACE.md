# TrackControl User Interface (Phase 2)

## Navigation (`NavigationSplitView`)

1. **Overview:** Engine, hardware, permission, and active profile summary, live interactive trackpad overview highlighting touched/clicked parts, and recent gesture activity.
2. **Trackpad Editor:** Visual rectangular zone canvas supporting select, draw, drag, bottom-right resize handles, rename, duplicate, delete, enable/disable, priority, native-preservation flag, overlap status, live finger/click overlays, and full Undo/Redo.
3. **Gesture Manager:** Searchable list filterable by zone, gesture category, action, and profile, paired with a contextual inspector showing only parameters relevant to the selected gesture.
4. **Action Library:** Searchable 12-category catalog showing availability, permissions, parameter descriptors, safe Test Action button (blocking disruptive actions unless confirmed), and reusable custom action builder.
5. **Profiles:** Global and application-specific profile management with installed-application bundle ID discovery, manual override selector, and per-profile explicit disable overrides.
6. **Live Monitor:** Real-time finger coordinates, active zone, clicked trackpad part/zone highlight (`CLICKED` badge + coordinate pulse), lifecycle state, matched mapping, action result, Dry-Run testing toggle, and explicit simulation controls.
7. **Conflict Manager:** Actionable warnings for duplicate mappings, equal-priority overlaps, tap timing delays, multi-profile bundle collisions, unsupported gestures, missing actions/permissions, and native gesture conflicts.
8. **Settings & About:** Global engine toggle, Light/Dark/System appearance, `SMAppService` launch at login, Adaptive Dock/Menu Bar overrides, recognition sensitivity, feedback defaults, emergency disable shortcut, reset, and platform/privacy transparency details.
9. **Onboarding (9 Steps):** Includes interactive **Trackpad Touch & Click Verification** in Step 7, visually highlighting which part/zone of the trackpad the user touches or physically clicks in real time.

## Adaptive Menu Bar & Dock Lifecycle

`MenuBarController` + `TrackControlAppDelegate` keep the gesture engine running when all windows close, automatically switching between `.regular` (Dock + Menu Bar while windows are open) and `.accessory` (Menu Bar only when closed), with explicit overrides in Settings and safe listener shutdown on quit.
