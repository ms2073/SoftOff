# SoftOff Awake — live verification matrix

Asia/Dubai · 2026-12-09 · commits `1ca562f` (helper) · `ce4a431` (SleepDisabled parse fix)

## Final state

- **SleepDisabled:** 0
- **Helper installed:** no (clean uninstall; reinstall from SoftOff → Awake when needed)

## Results

| # | Scenario | Result |
| --- | --- | --- |
| 1 | Install (admin osascript) | PASS |
| 2 | Enable on AC → SleepDisabled 1 | PASS |
| 3 | Explicit disable | PASS |
| 4 | Physical AC unplug → auto restore | PASS |
| 5 | Battery floor reject | PASS |
| 6 | Session max timeout | PASS |
| 7 | Lease expiry (crash path) | PASS |
| 8 | Quit / disable IPC | PASS |
| 9 | Daemon kickstart | SKIP (uninstall + boot clear) |
| 10 | Full uninstall | PASS |
| Bag / heat in bag | SKIP intentional — UI warning + timeout verified only |

Full narrative: store doc `softoff-awake-helper.md`.
