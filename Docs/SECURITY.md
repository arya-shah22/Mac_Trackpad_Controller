# TrackControl Security Review & Safeguards

## Core Security Posture

- **No Root / No SIP Modification:** TrackControl runs strictly as a standard user-space process under Hardened Runtime (`ENABLE_HARDENED_RUNTIME = YES`).
- **Offline & Zero Telemetry:** No network requests, analytics, user accounts, or cloud configuration storage.
- **No Keystroke or Clipboard Harvesting:** `NativeEventInterceptor` watches `keyDown` solely to match the configured Emergency Disable keycode/modifiers and never logs, stores, or transmits typed characters or clipboard history.
- **No Persistent Raw Touch Recording:** Raw `MultitouchSupport` frames are processed transiently in memory; diagnostic ring-buffer entries hold up to 100 summary records only while running.

## Execution & Import Safeguards

1. **No Shell Injection in System Actions:** Built-in subprocess calls (`/usr/sbin/screencapture`, `/usr/bin/pmset`, `/usr/bin/shortcuts`) invoke explicit executable paths with discrete `[String]` argument arrays—never interpolating untrusted parameters into shell command strings.
2. **Explicit Script Authorization:** `developer.shell_script`, `developer.applescript`, `developer.shortcut`, and `developer.command` refuse execution (`script_unauthorized`) unless explicitly authorized by the user.
3. **Import Security Quarantine:** `ConfigurationTransferService` never executes actions during import and automatically strips authorization (`isUserAuthorized = false`, `authorized = "false"`) and disables (`isEnabled = false`) all imported shell scripts, AppleScripts, Shortcuts, commands, and disruptive system actions (`system.sleep`, `system.restart`, `system.shutdown`, `system.lock_screen`).
4. **Disruptive Action Opt-In:** Sleep, Restart, and Shutdown are blocked in normal runs and dry-run/test modes unless explicitly confirmed (`confirmDisruptive = true` / explicit user enablement).
5. **Fail-Open Input Guarantee:** If `CGEventTap` times out, fails, or is paused via Emergency Disable or Safe Mode, pointer/click interception releases immediately so the trackpad remains usable.
6. **Quit Protection:** `app.quit` refuses to terminate TrackControl itself via accidental gesture invocation.
