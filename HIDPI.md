# HiDPI and 2560 × 1440 monitors

Open **Custom resolutions** in the studio sidebar. Choose the display first,
enter any supported logical width and height, and use **Add to [display]…** to
review that exact size for that monitor. The target is captured when the editor
opens; changing the studio selection cannot redirect installation to a 4K screen.
Each display keeps its own calculator inputs while switching the target picker.

Expand **Panel measurements & sharpness** to check the panel's native pixel
dimensions and diagonal size against its specification. Mode backing pixels
reported by macOS can differ from physical panel pixels when scaling is active;
the calculator keeps those concepts separate. Native dimensions are detected when
available; custom width/height entry still works when native dimensions are unknown.

**More interface scales** offers 1× through 4× in 0.25× steps, including 3× and
4×. Enter a custom percentage from 100% through 400% for finer control, or edit
the logical dimensions directly. These factors describe interface size relative
to the panel's native 1× workspace. Every choice still calculates 2× render
backing; a 3× interface scale does not request a 3× render buffer.

A 27-inch 2560 × 1440 panel has about **108.8 physical pixels per inch**. Software
does not increase that density. HiDPI changes the resolution at which the desktop
is rendered, along with the size of text and controls. A 2× render uses four times
as many pixels as the same logical workspace at 1×. Downsampling can change edge
quality, but a 1440p panel cannot display the physical detail of a denser panel.

| Logical workspace | Requested 2× backing | Tradeoff on a 2560 × 1440 panel |
| --- | --- | --- |
| 1280 × 720 | 2560 × 1440 | Integer 2× relationship; large text and controls, much less desktop room. |
| 1920 × 1080 | 3840 × 2160 | Larger controls than native 1440p workspace; backing must be downsampled for physical 1440p output. |
| 2048 × 1152 | 4096 × 2304 | A middle workspace size; still requires downsampling for 1440p output. |
| 2560 × 1440 | 5120 × 2880 | Keeps the native workspace size while requesting a 5K render; greater rendering demand and a separate virtual workspace may be necessary. |

These are calculations. The calculator labels modes actually advertised by the
selected display separately. If an appropriate HiDPI mode exists, use its
**Preview mode** action and confirm only after inspecting text and app windows.
If it does not exist, use **Add to [display]…**, or **Add custom resolution…**
in the studio, to prepare native HiDPI size requests on a verified external Apple
silicon display. Installation
requires administrator authorization and a restart, and driver acceptance is
not guaranteed. The reviewed installer includes extended HiDPI size descriptors
and enables the shared macOS activation setting used for additional modes on
sub-4K panels. Its restoration flow preserves the prior setting. See
[NATIVE_SCALING.md](NATIVE_SCALING.md).

The display studio's resolution picker hides all standard-density modes and
keeps each available HiDPI refresh-rate variant. A current standard-density mode
is reported separately, and the app explains when a display has no HiDPI choices.
Scenes and automatic rollback retain the full mode catalog so an existing
standard-density configuration can still be restored.

The **Create virtual HiDPI workspace** action explicitly requests a separate
virtual screen with the calculated logical dimensions and 2× backing. It does
not change the physical monitor or automatically mirror it. macOS may reject the
request or choose another initial mode; inspect the requested/current dimensions
in **Virtual screens**. New HiDPI virtual screens also request smaller workspaces
in quarter-step interface scales through 4× relative to their requested logical
size. Choices stay within the requested 2× backing and a minimum 640 × 480
logical workspace; small or very wide screens therefore offer fewer steps.
Recreate an existing virtual screen to request the expanded mode list.
You can select the physical screen and preview mirroring
from the virtual source. macOS may change the available modes when building a
mirror set, so verify the resulting dimensions before keeping that setup.

The local viewer is another way to inspect a virtual workspace. It needs explicit
Screen Recording access and does not forward input. It is not a replacement for
an interactive mirrored desktop.

In macOS Displays settings, **Show all resolutions** can reveal more of the
display's existing modes. When mirroring, **Optimize for** controls which display
the system favors. Scaled modes can affect performance, so compare text quality
and responsiveness on your own Mac. These settings and availability are described
in Apple's [resolution guide](https://support.apple.com/en-gb/guide/mac-help/mchl86d72b76/mac)
and [Displays settings reference](https://support.apple.com/en-euro/guide/mac-help/mh40768/mac).

Mode and mirror actions initiated in BetterDisplayBro use its 15-second Keep/Revert
preview. The calculator itself is read-only until an explicitly labeled action
is pressed. Demo mode calculates and previews sample state without creating a
screen, capturing desktop content, or changing hardware.
