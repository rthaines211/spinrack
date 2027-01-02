#!/usr/bin/env python3
"""Tests for release.sh, sign-app.sh, check-release.sh, publish.sh, take-back.sh, rehearse.sh
and test-copy.sh with stand-ins for Apple's, Sparkle's, Flutter's and GitHub's tools, so they
run anywhere (the rehearsal with the real gh, where there is one):

    python3 macos/scripts/test_release.py

They prove the order, the refusals and what gets written. They can't prove that Apple or
Sparkle accept the result: only a real run on a Mac does.
"""
import json
import base64
import hashlib
import os
import plistlib
import re
import shutil
import socket
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
# Git wants a name for the commits the scripts make, and a test machine has none.
os.environ.update(GIT_AUTHOR_NAME="t", GIT_AUTHOR_EMAIL="t@t", GIT_COMMITTER_NAME="t", GIT_COMMITTER_EMAIL="t@t")
NOTES = "First release. You need a Mac with Apple silicon (M1 or later) and macOS 13 or later.\n"
KEY = base64.b64encode(b"k" * 32).decode()

# One stand-in for every tool: logs its call, then acts by name. State is in $FAKE.
FAKE = r'''#!%s
import json, os, plistlib, shutil, sys
from pathlib import Path
fake = Path(os.environ["FAKE"]); name = Path(sys.argv[0]).name; a = sys.argv[1:]
with open(fake / "calls", "a") as f: f.write(" ".join([name] + a) + "\n")
flag = lambda n: (fake / n).exists()
signed = fake / "signed"
def app():
    b = Path("build/macos/Build/Products/Release/LCS.app/Contents")
    sp = b / "Frameworks/Sparkle.framework/Versions/B"
    for p in ["MacOS/LCS", "MacOS/LCS Server", "Frameworks/App.framework/App", "Frameworks/sqlite3.dylib"]:
        (b / p).parent.mkdir(parents=True, exist_ok=True); (b / p).write_text("MACHO")
    for p in ["Sparkle", "Autoupdate", "Updater.app/Contents/MacOS/Updater",
              "XPCServices/Installer.xpc/Contents/MacOS/Installer", "XPCServices/Downloader.xpc/Contents/MacOS/Downloader"]:
        (sp / p).parent.mkdir(parents=True, exist_ok=True); (sp / p).write_text("MACHO")
    for n in ["Thumbnail", "Preview"]:
        x = b / f"PlugIns/LCS Cover {n}.appex/Contents/MacOS/LCS Cover {n}"
        x.parent.mkdir(parents=True, exist_ok=True); x.write_text("MACHO")
    h = b / "MacOS/LCS Server"
    h.write_text("#!/bin/sh\n# MACHO\necho ' -bookmark x'; echo ' -offline x'; echo ' -mcp'; echo ' -unpack'\n"); h.chmod(0o755)
    info = plistlib.loads(Path("macos/Runner/Info.plist").read_bytes())
    if not flag("no-rank"): info["CFBundleDocumentTypes"][1]["LSHandlerRank"] = os.environ["FLUTTER_XCODE_LCS_COMIC_RANK"]
    v, n = Path("pubspec.yaml").read_text().split("version: ")[1].split()[0].split("+")
    says = lambda what, usual: (fake / what).read_text() if flag(what) else usual
    info.update(CFBundleIdentifier="com.ryanhaines.spinrack", CFBundleExecutable="LCS",
                CFBundleShortVersionString=says("is-version", v), CFBundleVersion=says("is-build", n),
                LCSTestCopy="LCS Dev Test" if flag("test-copy") else "", LSMinimumSystemVersion=says("is-macos", "13.0"))
    (b / "Info.plist").write_bytes(plistlib.dumps(info))
    (b / "Resources").mkdir(exist_ok=True)
    (b / "Resources/bundled-licenses.txt").write_text(
        "=== LCS server\nhttps://github.com/rthaines211/local-comic-server/tree/" + os.environ["GUTTER_SERVER_REF"] + "\n")
    if not flag("no-notes"): (b / "Resources/whats-new.md").write_text("- New.\n")
    if flag("bad-byte"):
        with open(b / "Resources/bundled-licenses.txt", "ab") as f: f.write(b"\xa9 FreeType\n")
    built = Path("build/macos/Build/Products/Release")
    for p in ("LCS.app.dSYM", "App.framework.dSYM"): (built / p).mkdir(exist_ok=True)
    (built / "LCS Server.names").write_bytes(b"\xca\xfe\xba\xbe names")
    if flag("no-names"): (built / "LCS Server.names").unlink()
if name == "uname": print("Darwin")
elif name == "dwarfdump":
    who = next(w for w in ("Server", "App.framework", "LCS") if w in a[-1])
    print("UUID: %%s (arm64) %%s" %% ({"Server": "AAAA-1", "App.framework": "BBBB-2", "LCS": "CCCC-3"}[who] if not (flag("old-names") and "dSYM" in a[-1]) else "DDDD-4", a[-1]))
elif name == "atos": print("\n".join("name_of_" + x for x in a[6:]))
elif name == "flutter":
    if a == ["--version", "--machine"]: print('{\n  "frameworkVersion": "%%s",\n  "channel": "stable"\n}' %% ((fake / "flutter-is").read_text() if flag("flutter-is") else "3.41.9"))
    elif a[:3] == ["build", "macos", "--release"]:
        app()
        if flag("dirty-build"): Path("macos/Podfile.lock").write_text("changed by the build")
    elif flag("bad-" + a[0]): sys.exit(1)
elif name == "go" and a[:2] == ["tool", "addr2line"]:
    if Path(a[2]).read_bytes()[:4] == b"\xca\xfe\xba\xbe": sys.exit("unrecognized object file")
    for x in sys.stdin.read().split(): print("?\n?:0" if x == "0x100000020" else f"main.at_{x}\n/src/main.go:7")
elif name == "nm": print("0000000100000000 T __mh_execute_header\n0000000100000018 t _sqlite3_step\n0000000100000030 t _other")
elif name == "go" and a[:2] == ["env", "GOVERSION"]: print(os.environ.get("GOTOOLCHAIN", "go1.27.2"))
elif name == "go" and a[0] == "version": print(a[1] + ": " + ("go1.27.2" if flag("other-go") else os.environ.get("GOTOOLCHAIN", "go1.27.2")))
elif name == "go": sys.exit(1 if a[0] == "test" and flag("bad-server") else 0)
elif name == "xcodebuild" and a == ["-version"]: print("Xcode 27.2\nBuild version 27B1")
elif name == "xcodebuild": sys.exit(1 if flag("bad-mac") else 0)
elif name == "ditto":
    if a[0] == "-c": Path(a[-1]).write_text("zip")
    else: shutil.copytree(a[0], a[1], symlinks=True)
elif name == "xattr": pass
elif name == "plutil":
    raw = Path(a[-1]).read_bytes()
    d = json.loads(raw) if raw[:1] == b"{" else plistlib.loads(raw)
    v = d
    for k in a[1].split("."):
        try: v = v[int(k) if isinstance(v, list) else k]
        except (KeyError, IndexError): sys.exit(1)
    print({True: "true", False: "false"}.get(v, v) if isinstance(v, bool) else v)
elif name == "security":
    if flag("two-certs"): print('  1) ABC "Developer ID Application: Test (TEAM123456)"\n  2) DEF "Developer ID Application: Other (TEAM654321)"\n     2 valid identities found')
    elif not flag("no-cert"): print('  1) ABC "Developer ID Application: Test (TEAM123456)"\n     1 valid identities found')
elif name == "lipo" and "-thin" in a: Path(a[-1]).write_text("one half")
elif name == "lipo": print("arm64 x86_64" if flag("two-halves") and a[-1].endswith("LCS Server") or flag("intel-too") else "x86_64" if flag("intel-only") else "arm64")
elif name == "vtool": print(a[-1] + ":\nLoad command 10\n      cmd LC_BUILD_VERSION\n  cmdsize 32\n platform MACOS\n    minos %%s\n      sdk 27.1\n   ntools 1\n     tool LD\n  version 1267.0" %% ((fake / "needs-macos").read_text() if flag("needs-macos") and a[-1].endswith("Server") else "13.0"))
elif name == "file": print("Mach-O 64-bit" if "MACHO" in Path(a[-1]).read_text(errors="ignore") else "ASCII text")
elif name == "codesign":
    if "--sign" in a:
        with open(signed, "a") as f: f.write(a[-1] + "\n")
    elif a[0] == "-d":
        t = a[-1]; done = signed.read_text().split("\n") if signed.exists() else []
        if flag("skip") and (fake / "skip").read_text() in t:
            print("code object is not signed at all", file=sys.stderr); sys.exit(1)
        if not any(s and t.startswith(s) for s in done): sys.exit(1)
        if "--entitlements" in a and t.endswith("LCS Server") and not flag("no-ents"):
            print("<key>com.apple.security.cs.allow-unsigned-executable-memory</key><true/>")
        if "--entitlements" in a and t.endswith(".appex") and not flag("no-sandbox"):
            print("<key>com.apple.security.app-sandbox</key><true/>")
        if "--entitlements" not in a:
            print("CodeDirectory v=20500 size=1 flags=0x10000(runtime) hashes=1\nAuthority=Developer ID Application: Test (TEAM123456)\nTimestamp=today\nTeamIdentifier=TEAM123456", file=sys.stderr)
elif name == "xcrun":
    if a[:2] == ["notarytool", "history"]: sys.exit(1 if flag("no-profile") else 0)
    if a[:2] == ["notarytool", "submit"]: print(json.dumps({"id": "sub-1", "status": "Invalid" if flag("refuse") else "Accepted"}))
    if a[:2] == ["notarytool", "log"]: print("The signature is invalid.")
elif name == "hdiutil": Path(a[-1]).write_text("dmg")
elif name == "spctl": print(a[-1] + ": accepted\nsource=" + ("Unnotarized Developer ID" if flag("unnotarized") else "Notarized Developer ID"))
elif name == "generate_keys":
    if flag("no-key"): sys.exit(1)
    print("%s")
elif name == "generate_appcast":
    pre = a[a.index("--download-url-prefix") + 1]
    build = Path("pubspec.yaml").read_text().split("+")[1].split()[0]
    marks = ""
    if "--critical-update-version" in a:
        v = a[a.index("--critical-update-version") + 1]
        marks += '<sparkle:criticalUpdate%%s></sparkle:criticalUpdate>' %% (' sparkle:version="%%s"' %% v if v else "")
    if "--phased-rollout-interval" in a and not flag("old-sparkle"):
        marks += "<sparkle:phasedRolloutInterval>%%s</sparkle:phasedRolloutInterval>" %% a[a.index("--phased-rollout-interval") + 1]
    Path(a[a.index("-o") + 1]).write_text('<item>' + marks + '<sparkle:version>%%s</sparkle:version><enclosure url="%%sLCS-update.dmg" %%s/></item>' %% (build, pre, "" if flag("no-signature") else 'sparkle:edSignature="x"'))
elif name == "curl":
    out = a[a.index("-o") + 1]; live = fake / "live.xml"
    if live.exists(): shutil.copy(live, out)
    if "-w" in a and flag("feed-down"): print("000", end=""); sys.exit(6)
    if "-w" in a: print(200 if live.exists() else 404, end="")
    elif not live.exists(): sys.exit(22)
elif name == "gh":
    if a[0] == "api" and "/tags/" in a[3]: sys.exit(0 if flag("published") else 1)
    if a[0] == "api": sys.exit(1 if flag("no-rights") and "POST" in a or flag("no-login") else 0)
    if a[:2] == ["release", "create"]: shutil.copy(a[-1], fake / "live.xml")
''' % (sys.executable, KEY)

