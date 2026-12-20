# MediaDock 9 — Project Handoff

## 2026-12-20 — v0.4.1 (build 10): Zero `pipx` Requirement (`gamdl` via Homebrew, `spotdl` via `uv` or Private App Venv)

- **Synced downstream from Housekeeper `0.38.27` (build `103`)**:
  - Removed `pipx` as a required Setup dependency (`DependencyID.allCases` is now 6 clean rows: `Homebrew`, `FFmpeg`, `Deno`, `yt-dlp`, `Gamdl`, `SpotDL`).
  - `Gamdl` now installs directly via Homebrew (`brew install gamdl`).
  - `SpotDL` installs via `uv tool install spotdl` (when `uv` is present) or into MediaDock's own private virtual environment (`~/Library/Application Support/MediaDock9/venv/spotdl`, managed as `App Venv`).
  - Legacy `pipx` installs of `spotdl` / `gamdl` remain cleanly detected as `MANAGED` and updated by **Update All**.
- **Verified:** `scripts/check_harness.py` `9/9`, `zsh scripts/build_app.sh` PASS, `--self-test` PASS, `scan_ui_slop.py` `0 BAN / 0 WARN`, packaged `MediaDock9-0.4.1-App.zip` (`SHA256: 792065019003166ce4469a9eb47a81909f4f020f6785a2e9572f6917fb39d6f2`), installed `/Applications/MediaDock 9.app`, visually verified live 6-row Setup screenshot.

## 2026-12-20 — v0.4.0 (build 9): End-to-End Setup, Chrome Profile Picker, macOS Permission Detection & Actionable Recovery Banner

- **Synced downstream from mother app Housekeeper `0.38.26` (build `102`)** per C3PO Rule 12.
- **What changed:**
  - `Sources/MediaDock9/MediaDockDiagnostics.swift`: Added `BrowserProfile`, `BrowserAccessState`, `BrowserCookieProbe` (read-only per-process probe + Chromium `Local State` `info_cache[dir].name` parser + fixed `pipx list --short` parser), and `MediaDockErrorClassifier` separating missing tools, macOS permission denials (`EPERM`), missing Chrome/browser profiles, Keychain/DB locks, expired/rotated cookies, YouTube anti-bot sign-in checks, network errors, Apple Music cookie errors, and service declines.
  - `Sources/MediaDock9/CommandRuntime.swift`: Added `MacHardwareProfile` (Apple Silicon vs Intel Homebrew prefix + idempotent all-in-one Terminal setup command), concurrent `DependencyScanner.scan()` with single `brew list --formula -1` query and fixed `pipx` detection, `~/.deno/bin` and `Python/3.14–3.15/bin` search paths, and per-run `CommandRunner.lastRunLines`.
  - `Sources/MediaDock9/AppModel.swift`: Added live `RuntimeEnvironment.locate` fallback (`resolvedExecutablePath`), `NSApplication.didBecomeActiveNotification` auto-refresh, 1-click `requestInstallMissing(for:)` batching (including installing `pipx` + `spotdl`/`gamdl` in one batch), `browserProfileDirectory` persistence without silent profile switching, pre-flight browser access check, and `performRecoveryAction(_:)`.
  - `Sources/MediaDock9/MainViews.swift` & `RootView.swift`: Added Download missing-tools setup bar, `Install All Missing` button in Setup, `BrowserCookieControls` with live Chrome/Chromium profile picker + macOS permission status + 1-click **Open Full Disk Access** / **Show App in Finder**, `RecoveryBanner` directly above the Activity Console, `"Made by Morad"` sidebar credit, and `"More Apps by Morad"` card in Troubleshooting.
  - `Info.plist`: Bumped to `0.4.0` (`9`), added `NSAppleEventsUsageDescription`.
  - Harness engineering: Added `AGENTS.md`, `scripts/check_harness.py`, `docs/failures/001-mediadock-setup-chrome-profile-and-recovery.md`, expanded `Sources/MediaDock9/SelfCheck.swift`, updated `README.md`.
- **Verified:**
  - `python3 scripts/check_harness.py`: `8 passed, 0 failed`
  - `zsh scripts/build_app.sh`: PASS (built `dist/MediaDock 9.app`)
  - `"./dist/MediaDock 9.app/Contents/MacOS/MediaDock9" --self-test`: `MediaDock 9 self-test: PASS`
  - `scan_ui_slop.py Sources/MediaDock9`: `0 BAN, 0 WARN`
  - Packaged `dist/MediaDock9-0.4.0-App.zip` (`SHA256: 5b0cc78ecd716c820c01a22d561ca9ea06d92b9bda54d977b44a7aaeff494a11`) + `SHA256SUMS.txt` + `CHECKSUMS.txt`; installed to `/Applications/MediaDock 9.app`.
  - Live GUI test: All 7 tools detected as `MANAGED` (`SpotDL` & `Gamdl` as `PIPX`); Cookies screen accurately detected `macOS blocked Chrome access (Full Disk Access needed)` in the ad-hoc GUI build; unsigned Cannes link (`Lbg4mm7__lA`) surfaced the `YOUTUBE SIGN-IN` Recovery Banner cleanly.
- **Open note:** Because standalone `MediaDock 9.app` is ad-hoc signed, macOS requires granting it **Full Disk Access** in System Settings → Privacy & Security after install/update if using live Chrome or Safari cookies (`--cookies-from-browser`).
