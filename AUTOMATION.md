# Local automation

Use `betterdisplaybro://` for new commands. Existing `displaycraft://` bookmarks
remain accepted with the same validation and preview safeguards. The renamed CLI
is `./scripts/betterdisplaybro.sh`. It verifies the local release signature and source receipt, rebuilding when necessary. URL delivery checks the running application’s code identity. If an older release is open, quit it normally and retry.

All implemented operations are available free of charge. BetterDisplayBro registers
the `betterdisplaybro` URL scheme. Run the app once after building so LaunchServices
can discover it. Enable **Allow display changes from URL commands** in Settings before sending commands
that change displays or open a viewer. This grants other apps and links the same
access. Read-only queries and emergency Revert work by default.

```sh
./scripts/betterdisplaybro.sh list
./scripts/betterdisplaybro.sh 'betterdisplaybro://brightness?display=main&value=0.7'
```

`list` and `summary` print read-only JSON from a separate diagnostic process.
Scene UUIDs are included. Mode IDs are valid for the currently connected display;
refresh diagnostics after reconnecting. `display=main` resolves the current main
screen at execution time. Other display targets must match a unique stable UUID
from the diagnostics. Quote the full URL in a shell, and percent-encode query
values when constructing URLs programmatically.

Brightness and warmth commands honor the linked software adjustment group, just
like the studio sliders and global shortcuts. Scene restore uses the individual
values captured in the scene. Color reset remains a per-screen or global recovery
action, independent of linked-group membership.

| Command | Parameters | Behavior |
| --- | --- | --- |
| `brightness` | `display`, `value=0.15…1` | Software brightness; uses the same support and preview checks as the sliders. |
| `warmth` | `display`, `value=0…1` | Software warmth. |
| `reset` | Optional `display` | Reverts a pending preview and restores captured colors for that screen, or all screens when omitted. |
| `scene` | `id=<scene UUID>` | Applies the saved scene as a 15-second preview. |
| `mode` | `display`, `id=<mode ID>` | Applies an advertised mode as a preview. |
| `primary` | `display` | Previews the main display change. |
| `arrange` | `display`, `position=left/right/above/below` | Previews placement relative to the main screen. |
| `mirror` | `display`, `source=<display UUID/main/off>` | Previews mirroring or extended desktop. |
| `viewer` | `display` | Opens the local viewer; Screen Recording access remains explicit. |
| `keep` | None | Directs the caller to confirm in the app. Use Keep in the menu bar or display studio. |
| `revert` | None | Retries restoration of the currently pending preview. |
| `refresh` | None | Refreshes connected displays. |

For example, `betterdisplaybro://mirror?display=DISPLAY-UUID&source=main`
uses the external display as the mirror target. Save a scene in the interface
before using `betterdisplaybro://scene?id=SCENE-UUID`.

URLs are an integration interface for local apps, shell scripts, or the macOS
Shortcuts **Open URLs** action. The CLI reports delivery through LaunchServices;
it does not report hardware success or wait for confirmation. Status and errors
appear in BetterDisplayBro. Malformed, ambiguous, duplicate, and unknown parameters
are rejected before changing settings. The demo controller uses the same parser
and stays in memory. No HTTP server, network listener, shell execution, or
authentication service is added.

Scripts that previously sent `keep` now require a person to confirm the visible
preview in BetterDisplayBro.
If a mode makes the screen unreadable, wait 15 seconds for recovery. A failed
restoration remains pending and can be retried using `revert`; physical monitor
input and power changes have their own recovery requirements in the hardware
panel and are not exposed through this URL interface.