TOOLS = ("uname flutter ditto xattr plutil security lipo file codesign xcrun hdiutil spctl curl gh go xcodebuild dwarfdump atos nm vtool").split()


def git(cwd, *args):
    subprocess.run(["git", "-c", "user.name=t", "-c", "user.email=t@t", "-C", str(cwd), *args],
                   check=True, capture_output=True)


class Release(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.tmp)
        self.fake = self.tmp / "fake"
        self.bin = self.tmp / "bin"
        self.repo = self.tmp / "app"
        self.server = self.tmp / "server"
        for d in (self.fake, self.bin, self.server):
            d.mkdir()
        for t in TOOLS + ["generate_keys", "generate_appcast"]:
            (self.bin / t).write_text(FAKE)
            (self.bin / t).chmod(0o755)
        shutil.copytree(ROOT / "macos/scripts", self.repo / "macos/scripts",
                        ignore=shutil.ignore_patterns("__pycache__"))
        shutil.copytree(ROOT / "macos/dmg", self.repo / "macos/dmg")
        (self.repo / "macos/Runner").mkdir()
        for e in ("Release", "Helper"):
            shutil.copy(ROOT / f"macos/Runner/{e}.entitlements", self.repo / "macos/Runner")
        self.set_key(KEY)
        (self.repo / "pubspec.yaml").write_text("name: x\nversion: 1.1.1+16\n")
        (self.repo / "docs/lcs/releases").mkdir(parents=True)
        (self.repo / "docs/lcs/releases/1.1.1.md").write_text(NOTES)
        (self.repo / ".gitignore").write_text("/build/\n")
        shutil.copy(ROOT / "macos/tool-versions", self.repo / "macos/tool-versions")
        (self.repo / "macos/Podfile.lock").write_text("as committed")
        (self.server / "go.mod").write_text("module gutter-server\n\ngo 1.26.12\n")
        (self.server / "scripts").mkdir()
        (self.server / "scripts/check-server.sh").write_text('#!/bin/sh\n[ ! -e "$FAKE/bad-comic" ] && echo "All passed."\n')
        (self.server / "scripts/check-server.sh").chmod(0o755)
        for r in (self.server, self.repo):
            if r is self.repo:
                self.pin("HEAD")
            git(r, "init", "-q", "-b", "main")
            self.commit(r)
            git(self.tmp, "init", "-q", "--bare", r.name + ".git")
            git(r, "remote", "add", "origin", str(self.tmp / (r.name + ".git")))
            git(r, "push", "-q", "origin", "main")
        self.out = self.repo / "build/lcs-release"

    def head(self, r):
        return subprocess.run(["git", "-C", str(r), "rev-parse", "HEAD"], capture_output=True, text=True).stdout.strip()

    def pin(self, ref):
        r = subprocess.run([str(self.repo / "macos/scripts/server-version.sh"), ref], text=True, capture_output=True,
                           env={**os.environ, "GUTTER_SERVER_DIR": str(self.server)})
        return r.returncode, r.stdout + r.stderr

    def commit(self, r):
        git(r, "add", "-A")
        git(r, "commit", "-qm", "c")

    def set_key(self, key):
        info = plistlib.loads((ROOT / "macos/Runner/Info.plist").read_bytes())
        info["SUPublicEDKey"] = key
        (self.repo / "macos/Runner/Info.plist").write_bytes(plistlib.dumps(info))

    def run_script(self, name, *args, stdin="", ref=False, **more):
        env = {**os.environ, "PATH": f"{self.bin}:{os.environ['PATH']}", "FAKE": str(self.fake),
               "GUTTER_SERVER_DIR": str(self.server), "SPARKLE_BIN": str(self.bin),
               "LCS_DEBUG_FILES": str(self.tmp / "kept"), **more}
        for k in (() if ref else ("GUTTER_SERVER_REF",)) + ("LCS_SKIP_TESTS", "LCS_SIGN_IDENTITY", "LCS_ARCHS", "NOTARY_PROFILE"):
            if k not in more:
                env.pop(k, None)
        r = subprocess.run([str(self.repo / "macos/scripts" / name), *args], env=env, input=stdin,
                           text=True, capture_output=True)
        return r.returncode, r.stdout + r.stderr

    def calls(self, start=""):
        f = self.fake / "calls"
        return [c for c in f.read_text().splitlines() if c.startswith(start)] if f.exists() else []

    def test_check_lists_everything_missing_at_once(self):
        for f in ("no-cert", "no-profile", "no-key", "no-login"):
            (self.fake / f).touch()
        (self.repo / "docs/lcs/releases/1.1.1.md").unlink()
        code, out = self.run_script("release.sh", "--check")
        self.assertEqual(code, 1, out)
        for s in ("uncommitted", "No release notes", "No Developer ID certificate", "notary login",
                  "No update key", "gh isn't signed in", "Not ready: 6 to fix."):
            self.assertIn(s, out)
        self.assertFalse(self.calls("flutter build"))

    def test_an_empty_or_other_key_is_refused(self):
        self.set_key("")
        self.commit(self.repo)
        git(self.repo, "push", "-q", "origin", "main")
        code, out = self.run_script("release.sh", "--check")
        self.assertEqual(code, 1, out)
        self.assertIn(f"It should be: {KEY}", out)
        self.assertIn("Not ready: 1 to fix.", out)

    def test_only_from_main(self):
        git(self.repo, "switch", "-qc", "other")
        (self.repo / "x").write_text("x")
        self.commit(self.repo)
        code, out = self.run_script("release.sh")
        self.assertEqual(code, 1, out)
        self.assertIn("isn't the latest main", out)
        self.assertFalse(self.calls("flutter build"))

    def test_a_trial_works_from_a_branch_and_cant_be_published(self):
        git(self.repo, "switch", "-qc", "other")
        (self.repo / "x").write_text("x")
        self.commit(self.repo)
        os.environ["LCS_DOWNLOAD_PREFIX"] = "http://127.0.0.1:8765/"
        self.addCleanup(os.environ.pop, "LCS_DOWNLOAD_PREFIX")
        code, out = self.run_script("release.sh", "--trial")
        self.assertEqual(code, 0, out)
        self.assertIn('"http://127.0.0.1:8765/LCS-update.dmg"', (self.out / "appcast.xml").read_text())
        code, out = self.run_script("publish.sh", stdin="1.1.1\n")
        self.assertEqual(code, 1, out)
        self.assertIn("trial build", out)
        self.assertFalse(self.calls("gh"))

    def test_ready_builds_nothing_with_check(self):
        code, out = self.run_script("release.sh", "--check")
        self.assertEqual(code, 0, out)
        self.assertIn("this is the first LCS", out)
        self.assertFalse(self.calls("flutter build"))

    def test_makes_a_release_and_publishes_nothing(self):
        code, out = self.run_script("release.sh")
        self.assertEqual(code, 0, out)
        self.assertIn("PASS: 11 programs, team TEAM123456", out)
        self.assertTrue((self.out / "LCS.dmg").exists())
        self.assertIn("releases/download/lcs-v1.1.1/LCS-update.dmg", (self.out / "appcast.xml").read_text())
        self.assertEqual((self.out / "LCS-update.dmg").read_bytes(), (self.out / "LCS.dmg").read_bytes())
        notes = (self.out / "notes.md").read_text()
        self.assertIn("local-comic-server/tree/", notes)
        # The fingerprint of this very file, and how to compare it. Not in the update window.
        sha = hashlib.sha256((self.out / "LCS.dmg").read_bytes()).hexdigest()
        self.assertIn(f"```\n{sha}\n```", notes)
        self.assertIn("shasum -a 256 ~/Downloads/LCS.dmg", notes)
        self.assertNotIn(sha, (self.out / "feed/LCS-update.md").read_text())
        self.assertEqual({c.split()[1] for c in self.calls("gh")}, {"api"})
        order = [c.split()[0] + " " + c.split()[1] for c in self.calls("xcrun") if "history" not in c]
        self.assertEqual(order, ["xcrun notarytool", "xcrun stapler"] * 2)
        submitted = [c.split()[3] for c in self.calls("xcrun notarytool submit")]
        self.assertEqual([Path(s).name for s in submitted], ["LCS.zip", "LCS.dmg"])

    def feed(self):
        return (self.out / "appcast.xml").read_text()

    def live(self, build, mark=""):
        (self.fake / "live.xml").write_text(f"<item>{mark}<sparkle:version>{build}</sparkle:version></item>")

    def test_an_ordinary_release_has_no_marks(self):
        self.live(15)
        code, out = self.run_script("release.sh")
        self.assertEqual(code, 0, out)
        self.assertNotIn("critical", self.feed())
        self.assertNotIn("phased", self.feed())

    def test_an_urgent_release_is_urgent_for_everyone(self):
        self.live(15, '<sparkle:criticalUpdate sparkle:version="9"></sparkle:criticalUpdate>')
        code, out = self.run_script("release.sh", "--urgent")
        self.assertEqual(code, 0, out)
        self.assertIn("<sparkle:criticalUpdate></sparkle:criticalUpdate>", self.feed())
        self.assertNotIn("phased", self.feed())
        code, out = self.run_script("publish.sh", stdin="no\n")
        self.assertIn("as urgent", out)

    def test_a_gradual_release_takes_seven_days(self):
        code, out = self.run_script("release.sh", "--gradual")
        self.assertEqual(code, 0, out)
        self.assertIn("<sparkle:phasedRolloutInterval>86400</sparkle:phasedRolloutInterval>", self.feed())
        self.assertNotIn("critical", self.feed())
        code, out = self.run_script("publish.sh", stdin="no\n")
        self.assertIn("over 7 days", out)

    def test_whoever_missed_an_urgent_one_still_needs_it(self):
        """The feed has one release: the next one has to say it for the urgent one before it."""
        for mark, build in (("<sparkle:criticalUpdate></sparkle:criticalUpdate>", 15),
                            ('<sparkle:criticalUpdate sparkle:version="12"></sparkle:criticalUpdate>', 12)):
            self.live(15, mark)
            code, out = self.run_script("release.sh", "--gradual")
            self.assertEqual(code, 0, out)
            self.assertIn(f'<sparkle:criticalUpdate sparkle:version="{build}">', self.feed())
            self.assertIn("phasedRolloutInterval", self.feed())
            self.assertIn(f"before build {build} this is urgent", out)

    def test_a_feed_without_its_mark_is_refused(self):
        (self.fake / "old-sparkle").touch()
        code, out = self.run_script("release.sh", "--gradual")
        self.assertEqual(code, 1, out)
        self.assertIn("doesn't say how the update reaches people (gradual)", out)

    def test_urgent_and_gradual_is_refused(self):
        code, out = self.run_script("release.sh", "--urgent", "--gradual")
        self.assertEqual(code, 2, out)
        self.assertFalse(self.calls())

    def test_signs_inside_out_with_runtime_and_timestamp(self):
        self.run_script("release.sh")
        signs = [c for c in self.calls("codesign") if "--sign" in c]
        names = [c.rsplit("/", 1)[-1] for c in signs]
        self.assertEqual(names, ["Installer.xpc", "Downloader.xpc", "Autoupdate", "Updater.app",
                                 "sqlite3.dylib", "App.framework", "Sparkle.framework",
                                 "LCS Cover Preview.appex", "LCS Cover Thumbnail.appex",
                                 "LCS Server", "LCS.app", "LCS.dmg"])
        for c in signs[:-1]:
            self.assertIn("--options runtime --timestamp", c)
            self.assertNotIn("--deep", c)
        self.assertEqual([(c.rsplit("/", 1)[-1], Path(c.split()[c.split().index("--entitlements") + 1]).name)
                          for c in signs if "--entitlements" in c],
                         [("LCS Cover Preview.appex", "Covers.entitlements"), ("LCS Cover Thumbnail.appex", "Covers.entitlements"),
                          ("LCS Server", "Helper.entitlements"), ("LCS.app", "Release.entitlements")])

    def test_covers_without_their_sandbox_stop_it(self):
        (self.fake / "no-sandbox").touch()
        code, out = self.run_script("release.sh")
        self.assertEqual(code, 1, out)
        self.assertIn("LCS Cover Thumbnail has no sandbox", out)
        self.assertFalse(self.calls("xcrun notarytool submit"))

    def test_an_account_that_may_not_publish_stops_it_before_the_build(self):
        (self.fake / "no-rights").touch()
        code, out = self.run_script("release.sh")
        self.assertEqual(code, 1, out)
        self.assertIn("may not publish in rthaines211/spinrack", out)
        self.assertIn("Not ready: 1 to fix.", out)
        self.assertFalse(self.calls("flutter build") + self.calls("go test"))
        self.assertEqual(self.run_script("release.sh", "--trial")[0], 0)  # never published

    def test_debugging_files_are_of_this_build_and_kept_when_published(self):
        for flag, said in (("no-names", "MacOS/LCS Server"), ("old-names", "MacOS/LCS of this build")):
            (self.fake / flag).touch()
            code, out = self.run_script("release.sh")
            self.assertEqual(code, 1, out)
            self.assertIn("No debugging file for " + said, out)
            self.assertFalse(self.calls("xcrun notarytool submit"))
            (self.fake / flag).unlink()
        self.assertEqual(self.run_script("release.sh")[0], 0)
        kept = self.tmp / "kept"
        self.assertFalse(kept.exists())
        code, out = self.run_script("publish.sh", stdin="1.1.1\n")
        self.assertEqual(code, 0, out)
        self.assertEqual(sorted(p.name for p in (kept / "1.1.1 (16)").iterdir()),
                         ["App.framework.dSYM", "LCS Server.names", "LCS.app.dSYM"])
        self.assertNotIn("dSYM", " ".join(self.calls("gh release create")))

        report = self.tmp / "LCS.ips"
        report.write_text(json.dumps({"app_name": "LCS", "app_version": "1.1.1", "build_version": "16"}) + "\n" + json.dumps({
            "usedImages": [{"uuid": "cccc-3", "base": 4096, "name": "LCS"}, {"uuid": "eeee-5", "base": 8192, "name": "AppKit"},
                           {"uuid": "aaaa-1", "base": 65536, "name": "LCS Server"}],
            "threads": [{"frames": []}, {"triggered": True, "frames": [
                {"imageIndex": 1, "imageOffset": 1, "symbol": "-[NSApplication run]"}, {"imageIndex": 0, "imageOffset": 16},
                {"imageIndex": 2, "imageOffset": 16}, {"imageIndex": 2, "imageOffset": 32}]}]}))
        code, out = self.run_script("read_crash.py", str(report))
        self.assertEqual(code, 0, out)
        self.assertIn("-[NSApplication run]", out)
        self.assertIn("name_of_0x1010", out)
        self.assertIn("main.at_0x100000010 (main.go:7)", out)  # the server, in Go
        self.assertIn("sqlite3_step", out)  # and the C in it
        shutil.rmtree(kept)
        code, out = self.run_script("read_crash.py", str(report))
        self.assertEqual(code, 1, out)
        self.assertIn("aren't in", out)

    def rank(self):
        info = plistlib.loads((self.out / "work/LCS.app/Contents/Info.plist").read_bytes())
        return {t["CFBundleTypeName"]: t["LSHandlerRank"] for t in info["CFBundleDocumentTypes"]}["Comic"]

    def test_only_a_download_offers_itself_for_comic_files(self):
        self.assertIn("LCS_COMIC_RANK = None\n", (ROOT / "macos/Runner/Configs/AppInfo.xcconfig").read_text())
        self.assertEqual(self.run_script("release.sh", "--trial")[0], 0)
        self.assertEqual(self.rank(), "None")
        self.assertEqual(self.run_script("release.sh")[0], 0)
        self.assertEqual(self.rank(), "Alternate")
        (self.fake / "no-rank").touch()
        code, out = self.run_script("release.sh")
        self.assertEqual(code, 1, out)
        self.assertIn("offer itself for comic files as Alternate", out)

    def test_a_server_that_would_draw_pdfs_slowly_stops_it(self):
        (self.fake / "no-ents").touch()
        code, out = self.run_script("release.sh")
        self.assertEqual(code, 1, out)
        self.assertIn("no Helper.entitlements", out)
        self.assertFalse(self.calls("xcrun notarytool submit"))

    def test_a_failing_test_stops_it_before_anything_is_made(self):
        for flag, said in (("bad-server", "The server's tests failed."), ("bad-test", "The app's tests failed."),
                           ("bad-mac", "The Mac tests failed.")):
            (self.fake / flag).touch()
            code, out = self.run_script("release.sh")
            self.assertEqual(code, 1, out)
            self.assertIn(said, out)
            self.assertFalse(self.calls("flutter build macos --release"))
            self.assertFalse(self.out.exists())
            (self.fake / flag).unlink()

    def test_the_finished_server_opens_every_kind_of_comic(self):
        (self.fake / "bad-comic").touch()
        code, out = self.run_script("release.sh")
        self.assertEqual(code, 1, out)
        self.assertFalse(self.calls("xcrun notarytool submit"))

    def test_the_server_is_the_one_in_the_file(self):
        old = self.head(self.server)
        (self.server / "new").write_text("x")
        self.commit(self.server)
        code, out = self.pin("HEAD")
        self.assertEqual(code, 1, out)
        self.assertIn("isn't on GitHub", out)
        git(self.server, "push", "-q", "origin", "main:side")
        git(self.server, "fetch", "-q", "origin")
        code, out = self.run_script("release.sh", "--check")
        self.assertEqual(code, 0, out)
        self.assertIn(f"Server {old}", out)  # a newer one changes nothing by itself
        self.assertEqual(self.pin("HEAD")[0], 0)
        self.commit(self.repo)
        git(self.repo, "push", "-q", "origin", "main")
        self.assertIn("isn't on the server's main", self.run_script("release.sh", "--check")[1])
        self.assertEqual(self.run_script("release.sh", "--trial")[0], 0)
        git(self.server, "push", "-q", "origin", "main")
        os.environ["GUTTER_SERVER_REF"] = old
        self.addCleanup(os.environ.pop, "GUTTER_SERVER_REF", None)
        self.assertIn("and macos/server-version says", self.run_script("release.sh", "--check", ref=True)[1])

    def test_unused_halves_and_test_copies_are_refused(self):
        for flag, said in (("two-halves", "the server is for arm64 x86_64, the app for arm64"), ("test-copy", "this is a test copy")):
            (self.fake / flag).touch()
            code, out = self.run_script("release.sh")
            self.assertEqual(code, 1, out)
            self.assertIn(said, out)
            (self.fake / flag).unlink()

    def test_unfinished_notes_are_refused(self):
        (self.repo / "docs/lcs/releases/1.1.1.md").write_text("TODO: say what\n")
        self.commit(self.repo)
        git(self.repo, "push", "-q", "origin", "main")
        self.assertIn("aren't finished", self.run_script("release.sh", "--check")[1])

    def push_notes(self, text):
        (self.repo / "docs/lcs/releases/1.1.1.md").write_text(text)
        self.commit(self.repo)
        git(self.repo, "push", "-q", "origin", "main")

    def test_an_app_that_isnt_what_its_notes_promise_is_refused(self):
        for flag, text, said in (
                ("is-version", "1.1.0", "the app is version 1.1.0, not 1.1.1"),
                ("is-build", "15", "the app is build 15, not 16"),
                ("is-macos", "14.0", "the app asks for macOS 14.0, its notes promise macOS 13"),
                ("needs-macos", "13.3", "MacOS/LCS Server needs macOS 13.3, its notes promise macOS 13"),
                ("intel-only", "", "MacOS/LCS is for x86_64, its notes promise arm64"),
                ("intel-too", "", "MacOS/LCS is for arm64 x86_64, its notes promise arm64")):
            with self.subTest(flag):
                (self.fake / flag).write_text(text)
                code, out = self.run_script("release.sh", "--trial", LCS_SKIP_TESTS="1")
                self.assertEqual(code, 1, out)
                self.assertIn("FAIL: " + said, out)
                self.assertFalse(self.calls("xcrun notarytool submit"))
                self.assertFalse((self.out / "LCS.dmg").exists())
                (self.fake / flag).unlink()
        (self.fake / "needs-macos").write_text("12.0")  # an older one is fine
        code, out = self.run_script("release.sh", "--trial", LCS_SKIP_TESTS="1")
        self.assertEqual(code, 0, out)
        self.assertIn("PASS: LCS 1.1.1 (16) for arm64, macOS 13 or later, as its notes say", out)

    def test_notes_that_promise_intel_need_both_halves(self):
        self.push_notes("For a Mac with Apple silicon or Intel, and macOS 13 or later.\n")
        code, out = self.run_script("release.sh", "--trial", LCS_SKIP_TESTS="1")
        self.assertEqual(code, 1, out)
        self.assertIn("MacOS/LCS is for arm64, its notes promise arm64 x86_64", out)
        (self.fake / "intel-too").touch()
        self.assertEqual(self.run_script("release.sh", "--trial", LCS_SKIP_TESTS="1")[0], 0)

    def test_notes_that_promise_nothing_are_refused_before_the_build(self):
        self.push_notes("First release.\n")
        code, out = self.run_script("release.sh", "--check")
        self.assertEqual(code, 1, out)
        self.assertIn("1.1.1.md doesn't say for which Macs it is", out)
        self.assertIn("Not ready: 1 to fix.", out)

    def test_two_certificates_stop_it_until_one_is_chosen(self):
        (self.fake / "two-certs").touch()
        code, out = self.run_script("release.sh")
        self.assertEqual(code, 1, out)
        self.assertIn("More than one Developer ID certificate.", out)
        self.assertIn("Not ready: 1 to fix.", out)
        self.assertFalse(self.calls("flutter build") + self.calls("codesign"))
        code, out = self.run_script("release.sh", "--check", LCS_SIGN_IDENTITY="Developer ID Application: Test (TEAM123456)")
        self.assertEqual(code, 0, out)

    def test_an_update_file_that_cant_be_read_stops_it(self):
        (self.fake / "feed-down").touch()
        code, out = self.run_script("release.sh")
        self.assertEqual(code, 1, out)
        self.assertIn("Can't read the published feed.", out)
        (self.fake / "feed-down").unlink()
        (self.fake / "live.xml").write_text("<html>Please try again later</html>")
        code, out = self.run_script("release.sh")
        self.assertEqual(code, 1, out)
        self.assertIn("isn't newer than the published one (unreadable)", out)
        self.assertFalse(self.calls("flutter build"))

    def test_a_build_that_changes_the_code_stops_it(self):
        (self.fake / "dirty-build").touch()
        code, out = self.run_script("release.sh")
        self.assertEqual(code, 1, out)
        self.assertIn("M macos/Podfile.lock", out)
        self.assertIn("The build changed files in the repo.", out)
        self.assertFalse(self.calls("codesign") + self.calls("xcrun notarytool submit"))

    def test_an_unsigned_update_stops_it(self):
        (self.fake / "no-signature").touch()
        code, out = self.run_script("release.sh")
        self.assertEqual(code, 1, out)
        self.assertIn('appcast.xml has no sparkle:edSignature="', out)
        self.assertFalse((self.out / "LCS.dmg").exists())
        code, out = self.run_script("publish.sh", stdin="1.1.1\n")
        self.assertEqual(code, 1, out)
        self.assertIn("Nothing to publish", out)

    def test_other_tools_are_named_and_every_release_says_its_own(self):
        self.assertNotIn("Note:", self.run_script("release.sh", "--check")[1])
        (self.fake / "flutter-is").write_text("3.50.4")
        code, out = self.run_script("release.sh")
        self.assertEqual(code, 0, out)  # a note, never a refusal
        self.assertIn("Note: this Mac has Flutter 3.50.4, and macos/tool-versions says 3.41.9.", out)
        self.assertIn("Made with Flutter 3.50.4, Go 1.26.12, Xcode 27.2.", (self.out / "notes.md").read_text())
        made = (self.out / "release.env").read_text()
        for line in ("FLUTTER=3.50.4", "GO=1.26.12", "XCODE=27.2"):
            self.assertIn(line + "\n", made)

    def test_the_server_is_built_with_the_go_in_the_file(self):
        (self.fake / "other-go").touch()
        code, out = self.run_script("release.sh")
        self.assertEqual(code, 1, out)
        self.assertIn("The server was built with Go 1.27.2, not 1.26.12", out)
        self.assertFalse(self.calls("codesign"))
        (self.server / "go.mod").write_text("module gutter-server\n\ngo 1.27.5\n")
        self.commit(self.server)
        git(self.server, "push", "-q", "origin", "main")
        self.assertEqual(self.pin("HEAD")[0], 0)
        self.commit(self.repo)
        git(self.repo, "push", "-q", "origin", "main")
        code, out = self.run_script("release.sh", "--check")
        self.assertEqual(code, 1, out)
        self.assertIn("The server needs Go 1.27.5, and macos/tool-versions says 1.26.12.", out)

    def test_an_unsigned_program_stops_it_before_apple(self):
        (self.fake / "skip").write_text("Autoupdate")
        code, out = self.run_script("release.sh")
        self.assertEqual(code, 1, out)
        self.assertIn("Autoupdate isn't signed", out)
        self.assertFalse(self.calls("xcrun notarytool submit"))

    def test_apple_refusing_shows_why_and_leaves_no_download(self):
        (self.fake / "refuse").touch()
        code, out = self.run_script("release.sh")
        self.assertEqual(code, 1, out)
        self.assertIn("The signature is invalid.", out)
        self.assertFalse((self.out / "LCS.dmg").exists())

    def test_a_license_list_that_isnt_utf8_is_refused(self):
        (self.fake / "bad-byte").touch()
        code, out = self.run_script("release.sh")
        self.assertEqual(code, 1, out)
        self.assertIn("bundled-licenses.txt isn't UTF-8", out)
        self.assertFalse(self.calls("xcrun notarytool submit"))

    def test_an_app_without_its_notes_is_refused(self):
        (self.fake / "no-notes").touch()
        code, out = self.run_script("release.sh")
        self.assertEqual(code, 1, out)
        self.assertIn("no whats-new.md", out)

    def test_macos_refusing_stops_it(self):
        (self.fake / "unnotarized").touch()
        code, out = self.run_script("release.sh")
        self.assertEqual(code, 1, out)
        self.assertIn("macOS would refuse LCS.app", out)

    def test_a_build_number_already_out_is_refused(self):
        (self.fake / "live.xml").write_text("<sparkle:version>16</sparkle:version>")
        code, out = self.run_script("release.sh")
        self.assertEqual(code, 1, out)
        self.assertIn("isn't newer than the published one (16)", out)

    def test_publish_needs_the_version_typed(self):
        self.assertEqual(self.run_script("release.sh")[0], 0)
        code, out = self.run_script("publish.sh", stdin="yes\n")
        self.assertEqual(code, 1, out)
        self.assertFalse(self.calls("gh release create"))
        code, out = self.run_script("publish.sh", stdin="1.1.1\n")
        self.assertEqual(code, 0, out)
        c, = self.calls("gh release create")
        self.assertIn("lcs-v1.1.1 --repo github.com/rthaines211/spinrack", c)
        self.assertEqual([Path(f).name for f in c.split("--latest ")[1].split()], ["LCS.dmg", "LCS-update.dmg", "appcast.xml"])

    def test_publish_refuses_a_changed_or_published_one(self):
        self.assertEqual(self.run_script("publish.sh", stdin="1.1.1\n")[0], 1)  # nothing made
        self.assertEqual(self.run_script("release.sh")[0], 0)
        (self.fake / "published").touch()
        self.assertIn("already published", self.run_script("publish.sh", stdin="1.1.1\n")[1])
        (self.fake / "published").unlink()
        for f in ("LCS.dmg", "LCS-update.dmg", "appcast.xml"):
            made = (self.out / f).read_bytes()
            (self.out / f).write_text("other")
            code, out = self.run_script("publish.sh", stdin="1.1.1\n")
            self.assertEqual(code, 1, out)
            self.assertIn("changed since", out)
            (self.out / f).write_bytes(made)
        self.assertFalse(self.calls("gh release create"))


