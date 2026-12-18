# Profile System (Phase 2)

## Deterministic Precedence

`MappingResolver.resolveActiveProfile` evaluates profiles in strict order:
1. **Manual Override** (`globalSettings.manualProfileOverrideID`, if enabled).
2. **Foreground Application Profile** (first enabled non-global profile whose `bundleIdentifiers` contains `NSWorkspace.shared.frontmostApplication?.bundleIdentifier`).
3. **Global Default Profile** (`isGlobalDefault == true`).

## Explicit Disable Override Protection

When an application-specific profile is active and defines a disabled mapping for a `(zoneID, gestureType, fingerCount, modifiers)` signature (or lists a mapping ID in `explicitlyDisabledMappingIDs`), `MappingResolver` blocks fallback to the Global Default profile for that signature.
