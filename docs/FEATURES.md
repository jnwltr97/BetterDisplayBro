# Features

What is implemented today, in detail.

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
- Named session virtual screens with preset or custom sizes, 24–120 Hz requests, a HiDPI option, and saved definitions for explicit recreation or opt-in recreation when the app opens, when the system's private virtual-display API is available.
- Local live viewers for physical and virtual displays using ScreenCaptureKit, with an explicit Screen Recording permission flow, configurable quality/frame rate, flipping, centered crop, float, and full-screen controls.
- Local URL automation and an included CLI wrapper for display controls and read-only diagnostics; see [AUTOMATION.md](AUTOMATION.md).
- Menu bar controls, reassignable global keyboard shortcuts, launch-at-login, an in-app self-test, and local diagnostic export.

The exact boundaries and remaining feature gaps are in [FEATURE_PARITY.md](FEATURE_PARITY.md). This build does not yet cover every BetterDisplay feature. DDC and virtual displays are implemented but need hands-on validation with the attached monitors and current macOS build; capability detection alone does not prove a monitor will accept an operation.
