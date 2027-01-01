#!/usr/bin/env python3
"""Watches the public LCS download, with nothing but GitHub's own public numbers:

    watch_download.py count             downloads and update checks, per version and per day
    watch_download.py check             does everything of check_download.py, and that the update
                                        feed offers the newest version
    watch_download.py check --alarm     the same, and says so in a GitHub issue when it's wrong
                                        (one issue; closed again once all is well)
    watch_download.py note <file>       adds today's numbers to <file>, what `count` reads

.github/workflows/lcs-watch.yml runs the last two every day and keeps the file on the branch
lcs-numbers. LCS itself tells nobody anything: GitHub counts how often a file was fetched, not
by whom. The check's own downloads are counted too, so they are written down and taken off.
Needs Python and curl, and gh for the alarm.
"""
import argparse
import csv
import datetime
import json
import re
import subprocess
import sys
import tempfile
import time
from pathlib import Path

import check_download as cd

REPO = "rthaines211/spinrack"
API = f"https://api.github.com/repos/{REPO}"
NUMBERS = f"https://raw.githubusercontent.com/{REPO}/lcs-numbers/lcs-downloads.csv"
FIELDS = ["day", "version", "downloads", "update_checks", "our_downloads", "our_checks"]
ISSUE = "LCS can't be downloaded or updated"


def after_release(first):
    """What lcs-after-release.yml fetches of a new release: LCS.dmg on each of its three Macs, and
    once more by the LCS before it that updates itself."""
    return 3 if first else 4



def get(url):
    with tempfile.TemporaryDirectory() as tmp:
        return cd.fetch(url, Path(tmp) / "f").read_text()


# --- Is it there? --------------------------------------------------------------------


def published(api=API):
    """Whether LCS was ever published: a release leaves its tag, also when it's taken back."""
    return bool(json.loads(get(f"{api}/git/matching-refs/tags/lcs-v")))


def check(api=API, pages=cd.PAGES, feed=cd.FEED, say=print):
    """(all well, what was said, how often this fetched each file)"""
    said, ours = [], {"LCS.dmg": 0, "appcast.xml": 0}

    def tell(line):
        said.append(line)
        say(line)
    if not published(api):
        tell("LCS isn't published yet: nothing to watch.")
        return True, said, ours
    fetch = cd.fetch

    def counted(url, to):
        for name in ours:
            if url.endswith("/" + name):
                ours[name] += 1
        return fetch(url, to)
    cd.fetch = counted
    try:
        good = cd.check(pages=pages, release=f"{api}/releases/latest", feed=feed, made=Path("/nonexistent"), say=tell)
        try:
            tag = json.loads(get(f"{api}/releases/latest"))["tag_name"]
            offers = re.search(r"<sparkle:shortVersionString>([^<]+)<", get(feed))
            if not offers or f"lcs-v{offers[1]}" != tag:
                raise cd.Bad(f"the feed offers {offers[1] if offers else 'nothing'}, the newest release is {tag}")
            tell(f"GOOD  Version: installed copies are offered {offers[1]}")
        except (cd.Bad, KeyError, ValueError) as e:
            good = False
            tell(f"BAD   Version: {e}")
    finally:
        cd.fetch = fetch
    return good, said, ours


def gh(*args, **fields):
    flat = [x for k, v in fields.items() for x in ("-f", f"{k}={v}")]
    r = subprocess.run(["gh", "api", *args, *flat], text=True, capture_output=True)
    if r.returncode:
        raise SystemExit(f"GitHub refused: {r.stderr.strip()}")
    return json.loads(r.stdout or "null")


def alarm(good, said):
    """Opens the issue, or closes it. GitHub mails it to Ryan: it's assigned to the repo's owner."""
    here = f"repos/{REPO}/issues"
    last = next((i for i in gh(f"{here}?state=open&per_page=100") if i["title"] == ISSUE), None)
    text = "```\n" + "\n".join(said) + "\n```\n"
    if not good and not last:
        gh(here, "-X", "POST", title=ISSUE, **{"assignees[]": REPO.split("/")[0]},
           body="The daily check found this. What to do: docs/lcs/shipping.md, \"Watch it\".\n\n" + text)
        print("Opened an issue about it.")
    elif good and last:
        gh(f"{here}/{last['number']}/comments", "-X", "POST", body="All is well again.\n\n" + text)
        gh(f"{here}/{last['number']}", "-X", "PATCH", state="closed")
        print("Closed the issue about it.")


# --- How many? -----------------------------------------------------------------------


