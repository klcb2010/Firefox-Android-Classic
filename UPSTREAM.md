# Upstream source and UI baseline

- Canonical source: https://github.com/mozilla-firefox/firefox
- Mozilla Central mirror: https://hg.mozilla.org/mozilla-central/
- Current GeckoView source: Firefox for Android 161.0 stable (default: `FIREFOX_161_0_RELEASE`)
- Current Android Components source: same Firefox 161.0 stable source tree
- Current Fenix Gradle build configuration: same Firefox 161.0 stable source tree
- Classic Fenix app-source baseline: Firefox for Android 148.0.2
- Classic baseline ref: `FIREFOX_148_0_2_RELEASE`

The project repository stores only project-owned scripts, focused source overlays, and workflow files. It does not vendor the Mozilla source tree.

## Workflows

- **Classic UI source audit** checks the classic UI feature switches against the requested Mozilla source ref and uploads an audit report.
- **Build Firefox Android Classic (debug)** fetches the current stable Mozilla source (161.0 by default), overlays the 148.0.2 Fenix app source and its matching Nimbus / Glean definitions, keeps current GeckoView and Android Components unchanged, preserves the current Gradle build scripts and ensures the legacy UI module dependencies are present, applies classic UI defaults, and builds a debug APK artifact.

## Implementation rule

Keep current GeckoView and Android Components intact. Restore the 148.0.2 Fenix interface by using its matching app source and disabling the three redesigned UI paths (Tab Management enhancements, Composable Toolbar, and Menu Redesign). Keep the current Gradle build setup so the older frontend can be tested against the current shared components and GeckoView.

This deliberately rolls back the Fenix app-source layer to the 148.0.2 baseline. It does **not** roll back GeckoView or Android Components. The compatibility build must pass before this source combination is considered usable; any Fenix app-layer security fixes introduced after 148.0.2 will need to be reviewed and selectively carried forward.
