# SoftOff

Menu-bar desk control for Mac: software display on/off, lid-open built-in off, Win+P-style modes, named desk profiles, and keep-awake / lid-closed stay-awake.

**Stack:** Swift · SwiftUI `MenuBarExtra` · AppKit / CoreGraphics · privileged Awake helper  
**Requires:** macOS 15+ · Xcode / `xcodegen` · Apple Silicon recommended

## Features

1. Per-display enable / soft-off toggles  
2. Lid-open built-in off via **Externals** mode + fail-safe restore  
3. Quick modes: Laptop / Externals / Extend (+ hotkey HUD placeholder)  
4. Named desk profiles (± apply-on-connect)  
5. Safe defaults (restore on quit / unplug / crash recovery)  
6. **Awake:** open-lid IOPM keep-awake + lid-closed privileged helper (`SoftOffAwakeHelper`)

Soft-disconnect SPI is still stubbed for layout/dev; the UI can simulate soft-off state. See `docs/emergency-restore.md`.

## Build

```bash
cd SoftOff
# once: brew install xcodegen
xcodegen generate   # regenerates SoftOff.xcodeproj from project.yml
xcodebuild -scheme SoftOff -configuration Debug -derivedDataPath build/DerivedData build
open build/DerivedData/Build/Products/Debug/SoftOff.app
```

Debug panel / fixtures:

```bash
SOFTOFF_DEBUG_PANEL=1 SOFTOFF_PREVIEW=1 \
  open build/DerivedData/Build/Products/Debug/SoftOff.app --args -debugPanel -previewFixtures
```

Local packages (DMG/ZIP under `dist/`) are **not** committed — build and package on your machine, or attach releases separately.

## Gatekeeper / signing

Debug and local beta builds use ad-hoc signing (`CODE_SIGN_IDENTITY: "-"`). macOS Gatekeeper may block first launch:

- Right-click the app → **Open**, or  
- `xattr -dr com.apple.quarantine SoftOff.app`

Developer ID + notarization are required for frictionless distribution. Unsigned / ad-hoc builds will fail `spctl --assess` until you sign with a Developer ID certificate.

## Awake helper — risks

Lid-closed stay-awake installs a **LaunchDaemon** (admin password once) that leases `pmset disablesleep`. SoftOff never leaves bare sleep-disable without a restore path (lease expiry, quit/crash, AC unplug, battery floor, session max).

| Risk | Mitigation |
| --- | --- |
| Heat in a bag / pillow | Loud UI warning; short default max (60m); never indefinite |
| Forgotten `disablesleep` | Lease miss → clear; quit/crash disable; daemon boot clears |
| Battery drain | AC-only default; battery floor restore |
| Privileged helper | Only toggles sleep-disable + power status; no shell |

**Emergency clear** if SoftOff is gone:

```bash
sudo pmset -a disablesleep 0
sudo launchctl bootout system/app.softoff.SoftOff.AwakeHelper 2>/dev/null || true
```

Or SoftOff → Settings → Awake → Uninstall helper. Details: `docs/emergency-restore.md`, `docs/awake-live-matrix.md`.

## License

MIT — see [LICENSE](LICENSE).
