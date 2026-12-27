#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
/usr/bin/swiftc -swift-version 5 Sources/MediaDock9/{CommandRuntime,MediaDockDiagnostics,Models,GamdlTempDirectory,DownloadDirectory}.swift tests/runtime/RuntimeChecks.swift -o "$d/run"
"$d/run"
/usr/bin/swiftc -swift-version 5 Sources/MediaDock9/{CommandRuntime,MediaDockDiagnostics,Models,GamdlTempDirectory,DownloadDirectory}.swift tests/runtime/ProbeChecks.swift -o "$d/probe"
"$d/probe"
/usr/bin/swiftc -swift-version 5 Sources/MediaDock9/{CommandRuntime,MediaDockDiagnostics,Models,GamdlTempDirectory,DownloadDirectory,AppModel}.swift tests/runtime/PrivateModelChecks.swift -o "$d/model"
"$d/model"
/usr/bin/swiftc -swift-version 5 Sources/MediaDock9/{CommandRuntime,MediaDockDiagnostics,Models,GamdlTempDirectory,DownloadDirectory}.swift tests/runtime/TimeoutChecks.swift -o "$d/timeout"
"$d/timeout"
# The console publication gate uses only a benign generated text process.
# Compile optimized code so timings are useful diagnostics; pass/fail depends
# on exact history, privacy and bounded publications, not a fragile time limit.
/usr/bin/swiftc -swift-version 5 -O -warnings-as-errors Sources/MediaDock9/{CommandRuntime,MediaDockDiagnostics,Models,GamdlTempDirectory,DownloadDirectory}.swift tests/runtime/ConsolePublication.swift -o "$d/console"
"$d/console"
