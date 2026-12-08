# Reading action, portable UI captures, and Linux restoration

**Goal:** Resolve review items 1 and 3 and restore the existing Linux distribution from GitHub, as requested on 2026-12-08.

**Architecture:** Keep the existing Flutter/FastAPI architecture. The daily article action opens Wikipedia directly; library and chronology retain their card previews. Import Linux-specific files from `vlod1k/MARGO` commit `cd57b2fc4cbf1e0f896e952914a75b29e9a4ab90`, adapting packaging to current assets and configuration.

**Tech stack:** Flutter/Dart, GTK runner, Flatpak, GitHub Actions.

## Constraints and review focus

- Preserve existing uncommitted changes and account/application identifiers.
- Screenshot tests must use portable paths and create their output directory.
- Opening a full article must take one action and handle browser launch failures.
- Preserve saving and read status controls inside library previews.
- Linux packaging must stage the current fonts/images and pass API configuration.
- Do not claim a native Linux build unless it actually runs on a Linux host.
- Work in the supplied checkout: the fixes depend on its uncommitted UI/assets.
- No commits, pushes, or publication are part of this request.

## Tasks

- [x] Update daily-screen regression coverage and observe the expected failure.
- [x] Open Wikipedia directly with a clear button label; verify browser failure handling and existing preview controls.
- [x] Replace the temporary screenshot harness paths with bundled asset discovery and project-local output; run analysis and capture tests.
- [x] Restore Linux runner, metadata, Flatpak packaging, build script, and workflow from the pinned upstream commit.
- [x] Adapt Linux asset staging, build-time API settings, and demo smoke verification to the current UI.
- [x] Run Flutter analysis/full suite and inspect fresh desktop/mobile captures.
- [x] Validate restored shell/YAML/XML files and review the final diff; report any host limitations.

## Verification record

Baseline from this chat: 75 Flutter tests passed, `flutter analyze` failed on unnecessary interpolation braces in the temporary screenshot test. All 109 backend tests passed on SQLite. Linux files were confirmed in the pinned upstream tree.

Final source: `flutter analyze --no-pub` reports no issues; all 80 Flutter tests pass. The new launch expectation failed before the behavior change and passed afterward. A second regression reproduced the save label wrapping at 360px (three line boxes), then passed after replacing the constrained button row with the existing Wrap layout.

`flutter build windows --release --no-pub` completed successfully for the final source and produced `build/windows/x64/runner/Release/margo.exe`.

Playwright checks the current Flutter UI at 1440x900, 390x844, 360x800 and 1280x800, in light/dark themes, with demo providers. Checks cover direct Wikipedia popup URL (intercepted locally), saving, and library previews. Captures are in ignored `dist/design-preview/review-reading/`; native-rendered captures are in `apps/margo_flutter/build/design-preview/`.

Linux shell syntax, workflow/manifest YAML, AppStream XML, 128px icon, declared asset files and actual Flatpak input staging were validated. The staging check stops at a stub builder, before native compilation/export. Native Flatpak build/install/launch and Secret Service integration require a Linux host and remain unverified. A read-only independent review found no actionable issue, including the final narrow-screen adjustment.
