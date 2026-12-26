#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
folder=$(mktemp -d)
trap 'rm -rf "$folder"' EXIT
source_files=(Sources/MediaDock9/*.swift(N))
source_files=(${source_files:#*MediaDock9App.swift})
sdk="$(xcrun --sdk macosx --show-sdk-path)"
xcrun swiftc -swift-version 5 -sdk "$sdk" -module-cache-path "$folder/cache" "${source_files[@]}" scripts/tests/RecoveryLayout.swift -o "$folder/layout"
"$folder/layout"
