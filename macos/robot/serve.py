#!/usr/bin/env python3
"""serve.py <port> <folder>: gives LCS.dmg, LCS-update.dmg and appcast.xml from the folder to this Mac only, at
any address that ends in their names, as a GitHub release does."""
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path


class Files(BaseHTTPRequestHandler):
    def do_GET(self):
        name = self.path.split("?")[0].rsplit("/", 1)[-1]
        file = Path(sys.argv[2]) / name
        there = name in ("LCS.dmg", "LCS-update.dmg", "appcast.xml") and file.exists()
        body = file.read_bytes() if there else b""
        self.send_response(200 if there else 404)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), Files).serve_forever()