def totals(api=API):
    """{version: (downloads, update checks)} since each one came out, newest first."""
    out = {}
    for r in json.loads(get(f"{api}/releases?per_page=100")):
        if r["tag_name"].startswith("lcs-v"):
            n = {a["name"]: a["download_count"] for a in r["assets"]}
            out[r["tag_name"][5:]] = n.get("LCS.dmg", 0), n.get("appcast.xml", 0)
    return out


def read(text):
    return [{k: v if k in ("day", "version") else int(v) for k, v in r.items()} for r in csv.DictReader(text.splitlines())]


def note(rows, now, ours, newest, day):
    """rows with a line for each version on `day`; what we fetched ourselves is always of the newest."""
    before = {r["version"]: r for r in rows}  # the last line of each version
    rows = [r for r in rows if r["day"] != day]
    older = list(now)[1:]
    for v, (downloads, checks) in now.items():
        b = before.get(v)
        # The LCS before a new one was fetched once more then, to be updated.
        again = 1 if newest not in before and older and v == older[0] else 0
        rows.append({"day": day, "version": v, "downloads": downloads, "update_checks": checks,
                     "our_downloads": (b["our_downloads"] if b else after_release(v == list(now)[-1])) + again + (ours["LCS.dmg"] if v == newest else 0),
                     "our_checks": (b["our_checks"] if b else 0) + (ours["appcast.xml"] if v == newest else 0)})
    return rows


def table(rows, now):
    """The lines `count` prints."""
    if not now and not rows:
        return ["LCS isn't published yet: nobody can have downloaded it."]
    people = lambda r: (max(0, r["downloads"] - r["our_downloads"]), max(0, r["update_checks"] - r["our_checks"]))
    last = {r["version"]: r for r in rows}
    out = ["Since each version came out:", f"  {'version':<10}{'downloads':>10}{'update checks':>15}"]
    for v, (d, c) in now.items():
        b = last.get(v, {"our_downloads": after_release(v == list(now)[-1]), "our_checks": 0})
        d, c = people({**b, "downloads": d, "update_checks": c})
        out.append(f"  {v:<10}{d:>10}{c:>15}")
    days, seen = {}, {}
    for r in rows:
        new, old = people(r), seen.get(r["version"], (0, 0))
        seen[r["version"]] = new
        days.setdefault(r["day"], []).append((r["version"], max(0, new[0] - old[0]), max(0, new[1] - old[1])))
    if days:
        out += ["", "In the day before each count:", f"  {'day':<12}{'version':<10}{'downloads':>10}{'update checks':>15}"]
        out += [f"  {day:<12}{v:<10}{d:>10}{c:>15}" for day in sorted(days, reverse=True) for v, d, c in days[day]]
    else:
        out += ["", "No days yet: the daily count hasn't run."]
    return out + ["", "GitHub counts files, not people, and the checks are only those of copies that were",
                  "allowed to look for updates. Our own checks are taken off."]


def main():
    args = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    args.add_argument("what", choices=["count", "check", "note"])
    args.add_argument("file", nargs="?", type=Path)
    args.add_argument("--alarm", action="store_true")
    args.add_argument("--ours", type=Path, help="where `check` writes what it fetched, for `note`")
    a = args.parse_args()
    if a.what == "count":
        try:
            rows = read(get(NUMBERS))
        except cd.Bad:
            rows = []
        print("\n".join(table(rows, totals())))
    elif a.what == "check":
        good, said, ours = check()
        if not good and a.alarm:  # a hiccup isn't worth a mail
            print("Looking again in five minutes.", flush=True)
            time.sleep(300)
            good, said, again = check()
            ours = {k: ours[k] + again[k] for k in ours}
        if a.ours:
            a.ours.write_text(json.dumps(ours))
        if a.alarm:
            alarm(good, said)
        sys.exit(0 if good else 1)
    else:
        if not a.file:
            args.error("note needs a file")
        now = totals()
        if not now:
            return print("LCS isn't published yet: nothing to count.")
        ours = json.loads(a.ours.read_text()) if a.ours and a.ours.exists() else {"LCS.dmg": 0, "appcast.xml": 0}
        newest = json.loads(get(f"{API}/releases/latest"))["tag_name"][5:]
        rows = note(read(a.file.read_text()) if a.file.exists() else [], now, ours, newest,
                    datetime.datetime.now(datetime.timezone.utc).date().isoformat())
        with open(a.file, "w", newline="") as f:
            w = csv.DictWriter(f, FIELDS, lineterminator="\n")
            w.writeheader()
            w.writerows(rows)
        print("\n".join(table(rows, now)))


if __name__ == "__main__":
    main()