class TestCopy(unittest.TestCase):
    """test-copy.sh in a made-up home, with a stand-in for everything of the Mac."""

    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.tmp)
        self.bin, self.home, self.repo = self.tmp / "bin", self.tmp / "home", self.tmp / "app"
        for d in (self.bin, self.home / "Library", self.repo):
            d.mkdir(parents=True)
        fake = self.bin / "fake"
        fake.write_text("#!" + sys.executable + r'''
import os, plistlib, re, sys
from pathlib import Path
name, a = Path(sys.argv[0]).name, sys.argv[1:]
with open(os.environ["HOME"] + "/calls", "a") as f: f.write(" ".join([name] + a) + "\\n")
if name == "uname": print("Darwin")
elif name == "pgrep" or name == "security" or name == "osascript": sys.exit(1)
elif name == "lipo": print("arm64")
elif name == "codesign" and "--entitlements" in a: print("allow-unsigned-executable-memory")
elif name == "plutil": print(plistlib.loads(Path(a[-1]).read_bytes()).get(a[1], ""))
elif name == "flutter":
    v = dict(re.findall(r"^\\s*(\\w+) = (.*)$", Path("macos/Runner/Configs/TestCopy.xcconfig").read_text(), re.M))
    if os.environ.get("IGNORE"): v["PRODUCT_BUNDLE_IDENTIFIER"] = "com.ryanhaines.spinrack"
    c = Path("build/macos/Build/Products/Release") / (v["PRODUCT_NAME"] + ".app") / "Contents"
    (c / "MacOS").mkdir(parents=True)
    h = c / "MacOS/LCS Server"; h.write_text("#!/bin/sh\\necho ' -bookmark'; echo ' -offline'; echo ' -mcp'; echo ' -unpack'\\n"); h.chmod(0o755)
    (c / "MacOS" / v["PRODUCT_NAME"]).write_text("x")
    (c / "Info.plist").write_bytes(plistlib.dumps({"CFBundleIdentifier": v["PRODUCT_BUNDLE_IDENTIFIER"], "CFBundleExecutable": v["PRODUCT_NAME"],
        "LCSTestCopy": v["LCS_TEST_COPY"], "LCSTestPort": v["LCS_TEST_PORT"]}))
'''.replace("\\\\", "\\"))
        fake.chmod(0o755)
        for t in "uname pgrep security osascript lipo codesign plutil flutter open defaults tccutil".split():
            (self.bin / t).symlink_to(fake)
        # The app's real source, so its own names are looked at too.
        for d in ("macos/scripts", "macos/Runner", "lib"):
            shutil.copytree(ROOT / d, self.repo / d, ignore=shutil.ignore_patterns("__pycache__", "*.xcassets"))
        git(self.repo, "init", "-q", "-b", "main")
        git(self.repo, "add", "-A")
        git(self.repo, "commit", "-qm", "c")
        self.comics = self.tmp / "My Comics"
        self.comics.mkdir()
        # The real LCS's, and what the copy leaves behind.
        self.lib = self.home / "Library"
        self.mine = [self.lib / "Application Support/SpinRack/gutter.db", self.lib / "Preferences/com.ryanhaines.spinrack.plist",
                     self.lib / "Caches/com.ryanhaines.spinrack/x", self.lib / "Application Support/LCS Test/gutter.db",
                     self.lib / "Preferences/com.ryanhaines.lcsmactest.plist", self.lib / "Developer/LCSTestCopies/other/test-copy"]
        self.its = [self.lib / "Application Support/LCS Dev Test/gutter.db", self.lib / "Preferences/com.ryanhaines.lcscopy.devtest.plist",
                    self.lib / "Caches/com.ryanhaines.lcscopy.devtest/x"]
        for f in self.mine + self.its:
            f.parent.mkdir(parents=True, exist_ok=True)
            f.write_text("x")

    def run_it(self, *args, **env):
        r = subprocess.run([str(self.repo / "macos/scripts/test-copy.sh"), *args], text=True, capture_output=True,
                           env={**os.environ, "HOME": str(self.home), "PATH": f"{self.bin}:{os.environ['PATH']}", **env})
        return r.returncode, r.stdout + r.stderr

    def calls(self, start=""):
        f = self.home / "calls"
        return [c for c in f.read_text().splitlines() if c.startswith(start)] if f.exists() else []

    def test_opens_under_its_own_name_and_leaves_nothing(self):
        code, out = self.run_it("open", str(self.comics))
        self.assertEqual(code, 0, out)
        opened, = self.calls("open ")
        self.assertIn("LCSTestCopies/devtest/app/build/macos/Build/Products/Release/LCS Dev Test.app", opened)
        self.assertTrue(opened.endswith("/My Comics"))
        self.assertEqual(self.run_it("open")[0], 0)  # again, over the last one
        for c in self.calls("security"):
            self.assertRegex(c, r"-s com\.ryanhaines\.lcscopy\.devtest(\.server)?$")
        code, out = self.run_it("remove")
        self.assertEqual(code, 0, out)
        self.assertEqual([f for f in self.its if f.exists()], [])
        self.assertEqual([f for f in self.mine if not f.exists()], [])
        self.assertFalse((self.lib / "Developer/LCSTestCopies/devtest").exists())
        self.assertTrue(self.comics.exists())
        self.assertEqual(self.run_it("remove")[0], 0)  # nothing there is fine
        self.assertFalse([c for c in self.calls("defaults") if not c.endswith("lcscopy.devtest")])

    def test_never_opens_what_isnt_the_copy(self):
        code, out = self.run_it("open", IGNORE="1")
        self.assertEqual(code, 1, out)
        self.assertIn("isn't opened", out)
        self.assertFalse(self.calls("open"))

    def test_refuses_the_real_ones(self):
        for env in ({"LCS_TEST_NAME": "LCS"}, {"LCS_TEST_NAME": "LCS Test"}, {"LCS_TEST_NAME": "LCS ../x"}, {"LCS_TEST_PORT": "8081"}):
            for what in ("open", "remove"):
                self.assertEqual(self.run_it(what, **env)[0], 1, env)
        self.assertFalse(self.calls("open") + self.calls("flutter"))
        with open(self.repo / "macos/Runner/Keychain.swift", "a") as f:
            f.write('let other = "com.ryanhaines.spinrack.server"\n')
        code, out = self.run_it("open")
        self.assertEqual(code, 1, out)
        self.assertIn("Keychain.swift", out)


