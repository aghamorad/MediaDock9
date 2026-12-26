#!/usr/bin/env python3
"""Offline synthetic build and signing tools. Never touches an actual app."""
import os, pathlib, shutil, subprocess, tempfile, unittest
P = pathlib.Path(__file__).with_name("build_app.sh")
def executable(path, text):
    path.write_text(text); path.chmod(0o755)
class Packaging(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="mediadock-packaging-")
        self.addCleanup(self.temp.cleanup)
        self.root=pathlib.Path(self.temp.name)
        (self.root/"scripts").mkdir()
        shutil.copy(P,self.root/"scripts/build_app.sh")
        (self.root/"Resources").mkdir()
        for name in ("AppIcon-1024.png","benign-monster-octopus.png"):
            (self.root/"Resources"/name).write_text("synthetic")
        (self.root/"Info.plist").write_text("synthetic info")
        self.bin=self.root/"tools"; self.bin.mkdir()
        executable(self.bin/"xcrun",'#!/bin/sh\necho /synthetic.sdk\n')
        executable(self.bin/"swift",'''#!/bin/sh
set -eu
scratch=''
show=false
while [ "$#" -gt 0 ]; do
  case "$1" in --scratch-path) shift; scratch="$1";; --show-bin-path) show=true;; esac
  shift
done
if "$show"; then echo "$scratch/release"; exit 0; fi
if [ "${QA_SWIFT_FAIL:-0}" = 1 ]; then exit 23; fi
mkdir -p "$scratch/release"
printf '#!/bin/sh\\nexit %s\\n' "${QA_SELFTEST_FAIL:-0}" > "$scratch/release/MediaDock9"
chmod +x "$scratch/release/MediaDock9"
''')
        executable(self.bin/"codesign",'''#!/bin/sh
if [ "${QA_SIGN_FAIL:-0}" = 1 ]; then exit 42; fi
if [ "${QA_VERIFY_FAIL:-0}" = 1 ] && [ "$1" = "--verify" ]; then exit 43; fi
if [ "${QA_DELAY:-0}" = 1 ]; then sleep 1; fi
exit 0
''')
        self.app=self.root/"dist/MediaDock 9.app"
    def build(self, **kw):
        env={**os.environ,"PATH":str(self.bin)+":/usr/bin:/bin",**kw}
        return subprocess.run(["/bin/zsh",str(self.root/"scripts/build_app.sh")],env=env,capture_output=True,text=True,timeout=30)
    def prior(self):
        self.app.mkdir(parents=True)
        (self.app/"reviewed.txt").write_text("reviewed prior")
    def test_existing_reviewed_bundle_preserved(self):
        self.prior()
        result=self.build(QA_SIGN_FAIL="1")
        self.assertNotEqual(result.returncode,0)
        self.assertTrue((self.app/"reviewed.txt").is_file())
        self.assertEqual((self.app/"reviewed.txt").read_text(),"reviewed prior")
    def test_failed_sign_has_no_published_candidate(self):
        result=self.build(QA_SIGN_FAIL="1")
        self.assertNotEqual(result.returncode,0)
        self.assertFalse(self.app.exists())
    def test_fresh_valid_candidate(self):
        result=self.build()
        self.assertEqual(result.returncode,0,result.stderr)
        self.assertTrue((self.app/"Contents/MacOS/MediaDock9").is_file())
    def test_stale_binary_does_not_pass_build(self):
        old=self.root/".build/release"; old.mkdir(parents=True)
        executable(old/"MediaDock9",'#!/bin/sh\nexit 0\n')
        result=self.build(QA_SWIFT_FAIL="1")
        self.assertNotEqual(result.returncode,0)
        self.assertFalse(self.app.exists())
    def test_selftest_failure_never_publishes(self):
        result=self.build(QA_SELFTEST_FAIL="44")
        self.assertNotEqual(result.returncode,0)
        self.assertFalse(self.app.exists())
    def test_signature_verify_failure_never_publishes(self):
        result=self.build(QA_VERIFY_FAIL="1")
        self.assertNotEqual(result.returncode,0)
        self.assertFalse(self.app.exists())
    def test_concurrent_build_cannot_replace(self):
        from concurrent.futures import ThreadPoolExecutor
        with ThreadPoolExecutor(max_workers=2) as pool:
            jobs=[pool.submit(self.build, QA_DELAY="1") for _ in range(2)]
            result=[j.result() for j in jobs]
        self.assertEqual(sum(r.returncode==0 for r in result),1)
        self.assertTrue((self.app/"Contents/MacOS/MediaDock9").is_file())
        self.assertEqual(sorted(x.name for x in self.app.parent.iterdir()),[self.app.name])
if __name__=="__main__": unittest.main(verbosity=2)
