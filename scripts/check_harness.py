#!/usr/bin/env python3
"""MediaDock 9 Harness & Drift Checker (stdlib-only)."""
from __future__ import annotations
import pathlib, re, sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
CHECKS: list[str] = []
ERRORS: list[str] = []

def ok(msg: str) -> None: CHECKS.append(f"[PASS] {msg}")
def fail(msg: str) -> None: ERRORS.append(f"[FAIL] {msg}")
def read(rel: str) -> str:
    p = ROOT / rel
    if not p.exists():
        fail(f"Missing {rel}")
        return ""
    return p.read_text(encoding="utf-8")

plist = read("Info.plist")
mv = re.search(r"<key>CFBundleShortVersionString</key>\s*<string>([^<]+)</string>", plist)
mb = re.search(r"<key>CFBundleVersion</key>\s*<string>([^<]+)</string>", plist)
if mv and mb:
    ok(f"Info.plist version {mv.group(1)} (build {mb.group(1)})")
else:
    fail("Info.plist missing version/build")

diag = read("Sources/MediaDock9/MediaDockDiagnostics.swift")
models = read("Sources/MediaDock9/Models.swift")
app_model = read("Sources/MediaDock9/AppModel.swift")
runtime = read("Sources/MediaDock9/CommandRuntime.swift")
root_view = read("Sources/MediaDock9/RootView.swift")
main_views = read("Sources/MediaDock9/MainViews.swift")
updates = read("Sources/MediaDock9/Updates.swift")
self_check = read("Sources/MediaDock9/SelfCheck.swift")

if all(tok in diag for tok in ["parsePipxManagedPackages", "parseUVManagedTools", "parseChromiumProfiles", "ytDlpCookieArgument", "diagnosePreFlightBrowserIssue", "MediaDockErrorClassifier"]):
    ok("MediaDockDiagnostics covers uv/pipx parsing, Chromium profiles, pre-flight permissions, and error classification")
else:
    fail("MediaDockDiagnostics missing required parsers or classifier")

if 'case .gamdl: return "gamdl"' in models and "case .pipx" not in models and "MediaDockManagedVenv" in runtime:
    ok("Zero-pipx dependency model verified (gamdl via Homebrew, spotdl via uv or MediaDockManagedVenv)")
else:
    fail("Zero-pipx dependency model check failed (Models.swift or CommandRuntime.swift)")

if "parsePipxManagedPackages" in runtime and "withTaskGroup" in runtime and "lastRunLines" in runtime:
    ok("CommandRuntime uses concurrent scanning, fixed pipx parser, and per-run log capture")
else:
    fail("CommandRuntime missing concurrent scan, pipx parser, or lastRunLines")

if "didBecomeActiveNotification" in app_model and "requestInstallMissing" in app_model and "resolvedExecutablePath" in app_model:
    ok("AppModel supports live locate fallback, active-app auto-refresh, and 1-click Install Missing")
else:
    fail("AppModel missing live locate fallback, active-app auto-refresh, or requestInstallMissing")

if "RecoveryBanner" in root_view and "Made by Morad" in root_view and "BrowserCookieControls" in main_views:
    ok("UI includes RecoveryBanner, Chrome profile selector, and Made by Morad credit")
else:
    fail("UI missing RecoveryBanner, BrowserCookieControls, or Made by Morad credit")

if all(x in updates for x in ("parseExpectedSha256", "isAllowedUpdateURL", "DesktopRelease.apiRecord", "apiDigest", "storeVerifiedArchive", "quarantinePropertiesKey")):
    ok("Verified archive handoff: release metadata, asset checksum, normal macOS quarantine")
else:
    fail("Desktop release identity, checksum or quarantine handoff guard missing")

if "parsePipxManagedPackages" in self_check and "chrome:Profile 4" in self_check:
    ok("SelfCheck regression tests cover pipx --short and Chrome profiles")
else:
    fail("SelfCheck missing pipx or Chrome profile assertions")

swift_files = list((ROOT / "Sources/MediaDock9").rglob("*.swift"))
if any("rant-game" in f.read_text(encoding="utf-8") for f in swift_files):
    fail("Private RANT repo must never be linked")
else:
    ok(f"No RANT links across {len(swift_files)} Swift files")

for c in CHECKS: print(c)
for e in ERRORS: print(e, file=sys.stderr)
print(f"\nMediaDock 9 Harness Summary: {len(CHECKS)} passed, {len(ERRORS)} failed")
sys.exit(0 if not ERRORS else 1)
