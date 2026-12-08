# Additional native HiDPI workspace sizes

The resolution picker itself now carries the ladder. Under the advertised
sizes, **Sizes macOS is not offering yet** lists workspaces this panel can
present, ordered from larger text to more space and labelled with the interface
percentage each one represents. The list is aspect-matched to the panel, derived
from its native pixels instead of from whatever macOS happens to advertise, and
bounded to the sizes the installer can encode. **Prepare** opens this editor
with that size already selected; nothing is written until you review and
authorize. The list is empty when the panel's identity cannot be read, which is
also when installation is unavailable.

Open **Custom resolutions** in the sidebar, choose the target display, enter
your width and height, and choose **Add to [display]…**. The same editor opens
from **Add custom resolution…** in a display’s **Display** section. This is
separate from selecting an already advertised resolution. BetterDisplay calls
its corresponding feature Flexible Scaling; its system configuration guide
describes administrator authorization and activation/restart requirements:
https://betterdisplay.pro/guide/interface-reference/settings/displays/display/system-configuration/

BetterDisplayBro implements an experimental, narrower override path. It requires
a runtime-verified physical external display on Apple silicon. Built-in, Intel,
virtual, AirPlay, and unverified paths remain unavailable. macOS and display
drivers may ignore a request, especially on managed Apple displays and newer
hardware. A successful installation does not prove a mode is available.

## Use the setup

1. Check the display named at the top of the editor. It stays pinned to that
   display’s stable identity; a disconnected, recycled, or ambiguous identity
   blocks installation rather than falling back to another monitor.
2. Add specific logical sizes or expand the optional suggested-size generator.
   Native panel dimensions are filled when an advertised native mode can be
   read; active HiDPI backing is never substituted for native panel pixels.
   Suggestions preserve custom sizes and selections. Installed custom sizes are
   loaded into the editor when reopened. Review
   the 2× render dimensions and the Available now / Not yet available status.
   Requests are bounded to 640 × 480 through 4096 × 2160 logical points and at
   most 32 distinct sizes. Refresh rates are not encoded or invented.
3. Choose **Install [count] resolutions…**. macOS handles authorization. The app
   never receives your password. Installation affects all displays with the
   reviewed vendor and model IDs, including matching displays connected later.
   It also enables macOS’s shared additional-resolution activation setting.
4. Restart the Mac yourself, then reopen setup and choose **Recheck availability**.
   Only actual advertised HiDPI modes appear in the studio’s normal dropdowns.
5. To undo, choose **Restore original configuration…**, authorize with macOS, and
   restart. The shared activation setting returns to its prior value after the
   last configured model is restored. If another tool has changed the installed
   override or made an unrecognized activation-key change, restoration
   stops and preserves both that file and the original backup.

The app does not force a reboot, reinitialize a connection, select a mode during
installation, modify firmware, change EDID bytes, alter SIP, or request new
physical refresh timings. Mode changes after activation still use the normal
15-second confirmation. The timer does not roll back a system override; use the
explicit restoration action for that file.

## Files and recovery

The model override is:

`/Library/Displays/Contents/Resources/Overrides/DisplayVendorID-<hex>/DisplayProductID-<hex>`

Recovery records are root-owned files under:

`/Library/Application Support/BetterDisplayBro/DisplayOverrides/`

The installer merges requested `scale-resolutions` into the original property
list while preserving its other keys, including an existing EDID override. It
records original bytes, POSIX permissions, and group ownership before publication. An extended ACL on an override file makes the installer decline the change. Updates rebuild from
that baseline, replacing only this app’s prior request list. Restore puts back
the original file or removes only the file created by this app. Neighboring
model files and shared directories are retained.

Each size includes the legacy descriptor, extended 16-byte HiDPI descriptors,
and companion backing/logical sizes. The extended formats address drivers that
ignore the legacy descriptor on sub-4K panels. Only actual advertised HiDPI modes
appear in the normal picker; companion entries do not create refresh timings.

The installer also sets the system `DisplayResolutionEnabled` preference to true
through CFPreferences for all users on this Mac. It verifies that value against
`/Library/Preferences/com.apple.windowserver.plist` before and after the change. It records that
key’s original value (including absence) before changing it, tracks the models
using it, and restores it when the last such model is removed. Restoration
restores the individual key through the preference service. macOS manages the
plist and its other keys. This activation is shared by macOS. The requested
resolution lists remain specific to the reviewed display model.

The packager embeds the signed installer's SHA-256 in the main executable.
Custom resolutions checks that digest before requesting authorization. After
authorization, a private temporary copy must match the same digest to run.
Replacing the helper in the writable app folder causes verification to fail.

The bundled `Contents/Helpers/BetterDisplayBroScaling` is a one-shot executable,
not a launch daemon or a general command service. Its only input is a bounded
JSON model request encoded as base64. All system destinations are derived from
validated numeric IDs under `/Library`. It rejects symbolic links, hard links,
special files, non-root ownership, and directories or files writable by other
users. Descriptor-relative traversal, a cooperating process lock, atomic writes,
durable original backups, and SHA-256 conflict checks protect recovery. The installer checks opened directory descriptors for ACLs that grant write or ownership rights, verifies the file displaced by a replacement or removal, and retains competing versions if another writer changes the destination during recovery. When it reports a preserved conflict, its error identifies the additional file in the vendor directory. The helper
declines directory ACLs that grant write access and preserves existing files
with extended ACLs by leaving them untouched. Changes to an override’s group,
permissions, or contents require review before another installation or restore.

An update exchanges the staged and visible files atomically and verifies the
file it displaced. Removal moves the entry aside for verification first. A retry
can finish interrupted publication using the saved digests. If another utility
publishes during recovery, the error identifies the preserved hidden entry in
the display vendor directory for comparison with the visible override.

Some drivers still reject or filter requested modes, including workspaces equal
to a sub-4K panel’s native size. A successful save does not establish availability.
The virtual HiDPI screen path remains available
without administrator authorization when native requests are ineffective.

## Verification

`./scripts/verify.sh` tests binary size encoding, bounds, merge preservation,
install/update/remove, display-target isolation, exact original restoration,
shared activation ownership and key restoration, conflict refusal, missing
backup behavior, interrupted publication, and rejection of unsafe filesystem
objects. These tests use temporary directories. Controller checks verify that
administrator setup prevents a competing mode preview. Demo and preview runs
disable privileged operations and never modify `/Library`.

The installer has not been activated against the attached monitor as part of the
automated checks. OS authorization, restart activation, and physical driver
acceptance still require an explicit user operation on the target Mac.

The independent encoder uses publicly described big-endian size descriptors,
HiDPI flags, and companion sizes. The activation key is also described here:

- https://github.com/MaorGabay222/hidpi-switcher
- https://github.com/xzhih/one-key-hidpi
- https://github.com/kirakirag/hidpi

Those projects document their own hardware results, not a compatibility guarantee
for BetterDisplayBro or this Mac.
