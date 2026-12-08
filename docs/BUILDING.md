# Building, verifying, and packaging

Everything needed to compile this checkout, render interface previews, and cut a release archive.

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

## Continuous integration

`.github/workflows/verify.yml` runs `./scripts/verify.sh` on every push to `main`
and every pull request, then packages the community archives when a `v*` tag is
pushed. The job needs a runner that provides the macOS 26 SDK; if the `macos-26`
label is unavailable, change it to `macos-latest` and confirm the SDK version in
the toolchain step.

Nothing is cached between runs. `build-environment.sh` keeps SwiftPM and compiler
caches inside a private scratch directory that is deleted on exit, so a dependency
cache would never be hit.

## Publishing a release

```sh
./scripts/package-community.sh       # verify, build, and write build/community/
git tag -a v0.7.0 -m "BetterDisplayBro 0.7.0"
git push origin v0.7.0               # triggers the packaging workflow
```

Create the GitHub release for that tag and attach the app archive, the source
archive, and `SHA256SUMS` from `build/community/`. To publish from this machine
instead:

```sh
gh release create v0.7.0 build/community/* --title "BetterDisplayBro 0.7.0" --notes-file docs/CHANGELOG.md
```

The archives are signed ad hoc (`codesign --sign -`) rather than notarized, so
downloaded copies need the one-time Gatekeeper approval described in the
README. Notarization requires a paid Apple Developer account and is not part of
this pipeline.
