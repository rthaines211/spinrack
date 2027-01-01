#!/usr/bin/env python3
"""trust.py <keychain> <its password> <LCS.app>...   until it is stopped (stand-in.sh --trust).

Lets each of these copies of LCS read what the others keep in that keychain. macOS knows a
copy that has no team of Apple's by its very bytes, so two versions are two apps to it, and the
second would be asked for the keychain's password. LCS saves its login again each time its
server stops, also in the middle of an update, so this looks again and again, and leaves alone
what is right already.
"""
import re
import subprocess
import sys
import time


def run(*args):
    return subprocess.run(args, capture_output=True, text=True, stdin=subprocess.DEVNULL)


chain, password, *apps = sys.argv[1:]
hashes = ["cdhash:" + re.search(r"^CDHash=(\w+)", run("codesign", "-d", "--verbose=4", a).stderr, re.M)[1] for a in apps]
while True:
    for item in run("security", "dump-keychain", "-a", chain).stdout.split("\nkeychain: "):
        named = {k: m[1] for k in ("acct", "svce") if (m := re.search(rf'^ *"{k}"<blob>="(.*)"$', item, re.M))}
        # What an item says of its readers is a property list, as hexadecimal digits.
        if len(named) < 2 or 'class: "genp"' not in item or all(h.encode().hex() in item.lower() for h in hashes):
            continue
        if named["svce"] == "com.ryanhaines.spinrack.server" and not globals().get("seen"): seen = 1; print("DEBUG", hashes, item)
        r = run("security", "set-generic-password-partition-list", "-s", named["svce"], "-a", named["acct"],
                "-S", ",".join(hashes), "-k", password, chain)
        print(time.strftime("%H:%M:%S"), named["svce"], "may be read by all" if r.returncode == 0 else r.stderr, flush=True)
    time.sleep(0.1)
