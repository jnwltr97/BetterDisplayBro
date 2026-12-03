# Contributing to BetterDisplayBro

BetterDisplayBro's source, documentation, and independently authored artwork in
this directory use the MIT license. Every implemented capability is available
without an account, trial, activation service, subscription, or payment. Keep
that property when contributing. The separate reference application bundle is
third-party software and is not covered by this license or distributed in
BetterDisplayBro's community archives.

Build with full Xcode and the macOS 26 SDK or newer. The deployment target is macOS 14.

```sh
./scripts/verify.sh
./scripts/build-app.sh release
```

Use demo mode for controller and interface checks. Core unit tests, the
controller self-test, and the automation self-test never modify real hardware.
Use `--diagnose-summary` for a read-only probe. Test coverage and source review
do not establish compatibility with a monitor's firmware or a private macOS API.
Describe the exact OS, Mac, cable/adapter, monitor, and observed readback when
reporting compatibility results. Do not include another person's display serial
numbers or captured desktop content in public reports.

Changes to display configuration must retain an explicit preview and rollback.
Resolve displays through stable identities, and reject ambiguous matches.
Hardware commands need an explicitly confirmed endpoint and a successful read.
Keep capture permission requests attached to a user action. Demo must never
write persistent settings or create/capture a real display. A failed file read
must preserve the original file; failed writes must preserve in-memory state.

Add regression coverage for behavior changes that can damage configuration or
persistence. Run the test suite, build an optimized app, and inspect appropriate
demo views. Record remaining verification limits honestly in the audit. Avoid
placeholder buttons or capability claims whose implementation has not landed.

Create local community release archives with:

```sh
./scripts/package-community.sh
```

This rebuilds, verifies, signs locally, and creates a source archive plus an app
archive and SHA-256 checksums in `build/community/`. It neither publishes files
nor uploads or notarizes the build. The app archive targets the architecture of
the build Mac. The source archive deliberately includes only this independent
project, including its license and tests.