GH = shutil.which("gh")


@unittest.skipUnless(GH, "needs the real gh")
class Rehearsal(Release):
    """The real gh against rehearsal_github.py, with a release made by the stand-ins."""

    def setUp(self):
        super().setUp()
        self.assertEqual(self.run_script("release.sh")[0], 0)
        for t in ("gh", "curl"):
            (self.bin / t).unlink()
        s = socket.socket()
        s.bind(("127.0.0.1", 0))
        self.port = str(s.getsockname()[1])
        s.close()

    def test_all_of_it(self):
        before = self.head(self.repo)
        # The stand-in feed has no length and points at the real GitHub: neither may be asked there.
        code, out = self.run_script("rehearse.sh", LCS_REHEARSAL_PORT=self.port)
        self.assertEqual(code, 0, out)
        for want in ("GOOD  Newest release: lcs-v1.1.1", "GOOD: new downloads and update checks get LCS 0.0.1.",
                     "GOOD  Newest release: lcs-v0.0.1", "LCS 1.1.2 (17) is started", "The rehearsal went well."):
            self.assertIn(want, out)
        asked = (self.repo / "build/lcs-rehearsal/files/asked.txt").read_text()
        self.assertNotIn("github.com", asked)
        self.assertIn("/download/lcs-v1.1.1/LCS-update.dmg", asked)  # the feed leads there
        # Nothing is left of the made-up fix.
        self.assertEqual(self.head(self.repo), before)
        self.assertNotIn("1.1.2", subprocess.run(["git", "-C", str(self.repo), "branch", "-a"], capture_output=True, text=True).stdout)

    def hub(self):
        p = subprocess.Popen([sys.executable, str(ROOT / "macos/scripts/rehearsal_github.py"), self.port, str(self.tmp / "hub")],
                             stderr=subprocess.DEVNULL)
        self.addCleanup(p.wait)
        self.addCleanup(p.kill)
        for _ in range(100):
            try:
                socket.create_connection(("127.0.0.1", int(self.port))).close()
                break
            except OSError:
                time.sleep(0.05)
        return {"LCS_REHEARSAL": f"http://127.0.0.1:{self.port}", "LCS_FIX_DIR": str(self.tmp / "fixes")}

    def test_taking_back_the_only_release(self):
        env = self.hub()
        self.assertIn("no published LCS", self.run_script("take-back.sh", **env)[1])
        self.assertEqual(self.run_script("publish.sh", stdin="1.1.1\n", **env)[0], 0)
        code, out = self.run_script("take-back.sh", "--check", **env)
        self.assertEqual(code, 0, out)
        self.assertIn("Stop all downloads", out)
        code, out = self.run_script("take-back.sh", stdin="yes\n", **env)
        self.assertEqual(code, 1, out)
        self.assertIn("Nothing changed.", out)
        self.assertIn("is already published", self.run_script("publish.sh", stdin="1.1.1\n", **env)[1])
        code, out = self.run_script("take-back.sh", stdin="1.1.1\n", **env)
        self.assertEqual(code, 0, out)
        self.assertIn("GOOD: nobody can download LCS now.", out)
        fix = self.tmp / "fixes/lcs-1.1.2"
        self.assertIn("version: 1.1.2+17\n", (fix / "pubspec.yaml").read_text())
        self.assertIn("TODO", (fix / "docs/lcs/releases/1.1.2.md").read_text())
        self.assertEqual(self.run_script("take-back.sh", **env)[0], 1)  # nothing is published any more

    def test_a_rehearsal_reaches_only_this_mac(self):
        for bad in ("https://github.com", "http://127.0.0.1:1@github.com:80", "http://example.com:8765"):
            code, out = self.run_script("publish.sh", stdin="1.1.1\n", LCS_REHEARSAL=bad)
            self.assertEqual(code, 1, out)
            self.assertIn("LCS_REHEARSAL must be", out)
        # With nobody listening, nothing is published anywhere.
        code, out = self.run_script("publish.sh", stdin="1.1.1\n", LCS_REHEARSAL=f"http://127.0.0.1:{self.port}")
        self.assertNotEqual(code, 0, out)
        self.assertNotIn("Published", out)


