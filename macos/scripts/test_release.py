#!/usr/bin/env python3
"""Tests for release.sh, sign-app.sh, check-release.sh and publish.sh with stand-ins for
Apple's, Sparkle's, Flutter's and GitHub's tools, so they run anywhere:

    python3 macos/scripts/test_release.py

They prove the order, the refusals and what gets written. They can't prove that Apple or
Sparkle accept the result: only a real run on a Mac does.
"""
import base64
import os
import plistlib
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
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
    info.update(CFBundleIdentifier="com.ryanhaines.spinrack", LSMinimumSystemVersion="13.0")
    (b / "Info.plist").write_bytes(plistlib.dumps(info))
    (b / "Resources").mkdir(exist_ok=True)
    (b / "Resources/bundled-licenses.txt").write_text(
        "=== LCS server\nhttps://github.com/rthaines211/local-comic-server/tree/" + os.environ["GUTTER_SERVER_REF"] + "\n")
    if flag("bad-byte"):
        with open(b / "Resources/bundled-licenses.txt", "ab") as f: f.write(b"\xa9 FreeType\n")
if name == "uname": print("Darwin")
elif name == "flutter": app()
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
    if not flag("no-cert"): print('  1) ABC "Developer ID Application: Test (TEAM123456)"\n     1 valid identities found')
elif name == "lipo": print("x86_64 arm64")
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
    Path(a[a.index("-o") + 1]).write_text('<item><sparkle:version>%%s</sparkle:version><enclosure url="%%sLCS.dmg" sparkle:edSignature="x"/></item>' %% (build, pre))
elif name == "curl":
    out = a[a.index("-o") + 1]; live = fake / "live.xml"
    if live.exists(): shutil.copy(live, out)
    if "-w" in a: print(200 if live.exists() else 404, end="")
    elif not live.exists(): sys.exit(22)
elif name == "gh":
    if a[:2] == ["release", "view"]: sys.exit(0 if flag("published") else 1)
    if a[:2] == ["release", "create"]: shutil.copy(a[-1], fake / "live.xml")
