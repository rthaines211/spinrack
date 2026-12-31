#!/usr/bin/env python3
"""Tests for check_download.py against a small web server on this computer:

    python3 macos/scripts/test_check_download.py
"""
import hashlib
import json
import tempfile
import threading
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

from check_download import check

DMG = b"disk image" * 1000
SHA = hashlib.sha256(DMG).hexdigest()


class CheckDownload(unittest.TestCase):
    def setUp(self):
        test = self

        class Answer(BaseHTTPRequestHandler):
            def do_GET(self):
                body = test.site.get(self.path)
                if isinstance(body, str) and body.startswith("->"):
                    self.send_response(302)
                    self.send_header("Location", body[2:])
                    self.end_headers()
                    return
                self.send_response(200 if body is not None else 404)
                self.end_headers()
                self.wfile.write(body.encode() if isinstance(body, str) else body or b"")

            def log_message(self, *_):
                pass

        server = ThreadingHTTPServer(("127.0.0.1", 0), Answer)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        self.at = f"http://127.0.0.1:{server.server_port}"
        self.made = Path(tempfile.mkdtemp()) / "release.env"
        self.site = {
            "/a/lcs": '<a class="button" href="/latest/LCS.dmg">Download</a> <a href="/latest/LCS.dmg">Again</a>',
            "/b/lcs": f"<a href='{self.at}/latest/LCS.dmg'>Download</a>",
            "/latest/LCS.dmg": "->/v1/LCS.dmg",  # GitHub redirects too
            "/v1/LCS.dmg": DMG,
            "/feed": f'<enclosure url="{self.at}/v1/LCS.dmg" length="{len(DMG)}" sparkle:edSignature="x"/>',
            "/release": self.release(),
        }

    def release(self, tag="lcs-v1.3.0", sha=SHA):
        return json.dumps({"tag_name": tag, "assets": [{"name": "LCS.dmg", "digest": f"sha256:{sha}"}]})

    def look(self):
        lines = []
        good = check([self.at + "/a/lcs", self.at + "/b/lcs"], self.at + "/release", self.at + "/feed",
                     self.made, lines.append)
        return good, lines

    def bad(self, *about):
        good, lines = self.look()
        self.assertFalse(good, lines)
        wrong = [l for l in lines if l.startswith("BAD")]
        self.assertEqual(len(wrong), len(about), lines)
        for l, text in zip(wrong, about):
            self.assertIn(text, l)

    def test_all_good(self):
        good, lines = self.look()
        self.assertTrue(good, lines)
        self.assertEqual(len([l for l in lines if l.startswith("GOOD")]), 4)

    def test_one_address_without_the_page(self):
        del self.site["/b/lcs"]
        self.bad("/b/lcs answered 404")

    def test_a_page_without_a_button(self):
        self.site["/a/lcs"] = "<p>Soon</p>"
        self.bad("no download button")

    def test_one_button_with_another_file(self):
        self.site["/a/lcs"] += '<a href="/old/LCS.dmg">Old</a>'
        self.site["/old/LCS.dmg"] = b"old"
        self.bad("/old/LCS.dmg is another file")

    def test_a_missing_file_breaks_every_way_in(self):
        del self.site["/v1/LCS.dmg"]
        self.bad("404", "404", "404")

    def test_a_feed_that_is_missing_unsigned_or_wrong(self):
        whole = self.site["/feed"]
        self.site["/feed"] = whole.replace("sparkle:edSignature", "x")
        self.bad("no signed download")
        self.site["/feed"] = whole.replace(f'"{len(DMG)}"', '"5"')
        self.bad("the feed says 5 bytes")
        del self.site["/feed"]
        self.bad("/feed answered 404")

    def test_another_kind_of_release_marked_latest(self):
        self.site["/release"] = self.release("v9")
        self.bad("not LCS", "nothing to compare", "nothing to compare", "nothing to compare")

    def test_not_the_file_this_mac_made(self):
        self.made.write_text(f"MODE=make\nTAG=lcs-v1.3.0\nDMG_SHA256={SHA}\n")
        self.assertIn("this Mac made", self.look()[1][0])
        self.made.write_text("MODE=make\nTAG=lcs-v1.3.0\nDMG_SHA256=other\n")
        self.bad("isn't the file this Mac made")


if __name__ == "__main__":
    unittest.main()
