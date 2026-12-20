# MediaDock 9 (macOS) — Agent Instructions & Harness Rules

Standalone mirror of Housekeeper's Media Studio (`aghamorad/Housekeeper` is the mother app; keep shared MediaDock improvements aligned across both repositories).

## Architecture
- `Sources/MediaDock9/MediaDockDiagnostics.swift` — Read-only browser profile & macOS permission probe (`BrowserCookieProbe`), `pipx list --short` parser, and structured `MediaDockErrorClassifier`.
- `Sources/MediaDock9/CommandRuntime.swift` — Architecture-aware search paths (`MacHardwareProfile`), concurrent `DependencyScanner`, live `CommandRunner` tracking `lastRunLines`.
- `Sources/MediaDock9/AppModel.swift` — Preferences, live-locate fallback, pre-flight browser permission/profile checks, 1-click `requestInstallMissing`, and `performRecoveryAction`.
- `Sources/MediaDock9/MainViews.swift` & `RootView.swift` — Download, Setup, Cookies (with Chrome/Chromium profile picker), Troubleshooting, and live `RecoveryBanner`.
- `Sources/MediaDock9/Updates.swift` — 1-click in-app self-updater with fail-closed SHA-256 verification.

## Non-Negotiable Invariants
1. **Never read, copy, log, or export browser cookie contents** (`BrowserCookieProbe` reads ONLY `Local State` profile display names and `O_RDONLY` existence/readability checks).
2. **Never silently switch browser profiles or auto-retry failed downloads in a loop.**
3. **Keep `"Made by Morad"` and `"More Apps by Morad"` (never linking `RANT`) visible in-app.**
4. **Keep fail-closed SHA-256 self-updater verification intact.**

## Verification Commands
```bash
python3 scripts/check_harness.py
zsh scripts/build_app.sh
"./dist/MediaDock 9.app/Contents/MacOS/MediaDock9" --self-test
python3 /Users/Morad/Skills/anti-slop-design/scripts/scan_ui_slop.py Sources/MediaDock9
```
