#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
# All target data uses fresh temporary roots. Compile the fixture, not the app entrypoint.
t=$(mktemp -d /private/tmp/md9-shell-test.XXXXXX)
trap 'rm -rf "$t"' EXIT
mkdir -p "$t/home/empty" "$t/tmp"
source_files=(Sources/MediaDock9/*.swift(N))
source_files=(${source_files:#*MediaDock9App.swift})
xcrun swiftc -O -warnings-as-errors -swift-version 5 -sdk "$(xcrun --sdk macosx --show-sdk-path)" \
  -module-cache-path "$t/cache" "${source_files[@]}" scripts/tests/LeanShellLifecycle.swift -o "$t/host"
# The executable is already linked: no child processes, network, or actual home records are needed.
cat > "$t/test.sb" <<'SB'
(version 1)(allow default)(deny network*)(deny process-fork)(deny file-read* file-write* (subpath (param "PRIVATE_HOME")))
SB
/usr/bin/env -i HOME="$t/home" CFFIXED_USER_HOME="$t/home" MD9_FIXTURE_HOME="$t/home" TMPDIR="$t/tmp" PATH=/usr/bin:/bin \
 /usr/bin/sandbox-exec -D PRIVATE_HOME="$HOME" -f "$t/test.sb" "$t/host"
