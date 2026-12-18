# Known Limitations

1. **Private API Dependencies:**
   - `MultitouchSupport.framework` (`MTDevice*`, `MTRegisterContactFrameCallback`, `MTUnregisterContactFrameCallback`) is undocumented and loaded dynamically via `dlopen`/`dlsym`. Future macOS updates could alter struct layouts or symbol availability.
   - `DisplayServices.framework` and `CoreBrightness.framework` are private frameworks wrapped behind dynamic bridges; when unavailable or blocked, display brightness automatically falls back to stepped synthetic HID brightness keys (`Set Exact Brightness` and `Keyboard Backlight` report unavailable cleanly).
2. **`CGEventTap` Interception Boundaries:**
   - `CGEventTap` can suppress pointer movement, clicks, drags, and scroll events, but cannot intercept system-level multi-finger WindowServer/Dock gestures (e.g., 3/4-finger Mission Control or Spaces swipes) once macOS handles them below `CGEventTap`.
3. **Spaces & Haptics Public API Limits:**
   - macOS exposes no public direct Spaces API; Spaces actions dispatch standard Mission Control / `⌃←` / `⌃→` / `⌃↓` / `F11` shortcuts.
   - TrackControl uses AppKit `NSHapticFeedbackManager.defaultPerformer` best-effort feedback rather than forcing private `MTActuator` global haptic patterns.
4. **Automated CI vs Interactive Hardware Validation:**
   - Inside automated sandboxes/CI runners, `MTDeviceCreateList()` returns `0` devices and `AXIsProcessTrusted()`/`CGPreflightListenEventAccess()` return `0`; automated CI tests validate the engine deterministically via synthetic frame sequences, while physical built-in trackpad behavior is verified interactively on `macOS 27.0` (`arm64`) with permissions granted.
5. **V1 Scope Boundaries:**
   - Built-in Apple Silicon MacBook trackpads only (no external Magic Trackpad, Magic Mouse, third-party mice, or Intel Macs), rectangular zones only, sequential automations without conditionals/loops, and offline local-only storage.
