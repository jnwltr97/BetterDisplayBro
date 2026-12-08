# Closure of the macOS 27.3 independent audit

November 23, 2026. The three original GPT-6.2 Astra Ultra reviewers implemented the repairs and rotated reviews. The Swift reviewer checked the UI, delegate, and launcher. The design reviewer checked hardware, capture, and scaling recovery. The platform reviewer checked the controller’s native commit and Quit paths. The original findings and their initial disposition are preserved below.

| Original finding | Repair and regression evidence |
| --- | --- |
| Quit discarded unfinished recovery | Ordinary Quit attempts restoration and keeps the app running with its snapshot or original color table when readback fails or a managed display is absent. Demo tests disconnect the target, attempt Quit, reconnect and retry. |
| Native Keep could commit too late or to a recycled display | Mode, layout, and output-format confirmation check the current endpoint and deadline immediately before the native completion call. Tests pause the prepared transaction and expire its deadline or replace its target. |
| Keep accepted partial scene or layout changes | The controller compares requested mode, geometry, primary or mirror state, and managed software colors with readback. Tests change ColorSync state or normalize a requested layout during preview. |
| Global reset left an offline dimming request active | Reset clears dimming intent immediately and keeps the original table for a verified restoration after reconnect. The tests cover both reset and ordinary Quit while unplugged. |
| Launcher, CLI, or a previously running release could select obsolete code | Both wrappers require a matching source receipt and strict bundle signature. The helper validates the running process. Each CLI URL addresses one signed build and the recipient checks its own identity before executing it. Tests cover rebuilding stale or damaged products, build failure, process identity after executable replacement, and delivery to a different release. |
| Drafts and confirmations could refer to the wrong monitor | Resolution editing uses the physical UUID and connection ID, and validates the selected timing before applying. Confirmations name affected displays and an external preview opens a keyboard-accessible recovery panel. Tests recycle display and mode IDs, route a demo URL and revert through the actual panel. |
| Reset wording and global shortcut feedback were misleading | Recovery actions describe combined rollback and color restoration. Settings reports each failed shortcut registration next to its switch. Demo tests simulate partial registration and rejected commands. |
| Dark contrast, compact layout, and menu fixture differed from production | Studio gives current timing greater contrast and uses a single-line display summary at short heights. The renderer uses the production menu contents, controls and footer. |
| DDC writes could overlap display reconfiguration | Hardware writes and configuration share a reservation through the actual native write. Tests pause either operation and verify that the conflicting operation cannot begin. |
| Scaling could replace files with extended access permissions | Opened descriptors are checked for extended ACLs. The helper declines unsafe directories and ACL-bearing files, detects mode or group changes, and retains the old file. Tests use native ACLs on temporary files and directories. |
| DDC and viewer identities could be ambiguous | Both registry observations must identify the same DDC endpoint. Capture requires a unique UUID across the current online topology and revalidates before frame delivery. Fixtures cover disagreement, duplicate UUIDs, replacement, and topology invalidation. |
| Concurrent scaling override edits could be lost | Atomic exchange or exclusive move preserves the actual displaced file. The helper checks bytes and metadata, detects a second writer during recovery, and reports preserved conflict files. Tests cover install, removal, updates, and interrupted publication under an isolated Library root. |

### Final verification on macOS 27.3, build 26C5047e

- The clean verification script passed **179 XCTest cases** (178 core and one running-process identity test), the launcher/CLI shell regression suite, and **221 counted app checks**. The optimized signed app repeated the 221 checks, verified its embedded scaling helper, and compiled both administrator scripts without executing them.
- The optimized external-recovery fixture verified target-named native accessibility buttons, initial keyboard focus on Revert, tab order, Escape rollback, and native accessibility Press on Keep. The menu fixture uses the production menu contents. At 380 × 420 it showed both recovery actions and the Settings/Quit footer. At 640 × 420 the dark Studio displayed the current timing and both mode selectors.
- Before installation the repaired CLI refused the old running application. After a normal quit, the verified release replaced the installed bundle and was reopened from `/Applications/BetterDisplayBro.app`. Both Finder launchers reached that same process. Both URL schemes delivered a read-only refresh. The CLI’s full and summary JSON reported three connected displays.
- Strict signature verification, a recursive bundle comparison, and a fresh source-receipt calculation confirmed that the checkout and installed products match. The release receipt is `65e8fbab303d9b7790fd690bffde97260e1dbe436db38338bdf23e1684999c38`.
- Live VoiceOver speech and focus in the installed menu extra remain unverified because external Accessibility inspection was disabled. Physical hot-plug, monitor firmware writes, capture across a real disconnect, and post-restart native scaling remain hardware acceptance checks. Validation used sample displays, temporary filesystem fixtures, and read-only live diagnostics.

The native runner paths and tests are in [DisplayController.swift](../Sources/BetterDisplayBro/DisplayController.swift), [ControllerSelfTest.swift](../Sources/BetterDisplayBro/ControllerSelfTest.swift), [the launcher](../Sources/BetterDisplayBroLauncher/main.swift), [the wrapper regressions](../Tests/launcher-regression.sh), and [the unit tests](../Tests/BetterDisplayBroCoreTests).

---

# Initial independent release review of the macOS 27.3 changes

**November 23, 2026 · Initial disposition: hold.** Three independent GPT-6.2 Astra
reviewers at Ultra effort examined Swift engineering, native macOS interaction
design, and Apple platform reliability. All three identified open release
issues. This section qualifies the implementation audit below.

### Swift engineering

