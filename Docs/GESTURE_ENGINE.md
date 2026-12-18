# Gesture Engine Design (Phase 1)

## Coordinate & Zone Rules

- **Coordinate Space:** Top-left `(0.0, 0.0)` to bottom-right `(1.0, 1.0)`. `MultitouchHardwareProvider` inverts MultitouchSupport's bottom-left `Y` (`1.0 - y`).
- **Default Zones (9):** `Top-Left Corner`, `Top Edge`, `Top-Right Corner`, `Left Edge`, `Center` (`preservesNativeBehaviorByDefault = true`), `Right Edge`, `Bottom-Left Corner`, `Bottom Edge`, `Bottom-Right Corner` (default 15% border width).
- **Overlap Tie-Breaking:** Higher `priority` -> smaller rectangle `area` -> lexicographically smaller `UUID`.
- **Chord & Resting-Thumb Guard:** Simultaneous landings within `chordWindowSeconds` (`35 ms`) re-anchor the session start centroid and update peak finger count. Stationary edge contacts with displacement `< 0.015` while another finger moves inside `Center` are ignored so normal cursor control is preserved.

## Deterministic State Machine

States: `idle` -> `touchBegan` -> `candidateDetected` -> `tracking` -> `recognized` -> `completed` / `cancelled`.

### Disambiguation Guarantees

1. **Tap vs Double/Triple Tap:** Single tap waits `doubleTapInterval` (`0.32 s`) when `expectsDoubleTap` or `expectsTripleTap` is active in the zone; double tap waits `tripleTapInterval` (`0.36 s`) when `expectsTripleTap` is active.
2. **Tap vs Swipe:** Movement exceeding `movementTolerance` (`0.03`) cancels tap/hold candidates and transitions to directional swipe / press-and-swipe tracking (`minSwipeDistance = 0.08`, 8-sector angular classification).
3. **Long Press vs Tap:** Once `longPressDuration` (`0.50 s`) triggers, tap emission on liftoff is suppressed.
4. **Click vs Touch:** Physical click down (`CGEventTap` / `isPhysicallyClicked`) separates `singleClick`/`doubleClick`/`tripleClick`/`clickAndHold`/`pressAndSwipe*` from touch-only gestures.
5. **Zero Idle Polling:** Timer deadlines are computed via `nextPendingDeadline()` only while a tap or hold candidate is pending.
