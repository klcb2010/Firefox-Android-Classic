# Upstream source and UI baseline

- Canonical source: https://hg.mozilla.org/mozilla-central/
- Android browser frontend: `mobile/android/fenix`
- Shared Android Components: `mobile/android/android-components`
- Classic UI reference: Firefox for Android 148.0.2
- Initial audit ref: `FIREFOX_148_0_2_RELEASE`

The project repository stores only project-owned scripts, workflow files, and focused patches. It does not vendor the Mozilla source tree.

## Workflow

Run **Classic UI source audit** from GitHub Actions. The workflow fetches the requested Mozilla revision, inventories the Android frontend, and uploads a searchable report. It does not build or publish an APK.

## Implementation rule

Do not bulk-revert GeckoView or browser security changes to restore the interface. Compare the 148.0.2 Fenix/Android Components UI against current code, then port only the UI behavior and presentation needed for the classic experience.