# Only its own tests, not Release's once more.
for name in [n for n in dir(Release) if n.startswith("test_")]:
    setattr(Rehearsal, name, None)


class ToolVersions(unittest.TestCase):
    def test_github_tests_with_the_same_flutter(self):
        want = re.search(r"^Flutter (.+)$", (ROOT / "macos/tool-versions").read_text(), re.M)[1]
        named = {f.name: v for f in (ROOT / ".github/workflows").glob("*.yml")
                 for v in re.findall(r"FLUTTER_VERSION: *(\S+)", f.read_text())}
        self.assertTrue(named)
        self.assertEqual({f: v for f, v in named.items() if v != want}, {})


class BundledLicenses(unittest.TestCase):
    def test_a_module_without_a_license_stops_the_build(self):
        tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, tmp)
        for d in ("src", "bin", "mod/c"):
            (tmp / d).mkdir(parents=True)
        (tmp / "src/LICENSE").write_text("AGPL\n")
        go = tmp / "bin/go"
        go.write_text(f'#!/bin/sh\n[ "$1" = env ] && echo /nonexistent || echo "example.com/m {tmp}/mod"\n')
        go.chmod(0o755)
        # A sort that puts a module's own license last unless the locale is C, as en_US does on a Mac.
        sort = tmp / "bin/sort"
        sort.write_text(f'#!/bin/sh\n[ "$LC_ALL" = C ] && exec {shutil.which("sort")} "$@"\nexec {shutil.which("sort")} -r "$@"\n')
        sort.chmod(0o755)
        run = lambda *extra: subprocess.run(
            [str(ROOT / "macos/scripts/bundled-licenses.sh"), str(tmp / "src"), "abc", str(tmp / "out"), *extra],
            env={**os.environ, "LC_ALL": "en_US.UTF-8", "PATH": f"{tmp}/bin:{os.environ['PATH']}"}, text=True, capture_output=True)
        r = run()
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("no license file for example.com/m", r.stderr)
        self.assertFalse((tmp / "out").exists())
        (tmp / "mod/LICENSE").write_text("MIT\n")
        (tmp / "mod/c/COPYING").write_text("LGPL\n")
        (tmp / "src/LICENSE-pdfium.txt").write_text("BSD\n")
        r = run()
        self.assertEqual(r.returncode, 0, r.stderr)
        heads = [l for l in (tmp / "out").read_text().splitlines() if l.startswith("===")]
        self.assertEqual(heads, ["=== LCS server", "=== LCS server (pdfium)", "=== example.com/m", "=== example.com/m (c)"])
        # A file in another encoding stops the build, by name, wherever it comes from.
        extra = tmp / "Sparkle-LICENSE"
        for f in (tmp / "src/LICENSE-pdfium.txt", tmp / "mod/c/COPYING", extra):
            extra.write_text("MIT © Sparkle\n", encoding="utf-8")
            self.assertEqual(run(f"Sparkle={extra}").returncode, 0)
            good = f.read_bytes()
            f.write_bytes(b"copyright \xa9 FreeType\n")
            (tmp / "out").unlink()
            r = run(f"Sparkle={extra}")
            self.assertNotEqual(r.returncode, 0, f)
            self.assertIn("isn't UTF-8", r.stderr)
            self.assertFalse((tmp / "out").exists())
            f.write_bytes(good)



