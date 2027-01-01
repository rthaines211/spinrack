#!/usr/bin/env python3
"""Tests for watch_download.py against a made-up GitHub on this computer:

    python3 macos/scripts/test_watch_download.py
"""
import json
import os
import sys
import tempfile
import unittest
from pathlib import Path

import check_download as cd
import test_check_download as site
import watch_download as w


class Watch(site.CheckDownload):
    def setUp(self):
        super().setUp()
        self.site["/api/git/matching-refs/tags/lcs-v"] = '[{"ref": "refs/tags/lcs-v1.3.0"}]'
        self.site["/api/releases/latest"] = self.release()
        # The names GitHub uses: what is fetched is counted by them.
        self.site["/v1/LCS-update.dmg"] = self.site["/v1/LCS.dmg"]
        self.site["/latest/appcast.xml"] = self.site.pop("/feed").replace("LCS.dmg", "LCS-update.dmg") + "<sparkle:shortVersionString>1.3.0</sparkle:shortVersionString>"

    def watch(self):
        good, said, ours = w.check(f"{self.at}/api", [f"{self.at}/a/lcs"], f"{self.at}/latest/appcast.xml", lambda _: None)
        return good, "\n".join(said), ours

    def test_all_well(self):
        good, said, ours = self.watch()
        self.assertTrue(good, said)
        self.assertIn("offered 1.3.0", said)
        self.assertEqual(ours, {"LCS.dmg": 1, "LCS-update.dmg": 1, "appcast.xml": 2})
        self.assertEqual(cd.fetch.__name__, "fetch")

    def test_before_the_first_release_all_is_calm(self):
        self.site = {"/api/git/matching-refs/tags/lcs-v": "[]"}
        good, said, ours = self.watch()
        self.assertTrue(good)
        self.assertIn("isn't published yet", said)

    def test_planted_faults_are_found(self):
        whole = dict(self.site)
        faults = {
            "the download is gone": {"/v1/LCS.dmg": None},
            "another file": {"/v1/LCS.dmg": b"something else"},
            "another file for updates": {"/v1/LCS-update.dmg": b"something else"},
            "no file for updates": {"/v1/LCS-update.dmg": None},
            "no update feed": {"/latest/appcast.xml": None},
            "the feed offers an older one": {"/latest/appcast.xml": whole["/latest/appcast.xml"].replace("1.3.0<", "1.2.9<")},
            "another app's release is the newest": {"/api/releases/latest": self.release("v9.9")},
            "every release was taken back": {"/api/releases/latest": None},
            "the page has no button": {"/a/lcs": "<p>Soon</p>"},
        }
        for name, change in faults.items():
            self.site = {**whole, **change}
            good, said, _ = self.watch()
            self.assertFalse(good, name)
            self.assertIn("BAD", said, name)


for name in [n for n in dir(site.CheckDownload) if n.startswith("test_")]:
    setattr(Watch, name, None)


class Alarm(unittest.TestCase):
    def setUp(self):
        tmp = Path(tempfile.mkdtemp())
        self.calls, self.open = tmp / "calls", tmp / "open"
        self.open.write_text("[]")
        gh = tmp / "gh"
        gh.write_text(f"#!{sys.executable}\nimport sys\na = sys.argv[1:]\nopen({str(self.calls)!r}, 'a').write(' '.join(a) + '\\n')\n"
                      f"print(open({str(self.open)!r}).read() if '-X' not in a else '{{}}')\n")
        gh.chmod(0o755)
        path = os.environ["PATH"]
        os.environ["PATH"] = f"{tmp}:{path}"
        self.addCleanup(os.environ.__setitem__, "PATH", path)

    def told(self, good):
        self.calls.write_text("")
        w.alarm(good, ["BAD   x"])
        return [c for c in self.calls.read_text().splitlines() if "-X" in c]

    def test_one_issue_and_closed_when_well(self):
        self.assertEqual(self.told(True), [])
        opened, = self.told(False)
        self.assertIn(f"title={w.ISSUE}", opened)
        self.assertIn("assignees[]=rthaines211", opened)
        self.open.write_text(json.dumps([{"title": w.ISSUE, "number": 7}]))
        self.assertEqual(self.told(False), [])
        self.assertEqual(["PATCH" in c for c in self.told(True)], [False, True])


class Count(unittest.TestCase):
    def test_per_version_and_day_without_our_own(self):
        none = dict.fromkeys(w.NAMES, 0)
        daily = {"LCS.dmg": 2, "LCS-update.dmg": 1, "appcast.xml": 1}
        rows = w.note([], {"1.3.0": (3, 0, 0)}, none, "1.3.0", "2027-01-10")
        rows = w.note(rows, {"1.3.0": (25, 1, 11)}, daily, "1.3.0", "2027-01-11")
        rows = w.note(rows, {"1.3.0": (26, 1, 11)}, none, "1.3.0", "2027-01-11")  # twice on one day
        rows = w.note(rows, {"1.3.1": (11, 22, 31), "1.3.0": (27, 1, 11)}, daily, "1.3.1", "2027-01-12")
        self.assertEqual(rows, w.read("\n".join([",".join(w.FIELDS)] + [",".join(str(r[f]) for f in w.FIELDS) for r in rows])))
        out = "\n".join(w.table(rows, {"1.3.1": (11, 22, 31), "1.3.0": (27, 1, 11)}))
        for line in ("  1.3.1              6        20             30", "  1.3.0             21         0             10",
                     "2027-01-12  1.3.1              6        20             30", "2027-01-12  1.3.0              0         0              0",
                     "2027-01-11  1.3.0             21         0             10", "2027-01-10  1.3.0              0         0              0"):
            self.assertIn(line, out)

    def test_a_line_from_before_updates_were_counted(self):
        row, = w.read("day,version,downloads,update_checks,our_downloads,our_checks\n2027-01-10,1.3.0,9,2,3,1")
        self.assertEqual((row["downloads"], row["updates"], row["our_updates"]), (9, 0, 0))

    def test_before_the_first_release(self):
        self.assertIn("isn't published yet", w.table([], {})[0])


if __name__ == "__main__":
    unittest.main()
