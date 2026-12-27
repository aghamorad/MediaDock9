#!/bin/zsh
# Compile the reviewed views unchanged; add testing-only accessors for the
# synthetic published fields and private console. Never start the App scene.
set -euo pipefail
here=${0:A:h:h}
root=${1:-$here}
out=$(mktemp -d /private/tmp/md9-lean-console.XXXXXX)
trap 'rm -rf -- "$out"' EXIT
mkdir -p "$out/home/Library" "$out/tmp" "$out/files" "$out/cache"
cp "$root"/Sources/MediaDock9/*.swift "$out/files"
rm "$out/files/MediaDock9App.swift"
cat >> "$out/files/CommandRuntime.swift" <<'SWIFT'
@MainActor extension CommandRunner {
    func qaSet(_ rows:[LogEntry]?,_ busy:Bool?) { if let rows {entries=rows};if let busy {isRunning=busy} }
    func qaDetail(_ detail:String) {currentItem=detail}
}
SWIFT
if grep -q 'ActivityConsole(runner: model.runner)' "$out/files/RootView.swift"; then console='ActivityConsole(runner: model.runner)'; else console='ActivityConsole()'; fi
printf '\n@MainActor func qaConsole(_ model: AppModel) -> AnyView { AnyView(%s.environmentObject(model)) }\n' "$console" >> "$out/files/RootView.swift"
xcrun swiftc -swift-version 5 -O -warnings-as-errors -module-cache-path "$out/cache" "$out/files"/*.swift "$here/scripts/tests/LeanConsole.swift" -o "$out/check"
echo "fixture $out"
cat > "$out/guard.sb" <<'SB'
(version 1)
(allow default)
(deny network*)
(deny process-fork)
(deny file-read* (subpath (param "PRIVATE-LIBRARY")) (subpath (param "PRIVATE-DOWNLOADS")))
SB
real="$HOME"
env -i HOME="$out/home" CFFIXED_USER_HOME="$out/home" TMPDIR="$out/tmp" PATH=/usr/bin:/bin MD9_CONSOLE_FIXTURE="$out/home" /usr/bin/sandbox-exec -D PRIVATE-LIBRARY="$real/Library" -D PRIVATE-DOWNLOADS="$real/Downloads" -f "$out/guard.sb" "$out/check"
