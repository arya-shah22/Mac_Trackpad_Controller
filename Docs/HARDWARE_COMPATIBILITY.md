# Hardware Compatibility & Private API Findings

## Verified Machine & Toolchain

- **OS:** macOS 27.0 (`Build 26A428`)
- **Architecture:** `arm64` (Apple Silicon), `16 GB` RAM
- **Toolchain:** Xcode 27.0 (`27A266a`), Swift 6.4
- **HID Hardware Observed (`hidutil list` / `ioreg`):** `AppleMultitouchDevice` (`Apple Internal Keyboard / Trackpad`, `Built-In = 1`, board `J713AP`)

## `MultitouchSupport.framework` Inspection

Dynamic symbol resolution (`dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport")`) and `xcrun dyld_info -exports` confirmed 334 exported symbols including:
- Device lifecycle: `MTDeviceCreateList`, `MTDeviceCreateDefault`, `MTDeviceRelease`, `MTDeviceStart`, `MTDeviceStop`, `MTDeviceIsRunning`, `MTDeviceIsBuiltIn`, `MTDeviceGetDeviceID`, `MTDeviceGetFamilyID`, `MTDeviceGetSensorSurfaceDimensions`, `MTDeviceSupportsForce`, `MTDeviceSupportsActuation`.
- Callbacks: `MTRegisterContactFrameCallback`, `MTUnregisterContactFrameCallback`, `MTRegisterContactFrameCallbackWithRefcon` (note: `MTUnregisterContactFrameCallbackWithRefcon` is **not** exported on macOS 27.0, so TrackControl uses `MTRegisterContactFrameCallback` + `MTUnregisterContactFrameCallback` with a mutex-protected dispatch table).
- Struct offsets empirically verified against `MTContact_isActive` and `MTContact_getEllipse*`:
  - `sizeof(MTContactStruct) == 96`
  - `state` @ offset `20`
  - `angle` @ offset `56`
  - `majorAxis` @ offset `60`
  - `minorAxis` @ offset `64`

## Sandbox & Live Hardware Validation Status

- Inside the automated build/test sandbox, `MTDeviceCreateList()` returns `0` devices and `AXIsProcessTrusted()` / `CGPreflightListenEventAccess()` return `0` due to IOKit/privacy sandbox isolation.
- **Physical built-in trackpad live event validation is therefore marked Pending** until launched interactively in a normal user GUI session on the MacBook with Input Monitoring and Accessibility permissions granted.
- **Do not claim App Store eligibility:** Reliance on `MultitouchSupport.framework` precludes Mac App Store distribution; TrackControl targets Direct Distribution with Hardened Runtime (non-sandboxed).

## Native Event Interception Limitations

- `CGEventTap` reliably intercepts and suppresses `mouseMoved`, `leftMouseDown`/`Up`/`Dragged`, `rightMouseDown`/`Up`/`Dragged`, `scrollWheel`, and modifier key events when Accessibility and Input Monitoring permissions are granted.
- System-level WindowServer/Dock multi-finger gestures (Mission Control, Spaces 3/4-finger swipes, App Exposé) execute below `CGEventTap` and cannot be suppressed post-recognition via public `CGEventTap` APIs.