class BuildHelper(unittest.TestCase):
    def test_a_server_that_keeps_no_originals_stops_the_build(self):
        tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, tmp)
        (tmp / "server/config").mkdir(parents=True)
        (tmp / "bin").mkdir()
        # The build ends here once the server is new enough.
        (tmp / "bin/go").write_text("#!/bin/sh\necho reached go >&2\nexit 7\n")
        (tmp / "bin/go").chmod(0o755)
        git = lambda *a: subprocess.run(["git", "-C", str(tmp / "server"), "-c", "user.name=t", "-c", "user.email=t@example.com",
                                         "-c", "commit.gpgsign=false", *a], check=True, capture_output=True)
        git("init", "-q")
        script = (ROOT / "macos/scripts/build-helper.sh").read_text()
        # Only the stand-in tools: the script puts the Mac's own places first.
        script = script.replace("/opt/homebrew/bin:/usr/local/go/bin:/usr/local/bin:", "")
        (tmp / "build-helper.sh").write_text(script)

        def build(source):
            (tmp / "server/config/config.go").write_text(source)
            git("add", "-A")
            git("commit", "-qm", "x")
            return subprocess.run(["sh", str(tmp / "build-helper.sh")], text=True, capture_output=True, env={
                **os.environ, "PATH": f"{tmp}/bin:{os.environ['PATH']}", "GUTTER_SERVER_DIR": str(tmp / "server"),
                "GUTTER_SERVER_REF": "HEAD", "SRCROOT": str(ROOT / "macos"), "DERIVED_FILE_DIR": str(tmp / "derived"), "MACOSX_DEPLOYMENT_TARGET": "13.0"})

        r = build("package config // writeback_disabled\n")
        self.assertEqual(r.returncode, 1, r.stderr)
        self.assertIn("too old for this LCS", r.stderr)
        r = build("package config // writeback_disabled, writeback_originals\n")
        self.assertEqual(r.returncode, 7, r.stderr)
        self.assertIn("reached go", r.stderr)


if __name__ == "__main__":
    unittest.main()
