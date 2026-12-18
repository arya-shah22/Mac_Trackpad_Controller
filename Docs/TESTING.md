# TrackControl Testing Summary & Manual Checklist

## Automated Test Results (`TrackControlTests`)

All **29 / 29** Swift Testing tests across 3 test suites passed after final edits (`~2.15 seconds` total runtime via `xcrun xctest`):

1. **`Phase1CoreTests` (16/16 passed):**
   - `MTContactStruct` 96-byte ABI layout & empirical offset validation.
   - Coordinate normalization (`0.0...1.0` top-left origin).
   - 9 default zones boundary detection & Center native preservation.
   - Overlapping zone priority + specificity + UUID tie-breaking.
   - Invalid zone rejection & resting-thumb guard.
   - Single/double/triple tap disambiguation, 8-way swipe & press-and-swipe, long press tap lockout, 2/3-finger chord counting, cooldown enforcement.
   - Zone-entry pre-suppression logic, profile & mapping precedence, atomic JSON backup/corruption recovery, and simulated click-zone attribution + Dark/Light UI snapshots.
2. **`Phase2ApplicationTests` (7/7 passed):**
   - 12-category `ActionRegistry` completeness (`>= 55` built-in actions).
   - Action parameter validation, disruptive/unauthorized script blocking, dry-run execution.
   - 15-mapping editable default preset with `Sleep MacBook` and `Lock Screen` disabled by default.
   - `ContinuousActionExecutor` threshold & rate-limiting, Zone CRUD + Undo/Redo + Conflict detection/resolution, MenuBar adaptive policy, and 8 Phase 2 UI screen snapshots (including Onboarding Step 7 Verification).
3. **`Phase3ProductionTests` (6/6 passed):**
   - `AutomationRunner` sequential execution, disabled-step skipping, `stopOnFailure` vs `continueOnFailure`, duplicate-run guard, and cancellation.
   - `PresetLibrary` 7 built-in presets validation, replace/merge, custom preset persistence, and Undo.
   - `ConfigurationTransferService` export/import roundtrip, duplicate ID regeneration, malformed JSON rejection, and script/disruptive quarantine across mappings, definitions, and automation steps.
   - Safe Mode, Emergency Disable fail-open, and Last Known Valid Backup recovery.
   - 10,000-frame processing latency benchmark (`0.00738 ms/frame`).
   - Phase 3 UI screen snapshots (*Automations*, *Presets & Backup*, polished *Trackpad Editor*).

## Manual Hardware & System Verification Checklist (User MacBook Session)

Because the automated sandbox isolates `MTDeviceCreateList()`, `AXIsProcessTrusted()`, and DiskArbitration, perform these checks on your MacBook Air M4 outside the sandbox:
- [ ] Launch `dist/TrackControl.app`, complete Onboarding Steps 1–9, and verify **Step 7** highlights every corner, edge, and Center when physically clicked.
- [ ] Verify normal cursor movement, tap-to-click, dragging, text selection, 2-finger scrolling, and native 3/4-finger Spaces gestures remain intact in `Center`.
- [ ] Test continuous Right-edge `Press + Swipe Up/Down` (Volume) and Left-edge `Press + Swipe Up/Down` (Brightness), plus Screenshots, Window Snap Left/Right, Spaces, and Media playback.
- [ ] Verify closing the main window keeps the menu bar active and switches off the Dock icon (Adaptive mode), and quitting stops listeners completely.
- [ ] Test `⌃⌥⌘⎋` Emergency Disable mid-gesture, System Sleep/Wake recovery, Screen Lock/Unlock, and `--safe-mode` launch.
