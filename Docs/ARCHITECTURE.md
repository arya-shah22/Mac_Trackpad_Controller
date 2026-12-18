# TrackControl Architecture (Phase 1)

## Layer Separation

1. **`Core/MultitouchBridge` (`MultitouchBridgeC.h` / `MultitouchBridgeC.c`)**
   - Dynamically loads `MultitouchSupport.framework` (`dlopen` / `dlsym`).
   - Validates `MTContactStruct` size (96 bytes) and empirically verified field offsets at compile time (`_Static_assert`) and runtime.
   - Serializes device attach/detach via `pthread_mutex_t` and forwards immutable frame pointers without blocking hardware callbacks.

2. **`Core/Hardware` (`TrackpadHardwareProvider.swift`)**
   - Protocol-abstracted (`TrackpadHardwareProviding`) so hardware access is replaceable and testable.
   - Converts MultitouchSupport bottom-left normalized `Y` to top-left origin (`1.0 - y`).
   - Handles `NSWorkspace.willSleepNotification` / `didWakeNotification` cleanly to avoid orphaned or duplicate callbacks.
   - Separates `MultitouchHardwareProvider` (real device) from `SimulatedTrackpadProvider` (explicit test/diagnostic simulation only).

3. **`Core/ZoneEngine` (`ZoneEngine.swift`)**
   - Manages 9 default non-overlapping rectangular zones (15% edges/corners, Center preserving native behavior by default) plus arbitrary custom zones.
   - Resolves overlaps deterministically: highest `priority` -> smallest rectangle `area` -> lexicographically smallest `UUID`.
   - Applies chord-centroid resolution with a stationary resting-thumb guard so resting a thumb on an edge does not freeze Center pointer motion.

4. **`Core/GestureEngine` (`GestureRecognitionEngine.swift`, `MappingResolver.swift`)**
   - Deterministic state machine (`idle` -> `touchBegan` -> `candidateDetected` -> `tracking` -> `recognized` -> `completed` / `cancelled`) with injectable timestamps and on-demand timer deadlines (zero idle polling).
   - Emits standardized `GestureEvent` values without knowing anything about individual system actions.
   - `MappingResolver` resolves active profile (`Manual Override` > `Foreground App Bundle ID` > `Global Default`) and highest-priority matching mapping while respecting explicit per-profile disables.

5. **`Core/EventEngine` (`NativeEventInterceptor.swift`)**
   - Wraps `CGEventTap` (`cgSessionEventTap`, `.defaultTap`).
   - Implements zone-entry pre-suppression in `Automatic` / `Exclusive` policies for non-native zones, keeps Center and `Passthrough` native, tags synthetic events (`0x5443544C`) to prevent recursion, recovers from tap timeouts, and fails open on errors or emergency disable.

6. **`Models`, `Actions`, `Services`, `Features/LiveMonitor`**
   - Atomic versioned JSON configuration (`Application Support/TrackControl/config.json` + `.backup.json`) with schema migration (`v0 -> v1`) and corruption quarantine/recovery.
   - `TrackpadCanvasView` + `LiveDiagnosticView` visualize live contacts, touched zones, and physical click locations/zones in real time.