''' % (sys.executable, KEY)

TOOLS = ("uname flutter ditto xattr plutil security lipo file codesign xcrun hdiutil spctl curl gh").split()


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
        (self.repo / "macos/Runner").mkdir()
        for e in ("Release", "Helper"):
            shutil.copy(ROOT / f"macos/Runner/{e}.entitlements", self.repo / "macos/Runner")
        self.set_key(KEY)
        (self.repo / "pubspec.yaml").write_text("name: x\nversion: 1.1.1+16\n")
        (self.repo / "docs/lcs/releases").mkdir(parents=True)
        (self.repo / "docs/lcs/releases/1.1.1.md").write_text("First release.\n")
        (self.repo / ".gitignore").write_text("/build/\n")
        (self.server / "f").write_text("x")
        for r in (self.repo, self.server):
            git(r, "init", "-q", "-b", "main")
            self.commit(r)
            git(self.tmp, "init", "-q", "--bare", r.name + ".git")
            git(r, "remote", "add", "origin", str(self.tmp / (r.name + ".git")))
            git(r, "push", "-q", "origin", "main")
        self.out = self.repo / "build/lcs-release"

    def commit(self, r):
        git(r, "add", "-A")
        git(r, "commit", "-qm", "c")

    def set_key(self, key):
        info = plistlib.loads((ROOT / "macos/Runner/Info.plist").read_bytes())
        info["SUPublicEDKey"] = key
        (self.repo / "macos/Runner/Info.plist").write_bytes(plistlib.dumps(info))

    def run_script(self, name, *args, stdin=""):
        env = {**os.environ, "PATH": f"{self.bin}:{os.environ['PATH']}", "FAKE": str(self.fake),
               "GUTTER_SERVER_DIR": str(self.server), "SPARKLE_BIN": str(self.bin)}
        for k in ("GUTTER_SERVER_REF", "LCS_SIGN_IDENTITY", "LCS_ARCHS", "NOTARY_PROFILE"):
            env.pop(k, None)
        r = subprocess.run([str(self.repo / "macos/scripts" / name), *args], env=env, input=stdin,
                           text=True, capture_output=True)
        return r.returncode, r.stdout + r.stderr

    def calls(self, start=""):
        f = self.fake / "calls"
        return [c for c in f.read_text().splitlines() if c.startswith(start)] if f.exists() else []

    def test_check_lists_everything_missing_at_once(self):
        for f in ("no-cert", "no-profile", "no-key"):
            (self.fake / f).touch()
        (self.repo / "docs/lcs/releases/1.1.1.md").unlink()
        code, out = self.run_script("release.sh", "--check")
        self.assertEqual(code, 1, out)
        for s in ("uncommitted", "No release notes", "No Developer ID certificate", "notary login",
                  "No update key", "Not ready: 5 to fix."):
            self.assertIn(s, out)
        self.assertFalse(self.calls("flutter"))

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
        self.assertFalse(self.calls("flutter"))

    def test_a_trial_works_from_a_branch_and_cant_be_published(self):
        git(self.repo, "switch", "-qc", "other")
        (self.repo / "x").write_text("x")
        self.commit(self.repo)
        os.environ["LCS_DOWNLOAD_PREFIX"] = "http://127.0.0.1:8765/"
        self.addCleanup(os.environ.pop, "LCS_DOWNLOAD_PREFIX")
        code, out = self.run_script("release.sh", "--trial")
        self.assertEqual(code, 0, out)
        self.assertIn('"http://127.0.0.1:8765/LCS.dmg"', (self.out / "appcast.xml").read_text())
        code, out = self.run_script("publish.sh", stdin="1.1.1\n")
        self.assertEqual(code, 1, out)
        self.assertIn("trial build", out)
        self.assertFalse(self.calls("gh"))

    def test_ready_builds_nothing_with_check(self):
        code, out = self.run_script("release.sh", "--check")
        self.assertEqual(code, 0, out)
        self.assertIn("this is the first LCS", out)
        self.assertFalse(self.calls("flutter"))

    def test_makes_a_release_and_publishes_nothing(self):
        code, out = self.run_script("release.sh")
        self.assertEqual(code, 0, out)
        self.assertIn("PASS: 11 programs, team TEAM123456", out)
        self.assertTrue((self.out / "LCS.dmg").exists())
        self.assertIn("releases/download/lcs-v1.1.1/LCS.dmg", (self.out / "appcast.xml").read_text())
        self.assertIn("local-comic-server/tree/", (self.out / "notes.md").read_text())
        self.assertFalse(self.calls("gh"))
        order = [c.split()[0] + " " + c.split()[1] for c in self.calls("xcrun") if "history" not in c]
        self.assertEqual(order, ["xcrun notarytool", "xcrun stapler"] * 2)
        submitted = [c.split()[3] for c in self.calls("xcrun notarytool submit")]
        self.assertEqual([Path(s).name for s in submitted], ["LCS.zip", "LCS.dmg"])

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
        self.assertIn("lcs-v1.1.1 --repo rthaines211/spinrack", c)
        self.assertIn("--latest", c)

    def test_publish_refuses_a_changed_or_published_one(self):
        self.assertEqual(self.run_script("publish.sh", stdin="1.1.1\n")[0], 1)  # nothing made
        self.assertEqual(self.run_script("release.sh")[0], 0)
        (self.fake / "published").touch()
        self.assertIn("already published", self.run_script("publish.sh", stdin="1.1.1\n")[1])
        (self.fake / "published").unlink()
        (self.out / "LCS.dmg").write_text("other")
        code, out = self.run_script("publish.sh", stdin="1.1.1\n")
        self.assertEqual(code, 1, out)
        self.assertIn("changed since", out)
        self.assertFalse(self.calls("gh release create"))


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
                "GUTTER_SERVER_REF": "HEAD", "DERIVED_FILE_DIR": str(tmp / "derived"), "MACOSX_DEPLOYMENT_TARGET": "13.0"})

        r = build("package config // writeback_disabled\n")
        self.assertEqual(r.returncode, 1, r.stderr)
        self.assertIn("too old for this LCS", r.stderr)
        r = build("package config // writeback_disabled, writeback_originals\n")
        self.assertEqual(r.returncode, 7, r.stderr)
        self.assertIn("reached go", r.stderr)


if __name__ == "__main__":
    unittest.main()
