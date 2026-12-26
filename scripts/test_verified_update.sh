#!/bin/zsh
set -euo pipefail
root="${0:A:h:h}"; cd "$root"
qa=$(mktemp -d); trap 'rm -rf "$qa"' EXIT
mkdir -p "$qa/MediaDock 9.app/Contents"
# Synthetic app metadata only. No app, updater helper or remote service is launched.
python3 - "$qa" <<'PY'
import sys,pathlib,plistlib,zipfile
p=pathlib.Path(sys.argv[1])
for case in ('fixture','noexe','wrongbundle','extra'):
 with zipfile.ZipFile(p/(case+'.zip'),'w') as z:
  if case != 'noexe': z.writestr('MediaDock 9.app/Contents/MacOS/MediaDock9',b'Fixture, not executable')
  if case == 'extra': z.writestr('Other.app/Contents/Info.plist',b'Unrelated')
  z.writestr('MediaDock 9.app/Contents/Info.plist',plistlib.dumps({'CFBundleShortVersionString':'0.4.1','CFBundleIdentifier':('other' if case=='wrongbundle' else 'com.morad.mediadock9'),'CFBundleExecutable':'MediaDock9'}))
PY
for suite in ReleaseComparisons ReleaseHandoff; do
  swiftc -parse-as-library Sources/MediaDock9/{RetroTheme,Updates}.swift "scripts/tests/$suite.swift" -o "$qa/test"
  "$qa/test" "$qa/fixture.zip"
done
