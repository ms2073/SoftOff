# SoftOff

Menu-bar desk control for Mac: software display on/off, lid-open built-in off, Win+P-style modes, and named desk profiles.

**Stack:** Swift · SwiftUI `MenuBarExtra` · AppKit/CoreGraphics (private soft-disconnect SPI stubbed)

## MVP surfaces

1. Per-display enable / soft-off toggles  
2. Lid-open built-in off via **Externals** mode + fail-safe restore  
3. Quick modes: Laptop / Externals / Extend (+ hotkey HUD placeholder)  
4. Named desk profiles (± apply-on-connect)  
5. Safe defaults (restore on quit / unplug)  
6. Awake: open-lid IOPM keep-awake + lid-closed privileged helper (`SoftOffAwakeHelper`)

Lid-closed stay-awake installs a LaunchDaemon (admin once) that leases `pmset disablesleep` with AC/battery/timeout/quit restore. See Settings → Awake or the store doc `softoff-awake-helper.md`.

## Build

```bash
cd SoftOff
xcodegen generate   # regenerates SoftOff.xcodeproj from project.yml
xcodebuild -scheme SoftOff -configuration Debug -derivedDataPath build build
open build/Build/Products/Debug/SoftOff.app
```

Debug panel for screenshots:

```bash
SOFTOFF_DEBUG_PANEL=1 SOFTOFF_PREVIEW=1 open build/Build/Products/Debug/SoftOff.app --args -debugPanel -previewFixtures
```

## SPI status

`DisplayService` enumerates displays with public CoreGraphics. Soft-disconnect is stubbed in `SoftDisconnectSPI` / `DisplayService.setEnabled` until the API spike lands. The UI shell simulates soft-off state for layout work.
