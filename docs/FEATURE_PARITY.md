# BetterDisplayBro feature scope

BetterDisplayBro is an independent macOS utility built from new Swift and Objective-C source. The
reference folder contains a BetterDisplay application bundle, not a source
project. BetterDisplayBro does not load its binaries, assets, frameworks, license
components, or private helper.

This build combines everyday display controls with virtual screens, a local
viewer, and experimental hardware control. Complete BetterDisplay compatibility
is not claimed. macOS or the attached hardware can reject an operation; errors
are shown in the interface.

All implemented capabilities are available under the MIT license. There are no
paid tiers or hidden unlocks. This scope document includes gaps as engineering
work; an unimplemented capability is not presented as a disabled paid feature.

## Implemented in this project

| Capability | Current behavior and limits |
| --- | --- |
| Connected displays | Enumerates live macOS displays and reads their names, main/built-in/mirror status, logical and pixel dimensions, refresh rate, and available modes. Refreshes when screen parameters change. |
| Resolution and refresh | The searchable picker groups HiDPI modes by logical workspace size, lists refresh rates separately, preserves pixel-backing variants and fractional rates, and retains the closest advertised timing when changing resolution. Current standard-density modes are reported separately; scenes and rollback retain the complete catalog. A second list proposes panel-matched workspaces macOS does not advertise yet and opens the administrator-reviewed installer primed with the chosen size; only actual advertised modes are selectable here. |
| Safe preview | Mode, output-format, layout, mirroring, and scene changes have a 15-second Keep/Revert countdown. VoiceOver focus moves to Revert when a confirmation appears. Initial configuration changes are scoped to this app; confirmed changes are committed for the current login session. |
| Software dimming | Adjusts the display's existing gamma table when macOS exposes one and every connected display has a verified factory ColorSync profile. Range is 15–100%. Custom/unverified profiles pause controls across the workspace. This does not change monitor backlight brightness or extend HDR brightness. |
| Custom resolutions and HiDPI calculator | Selects a target display, accepts custom width/height, and carries the exact size into a pinned installation editor. Keeps per-display calculator inputs while switching targets. Calculates physical pixel density from panel specifications and diagonal size, logical workspace choices, and exact 2× render backing. Includes aspect-matched presets, 1×–4× interface scales in quarter steps, custom 100–400% scaling, and actual advertised-mode availability; explicitly requests separate virtual HiDPI workspaces. New virtual HiDPI screens request additional smaller workspaces within their backing and minimum logical-size limits. Installation is an explicit administrator-authorized review; it cannot increase a panel’s physical pixel density. See [HIDPI.md](HIDPI.md). |
| Software warmth | Reduces green and blue gains through the same gamma-table path. It is a relative image adjustment, not calibrated Kelvin or a replacement for Night Shift. |
| Color reset | Restores captured pre-adjustment gamma tables from Reset and on normal app shutdown. A force kill cannot execute shutdown cleanup. |
| Main display | Moves the selected unmirrored display to the desktop origin and translates the other display origins with it. Requires preview confirmation. |
| Basic arrangement | A selectable desktop map reads live positions and mirroring; it does not drag or apply changes. The controls place a secondary display left, right, above, or below the main display. Requires preview confirmation. No arbitrary dragging, anchors, or persistent layout protection. |
| Basic mirroring | Mirrors a selected secondary display to any connected source, or returns it to an extended desktop. Requires preview confirmation. |
| Saved Scenes | Captures mode, dimming, warmth, desktop origin, and mirror-source UUID for each display. Cards show complete saved settings, readiness, and disconnected skips before Preview. Shared preflight checks identities across the workspace, mode availability, software-color support, and mirror topology; the controller refreshes and checks again before changing settings. Main-display position is represented by the desktop origin. Color profiles and DDC values are not captured. Corrupt files and concurrent edits are preserved instead of being overwritten. |
| Native scaling requests | Experimental external physical Apple silicon model overrides, with generated/custom bounded HiDPI size requests, explicit one-shot administrator authorization, extended descriptors for sub-4K panels, preservation of installed custom sizes, exact original-model recovery, shared activation-key ownership/restoration, conflict detection, and post-restart advertised-mode checks. No EDID editing, custom signal timings, built-in/Intel support, forced activation, or guaranteed driver acceptance. See NATIVE_SCALING.md. |
| Virtual screens | Creates named session desktops through runtime lookup of private `CGVirtualDisplay` classes. Presets: 1920 × 1080, 2560 × 1440, and 3440 × 1440 logical points; custom sizes: 640–4096 × 480–2160; 24–120 Hz requested refresh and optional HiDPI 2×. Definitions can be saved locally and explicitly recreated with a stable requested descriptor identity. An opt-in Setting recreates every saved definition once when the app opens: it is off by default, runs once per launch, and reports per-screen failures without retrying. Owned objects stay retained until individual/all removal or app exit. Class/selector availability is checked before use; OS rejection and Objective-C exceptions become errors. |
| Virtual-screen cleanup | Removal releases this app's retained objects, then checks whether macOS removed the screen. Some OS builds retain screens internally until the process exits; the UI explicitly reports when quitting/reopening is needed. Actual current dimensions are shown alongside the requested configuration. Creation and HiDPI behavior require interactive verification on the target system. |
| Local display viewer | Opens an on-demand ScreenCaptureKit viewer for a physical or virtual display. Requires Screen Recording permission, requested from an explicit button. 15/30/60 fps targets, maximum width 1280/1600/2560/3840 pixels, aspect preserved, audio disabled. Pointer visibility, horizontal/vertical flipping, centered crop, floating window, and fullscreen are available. Capture excludes this app to prevent recursive viewer feedback. Stops on closing the viewer. This is a local view, not network streaming or remote input control. |
| Experimental DDC/CI | On Apple Silicon, discovers external DCP hardware endpoints through runtime `IOAVService` symbols. The user explicitly maps an endpoint and reads controls before writing monitor brightness, contrast, RGB gains, speaker volume, input, or power. Serial background I2C, protocol/range checks, and readback are implemented. Monitor/cable/adapter compatibility has not been hardware verified. Input and power are explicit confirmed commands, restricted to standard MCCS codes; they clear cached controls after sending and cannot promise readback after a connection disappears. |
| Global shortcuts | Command-Control-Option + Up/Down adjusts software dimming; Left/Right adjusts warmth for the screen under the pointer; 0 reverts a pending change and resets colors. Can be disabled in Settings. Every action's combination can be reassigned; a combination needs at least one of Control, Option, or Command, duplicates are rejected, and a rejected change leaves the previous registrations working. Unreadable or invalid stored combinations fall back to the defaults instead of registering nothing. Uses macOS hot-key registration without an Accessibility event tap. Does not intercept media keys. |
| Display personalization | Local display aliases, favorite modes identified by geometry/refresh rather than transient mode IDs, and a linked group for software brightness and warmth. Group values are relative software adjustments, not calibrated nits or hardware backlight matching. |
| Local automation | Opt-in URL commands and a CLI wrapper for display modes, brightness, warmth, scenes, placement, mirroring, and the viewer. Refresh and Revert are always available. Keep requires confirmation in the app. Read-only JSON includes scene UUIDs. See [AUTOMATION.md](AUTOMATION.md). |
| Local persistence | Stores scenes in `~/Library/Application Support/BetterDisplayBro/scenes.json`. Writes atomically; malformed data throws and is left intact. No cloud account or server is involved. |
| Menu bar and window | Native SwiftUI controls, display list, saved scenes, and settings. The menu bar shows one card per connected display with its own brightness, warmth, and resolution list, and the status icon reports detached displays, errors, pending previews, and optionally the main workspace. |
| Diagnostics | Local JSON export defaults to generic display/scene labels and omits names, IDs, and free-text errors through nested allowlists. An explicit detailed export includes identifiers. Shared reports retain sizes, modes, capabilities, and macOS version, plus stored settings and shortcut combinations and virtual screen counts; saved virtual screen names are redacted like display names. A copy-to-clipboard action uses the same shared policy. CLI JSON retains full identities for automation. The diagnostic mode reads hardware state without applying settings. |
| Connection color selection | On supported unmirrored physical external Apple silicon paths, lists native 8-bit/10-bit complete formats for the current timing and SDR/HDR state. App-scoped 15-second preview, exact format readback, Keep/session commit, timeout/quit/failure restoration and retained retry state are implemented. UUID, physical endpoint, identity, timing, catalog and exact tuple are rechecked before staging. Native private APIs are runtime guarded; built-in/virtual/mirrored/Intel and unknown schemas fail closed. No HDR-state switch, custom format injection, persisted protection, or scene capture of connection modes. |
| Color-depth information | The active native connection format is separate from NSScreen.depth screen-memory bits per sample/pixel. Missing reports stay unavailable; neither determines native panel precision or dithering. |
| Wake and profile recovery | Refreshes and briefly retries after wake/reconnect. Checks live identities and ColorSync profiles before reapplying gamma. Profile changes discard stale color baselines; even temporary inability to verify a profile can reset software adjustments. Pending mode/layout rollback remains available with neutral colors. |
| Demo mode | Uses explicitly labeled sample displays to review the interface without changing hardware. |

