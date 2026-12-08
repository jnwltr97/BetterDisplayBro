# Hardware compatibility

This table records what has actually been exercised, and on which hardware. Runtime capability detection is not acceptance: a driver can advertise a mode and still refuse to switch to it.

No hardware results have been contributed yet. Everything below is either verified without real hardware changes, or unverified.

| Capability | macOS | Mac | Display, cable, adapter | Result |
| --- | --- | --- | --- | --- |
| Mode and refresh switching | 27.3 (26C5047e) | Development Mac | Sample displays only | Interface and controller verified in demo mode; no real mode change recorded |
| Mirroring and arrangement | 27.3 (26C5047e) | Development Mac | Sample displays only | Preview and rollback verified in demo mode; no real layout change recorded |
| Software brightness and warmth | 27.3 (26C5047e) | Development Mac | Sample displays only | Verified with an in-memory adapter; real gamma capture and restoration not recorded |
| Output format, 8-bit and 10-bit | 27.3 (26C5047e) | Apple silicon | Sample displays only | Private API path traced; no physical format change recorded |
| Monitor hardware, DDC/CI | 27.3 (26C5047e) | Apple silicon | Sample displays only | Transport and validation tested against fixtures; no monitor write recorded |
| Virtual screens | 27.3 (26C5047e) | Apple silicon | None created | Required private classes and selectors present; no screen created |
| Native scaling install | 27.3 (26C5047e) | Apple silicon | No external Apple display configured | Installer, backup, and restoration covered by filesystem fixtures; no post-restart install recorded |
| Live viewer | 27.3 (26C5047e) | Apple silicon | Sample displays only | Capture path implemented; no real capture recorded |
| Global shortcuts | 27.3 (26C5047e) | Development Mac | Not applicable | Registration, conflict reporting, and a reassigned combination tested in demo mode; no physical key press recorded |

"Sample displays only" means the result came from the demo adapter, the controller self-test, or filesystem fixtures. Those runs never change real display configuration. The closure report in [AUDIT.md](AUDIT.md) describes exactly what was and was not exercised.

## Report a result

Real hardware reports are the only way this table grows. A useful report says which Mac, which macOS build, which monitor, which cable or adapter, and what the app showed afterwards.

1. Update to a build from the current `main` branch or a release built from it.
2. Run the read-only probe and keep the output:
   ```sh
   ./scripts/betterdisplaybro.sh summary
   ```
3. Run the self-test, which never changes display settings, from Settings → Troubleshooting → **Run self-test** or from a terminal:
   ```sh
   ./scripts/verify.sh
   ```
4. Open an issue with the [bug report form](https://github.com/jnwltr97/BetterDisplayBruh/issues/new/choose) and paste both outputs. For a result that worked, say so explicitly — a success with a model number is as valuable as a failure.
5. For a hardware feature, note whether DDC/CI is enabled in the monitor's own menu, and whether the connection is direct or through a dock, hub, or DisplayLink adapter.

Do not include display serial numbers, captured desktop content, or other people's data.

## What cannot be promised

- Private macOS interfaces: virtual displays (`CGVirtualDisplay`), native output formats (SkyLight), and DDC transports (`IOAVService`). Any system update can change or remove them, and the app fails closed when they are missing.
- Monitor firmware: input switching and power commands may disconnect the monitor, and readback is not guaranteed.
- Native scaling: installing an override does not guarantee macOS will advertise the requested size or refresh rate after the restart.
