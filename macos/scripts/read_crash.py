#!/usr/bin/env python3
"""Shows where LCS crashed, with names of functions, from a crash report of macOS.

    read_crash.py <report.ips> [--files <folder>]... [--all]

A report is in ~/Library/Logs/DiagnosticReports, or is what someone sent. The names come from
the debugging files that publish.sh keeps of each LCS (debug-files.sh); --files looks in another
folder too, such as build/lcs-release/debug. --all shows every thread, not only the one that
crashed. Works on a Mac with Xcode and Go. Nothing is sent anywhere.
"""
import argparse
import bisect
import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path


def debugging_files(folders):
    """{identity of a program: (file, kind of Mac)}"""
    found = {}
    for folder in folders:
        for f in [*folder.rglob("*.dSYM"), *folder.rglob("*.names")]:
            out = subprocess.run(["dwarfdump", "--uuid", str(f)], capture_output=True, text=True).stdout
            for uuid, arch, path in re.findall(r"^UUID: (\S+) \((\S+)\) (.+)$", out, re.M):
                found[uuid.lower()] = (path, arch)
    return found


def names(file, arch, base, addresses):
    out = subprocess.run(["atos", "-arch", arch, "-o", file, "-l", hex(base), *map(hex, addresses)],
                         capture_output=True, text=True, check=True).stdout.splitlines()
    return dict(zip(addresses, out))


def server_names(file, arch, base, addresses):
    """atos finds no names in a Go program; Go's own tool does, with the line. The C in it
    (SQLite) is a "?" to Go, and gets the nearest name before it from nm."""
    start = 0x100000000  # where every 64-bit program says it begins
    with tempfile.TemporaryDirectory() as t:
        with open(file, "rb") as f:
            universal = f.read(4) == b"\xca\xfe\xba\xbe"  # also with one kind of Mac in it; Go reads no such file
        if universal:
            one = f"{t}/server"
            subprocess.run(["lipo", file, "-thin", arch, "-output", one], check=True)
            file = one
        go = subprocess.run(["go", "tool", "addr2line", file], capture_output=True, text=True,
                            input="".join(f"{a - base + start:#x}\n" for a in addresses))
        if go.returncode:
            sys.exit(f"Go couldn't read {file}: {go.stderr.strip()}")
        out = go.stdout.splitlines()
        said = {a: f"{name} ({line.rsplit('/', 1)[-1]})" for a, name, line in zip(addresses, out[::2], out[1::2]) if name != "?"}
        if len(said) < len(addresses):
            table = re.findall(r"^([0-9a-f]+) [tT] (\S+)$", subprocess.run(
                ["nm", "-n", file], capture_output=True, text=True, check=True).stdout, re.M)
            starts = [int(at, 16) for at, _ in table]
            for a in addresses:
                n = bisect.bisect_right(starts, a - base + start)
                if a not in said and n:
                    said[a] = table[n - 1][1].removeprefix("_")
    return said


def read(text):
    """The report's own two parts: one line about it, then the rest."""
    first, _, rest = text.partition("\n")
    try:
        return json.loads(first), json.loads(rest)
    except ValueError:
        sys.exit("This isn't a crash report of macOS 12 or later (a file that ends in .ips).")


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("report", type=Path)
    p.add_argument("--files", type=Path, action="append", default=[])
    p.add_argument("--all", action="store_true")
    a = p.parse_args()
    head, crash = read(a.report.read_text())
    kept = Path(os.environ.get("LCS_DEBUG_FILES") or Path.home() / "Library/Developer/LCS Debug Files")
    files = debugging_files([*a.files, kept])
    images, threads = crash["usedImages"], crash["threads"]

    print(f"{head.get('app_name')} {head.get('app_version')} ({head.get('build_version')}), {head.get('os_version')}")
    why = crash.get("exception", {})
    print(f"{why.get('type', '?')} {why.get('signal', '')} {crash.get('termination', {}).get('indicator', '')}".strip())

    shown = [(n, t) for n, t in enumerate(threads) if a.all or t.get("triggered")] or list(enumerate(threads))[:1]
    unknown = set()
    for n, t in shown:
        print(f"\nThread {n} {t.get('queue') or t.get('name') or ''}".rstrip() + (", which crashed" if t.get("triggered") else ""))
        asked = {}
        for f in t["frames"]:
            asked.setdefault(f["imageIndex"], []).append(images[f["imageIndex"]].get("base", 0) + f["imageOffset"])
        said = {}
        for i, addresses in asked.items():
            file = files.get(str(images[i].get("uuid", "")).lower())
            if file:
                ask = server_names if ".names" in file[0] else names
                said[i] = ask(*file, images[i]["base"], addresses)
        for k, f in enumerate(t["frames"]):
            i, image = f["imageIndex"], images[f["imageIndex"]]
            address = image.get("base", 0) + f["imageOffset"]
            name = said.get(i, {}).get(address) or f.get("symbol")
            if not name:
                name = hex(address)
                unknown.add(f"{image.get('name', '?')} {image.get('uuid', '')}")
            print(f"{k:3} {image.get('name', '?'):<28} {name}")
    if unknown:
        print("\nNo names for: " + ", ".join(sorted(unknown)))
        if any(u.startswith(("LCS ", "App ")) for u in unknown):
            sys.exit("The debugging files of this LCS aren't in " + ", ".join(map(str, [*a.files, kept])) + ".")


if __name__ == "__main__":
    main()