## Future work; not implemented

BetterDisplay's public feature catalog includes the following larger capabilities.
Their presence in the reference app does not imply availability in BetterDisplayBro:

- Automatic DDC endpoint/capability matching, configurable input codes, DisplayLink control, and broader Intel/built-in-HDMI connection support.
- Broad native Flexible Scaling parity, built-in/Intel model overrides, EDID editing, custom physical signal timings, driver-specific activation, and configuration protection. The experimental external Apple silicon size-request installer above does not establish compatibility with every display driver.
- Native Apple-panel brightness, overlay dimming, combined hardware/software dimming, full dimming to black, XDR/HDR extra brightness, HDR forcing, and calibrated brightness in nits.
- Automatic restoration/association of saved virtual screens, HDR virtual modes, remote/network streaming, selected-window/group capture, rotation/position/stretch controls for streaming, compositor filter windows, and remote input.
- Soft disconnect/reconnect and automatic built-in-display disconnection.
- Calibrated software temperature/contrast, sharpening/geometry/color filters, custom 3D LUTs, color profiles, XDR presets, and enabling system Night Shift on unsupported TVs.
- TV and receiver control through HDMI-CEC or network protocols.
- Configurable shortcut bindings, media-key interception, custom/native OSD and nits display, native App Intents, HTTP, built-in console/log UI, notifications, connect/disconnect/sleep/wake actions, and display-dependent sleep prevention. URL commands can be called using the Shortcuts Open URLs action today.
- Adaptive layout/configuration protection with anchors/grid snapping, multiple named groups, calibrated nits synchronization, advanced filter synchronization, and resolution/UI-scale matching. One basic linked software adjustment group is available today.
- Rotation and arbitrary visual layout editing.
- Built-in and Intel color-depth control, HDR-state/mixed connection formats, persistent connection-format protection, additional/NTSC refresh rates, HDR-dependent profile switching, native/default mode overrides, EDID export, ambient-light readings, and expanded link-bandwidth/compression diagnostics.
- Device-specific HDR calibration, PWM/dithering mitigation, external HUD/notch integration, and stream-target cursor exclusion.

