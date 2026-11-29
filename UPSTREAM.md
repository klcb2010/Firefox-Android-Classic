# Firefox-Android-Classic

- Mozilla source: https://github.com/mozilla-firefox/firefox
- Current engine / Android Components: selected Firefox stable source ref
- Current Fenix Gradle build system: same current source ref
- Classic UI mod: `mod/148/`
- Classic UI baseline: Firefox for Android 148.0.2 (`FIREFOX_148_0_2_RELEASE`)

## Versioned mod layout

All Firefox 148 classic-interface customizations live under `mod/148/`:

- `apply.sh`: injects the 148 Fenix app layer into the checked-out current Firefox source.
- `apply-classic-ui.sh`: disables the redesigned toolbar, menu, and tab-management feature paths.
- `README.md`: documents the mod and how to apply it.

The Mozilla source tree is fetched during the build and is not copied into this repository. This keeps the mod separate from the upstream source, so a future Firefox update only requires checking out the new upstream ref and injecting `mod/148` again.

## Build naming

The manual build workflow defaults to Firefox 161.0 and outputs:

`Firefox-Android-Classic-161.apk`

The workflow's `version_name` input controls the APK and artifact suffix for later versions (for example, 162).

## Compatibility and security

The mod replaces the Fenix app-source layer with the 148.0.2 baseline while preserving current GeckoView, Android Components, and the current Gradle build configuration. It also checks that engine/component files remain untouched.

This is a deliberate UI rollback, not a full upstream app-layer merge. The build artifact includes a heuristic security-related path delta report for review; that report is not a complete security audit. A successful compile is required before treating a new upstream version as compatible.
