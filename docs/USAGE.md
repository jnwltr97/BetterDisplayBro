# Using BetterDisplayBro

Reference for the controls, previews, and recovery behaviour.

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

### Keyboard brightness and menu controls

Enable keyboard brightness access in Settings and grant macOS Accessibility permission. Brightness media keys change the external monitor’s actual brightness through DDC/CI, following the display under the pointer; Shift uses finer steps. Built-in display brightness stays with macOS. Hardware endpoints are automatically resolved from the live framebuffer and DCP connection paths, including monitors with missing or identical serial numbers. Monitor hardware opens with automatic detection and read-only capability discovery. No manual pairing is needed or used. Unsupported connections report an error rather than changing software dimming. Monitor DDC/CI must be enabled. Keys use a separate hardware path from the software brightness sliders and software linked group.

The menu bar shows one card per connected display: its live workspace and refresh rate, its own brightness and warmth, and a resolution menu for every mode macOS advertises. No display picker stands between you and the monitor you want to change. Arrangement, main-display selection, mirroring, linked adjustments, and opt-in hardware controls stay with the selected display. Resolution changes retain the preview countdown and automatic rollback. Every menu-bar stop is a mode macOS advertises; sizes that still need an administrator install stay in the studio. The status icon reports detached displays, unread errors, and a pending preview, and Settings can add the main display’s workspace beside it.
