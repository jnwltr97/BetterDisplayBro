# BetterDisplayBro

A free macOS app for taking control of your displays. Dim a monitor that has no brightness keys, get sharper text out of a 1440p screen, arrange and mirror your desktops, and save the whole setup — from one window and one menu bar icon.

Independent project. No account, no subscription, no trial, no activation check, no third-party packages, and nothing sent off your Mac. Every feature is free. Current version: **0.7.0**.

## Screenshots

| Light mode | Dark mode |
| --- | --- |
| ![Display studio in light mode](docs/screenshots/studio-light.jpg) | ![Display studio in dark mode](docs/screenshots/studio-dark.jpg) |

| Resolution and refresh rate | The menu bar panel |
| --- | --- |
| ![Resolution picker grouped by workspace size](docs/screenshots/hidpi-picker.jpg) | ![Menu bar panel with one card per display](docs/screenshots/menu-bar.jpg) |

| Saved scenes | Color depth and hardware |
| --- | --- |
| ![Saved scenes with readiness checks](docs/screenshots/scenes.jpg) | ![Color depth and monitor hardware controls](docs/screenshots/color-depth.jpg) |

| Settings, light | Settings, dark |
| --- | --- |
| ![Startup and shortcut settings in light mode](docs/screenshots/settings-light.jpg) | ![Startup and shortcut settings in dark mode](docs/screenshots/settings-dark.jpg) |

These were rendered by the app itself in demo mode with sample displays, so nothing on the machine that produced them was changed.

## What it does

- **Brightness and warmth for monitors macOS ignores.** Dim or warm any external display, then put the original colors back with one click or by quitting the app.
- **Sharper text on screens macOS under-serves.** Pick from the scaled resolutions the system hides, grouped by workspace size so you can see what you are choosing.
- **Workspaces the panel does not offer yet.** Prepare a custom HiDPI size (a 3440 × 1440 workspace on a 5K ultrawide, for example) with an administrator-approved installer and a restart.
- **Arrangement and mirroring.** Set the main display, place screens edge to edge, extend the desktop, or mirror one screen onto another.
- **Scenes.** Save modes, colors, arrangement, and mirroring together, then bring the setup back later.
- **8-bit or 10-bit output** on supported external displays, with a preview you must keep within 15 seconds.
- **Extra virtual screens** for the current session, useful for throwaway workspaces.
- **Live viewers.** Look at any display inside the app, without capturing or streaming it anywhere.
- **Menu bar and shortcuts.** Change the display under your pointer without opening a window.

## Safety first

Display changes are never silent. The app applies the new configuration, counts down for 15 seconds, and automatically restores the previous setup unless you press **Keep changes**. Software brightness and warmth are restored when you quit. Nothing is uploaded, no video is recorded, and no audio is captured.

## What you need

- macOS 14 or later. Apple silicon for the hardware brightness and color controls.
- **Screen Recording** permission only if you open a live viewer.
- **Accessibility** permission only if you want the keyboard brightness keys.
- Administrator approval only for custom resolution installs.

## Open the app

This repository contains the source, not a built app. Either build it once with Xcode — see [docs/BUILDING.md](docs/BUILDING.md) — or use a community release archive built from this source and double-click **Launch BetterDisplayBro.command**.

Releases from this project are signed ad hoc, not notarized, because that needs a paid Apple Developer certificate. macOS may therefore refuse the first launch. Approve it once from **System Settings → Privacy & Security → Open Anyway**, or right-click the app and choose **Open**. If you want to check what you downloaded, compare it against the published `SHA256SUMS`.

Closing the window leaves the icon in the menu bar. Choose **Quit** from that panel to restore your software color adjustments and exit.

## Keyboard shortcuts (defaults)

| Keys | Action |
| --- | --- |
| Control + Option + Command + ↑ / ↓ | Brightness up or down |
| Control + Option + Command + ← / → | Warmer or cooler |
| Control + Option + Command + 0 | Undo a pending change and restore colors |
| Command + 1 | Open the studio while the app is active |

The full list, including the brightness media keys, is in [docs/USAGE.md](docs/USAGE.md). Any of these can be reassigned in Settings → Keyboard shortcuts → Customize shortcuts.

## If something goes wrong

1. Open Settings → Troubleshooting → **Run self-test**. It runs the app's own checks in a separate process, changes no display settings, and its output has a Copy button.
2. Press **Copy shared diagnostics**. The report keeps display sizes, modes, your settings, and shortcut combinations, and leaves out names, identifiers, and error text.
3. Open a [bug report](https://github.com/jnwltr97/BetterDisplayBruh/issues/new/choose), paste both, and say which monitor and cable you use. [docs/COMPATIBILITY.md](docs/COMPATIBILITY.md) explains what a useful hardware report contains.

## Known limitations

- This is an independent utility, not a complete BetterDisplay replacement. [docs/FEATURE_PARITY.md](docs/FEATURE_PARITY.md) lists what is still missing.
- Custom resolution and scaling installs are an experimental path. Installation does not guarantee macOS will offer the size.
- Virtual screens rely on an undocumented macOS API and may stop working after a system update.
- Hardware controls need a monitor with DDC/CI enabled. Capability detection alone does not prove a monitor will accept a command.

## Documentation

Everything technical lives in [docs/](docs/README.md). The shortcuts:

| Document | What is inside |
| --- | --- |
| [docs/USAGE.md](docs/USAGE.md) | Controls, previews, recovery, and every shortcut |
| [docs/FEATURES.md](docs/FEATURES.md) | The full, detailed feature list |
| [docs/BUILDING.md](docs/BUILDING.md) | Build, verify, and package the app |
| [docs/AUTOMATION.md](docs/AUTOMATION.md) | URL and command-line automation |
| [docs/HIDPI.md](docs/HIDPI.md) | The HiDPI calculator and 1440p guide |
| [docs/NATIVE_SCALING.md](docs/NATIVE_SCALING.md) | How custom scaling overrides work |
| [docs/FEATURE_PARITY.md](docs/FEATURE_PARITY.md) | Known gaps against other tools |
| [docs/COMPATIBILITY.md](docs/COMPATIBILITY.md) | What has been tested on which hardware, and how to report yours |
| [docs/AUDIT.md](docs/AUDIT.md) | Source review findings and verification limits |
| [docs/CHANGELOG.md](docs/CHANGELOG.md) | Release notes |
| [docs/CONTRIBUTING.md](docs/CONTRIBUTING.md) | Contributing, testing, and reporting results |

## License

[MIT](LICENSE). The implementation and artwork were authored independently; no code or assets from another application bundle are loaded or reused.
