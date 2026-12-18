# TrackControl Distribution & Packaging

## Generated Release Artifacts

Running `./Scripts/package_release.sh` produces:
- `dist/TrackControl.app` — Release `arm64` Mach-O application bundle (`1.0.0`, `com.trackcontrol.TrackControl`, Hardened Runtime `-o runtime` non-sandboxed entitlements).
- `dist/TrackControl-1.0.0-arm64.dmg` — Compressed UDZO HFS+ installer disk image (`~2.0 MB`, checksum verified via `hdiutil verify`) containing `TrackControl.app` and an `Applications` symlink.

## Signing & Notarization Status

- **Current Status:** Locally built and ad-hoc signed (`Sign to Run Locally`, Hardened Runtime flag enabled in Release configuration). **Not Developer ID signed or notarized** because no Apple Developer ID certificate/credentials exist in this environment.
- **Mac App Store Eligibility:** TrackControl is **not eligible for Mac App Store distribution** because it uses Apple's private `MultitouchSupport.framework` (plus isolated dynamic adapters for `DisplayServices` / `CoreBrightness`) and operates outside the App Sandbox for `CGEventTap` and Accessibility window management.

## Signing & Notarizing for Public Release (When Developer ID Credentials Are Available)

```bash
export DEVELOPER_ID_APPLICATION="Developer ID Application: Your Name (TEAMID)"
./Scripts/package_release.sh

# Submit DMG to Apple Notarization service
xcrun notarytool submit dist/TrackControl-1.0.0-arm64.dmg \
  --keychain-profile "notary-profile" --wait

# Staple ticket to DMG and verify Gatekeeper
xcrun stapler staple dist/TrackControl-1.0.0-arm64.dmg
spctl --assess --type open --context context:primary-signature --verbose=2 dist/TrackControl-1.0.0-arm64.dmg
```
