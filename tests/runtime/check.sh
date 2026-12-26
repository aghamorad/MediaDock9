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
