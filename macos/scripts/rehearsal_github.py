#!/usr/bin/env python3
"""A made-up GitHub on this Mac for rehearse.sh, with only what LCS's releases use of it:

    rehearsal_github.py <port> <folder>

The real gh talks to its API and curl, Sparkle and check_download.py download from it.
Listens on 127.0.0.1 only, keeps the files in <folder>, and answers 502 to anything for
another host, so a rehearsal can't reach the real one. Writes what it was asked to
<folder>/asked.txt. It is not GitHub: that GitHub does the same is only known from its docs.
"""
import hashlib
import json
import re
import sys
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

REPO = "rthaines211/spinrack"
HOSTS = {"api.github.localhost", "github.localhost"}


class Hub:
    def __init__(self, folder):
        self.folder, self.releases, self.latest, self.n = Path(folder), [], None, 0
        self.lock = threading.Lock()  # gh uploads both files at once
        self.folder.mkdir(parents=True, exist_ok=True)

    def next(self):
        with self.lock:
            self.n += 1
            return self.n

    def new(self, d):
        n = self.next()
        r = {"id": n, "tag_name": d["tag_name"], "name": d.get("name") or "", "body": d.get("body") or "",
             "target_commitish": d.get("target_commitish") or "main", "draft": False, "prerelease": False,
             "assets": [], "html_url": f"http://github.localhost/{REPO}/releases/tag/{d['tag_name']}",
             "url": f"http://api.github.localhost/repos/{REPO}/releases/{n}",
             "upload_url": f"http://api.github.localhost/uploads/{n}/assets{{?name,label}}",
             "created_at": "2026-01-01T00:00:00Z", "published_at": "2026-01-01T00:00:00Z", "author": {"login": "rehearsal"}}
        self.releases.append(r)
        return self.change(r, d)

    def change(self, r, d):
        for k in ("draft", "prerelease", "name", "body", "tag_name", "target_commitish"):
            if d.get(k) is not None:
                r[k] = d[k]
        if d.get("make_latest") == "true":
            self.latest = r["id"]
        return r

    def newest(self):
        """The one marked latest; when that is hidden, the last one that isn't."""
        out = [r for r in self.releases if not r["draft"] and not r["prerelease"]]
        return next((r for r in out if r["id"] == self.latest), out[-1] if out else None)

    def add(self, r, name, data):
        n = self.next()
        (self.folder / str(n)).write_bytes(data)
        a = {"id": n, "name": name, "label": "", "size": len(data), "state": "uploaded", "download_count": 0,
             "content_type": "application/octet-stream", "digest": "sha256:" + hashlib.sha256(data).hexdigest(),
             "url": f"http://api.github.localhost/repos/{REPO}/releases/assets/{n}",
             "browser_download_url": f"http://github.localhost/{REPO}/releases/download/{r['tag_name']}/{name}"}
        r["assets"].append(a)
        return a


def handler(hub, port):
    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *_):
            pass

        def send(self, code, body=b"", kind="application/json", **headers):
            if not isinstance(body, bytes):
                body = json.dumps(body).encode()
            self.send_response(code)
            for k, v in {"Content-Type": kind, "Content-Length": str(len(body)), **headers}.items():
                self.send_header(k, v)
            self.end_headers()
            if self.command != "HEAD":
                self.wfile.write(body)

        def answer(self):
            u = urlsplit(self.path)
            data = self.rfile.read(int(self.headers.get("Content-Length") or 0))
            with open(hub.folder / "asked.txt", "a") as f:
                f.write(f"{self.command} {self.path}\n")
            own = f"127.0.0.1:{port}"
            host = u.netloc.removesuffix(":80") or self.headers.get("Host", "")
            if self.command == "CONNECT" or host not in HOSTS | {own}:
                return self.send(502, {"message": "a rehearsal reaches only itself"})
            path, m = u.path, None

            def at(pattern):
                nonlocal m
                m = re.fullmatch(pattern, path)
                return m

            def tagged(tag, drafts=False):
                return next((r for r in hub.releases if r["tag_name"] == tag and (drafts or not r["draft"])), None)

            api, web, none = f"/repos/{REPO}/releases", f"/{REPO}/releases", {"message": "Not Found"}
            if self.command in ("GET", "HEAD"):
                if path == api:
                    return self.send(200, hub.releases[::-1])
                if path == api + "/latest":
                    r = hub.newest()
                    return self.send(200, r) if r else self.send(404, none)
                if at(api + "/tags/(.+)"):
                    r = tagged(m[1])
                    return self.send(200, r) if r else self.send(404, none)
                if at(web + "/latest/download/(.+)"):
                    r = hub.newest()
                    return self.send(302, Location=f"http://{own}{web}/download/{r['tag_name']}/{m[1]}") if r else self.send(404)
                if at(web + "/download/([^/]+)/(.+)"):
                    r = tagged(m[1])
                    a = r and next((a for a in r["assets"] if a["name"] == m[2]), None)
                    if not a:
                        return self.send(404)
                    a["download_count"] += 1
                    return self.send(200, (hub.folder / str(a["id"])).read_bytes(), "application/octet-stream")
                if path == "/lcs":  # the website's page, as far as its button goes
                    return self.send(200, f'<a href="{web}/latest/download/LCS.dmg">Download</a>'.encode(), "text/html")
            if self.command == "POST" and path == api:
                return self.send(201, hub.new(json.loads(data)))
            if self.command == "POST" and at(r"/uploads/(\d+)/assets"):
                r = next((r for r in hub.releases if r["id"] == int(m[1])), None)
                return self.send(201, hub.add(r, parse_qs(u.query)["name"][0], data)) if r else self.send(404, none)
            if self.command == "PATCH" and at(api + r"/(\d+)"):
                r = next((r for r in hub.releases if r["id"] == int(m[1])), None)
                return self.send(200, hub.change(r, json.loads(data))) if r else self.send(404, none)
            self.send(404, none)

        do_GET = do_HEAD = do_POST = do_PATCH = do_DELETE = do_PUT = do_CONNECT = answer
    return Handler


if __name__ == "__main__":
    port, folder = int(sys.argv[1]), sys.argv[2]
    ThreadingHTTPServer(("127.0.0.1", port), handler(Hub(folder), port)).serve_forever()