| Finding | Evidence | Fix and acceptance check |
| --- | --- | --- |
| **High · Quit loses incomplete recovery.** The app retries restoration during shutdown, then clears its only snapshot even if the monitor is still disconnected. | Reproduced with the demo controller. Retry was pending after disconnect and Revert, and gone immediately after shutdown. [DisplayController.swift](../Sources/BetterDisplayBro/DisplayController.swift#L622) | Defer ordinary Quit after a failed restore or persist a UUID-bound recovery record. Verify recovery across quit and relaunch with one original monitor absent. |
| **High · Native Keep can start its session commit after expiry.** The clock checks surround a routine that enumerates display modes and prepares a full configuration. The final native completion has no deadline or fresh topology check. A slow preparation or recycled display ID leaves a gap before the write. | Source-traced. The demo does not run this CoreGraphics branch. [Keep](../Sources/BetterDisplayBro/DisplayController.swift#L284) · [Native preparation](../Sources/BetterDisplayBro/DisplayController.swift#L885) · [Commit](../Sources/BetterDisplayBro/DisplayController.swift#L961) | Cancel the prepared transaction if its deadline or display identities change before completion. Test with a paused native-backend fixture. |
| **Medium · Keep can report an incomplete scene as saved.** Profile changes reset software colors, while Keep compares the display layout. Arrangement and mirror previews similarly record the observed layout without checking every requested result. | A demo scene requesting brightness 0.45 reported “Demo changes kept.” with brightness 1.0 after a profile-change notification. Layout normalization is a separate source finding. [Profile handling](../Sources/BetterDisplayBro/DisplayController.swift#L695) · [Preview readback](../Sources/BetterDisplayBro/DisplayController.swift#L788) | Verify the requested fields that still apply. Invalidate confirmation or disclose the partial result when the system changes them. Preserve the color-profile protection. |
| **Medium · Global color reset misses a disconnected monitor.** Reset only visits currently listed displays. Its old dimming intent can be reapplied when the monitor returns. | Source-traced. [Global reset](../Sources/BetterDisplayBro/DisplayController.swift#L225) · [Reconnect reapplication](../Sources/BetterDisplayBro/DisplayController.swift#L969) | Clear disconnected adjustment intent and retain only any baseline needed for restoration. Test dim, unplug, reset, reconnect. |

**Deployment finding.** At review time the executable in `/Applications/BetterDisplayBro.app`
was byte-for-byte identical to the pre-existing checkout executable, whose
bundle lacked the new build receipt. The Finder command validates freshness.
The documented direct-open path and the CLI can still select the old app.
Use the same verified product selection for checkout launch and CLI, and
distinguish the macOS 14 runtime floor from the SDK required to compile the
Liquid Glass UI. [Launch instructions](../README.md#open-the-app) · [CLI wrapper](../scripts/betterdisplaybro.sh#L27) · [Finder launcher](../scripts/launch-app.sh#L7)

### Native macOS interaction design

| Finding | Evidence | Fix and acceptance check |
| --- | --- | --- |
| **High · A resolution draft can transfer to another monitor.** Studio preserves selection and editor state by numeric display ID. A different display inheriting that ID and compatible mode IDs can retain the old draft. | Source-traced hot-plug condition. The menu already keys its resolution editor by UUID. [Studio editor](../Sources/BetterDisplayBro/DisplayViews.swift#L77) · [Selection refresh](../Sources/BetterDisplayBro/DisplayController.swift#L182) · [Draft reset](../Sources/BetterDisplayBro/ResolutionControlsView.swift#L194) | Bind drafts and popovers to the captured UUID and connection. Verify a replacement with the same numeric IDs cannot inherit the selection. |
| **High · Keep can appear over the wrong display, or out of view.** Studio allows selection of B during A's preview. The confirmation names only the resolution and rate. With Studio closed, an enabled automation can start a preview without presenting the in-app confirmation. | The demo controller retained A's pending preview after selection moved to B. Both rendered banners omitted the monitor name. The closed-window case was traced in source. [Compact selector](../Sources/BetterDisplayBro/DisplayViews.swift#L259) · [Preview title](../Sources/BetterDisplayBro/DisplayController.swift#L208) · [URL handler](../Sources/BetterDisplayBro/BetterDisplayBroApp.swift#L148) | Name the affected display in the banner and spoken label. Bring an accessible confirmation surface into view for external previews. |
| **Medium · Recovery actions and shortcut status can mislead.** Restore colors during a mode preview also reverts the entire display configuration. A global shortcut registration conflict is reported outside the Settings form that enabled it. | Source-traced. Restore colors was visibly available in the menu fixture during a preview. [Reset](../Sources/BetterDisplayBro/DisplayController.swift#L225) · [Shortcut registration](../Sources/BetterDisplayBro/GlobalShortcuts.swift#L53) | Label the combined recovery action during previews and report the outcomes. Show conflicting shortcuts beside the toggle with a warning. |
| **Visual polish and accessibility.** Current resolution and timing were hard to read in the composited dark Studio. In the 640 × 420 Studio, the large display illustration and repeated name left the mode selectors below the fold. | Four fresh demo renders covered dark Studio, compact Studio, menu contents, and Settings. The compact Studio and menu fixtures both showed Keep and Revert. [Studio header](../Sources/BetterDisplayBro/DisplayViews.swift#L470) · [Menu renderer](../Sources/BetterDisplayBro/Diagnostics.swift#L205) | Increase secondary-text contrast and shorten the header at low heights. Check the actual menu extra and VoiceOver focus. The menu fixture has a different height and footer from the production popover. |

### Adversarial Apple platform review

| Finding | Evidence | Fix and acceptance check |
| --- | --- | --- |
| **High · A pending monitor input or power write can overlap a new preview.** The hardware worker checks cancellation before sending the command. The view updates that cancellation in response to the lock change, after the controller can start reconfiguring displays. | Source-traced timing window. No physical command was sent. [View lock](../Sources/BetterDisplayBro/HardwareControls.swift#L99) · [DDC write](../Sources/BetterDisplayBro/HardwareControls.swift#L779) | Make the transport and controller share ownership of the operation. Pause a mock DDC command between read and write, start a preview, and assert the two cannot overlap. |
| **High on systems with extended permissions · Scaling backup checks omit ACLs.** The helper validates ownership and POSIX mode. The backup records bytes, group, and mode. A pre-existing extended ACL can grant additional access or be changed by replacement and restoration. | Source-traced. The review did not establish that this Mac has such an ACL. [Backup record](../Sources/BetterDisplayBroCore/NativeScalingStore.swift#L10) · [Directory checks](../Sources/BetterDisplayBroCore/NativeScalingStore.swift#L289) · [File checks](../Sources/BetterDisplayBroCore/NativeScalingStore.swift#L372) | Validate ACLs on opened descriptors. Preserve supported permissions or decline the operation before changing the file. Exercise a managed-permissions fixture. |
| **Medium · Physical endpoint and capture identities can be ambiguous.** The DDC bridge can take a registry entry and a framebuffer path from separate observations without proving they agree. The viewer accepts the expected UUID for one display ID without checking whether a second online display shares it. | Source-traced. Wrong-monitor hardware writes or captures were not observed. [Registry lookup](../Sources/BetterDisplayBroVirtual/ConnectionColorNative.m#L137) · [Viewer identity](../Sources/BetterDisplayBro/DisplayViewer.swift#L324) | Reject disagreeing registry entries and ambiguous live UUIDs. Cover both cases using a pair of synthetic displays. |
| **Medium · A concurrent override change can be lost.** The helper checks the destination digest before preparing a replacement or removing the pathname. Another administrator tool can publish a newer file before that operation completes. | Source-traced. The app's lock coordinates its own helper instances. This concerns the model override file, separate from the WindowServer preference key. [Conflict check](../Sources/BetterDisplayBroCore/NativeScalingStore.swift#L78) · [Publication](../Sources/BetterDisplayBroCore/NativeScalingStore.swift#L345) | Preserve and verify the displaced version. Test competing legitimate writers using an isolated library root. |

### Verification and limits

All **166 unit tests and 184 app checks passed** in a fresh temporary build.
Two additional probes used a disposable copy of the source and the in-memory
controller to demonstrate the Quit and scene-confirmation failures above.
The review also confirmed preview arming before writes, a deadline check on
entry to Keep, URL Keep rejection, verification of the staged scaling helper,
and the per-key production preference change. The review used sample-data
UI renders and made no live hardware or administrator changes. Physical
hot-plug timing, monitor firmware behavior, and interactive VoiceOver remain
open verification items.

---

# macOS 27.3 beta 2 stability audit

Reviewed November 23, 2026 on Apple silicon, build `26C5047e`, with the macOS
27.3 SDK. The review covered the BetterDisplayBro application, Swift core,
Objective-C display adapters, scaling helper, UI, automation, tests, and
packaging. The separate BetterDisplay reference bundle is third-party material.
The macOS 14 deployment target is preserved. [Apple release notes](https://developer.apple.com/documentation/macos-release-notes/macos-27_3-release-notes)

| Priority | Finding and user impact | Repair |
| --- | --- | --- |
| High | The app authorized a scaling helper by its pathname inside a writable app. Replacing the file after review could change which program ran as administrator. | The packager embeds the signed helper’s SHA-256 in the main executable. The app checks it before the prompt and the authorized operation checks the private staged copy before execution. |
| High | Custom scaling replaced the entire WindowServer preference file. A concurrent write to an unrelated key could be lost. | The production helper changes one key through CFPreferences, checks it against the expected local domain, and preserves recovery records if verification fails. |
| High | A busy main thread could accept an expired display preview. Reconnecting with a missing display or mirror source could discard the original rollback snapshot. | Mode, scene and layout previews capture recovery state before the first change. Keep checks elapsed time and live configuration. Incomplete restoration retains the snapshot and offers Retry restore. |
| High | External brightness discovery could call a missing CoreDisplay symbol. Brightness events could also be consumed before the monitor demonstrated support or reach a different selected display. | The native bridge checks availability. Media-key handling requires opt-in and a verified DDC brightness read for the display under the pointer. Unsupported key presses pass through to macOS. |
| High | A display ID recycled between UI selection and opening the viewer could capture a different screen. | The window and command paths carry the selected UUID through open, reuse, and capture checks. Closing a stale viewer cannot affect the replacement session. |
| High | Any app opening a URL could confirm a pending display change. | Changing displays through URLs requires enabling Automation in Settings. A person completes Keep inside BetterDisplayBro. Revert remains available through the URL scheme. |
| Medium | The private virtual-display initializer on this OS uses a different dimension width from the assumed declaration. | The bridge checks runtime method signatures and uses the matching call signature for a supported initializer. |
| Medium | The menu could scroll recovery buttons offscreen, or show one resolution while previewing a filtered-out mode. Small logical workspaces could push studio controls outside the usable area. | Both surfaces keep recovery visible, give VoiceOver focus to Revert, and show a retry action after restoration failure. The picker validates its visible selection and the studio adapts to small windows. |
| Medium | Verification wrote compiler caches into the checkout. Packaging copied over a possibly running app in place. | SwiftPM intermediates use disposable directories. Packaging verifies a complete bundle and publishes it with a same-volume rename or swap. |

The general preview and rollback implementation is in [DisplayController.swift](../Sources/BetterDisplayBro/DisplayController.swift).
The hardware event and endpoint checks are in [NativeBrightnessKeys.swift](../Sources/BetterDisplayBro/NativeBrightnessKeys.swift)
and [HardwareControls.swift](../Sources/BetterDisplayBro/HardwareControls.swift).
The installer trust check and the preference transaction can be reviewed in
[NativeScalingSetupView.swift](../Sources/BetterDisplayBro/NativeScalingSetupView.swift)
and [NativeScalingStore.swift](../Sources/BetterDisplayBroCore/NativeScalingStore.swift).

### Verification on build 26C5047e

- All 166 XCTest cases passed. The optimized app passed 184 controller, hardware-routing,
  output-format, automation and diagnostic-privacy checks with in-memory fixtures.
- The packaged scaling helper matched the digest in the running app. A harmless
  executable passed the temporary staging check with its correct digest and
  was rejected with a mismatched digest. Both administrator scripts compiled.
- Strict signature verification passed on the published release bundle. Its
  signed build receipt matched an independent calculation from the checkout.
  The build also replaced a previous temporary app using the normal publishing path.
- Read-only diagnostics detected three displays, verified three external models,
  and reported no pending preview. The compact studio and menu were rendered
  with sample displays and reduced transparency. Revert and Keep were visible
  in both, including the 640 × 420 studio fixture with long display names.
- Build products, logs and preview images used a temporary audit directory.
  The pre-existing `.build/` and `build/` directories were preserved.

### Remaining hardware verification

The driver and monitor determine whether an advertised operation works.
DDC/CI brightness through a physical dock, hardware brightness-key delivery,
virtual display attach/detach, screen capture under granted permissions, and
recovery during a real mode switch or sleep/wake cycle require a desktop
session with the target equipment. Native scaling also requires separate
administrator approval, a restart, and mode readback. Private Apple interfaces
can change again in a later beta. The local build uses an ad-hoc signature.

---

# Custom resolutions and 1440p targeting

Verified November 5, 2026. Custom resolutions now starts with the target display
and editable logical width/height. Add to [display] carries that exact size into
a review editor pinned to the captured display ID and UUID. Installation also
rechecks the physical model. Missing, recycled, or ambiguous display identities
cannot fall back to another monitor. Each display keeps its calculator inputs
while switching the target picker. The studio exposes Add custom resolution.

The editor reloads installed custom sizes, adds suggestions without replacing
existing choices, and accepts custom sizes without needing detected native panel
dimensions. Presets follow the selected panel’s proportions. Whole-point rounding
at 135% on 1440p (1896 × 1067) no longer produces a false aspect-ratio warning.
The custom-size limit is shown explicitly if a transferred size cannot be added.

The installer now includes legacy and extended HiDPI descriptors plus companion
sizes. It enables WindowServer’s DisplayResolutionEnabled key, preserving the
prior value, including absence. A durable shared record tracks the configured
models so restoring one model cannot deactivate another. Restoring the last
model merges only the prior activation key and preserves unrelated preferences
added later. The same secure descriptor-relative filesystem checks protect the
new preference and recovery paths. Existing model backups remain compatible.
The macOS authorization prompts describe the shared activation change.

Verification passed: **162 XCTest tests**, including target isolation, custom
size preservation, extended encodings, activation ownership/restoration,
interrupted activation publication, conflict refusal, and unsafe-path rejection.
The final packaged executable passed **163 isolated app checks**, shell quoting,
and compilation of both updated administrator scripts. No authorization script
was executed. The optimized app builds without compiler warnings and its strict
local ad-hoc signature verifies. Apple’s debug-symbol generation and own-window
compositing required execution outside the restricted build environment.

Composited demo previews verified the 1440p custom form at normal dark size, the
minimum light window with long display names, and the final review editor with
1896 × 1067 selected for the 1440p model. Images:

- /tmp/BetterDisplayBro-custom-1440p-dark.png
- /tmp/BetterDisplayBro-custom-compact-light.png
- /tmp/BetterDisplayBro-custom-1440p-setup.png

Logs:

- /tmp/BetterDisplayBro-custom-resolutions-verify-20261105.log
- /tmp/BetterDisplayBro-custom-resolutions-build-20261105.log
- /tmp/BetterDisplayBro-custom-resolutions-packaged-checks-20261105.log

The read-only live query exposes only a Screen Sharing Virtual Display in this
session. It correctly remains ineligible for a physical model override. No real
monitor settings, system overrides, activation preferences, or firmware were
changed by this work. Acceptance of a requested mode on the user’s physical
M27T6 still requires explicit installation, restart, and per-display readback.
Installation success alone is not proof of mode availability. The source backup
is /tmp/BetterDisplayBro-before-custom-resolutions-20261105.tar.gz.

---

# Studio refinement and native scaling requests

Verified October 26, 2026 for version 0.6.0. This pass adds a grouped resolution
catalog and separate refresh dropdowns, exact-mode favorites, search and keyboard
navigation, staged selection summaries, a desktop-coordinate arrangement map,
refined pearl/midnight glass, and distinct everyday, hardware/color, and layout
sections. No commercial-feature-completeness claim is made.

More resolutions introduces an experimental external Apple silicon override
installer, separate from the 15-second display-mode preview. It uses a bounded
model request and one-shot macOS administrator authorization. The installer is
not run by a build, self-test, preview, or diagnostic query. It has fixed system
destinations derived from numeric IDs, secure descriptor traversal, no-follow
file operations, ownership/permission checks, atomic publication, original-byte
backups, interruption recovery, exact permission/group restoration, and conflict
refusal. No EDID bytes, global WindowServer preferences, firmware, or protection
settings are modified. See NATIVE_SCALING.md for exact scope and recovery.

Verification: **148 XCTest tests passed**, including six catalog tests and twelve
native-scaling tests. The packaged executable passed **163 isolated app checks**
(68 controller, 45 output-format controller, 5 output integration, 17 automation,
28 diagnostic privacy), plus shell-quoting checks and compilation of both actual
administrator scripts. The scripting compiler was checked outside the restricted
terminal after a valid positive control demonstrated that the restricted
terminal could not load the standard scripting dictionary. No authorization
script was executed. A valid request sent to the installer as a normal user
returned its privilege-refusal status without changing configuration.

The optimized app and nested installer passed strict local code-signature
verification. Composited demo renders cover light/dark, grouped dropdowns,
staged changes, standard-density and missing-HiDPI displays, long names, compact
layouts, preview confirmation, reduced transparency/increased contrast, scaling
setup, hardware/color, arrangement, scenes, virtual screens, and the calculator.
A native-glass label-contrast issue was corrected with explicit label colors and
a separate primary-action fill while retaining native glass surfaces.

The read-only live capability query in this execution session exposed a Screen
Sharing Virtual Display, not an eligible physical external monitor. Physical
model verification correctly remained unavailable. No system override was
installed, no authorization prompt was accepted, and no display mode or monitor
setting was changed. Administrator installation, restart activation, and actual
driver acceptance still require hands-on validation on the target physical
connection. Earlier independent review notes below predate this new installer.

# Scene readiness and diagnostic privacy follow-up

Reviewed October 21, 2026. This pass improves informed control and local data
sharing without changing the existing connection-format feature boundaries.

- Scene cards show the saved mode/refresh/backing size, software brightness and
  warmth, arrangement and mirror source, plus ready/partial/blocked status.
  The action is labeled Preview scene; the existing 15-second Keep/Revert flow
  remains in place. VoiceOver focus moves once to Revert when the banner appears.
- A pure shared assessment checks scene and workspace identities, saved modes,
  gamma support, valid colors, and combined saved/live mirror topology. The
  controller refreshes before assessing and retains live profile checks before
  writes. Ambiguous live identities outside the scene also block preview because
  rollback captures the whole workspace. Mode matching uses geometry and refresh
  rather than recycled runtime mode IDs.
- Settings defaults to diagnostics for sharing. Nested allowlists replace
  display/scene names and exclude IDs and arbitrary error text. Geometry, modes,
  capabilities and macOS version remain disclosed. A separate detailed export
  includes identifiers. CLI JSON retains its existing full schema for automation.

Verification passed: **130 XCTest tests** and **156 isolated app checks**
(61 controller/hardware, 45 output-format controller, 5 output integration,
17 automation, 28 diagnostic privacy). This includes 17 new scene-readiness tests,
5 privacy-policy tests, and actual app JSON checks. The optimized app and its
local ad-hoc signature were rebuilt and verified; its packaged executable passed
all 156 isolated checks. An independent read-only review identified the unrelated
display identity case, which was fixed and covered before the final pass.

Own-window composited demo captures covered ready scenes in light appearance,
partial scenes in dark appearance, compact blocked scenes, and the Settings
privacy options. The final visual pass strengthened saved-display name contrast
and removed a sidebar claim that every saved scene was ready. Local evidence:
`/tmp/BetterDisplayBro-scenes-ready.png`, `/tmp/BetterDisplayBro-partial-dark.png`,
`/tmp/BetterDisplayBro-blocked-compact.png`, and
`/tmp/BetterDisplayBro-settings-privacy.png`. Verification/build logs are
`/tmp/BetterDisplayBro-trust-verify.log` and
`/tmp/BetterDisplayBro-trust-build.log`.

No physical display settings were changed by verification. Real monitor
acceptance, real failure recovery and actual VoiceOver operation still require
hands-on testing. Shared diagnostics reduce identity disclosure; they still
contain hardware specifications and should be reviewed before being shared.
Apple debug-symbol generation and own-process window compositing required
execution outside the restricted sandbox.

---

# BetterDisplayBro 0.5 native output selector audit

Reviewed October 21, 2026. Actual 8-bit/10-bit connection-format selection now
uses a runtime native adapter, with a supported catalog and reversible preview.
This replaces the earlier readout-only limitation recorded in the historical
0.4 audit below. The app is version 0.5.0, build 5.

## Behavior and recovery

- Enumerates WindowServer's exact compatible connection descriptors for the
  current timing. Each complete tuple retains bits per component, full/limited
  range, SDR/HDR transfer function, and RGB/YCbCr encoding/chroma.
- Limits selection to known 8/10-bit formats in the current SDR/HDR state. It
  neither injects unsupported modes nor silently toggles HDR or signal timing.
- Validates display UUID, physical IOKit framebuffer endpoint, native identity
  fingerprint, timing, current descriptor and complete supported catalog again
  immediately before staging. Built-in, virtual, mirrored, Intel, missing-state
  and unrecognized-schema paths remain unavailable with an explanation.
- Saves the original complete format and arms the shared 15-second countdown
  before writing. Preview uses a public CoreGraphics app-scoped configuration;
  Keep revalidates and commits for the login session. CoreGraphics process scope
  also provides OS recovery when the previewing process exits.
- Revert, timeout, normal shutdown, mismatching readback and partially failed
  writes attempt exact restoration. Failed restoration retains its original
  snapshot and visible retry state. Keep cannot discard failed recovery.
- Uses ContinuousClock elapsed time and rechecks expiry after blocking native
  reads/writes, so a busy process cannot accept an expired preview.
- Re-resolves the original tuple on the same verified endpoint when native IDs
  change. It never substitutes a different range/encoding/depth/EOTF. Original
  depths outside 8/10 are retained for rollback.
- Shares the existing Keep/Revert banner and mutation locks with resolution,
  layout, gamma, scenes and hardware controls. Read-only diagnostics distinguish
  actual native connection formats from AppKit screen-memory depth and demo data.

## Native implementation evidence

The independent adapter runtime-loads SkyLight output-mode symbols. Exported
names were checked against Apple's SDK .tbd files, and signatures against the
installed Apple framework's implementation. The output descriptor is four
UInt32 fields (16 bytes), passed by value. Its tuple mapping was cross-checked
against Apple's named QuartzCore color formats. No original BetterDisplay
implementation, executable, framework, or asset is loaded or copied.

Read-only native discovery succeeded on all three attached physical displays.
One SDR display exposes both RGB full-range 8/10-bit choices. A current HDR10
RGB10 display exposes compatible HDR10 alternatives; SDR formats remain excluded
while HDR is active. The 144 Hz SDR display has 8-bit alternatives but no 10-bit
format at that timing. The app does not manufacture that missing choice.

A separate native ABI probe began a CoreGraphics transaction, staged an exact
advertised alternative through the new bridge, and unconditionally cancelled it
for each of the three displays. All stage/cancel calls passed; endpoint, identity,
timing, active descriptor and catalog were unchanged afterward. The probe has no
CGCompleteDisplayConfiguration or immediate setter import. **Zero configurations
were committed and zero real output changes occurred during verification.**
Probe sources: /private/tmp/bdb-native-color-read.m and
/private/tmp/bdb-native-color-stage-cancel.m.

## Verification and practical limits

Passed **108 XCTest tests, 55 existing controller/hardware checks, 45 output
coordinator checks, 5 shared-controller integration checks, and 17 automation
checks: 230 total**. New regressions exercise full tuple identity, stale catalogs,
endpoint changes, timeout/stale timers, partial failures, wrong-range readback,
failed restoration and retry, expiration during blocking work, Keep failures,
shutdown, and competing controller previews. The optimized packaged executable
passes the same isolated checks, and its ad-hoc signature verifies.

Composited own-window demo captures passed for the selector, compact selector
with confirmation, and the 900 × 620 main-window shared banner. Images are
build/BetterDisplayBro-output-selector.png,
build/BetterDisplayBro-output-selector-confirmation.png, and
build/BetterDisplayBro-output-main-confirmation.png. A packaged live read-only
JSON run verified native current formats and catalogs for all three monitors.

Logs: /tmp/BetterDisplayBro-output-selector-verify-20261021.log and
/tmp/BetterDisplayBro-output-selector-release-20261021.log. Local live diagnostic
JSON is /tmp/BetterDisplayBro-output-selector-live-20261021.json. The pre-change
source snapshot is /tmp/BetterDisplayBro-before-output-selector-20261021.tar.gz.

Native staging was cancelled before applying it; actual monitor switching and
physical blank-screen recovery were not exercised. Private API support can vary
with macOS and the display path. Connection modes are not saved in scenes or
automatically protected after reconnect; built-in/Intel depth and HDR-state
selection remain separate future work. All verification left physical outputs
unchanged.

---

# BetterDisplayBro 0.4 reliability and rename audit

Reviewed October 21, 2026. The supplied six-page GitHub overview largely matches
the feature families already tracked in the prior scope audit. The supplied
four-page release excerpt adds useful gamma-profile, wake/reconnect, and DDC
queue reliability lessons; it is not the complete upstream release history.

The app, executable, bundle identity, Swift modules, Objective-C header, icon
filenames, launchers, CLI, diagnostics, and build/package paths now use
BetterDisplayBro. Version is 0.4.0, build 4. The original reference bundle and
supplied PDFs remain separate.

## Color-depth information and midnight appearance follow-up

Updated October 21, 2026. Dark appearance now uses midnight blue (#0B1125),
raised navy surfaces, violet decoration, and lavender accents (#CCB8FF). Opaque
accessibility fallbacks retain the palette; light appearance and the existing
Follow macOS / Light / Dark setting remain available. The display illustration
switches to a purple midnight landscape.

A new color-depth panel and diagnostic fields report AppKit NSScreen.depth's
bits per sample and bits per pixel independently. Unknown values stay unavailable
or JSON null; a 32-bit pixel format never becomes an inferred channel depth.
Demo reports explicitly identify synthetic data. This is a read-only screen-memory
report, not a measurement or selector for HDMI/DisplayPort connection depth,
native panel precision, or dithering.

The original BetterDisplay's documented Apple silicon Color Mode control can
select compatible 8-bit/10-bit connection formats; Intel has a separate
framebuffer-depth submenu. Those capabilities remain missing from BetterDisplayBro.
Lack of a universal public switch is not evidence that the original feature is
impossible. The in-app guide and README make the implementation gap explicit.

Verification passed: **82 XCTest tests, 55 isolated controller/hardware checks,
and 17 automation-router checks**. The optimized app builds and its local
ad-hoc signature verifies. Packaged diagnostics preserve synthetic 10/30 and
8/32 sample/pixel fixtures without claiming a verified link depth. Composited
own-window previews verified normal dark, compact Settings, the color-depth
panel, Reduce Transparency/increased contrast, and the unchanged light palette.
The standalone color-depth preview's hosting size was corrected after inspection.

Logs: /tmp/BetterDisplayBro-depth-midnight-verify-20261021.log and
/tmp/BetterDisplayBro-depth-midnight-release-20261021.log. Preview images are
build/BetterDisplayBro-midnight.png, build/BetterDisplayBro-midnight-settings.png,
build/BetterDisplayBro-color-depth.png, build/BetterDisplayBro-midnight-accessible.png,
and build/BetterDisplayBro-daylight.png. No real monitor settings or HDR/color
modes were changed. The pre-change snapshot is
/tmp/BetterDisplayBro-before-depth-theme-20261021.tar.gz.

## Findings and fixes

| Finding | Corrected behavior |
| --- | --- |
| Custom color profiles can make gamma changes unsafe across a workspace. | ColorSync current/factory profile inspection gates every gamma write. One custom or unverifiable profile pauses software controls across all connected displays, with an explanation. |
| Profile changes invalidate previously captured gamma tables and pending color rollback. | ColorSync restores the active profiles; stale tables and saved rollback colors are discarded while mode/layout rollback remains available. Revert uses the updated neutral colors even if the unsafe state is first discovered during restoration. |
| Display state can settle after the first wake/reconnect notification. | A cancellable bounded retry refreshes live displays and resolves identities/profiles again before reapplying software adjustments. Shutdown cancels observers and recovery work. |
| One slow DDC monitor delayed all other endpoints. | Each registry endpoint has an independent serial transaction queue. Read/write/readback stays ordered for that endpoint; shared transport initialization is locked. |
| A partial scene could close a mirror cycle through an unchanged live display. | Scene validation combines proposed saved edges with retained live edges before applying any configuration or colors. |
| Renaming bundle/storage identifiers could hide existing settings. | Normal launch copies known legacy stores and preferences without overwriting new data or deleting originals. Copy failures pause scene, virtual-definition, and display-preference persistence, so creating a new file cannot strand the pending migration. |
| Automation bookmarks used the previous scheme. | New URLs use betterdisplaybro://; displaycraft:// remains registered and uses the same strict parser. |

## Verification and limits

The renamed project passes **77 XCTest tests, 55 isolated controller/hardware
checks, and 17 automation-router checks**. New coverage includes migration
allowlisting, destination preservation, interrupted-copy retry, persistence
barriers, legacy URL validation, partial live mirror cycles, per-endpoint queue
isolation/order, color-profile policy, and profile changes during pending preview.
Two implementation agents and an independent source reviewer checked the changes.

The optimized 0.4.0 app builds successfully, its ad-hoc signature verifies, and
the packaged executable passes the same 55 controller/hardware and 17 router
checks. Demo diagnostics confirm the new name and version. A composited capture
of its own 900 × 620 demo window with long display names confirms that the new
sidebar/window branding fits and remains readable. The image is
build/BetterDisplayBro-preview.png. It uses sample display data and captures only
this process's preview window.

Apple's dSYM step required a build-only retry outside the restricted sandbox;
own-window composited rendering also required GUI access outside that sandbox.
Build log: /tmp/BetterDisplayBro-release-retry-20261021.log.

These checks do not perform physical mode/layout changes, DDC monitor writes,
virtual-screen creation, or general screen capture. They do not establish
firmware compatibility or prove real sleep/wake behavior. ColorSync callbacks and
profile classification still need hands-on validation with the attached monitors.

The color policy deliberately fails closed: even a temporarily unverified
ColorSync profile can reset managed software brightness/warmth. Recovery retries
rediscover support and topology without replaying stale colors. Normal shutdown
with verified safe profiles restores the captured pre-app tables. The renamed
bundle may need Screen Recording permission and login launch enabled again.

Verification log: /tmp/BetterDisplayBro-verify-20261021.log.
The pre-change source snapshot is
/tmp/DisplayCraft-before-BetterDisplayBro-20261021.tar.gz; previous build outputs
and caches are preserved separately under /tmp. These are local backups.

Historical audit records below retain the former DisplayCraft name and their
original log paths.

---

# DisplayCraft 0.3 community audit

Reviewed October 21, 2026. Three AI review agents were assigned senior engineering
roles covering core/controller correctness, UI/accessibility, and hardware/capture.
The coordinating agent independently reviewed their changes; reviewers also
checked each other's feature integrations. This is a source/test/own-window
review, not a claim of human certification or monitor-firmware validation.

Every implemented feature is free. The independent project now has an MIT
license, a source-only contribution boundary, an included source launcher, and
local app/source release archives. The third-party reference application is not
loaded, modified, relicensed, or included in those archives.

## Findings and fixes

| Finding | Corrected behavior |
| --- | --- |
| Saving after a corrupt scene read could overwrite the original file. | Reads fail visibly and saves preserve the file. Stores validate before writing and use atomic replacement under a local advisory lock. |
| Stale instances could replace newer scenes, virtual definitions, or preferences. | Writes compare their loaded revision inside a lock and reject stale changes. Preferences retain session edits and show a persistent warning when disk data cannot safely be replaced. |
| Duplicate display identities and mirror cycles could reach configuration code. | Scenes and live requests validate identities/topology before changing state. |
| Rollback snapshots could contain missing state or transient mirror IDs. | Snapshots require complete stable identities, retain mirror-source UUIDs, and re-resolve live mode variants when reconnect IDs change. |
| Failed configuration/color recovery discarded the retry state. | Failed recovery stays pending with Revert available; reset preserves recovery errors. Partial scene color failures trigger restoration immediately. |
| A sleeping/busy Mac could extend a preview by counting timer callbacks. | Preview expiry uses elapsed ContinuousClock time; stale timer tokens remain ignored. |
| Demo topology/mode behavior differed from the production controller. | Demo records layout/mirror sources, validates saved modes first, and tests mirror-source ungrouping/cycles. |
| Display-coordinate conversions could overflow. | Configuration validates finite Int32-representable coordinates before casting. |
| Demo Settings could register login launch; failed toggles could re-enter. | Demo system-setting changes are disabled; explicit setters report login approval/failure without recursive registration. |
| Scene editor dismissed on failed persistence; deletion was immediate. | Save failure stays in the focused editor with feedback; scene deletion asks for explicit confirmation. |
| Long display names and compact/high-contrast layouts needed a second pass. | Full title wrapping, sidebar help/accessibility labels, smaller scrollable layouts, and stronger accessible foreground/outline styles. |
| Disabling shortcuts left queued callbacks/lifecycle context active. | Disabled callbacks are ignored; hotkeys and their Carbon handler are removed on destruction. Linked adjustments are honored by the global shortcuts. |
| DDC commands could survive a preview lock or use a newly selected confirmation target. | Slider and discrete-command jobs are separately canceled; live permission and captured endpoint generation are checked again before enqueue/send. |
| DDC packet behavior lacked isolated transport regressions. | A pure codec tests the existing distinct Get/Set checksum conventions, control matching, corrupt/unsupported replies, continuous ranges, and discrete replies. |
| Virtual registration could race UUID lookup; saved recreation used random identities. | Late registration binds only after descriptor vendor/product/serial checks. Saved definitions request a deterministic serial; active/retained/online collisions are rejected. |
| A busy UI could retain too many captured frames or spin indefinitely before the first frame. | At most one frame is queued for delivery, a first-frame deadline reports failure, stream starts await prior stops, and identity changes stop capture. |
| Automation could parse ambiguous input or operate after a failed refresh. | Typed, bounded URL parsing rejects duplicate/unknown inputs; routing stops on refresh failure, resolves unique display identities, and retains preview/recovery requirements. |

## Community feature additions

- DDC RGB gains and explicitly confirmed standard input/power commands.
- Reusable virtual definitions, explicit recreation, and 24–120 Hz requests.
- Viewer frame-rate/size/cursor options, flips, centered crop, floating, and full screen.
- Display aliases, favorite advertised modes, and linked software adjustments.
- URL automation and a local CLI wrapper, with read-only scene/display/mode JSON.
- A HiDPI calculator and focused 2560 × 1440 workflow, with physical density,
  workspace/backing calculations, actual-mode availability, and explicit virtual
  HiDPI requests. Computed modes are never advertised as installed physical modes.

## Verification

The final release is checked using `./scripts/package-community.sh`, which runs
unit/controller/automation checks, validates scripts and the app plist, builds the
optimized app, verifies its ad-hoc signature, and creates local community
archives. The source archive includes everything needed for an independent build without
the reference bundle or parent workspace; extract it and run its verify script
to repeat that check.

Release checks passed: **55 XCTest tests, 44 isolated controller/hardware checks,
and 17 automation-router checks**. The optimized 0.3.0 app builds without compiler
warnings and its local ad-hoc signature verifies. The restricted build process
could not finish Apple's dSYM generation; the authorized build-only retry outside
that sandbox completed successfully.

Own-window composited inspection passed for the 900 × 620 minimum layout with
long names/confirmation, dark scenes, virtual controls, 540 × 540 accessible
Settings, and the HiDPI calculator in minimum light and normal dark appearances.
The calculator shows 108.8 PPI for the 27-inch 1440p preset and the exact
1920 × 1080 logical → 3840 × 2160 backing result. Remaining sections scroll.

The extracted source archive also built cleanly and passed the same 55/44/17
checks from a fresh temporary folder, without the reference app or workspace
caches. Archive boundaries were verified across 51 project files; local preview
screenshots, macOS metadata sidecars, and build artifacts are excluded. The app
links only Apple system frameworks/libraries, and both archive checksums verify.

Test and release logs are local at `/tmp/DisplayCraft-final-core-verify.log`,
`/tmp/DisplayCraft-clean-source-verify.log`, and
`/tmp/DisplayCraft-community-release.log`. Community archives and SHA-256
checksums are produced in `build/community/`. No app/source archive is published
or uploaded by this workflow.

## Limits and feature completeness

No DDC write, physical mode/layout change, virtual-screen creation, or general
screen capture is performed by automated verification. Tests use pure models or
isolated demo/fake adapters. Own-window composited previews capture only this
process's preview window. VoiceOver operation, older macOS releases, multi-GPU
behavior, real reconnect recovery, and firmware/private API acceptance require
hands-on target-system testing.

Free access does not establish complete BetterDisplay feature parity. Missing
families—including physical custom modes/EDID overrides, HDR boosting, advanced
filters, soft disconnect, broader transport support, and device-specific TV
control—remain explicit in [FEATURE_PARITY.md](FEATURE_PARITY.md). The calculator
can explain a 1440p setup and request a separate virtual workspace; it cannot add
physical pixels, install unsupported monitor modes, or promise Retina-equivalent
output from a 1440p panel.

## HiDPI scaling follow-up

Updated October 21, 2026. The resolution picker now shows only HiDPI modes,
including refresh variants, with explicit current-standard and no-HiDPI states.
The complete mode catalog remains available for saved scenes and rollback.
HiDPI classification requires valid dimensions and higher density on both axes.
The calculator exposes thirteen quarter-step interface scales from 1× through
4× plus custom 100–400% input. Its render backing remains exactly 2×.

New virtual HiDPI screens request deduplicated backing/logical mode pairs for
smaller workspaces through 4× relative to the requested logical size. A pure C
planner enforces the original backing budget, bounded array capacity, and
640 × 480 minimum workspace. Standard virtual requests retain their single
mode. Existing virtual screens require explicit recreation for the new list.

Verification passed: **66 XCTest tests, 44 isolated controller/hardware checks,
and 17 automation-router checks**. The optimized app was rebuilt, its local
ad-hoc signature verified, and the packaged executable passed its isolated
checks. Apple's dSYM generation required a build-only retry outside the
sandbox. Own-window demo renders confirmed the standard-current HiDPI picker,
the disabled no-HiDPI state, and the expanded calculator in light/dark views.
Preview images are `/tmp/DisplayCraft-scaling-standard-final.png`,
`/tmp/DisplayCraft-scaling-none-final.png`, and
`/tmp/DisplayCraft-scaling-calculator-final.png`.

No real mode changes, virtual-screen creation, or monitor writes were performed.
The restricted read-only diagnostic returned zero displays, so live mode
availability and WindowServer's synthesis of the expanded virtual catalog remain
unverified. Physical-monitor custom modes remain unimplemented.

---

# DisplayCraft 0.2 design and engineering audit

Reviewed October 21, 2026, after the native Liquid Glass redesign. Two independent senior reviewers examined the implementation: a macOS UI/accessibility reviewer and an engineering regression reviewer. Findings were corrected and both reviewers completed a second verification pass.

## Findings and corrections

| Finding | Correction | Verification |
| --- | --- | --- |
| Small fixed accent text lacked sufficient contrast in both appearances. | Adaptive copper/peach foregrounds and higher-contrast variants; semantic status/error text. Pastels remain decorative. | Source review and calculated contrast: approximately 6.15:1 on white, 5.68:1 on the light backdrop, and 8.43:1 on the dark backdrop. |
| Settings was fixed at 780 points high. | Scrollable Form, minimum 540 × 520 and default 580 × 700. | Source review and compact composited Settings capture. |
| Offscreen bitmap capture rendered native glass regions black. | Public current-process ScreenCaptureKit window capture, filtered to the exact preview window. No desktop or other-app capture. | Composited light/dark, compact, Settings, menu, scenes, virtual-screen, confirmation, and accessibility captures. |
| Visible original-color recovery actions were disabled during a pending preview. | Restore remains available; the controller first reverts the preview and then restores captured colors. | Regression reviewer verified both main-window and menu actions. |
| A debounced hardware write could remain queued after a display preview began. | Lock changes cancel queued/in-flight jobs. The model checks a live, weak controller callback before scheduling and immediately after debounce; a missing controller denies the write. | Regression reviewer verified model gates and existing transport cancellation checks. No monitor write was performed. |

## Release checks

- Native Liquid Glass uses public macOS 26 APIs with availability guards.
- macOS 14–25 receive native material and bordered-control fallbacks.
- Reduce Transparency receives opaque surfaces; Reduced Motion suppresses custom interactive glass effects; Increased Contrast strengthens surface boundaries and foregrounds.
- Light, dark, compact/long-name, confirmation, scenes, virtual-screen, menu, Settings, and accessibility states were reviewed through captures of the app's own windows.
- All 25 unit tests and 18 isolated controller checks pass.
- The optimized 0.2.0 app builds without compiler warnings; its local signature verifies, and the packaged executable passes all 18 controller checks.
- Reviewers reported no remaining actionable findings within the reviewed scope after corrections.

## Practical limits

The review covered source and captured images. It did not include a hands-on VoiceOver session, quantitative runtime performance measurements, or running on an older macOS release. Hardware DDC writes, disruptive mode changes, and virtual-screen creation were not exercised during this visual redesign. Those compatibility boundaries remain documented in [FEATURE_PARITY.md](FEATURE_PARITY.md).
