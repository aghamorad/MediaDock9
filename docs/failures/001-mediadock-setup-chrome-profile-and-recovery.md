# 001 — MediaDock Setup Detection, Chrome Profiles & Actionable Error Recovery

- **Date:** 2026-12-20
- **Version:** `0.4.0` (build `9`), synced downstream from Housekeeper `0.38.26`

## Root Causes Fixed
1. `pipx list --short` emits `spotdl 4.6.0` / `gamdl 5.0` without a leading `package ` keyword; the previous regex misclassified both as `External` and skipped them in `Update All`.
2. `makeDownloadCommand` checked only cached `dependencies` without a live `RuntimeEnvironment.locate` fallback, causing false `"yt-dlp is not installed or is not on the app's search path"` errors.
3. Missing one-click in-app `Install All Missing` batch and missing auto-rescan on `NSApplication.didBecomeActiveNotification`.
4. macOS `com.apple.macl` App Data Protection causes `yt-dlp`'s `os.walk` to silently return zero files on `~/Library/Application Support/Google/Chrome` when the app lacks Full Disk Access, producing the misleading error `"could not find chrome cookies database"`.
5. No Chrome profile picker (`chrome:Default`, `chrome:Profile 4`, etc.) and no structured recovery banner separating missing tools, macOS permissions, missing profiles, Keychain locks, expired cookies, YouTube sign-in requirements, and network errors.

## Regression Guards
- `Sources/MediaDock9/SelfCheck.swift` (`--self-test`) verifies `pipx --short` parsing, Chromium `Local State` profile parsing, `chrome:Profile 4` argument generation, and error classification.
- `scripts/check_harness.py` verifies version alignment, diagnostics wiring, privacy invariants, `"Made by Morad"`, and self-updater SHA-256 verification.