A complete commercial-catalog replacement is not claimed. The remaining items
above need additional adapters and, for firmware/private-system operations,
compatible test hardware and macOS validation. No placeholder implementation or
capability probe is counted as a working feature.

## Verification and practical limits

Core tests exercise scene persistence, corrupt-file behavior, bounds on saved
adjustments, stable UUID matching, distinct mode variants, and the preview
transaction's confirmation, expiry, explicit revert, and stale-timer behavior.
The virtual-request validator has tests for valid preset/boundary dimensions,
invalid dimensions, invalid names, and nonfinite/out-of-range refresh rates;
these tests never create virtual displays or invoke private display classes.
These tests do not validate a particular monitor's firmware or macOS driver.

The CLI diagnostics and demo rendering can be verified without changing the
user's display settings. A read-only runtime probe confirmed all required
`CGVirtualDisplay` classes and selectors on this Mac; it did not create a screen.
Real mode, mirroring, layout, virtual-screen lifecycle, capture permission, DDC,
and color changes need interactive testing on the target hardware. Runtime API
availability alone does not prove a requested virtual mode will be accepted.

## Public reference sources

Capability categories were checked against the developer's [official feature
catalog](https://betterdisplay.pro/) and [official project
overview](https://github.com/waydabber/BetterDisplay). The [legacy feature
comparison](https://github.com/waydabber/BetterDisplay/wiki/List-of-free-and-Pro-features)
identifies itself as no longer maintained; use the official site for current
claims. Rechecked October 21, 2026. The current catalog also includes device-specific controls; the remaining-work list above covers those families rather than treating them as implemented.

The independent virtual-display adapter's runtime signatures and lifecycle
handling were checked against [DeskPad's published
header](https://github.com/Stengo/DeskPad/blob/main/DeskPad/CGVirtualDisplayPrivate.h)
and [VirtualDisplay's engineering
reference](https://github.com/PrimeLab-Foundation/VirtualDisplay/blob/main/docs/platform/macos-virtual-display-apis.md).
No implementation or assets were copied. The private API is not an Apple
compatibility guarantee, and the engineering reference documents OS-dependent
retention after removal.
