#!/usr/bin/env python3
"""Tests for check_claims.py: a page that is right, then each claim made wrong in turn.

    python3 macos/scripts/test_check_claims.py
"""
import unittest

from check_claims import the_app, the_release, wrong

APP = {"kinds": {"CBZ", "CBR", "CB7", "CBT", "PDF", "EPUB"}, "macos": "13.0", "panels": "14",
       "intel": False, "version": "1.3.0", "spinrack": "1.2"}
PAGE = """<head>
<meta name="description" content="CBZ, CBR, CB7, PDF and comic EPUB. Free.">
<script type="application/ld+json">{"operatingSystem": "macOS 13 or later, Apple silicon",
"softwareVersion": "1.3.0"}</script>
<style>p { color: red } /* macOS 9 */</style></head>
<!-- macOS 10, CBX, version 0.1.0 -->
<p class="note" id="release"><strong>Version 1.3.0</strong> &middot; January 5, 2027 &middot; 62 MB</p>
<p>Free. For Macs with an M1 or later, and macOS 13 or later.</p>
<p><a href="https://apps.apple.com/x">SpinRack 1.2 or later</a>, with iOS 26 or iPadOS 26.</p>
<li><strong>Panel by panel</strong> on macOS 14 or later.</li>
<p><strong>Your comics</strong> CBZ, CBR, CB7, CBT, PDF, or EPUBs made of pictures.</p>
<p>No. It needs an M1 or later. The Docker version runs on Intel.</p>
<p>SpinRack does not sell comics. Import CBZ and CBR files.</p>
<p>SpinRack was called Gutter before version 1.0.9.</p>
"""
OUT = {"version": "1.3.0", "mb": 62, "day": "January 5, 2027"}


class Claims(unittest.TestCase):
    def check(self, old="", new="", **app):
        self.assertIn(old, PAGE)
        return wrong(PAGE.replace(old, new) if old else PAGE, {**APP, **app}, "26.0", OUT)

    def test_a_true_page_is_good(self):
        self.assertEqual(self.check(), [])

    def test_each_wrong_claim_is_named_with_its_line(self):
        for line, old, new, why in (
                (2, "CB7, PDF", "CB7, RAR, PDF", "names RAR, which LCS doesn't open"),
                (2, "comic EPUB", "EPUB", "promises every EPUB"),
                (3, "macOS 13 or later, Apple", "macOS 14 or later, Apple", "says macOS 14, and it is macOS 13.0"),
                (4, '"1.3.0"', '"1.2.0"', "says version 1.2.0, and the newest is 1.3.0"),
                (7, "Version 1.3.0", "Version 1.4.0", "says version 1.4.0"),
                (7, "62 MB", "86 MB", "says 86 MB, and LCS.dmg is 62 MB"),
                (7, "January 5", "January 4", "says January 4, 2027, and it came out on January 5, 2027"),
                (8, "M1 or later, and", "M2 or later, and", "says M2"),
                (8, "Macs with an M1 or later", "any Mac", "promises every Mac"),
                (8, "and macOS 13", "and macOS 12", "says macOS 12"),
                (9, "SpinRack 1.2", "SpinRack 1.3", "asks for SpinRack 1.3, and the release notes say 1.2"),
                (9, "iPadOS 26", "iPadOS 17", "asks for iOS 17, and the App Store says 26.0"),
                (10, "macOS 14", "macOS 13", "says macOS 13, and it is macOS 14"),
                (12, "No. It needs an M1 or later. The Docker version runs on Intel.",
                 "Yes: Intel and Apple silicon.", "promises every Mac")):
            with self.subTest(new=new):
                bad = self.check(old, new)
                self.assertEqual(len(bad), 1, bad)
                self.assertTrue(bad[0].startswith(f"line {line}: "), bad[0])
                self.assertIn(why, bad[0])

    def test_what_the_page_leaves_out_is_named(self):
        self.assertEqual(self.check("CBT, ", ""), ["no line names CBT, which LCS opens"])
        self.assertIn("no line says the SpinRack it needs, or this check no longer understands it",
                      self.check("SpinRack 1.2 or later", "SpinRack"))

    def test_an_app_that_changed_makes_an_old_page_wrong(self):
        self.assertEqual([b.split(":")[0] for b in self.check(macos="14.0")], ["line 3", "line 8"])
        self.assertEqual([b.split(":")[0] for b in self.check(intel=True)], ["line 3", "line 8", "line 12"])

    def test_before_the_first_release_only_the_version_counts(self):
        self.assertEqual(wrong(PAGE, APP, "26.0", None), [])
        self.assertEqual(len(wrong(PAGE, {**APP, "version": "1.3.1"}, "26.0", None)), 2)

    def test_the_newest_lcs_is_found_between_other_releases(self):
        r = lambda tag, **more: {"tag_name": tag, "draft": False, "published_at": "2027-01-05T20:00:00Z",
                                 "assets": [{"name": "LCS.dmg", "size": 61_700_000}], **more}
        self.assertEqual(the_release([r("v9"), r("lcs-v1.3.1", draft=True), r("lcs-v1.3.0")]), OUT)
        self.assertIsNone(the_release([r("v9")]))

    def test_this_checkout_can_be_read(self):
        app = the_app()
        self.assertLessEqual({"CBZ", "CBR", "PDF"}, app["kinds"])
        self.assertRegex(app["macos"] + " " + app["panels"] + " " + app["spinrack"], r"^[\d.]+ \d+ [\d.]+$")


if __name__ == "__main__":
    unittest.main()
