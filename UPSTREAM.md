# Upstream source and UI baseline

- Canonical source: https://github.com/mozilla-firefox/firefox
- Mozilla Central mirror: https://hg.mozilla.org/mozilla-central/
- Current GeckoView source: selected current Mozilla revision (default: `main`)
- Current Android Components source: selected current Mozilla revision (default: `main`)
- Classic Fenix frontend baseline: Firefox for Android 148.0.2
- Classic baseline ref: `FIREFOX_148_0_2_RELEASE`

The project repository stores only project-owned scripts, focused source overlays, and workflow files. It does not vendor the Mozilla source tree.

## Workflows

- **Classic UI source audit** checks the classic UI feature switches against the requested Mozilla source ref and uploads an audit report.
- **Build Firefox Android Classic (debug)** fetches current Mozilla source, overlays only the 148.0.2 Fenix frontend, keeps current GeckoView and Android Components unchanged, applies the classic UI defaults, and builds a debug APK artifact.

## Implementation rule

Keep current GeckoView and Android Components intact. Restore the classic browser interface from the 148.0.2 Fenix frontend and disable the three redesigned UI paths (Tab Management enhancements, Composable Toolbar, and Menu Redesign). Do not roll back GeckoView, security fixes, browser engine code, or current shared Android Components as a shortcut.

The Fenix / Android Components API compatibility must be verified by the debug build before the overlay is treated as complete.
