# SoftOff — emergency display restore

If SoftOff leaves a display soft-off (black built-in or missing external):

```bash
/path/to/SoftOff.app/Contents/MacOS/SoftOff -restoreDisplays
```

Or reopen SoftOff after a crash; unclean-exit recovery restores persisted soft-off IDs when SPI is available.

Fail-safe defaults (on):
- restore on quit (`NSApp.terminate`)
- restore when last external disappears while built-in is soft-off
- crash recovery via watchdog + persisted soft-off IDs
