# BetterDisplayBro

An independent native macOS display utility. The source is included; the prebuilt app and its interface screenshots are not. There are no accounts, subscriptions, activation checks, third-party packages, or network services.

Build the app with `./scripts/build-app.sh release` and regenerate interface images with the `--render-preview` flags under [Build and verify](#build-and-verify). Historical screenshot artifacts named in [AUDIT.md](AUDIT.md) live on the maintainer's machine and are not part of this repository.

Version 0.6 refines the studio with pearl and midnight frosted surfaces, a compact display overview, and clear Display, Color & hardware, and Arrangement sections. Resolution choices are grouped by workspace size. Search a size, choose its refresh rate separately, favorite exact modes, and review the current-to-requested change before the 15-second preview. Fractional refresh rates and distinct render backings remain separate. The arrangement overview uses live desktop coordinates and lets you select a screen without changing its position.

**Custom resolutions** lets you choose the target display and enter your own width and height. **Add to [display]…** opens the review editor with that exact size; **Add custom resolution…** opens the same editor from the studio. The editor stays pinned to the chosen display and preserves installed custom sizes when reopened or when adding suggestions. Native scaling setup is available for verified physical external Apple silicon displays. It generates bounded scaling steps or accepts custom HiDPI workspace requests, shows which sizes macOS already advertises, and uses macOS administrator authorization to install a model-specific override. The app bundles a one-shot installer rather than a privileged background service. It includes extended descriptors for sub-4K HiDPI requests and enables macOS’s shared additional-resolution activation key. It preserves the original model override and prior activation value, and restores the shared key when the last configured model is removed. Unrelated WindowServer preferences remain intact. Restart and recheck availability after installing or restoring. Driver support varies; installation is not proof that macOS will offer a requested size or refresh rate. This is an experimental override path, not full BetterDisplay Flexible Scaling parity. See [NATIVE_SCALING.md](NATIVE_SCALING.md).

Saved scenes now show their readiness before you preview them: connected and skipped displays, unavailable modes, software-color restrictions, and mirror-source problems. Each card describes the saved resolution, refresh rate, backing pixels, software brightness, warmth, desktop position, and mirroring. **Preview scene** uses the same preflight after refreshing live state, then keeps the existing 15-second Keep/Revert confirmation. A VoiceOver focus handoff brings the Revert control into reach when a confirmation appears.

Settings → Troubleshooting offers **Export diagnostics for sharing…** with generic display and scene labels. Names, identifiers, and detailed error text are omitted by default; sizes, modes, capability information, and macOS version remain. **Detailed diagnostics** exposes an explicit full export when those identifiers are needed. Both save local JSON files. Review a report before sharing; the command-line diagnostics retain their complete identifiers for automation.

Version 0.5 adds an actual **8-bit/10-bit output-format selector** for supported, unmirrored physical external displays on Apple silicon. It reads native connection formats, stages app-scoped previews, verifies readback, and requires Keep within 15 seconds. The previous complete format remains available for rollback and retry.

Version 0.4 renames the app to **BetterDisplayBro** and adds workspace-wide color-profile safeguards, bounded wake/reconnect recovery, independent DDC queues for each hardware endpoint, and validation of partial scenes against the live mirror layout. The supplied GitHub overview was already largely represented in the feature audit; its release excerpt informed this reliability pass.

On normal first launch, existing DisplayCraft scenes, saved virtual-screen definitions, aliases, favorites, linked displays, appearance, and shortcut preferences are copied into the new identity. Originals and existing BetterDisplayBro data are preserved. Copy failures are shown and pause persistence until the next successful launch. Demo, preview, self-test, and diagnostic runs do not migrate data. Existing `displaycraft://` automation bookmarks remain accepted; use `betterdisplaybro://` for new commands. Login launch and Screen Recording permission belong to the new app identity and may need to be enabled again in macOS Settings.

Version 0.3 adds the community license, a HiDPI calculator with a focused 1440p guide, saved virtual screen definitions, DDC input/power/RGB controls, viewer options, display aliases, favorite modes, linked software adjustments, local URL/CLI automation, and stronger recovery and persistence checks. Every implemented feature is free.

The native interface uses pearl frosted surfaces and cool landscape artwork in light mode, and midnight surfaces with periwinkle accents in dark mode. A compact type hierarchy, native Liquid Glass navigation and control surfaces, and clear primary actions are available on macOS 26 or later; earlier systems use native materials. Reduce Transparency uses opaque surfaces while preserving the dark palette. Choose **Follow macOS**, **Light**, or **Dark** in Settings → Appearance.

The earlier community release received independent reviews of the core/controller, UI/accessibility, and hardware/capture code. The new scaling installer is covered by the v0.6 tests and verification notes; the earlier independent reviews do not establish its hardware compatibility. Findings, fixes, added regression coverage, and verification limits are recorded in [AUDIT.md](AUDIT.md). The independent project is [MIT licensed](LICENSE); the separate reference application is not part of that license or the community archives.

## Open the app

Double-click `Launch BetterDisplayBro.command` or run `./scripts/launch-app.sh` to open the release that matches this checkout. The source archive includes this launcher. Closing the studio window leaves the display icon in the menu bar. Choose **Quit** from that panel to restore software color adjustments and exit. If an original display must reconnect for restoration, the app keeps its recovery state and explains how to finish.

The packaged binary runs on macOS 14 or later on the architecture it was built for. Building this checkout requires full Xcode with the macOS 26 SDK or newer for the Liquid Glass controls and SwiftUI compiler plugins. DDC currently requires Apple Silicon.

## What is here

- Real display discovery with names, main/built-in/mirroring state, logical size, pixel size, and advertised modes.
- Searchable HiDPI resolution groups with a separate refresh-rate dropdown, fractional timing labels, exact-mode favorites, and render-backing details. Standard-density modes stay out of the picker; existing scenes and rollback can still restore them.
- A panel-derived scaling ladder below the advertised list: every workspace the physical panel can present, marked with its interface percentage, including useful stops macOS does not offer yet — 3440 × 1440 on a 5K ultrawide, for example. Preparing one opens the administrator-reviewed installer with that size already chosen, and it joins the picker after the restart. See [NATIVE_SCALING.md](NATIVE_SCALING.md).
- Native 8-bit/10-bit connection-format selection, including complete RGB/YCbCr, full/limited-range, and SDR/HDR labels. Only formats advertised for the current timing and SDR/HDR state appear. The separate macOS screen-memory readout remains labeled distinctly.
- Display-specific custom resolution entry with direct installation review, plus optional panel density, logical workspace, 2× backing, and practical 2560 × 1440 calculations. Interface scales span 1×–4× in quarter steps, including integer 3× and 4×, with a custom percentage option. See [the 1440p guide](HIDPI.md).
- Software brightness and warmth using the original display gamma tables, with restore controls.
- Primary-display selection, edge-based arrangement, extended desktop, and mirroring to any connected screen.
- Named scenes that save modes, colors, arrangement, and mirror relationships using stable display identities.
- Fifteen-second confirmation and rollback for mode, layout, mirroring, and scene changes.
- Display aliases, favorite resolution/refresh modes, and a linked group for software brightness and warmth.
- On-demand Apple Silicon DDC/CI hardware brightness, contrast, RGB channel gains, speaker volume, input switching, and power commands. The hardware panel requires explicit endpoint selection, identity confirmation, and a successful read before enabling writes.
- Named session virtual screens with preset or custom sizes, 24–120 Hz requests, a HiDPI option, and saved definitions for explicit recreation, when the system's private virtual-display API is available.
- Local live viewers for physical and virtual displays using ScreenCaptureKit, with an explicit Screen Recording permission flow, configurable quality/frame rate, flipping, centered crop, float, and full-screen controls.
- Local URL automation and an included CLI wrapper for display controls and read-only diagnostics; see [AUTOMATION.md](AUTOMATION.md).
- Menu bar controls, global keyboard shortcuts, launch-at-login, and local diagnostic export.

The exact boundaries and remaining feature gaps are in [FEATURE_PARITY.md](FEATURE_PARITY.md). This build does not yet cover every BetterDisplay feature. DDC and virtual displays are implemented but need hands-on validation with the attached monitors and current macOS build; capability detection alone does not prove a monitor will accept an operation.

## Daily controls

Select a display in the sidebar to adjust its software brightness and warmth. These controls affect the rendered image rather than the monitor backlight. **Restore original colors**, **⌘⇧R** while the app is active, or normal app exit restores captured color tables. Avoid running multiple gamma-control apps together; they can overwrite each other's adjustments.

Software gamma controls pause across the workspace when any connected display uses a custom color profile or macOS cannot verify its active factory profile. Profile changes reset managed adjustments through ColorSync instead of applying tables captured under another profile. Wake/reconnect recovery briefly retries discovery and reapplies adjustments only after profile and identity checks pass. A temporarily unverified profile can reset software brightness/warmth; recovery does not replay stale colors. Hardware DDC controls remain available independently.

Choose a workspace resolution, choose one of its available refresh rates, and press **Preview changes**. The Reset action discards the staged selection without changing the display. Press **Keep changes** within 15 seconds, or the app restores the preceding configuration. Confirmed display configuration changes last for the login session. A pending preview can also be reverted from the menu bar.

The mode picker shows only HiDPI choices, including all available refresh variants. If the active mode uses standard density, its current size is shown separately. If macOS offers no HiDPI modes, the app explains this and disables Preview changes. New virtual HiDPI screens request additional smaller workspaces at quarter-step interface scales through 4×, within the screen's backing size and minimum 640 × 480 logical size. Existing virtual screens need to be removed and recreated to request the expanded catalog; macOS determines which modes become available. Physical custom scaling requests can be installed separately through **Add custom resolution…**, with administrator approval and a restart. Only advertised modes appear in the normal picker; custom signal timings are not installed.

**Color depth · 8-bit / 10-bit** shows the active native connection format and the compatible 8-bit/10-bit choices for the selected display. Choose a complete format and press **Preview output format**. The app captures the original format, arms the countdown before writing, stages the exact native tuple inside an app-scoped CoreGraphics transaction, and rereads the actual output. Press **Keep changes** within 15 seconds to commit it for this login session, or **Revert** to restore the previous complete format. Timeout, failure, and normal app shutdown also attempt restoration. A failed restoration retains the snapshot and a visible Retry Revert state; it never silently accepts a different bit depth, encoding, range, or transfer function. Process-scoped preview configuration also lets macOS recover when the previewing process exits.

Discovery and selection revalidate the unique display UUID, physical registry endpoint and identity fingerprint, current timing, active format, and supported catalog. Unrecognized APIs/schema, built-in/virtual/mirrored paths, Intel Macs, missing native state, and unsupported choices remain unavailable. Only the current SDR/HDR state's 8/10-bit formats are offered, so selecting precision cannot silently enable or disable HDR. Review HDR and signal refresh rate in macOS Displays settings when looking for other available choices. A lower signal rate can expose formats absent at a higher rate; HiDPI desktop scaling may leave the physical signal unchanged. No custom unsupported format is injected, and no preference is automatically forced after reconnecting.

The previous format is preserved even when its depth is outside 8/10 bits. Mode IDs may be re-resolved after reconnecting the same verified endpoint, but restoration still requires the exact original tuple to be advertised. Connection output formats are not included in saved scenes yet. Native format operations use runtime-loaded private SkyLight APIs; OS updates can change availability.

The separate **macOS screen depth** rows describe AppKit screen-memory bits per sample and per pixel, not native panel precision or a physical measurement of the wire. Neither readout establishes the panel's native depth, dithering, or FRC. Sources: [Apple NSScreen depth](https://developer.apple.com/documentation/appkit/nsscreen/depth), [HDMI color-depth and bandwidth guide](https://hdmi.org/blog/detail/189), [Apple HDR display guidance](https://support.apple.com/en-us/102205). The original BetterDisplay [Color Mode guide](https://betterdisplay.pro/guide/interface-reference/app-menu/device-menu/color-mode/) describes the corresponding connection-format feature; Intel framebuffer-depth selection remains a separate capability.

**Save scene** captures the connected workspace. Review the readiness and saved settings on its card, then choose **Preview scene**. Disconnected displays are marked as skipped when the remaining scene is ready. An unavailable saved resolution, ambiguous identity, unavailable software-color adjustment, or missing mirror source prevents the scene from starting. The app checks again against refreshed state before applying, and actual hardware acceptance is still subject to the 15-second confirmation and rollback. Scenes are stored locally at `~/Library/Application Support/BetterDisplayBro/scenes.json`. Demo mode uses in-memory scenes and never writes this store.

**Virtual screens** creates extra desktops for this running app session. They appear in the display sidebar. Select a virtual screen and choose **Open live viewer** to see it locally, or mirror a physical display to it through **Choose source**. Virtual displays use an undocumented macOS API and may be unavailable after an OS update. Removing them releases the app's handle and checks whether macOS removed the screen; some systems require quitting the app to complete removal. Saved definitions live in `~/Library/Application Support/BetterDisplayBro/virtual-displays.json`. Use **Recreate** to request one again; screens are not automatically recreated at login. Saving a definition does not create or reconfigure a screen.

The viewer starts only when opened, captures no audio, saves no video, and sends no network traffic. If Screen Recording access is missing, it offers an explicit permission button and a macOS settings link. Closing the viewer stops capture. It is a view of the desktop; it does not forward mouse or keyboard input to another screen. Options include 15/30/60 fps targets, maximum capture width up to 3840 pixels, pointer visibility, horizontal/vertical flipping, a centered view crop, floating above other windows, and full screen. These options do not turn the viewer into network streaming.

For DDC, enable **DDC/CI** in the monitor's own menu first. Discover endpoints, choose the one matching the intended monitor, confirm the mapping, and read its controls. The app deliberately does not associate hardware endpoints by array order. Hardware changes persist in the monitor and are separate from gamma restoration and scene capture. Unsupported controls show their read failure and remain disabled. Input and power commands need a second explicit confirmation and may disconnect the monitor; use its physical buttons to recover. These discrete commands clear cached authorization after sending and cannot offer automatic rollback or guaranteed readback.

## Keyboard shortcuts

Global adjustments follow the display under the pointer. Toggle them in Settings if another application uses these combinations.

| Keys | Action |
| --- | --- |
| Control + Option + Command + ↑ / ↓ | Raise/lower software brightness by 5% |
| Control + Option + Command + ← / → | Reduce/increase warmth by 10% |
| Control + Option + Command + 0 | Revert a pending preview and restore original colors |
| Command + 1 | Open the display studio while the app is active |
| Command + R | Refresh displays while the app is active |
| Command + Shift + R | Restore original colors while the app is active |

These shortcuts use macOS hot-key registration and do not require Accessibility permission. They do not intercept the media brightness keys.

## Build and verify

```sh
./scripts/build-app.sh release
./scripts/verify.sh
```

When Command Line Tools is selected, the build script uses an installed full Xcode when available to load the SwiftUI compiler plugins. This does not change the global developer selection.

Build and verification use disposable SwiftPM and compiler caches. Verification cleans up on exit. A build publishes the signed app to `build/BetterDisplayBro.app`. Set `BETTERDISPLAYBRO_OUTPUT_DIR` to choose another destination. The Finder launcher and CLI verify the signature and receipt against the current source, resources, OS build, and toolchain. GUI launches and URL commands also check the identity of the running app. If a different release is running, quit it normally and try again.

The package includes the app icon, community license, and one-shot scaling installer. The app verifies the installer against a digest embedded in its executable. Custom resolutions requires separate administrator authorization. To use login launch, keep the app at a stable location and enable **Open at login** in Settings.

Read-only diagnostics:

```sh
./scripts/betterdisplaybro.sh summary
./scripts/betterdisplaybro.sh list
```

The summary reports current hardware and counts; the full form also includes available modes. A restricted terminal may not be allowed to contact WindowServer and can report zero displays; launching the normal app in the desktop session gives it normal display access.

Interface and isolated controller verification:

```sh
build/BetterDisplayBro.app/Contents/MacOS/BetterDisplayBro --demo
build/BetterDisplayBro.app/Contents/MacOS/BetterDisplayBro --self-test
build/BetterDisplayBro.app/Contents/MacOS/BetterDisplayBro --render-preview /tmp/BetterDisplayBro-preview.png
```

`--render-live-preview /tmp/BetterDisplayBro-live.png` renders the app's own interface with read-only connected-display data. It does not capture desktop content or apply monitor settings.

For faithful native glass images, add `--composited --appearance light` (or `dark`). This briefly opens the preview window and captures only that process's exact window through the public ScreenCaptureKit own-process API on macOS 14.4 or later. It does not request Screen Recording permission or capture other apps. Plain offscreen bitmap rendering cannot faithfully reproduce composited glass.

Preview navigation flags include `--preview-scenes`, `--preview-virtual`, `--preview-hidpi`, `--preview-menu`, `--preview-settings`, and `--preview-color-depth`. Add `--preview-output-confirmation` to the color-depth demo to inspect its shared Keep/Revert banner. Mode-picker checks include `--preview-mode-options`, `--preview-mode-selection`, `--preview-standard-mode`, and `--preview-no-hidpi`. Use `--preview-layout`, `--preview-hardware`, and `--preview-scaling-setup` for the new sections and read-only scaling setup fixture. Use `--preview-recovery-panel` with `--render-preview` to verify URL-triggered confirmation, its accessible actions, and Escape rollback in the desktop session. Layout checks support `--preview-compact`, `--preview-tall`, `--preview-long-names`, and `--preview-confirmation`; accessibility fallback checks support `--reduce-transparency`, `--reduce-motion`, and `--increase-contrast`. Sample scenes and mode previews are generated only in demo rendering, without changing the live scene store or hardware.

Demo mode is labeled and never changes monitor settings. Unit tests exercise mode identities, scene and virtual-definition persistence, concurrent scene edits, malformed scene topology, safe value decoding, UUID resolution, preview state transitions, command parsing, DDC packet/reply validation, and virtual-request validation. Controller checks exercise the production controller with its in-memory display adapter. They do not establish firmware compatibility, verify a real black-screen recovery, or grant screen-capture permission.

Add `--preview-scenes-partial` or `--preview-scenes-blocked` alongside `--preview-scenes` to inspect disconnected or unavailable-mode cards. `--preview-tall` also extends the Settings preview to show the diagnostic privacy options. These fixtures change only the demo controller's in-memory data.

## Project structure

`BetterDisplayBroCore` contains portable models, scene storage, and the preview state machine. `BetterDisplayBro` contains the SwiftUI interface, CoreGraphics adapter, menu bar lifecycle, hardware transport, capture viewer, and shortcuts. `BetterDisplayBroVirtual` is a small Objective-C runtime bridge with explicit ownership and exception boundaries for the private virtual-display API. The BetterDisplayBroScaling executable applies validated model overrides plus the shared additional-resolution activation key and restores their backups after macOS authorization. All frameworks are supplied by macOS.

The implementation and artwork were authored independently. Public API/transport references are linked beside the relevant adapters; no code or assets from the supplied proprietary application bundle are loaded or reused.

## Community releases

Run `./scripts/package-community.sh` to verify and build local source/app archives
with SHA-256 checksums in `build/community/`. The source archive includes this
independent project and its tests and license. It excludes the separate
third-party reference app, build caches, and local user settings. The script
does not publish, install, upload, or notarize anything. See
[CONTRIBUTING.md](CONTRIBUTING.md) for the contribution workflow.

No capability is reserved for a paid tier. This is still an independent utility
with documented capability gaps; free access does not imply complete feature
parity with another product. [FEATURE_PARITY.md](FEATURE_PARITY.md) records the
remaining work, including firmware/OS-specific functions that cannot be verified
on this machine.

### Keyboard brightness and menu controls

Enable keyboard brightness access in Settings and grant macOS Accessibility permission. Brightness media keys change the external monitor’s actual brightness through DDC/CI, following the display under the pointer; Shift uses finer steps. Built-in display brightness stays with macOS. Hardware endpoints are automatically resolved from the live framebuffer and DCP connection paths, including monitors with missing or identical serial numbers. Monitor hardware opens with automatic detection and read-only capability discovery. No manual pairing is needed or used. Unsupported connections report an error rather than changing software dimming. Monitor DDC/CI must be enabled. Keys use a separate hardware path from the software brightness sliders and software linked group.

The menu bar shows one card per connected display: its live workspace and refresh rate, its own brightness and warmth, and a resolution menu for every mode macOS advertises. No display picker stands between you and the monitor you want to change. Arrangement, main-display selection, mirroring, linked adjustments, and opt-in hardware controls stay with the selected display. Resolution changes retain the preview countdown and automatic rollback. Every menu-bar stop is a mode macOS advertises; sizes that still need an administrator install stay in the studio. The status icon reports detached displays, unread errors, and a pending preview, and Settings can add the main display’s workspace beside it.
