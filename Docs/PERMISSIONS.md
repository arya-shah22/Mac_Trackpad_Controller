# Permissions Guide (Phase 2)

TrackControl requests permissions progressively and continues running gracefully with available features if any permission is denied:

1. **Input Monitoring (`CGPreflightListenEventAccess` / `CGRequestListenEventAccess`)**
   - Required to access raw built-in trackpad coordinates (`MultitouchSupport`) and global keyboard shortcut detection.
2. **Accessibility (`AXIsProcessTrusted` / `AXIsProcessTrustedWithOptions`)**
   - Required for `CGEventTap` event suppression, dispatching synthetic keyboard shortcuts (Spaces, productivity, browser, presentation), and managing application windows via `AXUIElement`.
3. **Screen Recording (`CGPreflightScreenCaptureAccess` / `CGRequestScreenCaptureAccess`)**
   - Required only when executing screenshot capture actions.
4. **Automation (`NSAppleEventsUsageDescription`)**
   - Required only when executing appearance toggles, AppleScript, Shortcuts, or player-specific media AppleEvents.
5. **User Script Authorization (In-App Guard)**
   - Custom shell scripts, AppleScripts, Shortcuts, and configured executables never execute unless explicitly authorized by the user.
