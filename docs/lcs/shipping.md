# Shipping LCS for other people

How LCS becomes a download, and how installed copies update themselves. Written Dec 23, 2026.

## Where it stands

The app works on Ryan's Macs. These are what it needs before anyone else can install it:

| # | What's missing | State |
|---|---|---|
| 1 | Signed with a Developer ID, hardened runtime, notarized by Apple | Done in the Dec 29 trial: app and disk image `source=Notarized Developer ID` |
| 2 | Updates itself | Done in the Dec 29 trial: build 16 updated itself to 17, and refused a changed file |
| 3 | A disk image to download | `make lcs-trial` made it on Dec 29 |
| 4 | Shows the licenses of its server, the code inside it (unarr is LGPL) and Sparkle | Done: LCS > Licenses |
| 5 | A privacy text that is true for LCS | Done: LCS > Privacy, `PRIVACY.md` |
| 6 | Tried in a Mac account that never had it | Passed on Dec 29: see [Try it](#try-it). Not tried on another Mac |
| 7 | A page to download it from | Built on a branch of the site ([spinrack-site#21](https://github.com/rthaines211/spinrack-site/pull/21)). Merge it after the first release: its button has no file until then |
| 8 | PDFs open quickly in the signed app | Not tried: the server is signed with `Helper.entitlements` since the trial. Run `make lcs-trial` again and open a PDF |

The new look for LCS (#167, #168) is in, first run shows the LCS mark, and a series with no year shows
none. Since December 30 LCS also has an App Store code for SpinRack, folders named in any script are series of
their own, and comics loose in the chosen folder are grouped into series by their names.

**The first release is LCS 1.3.0**, made from this code (Ryan, December 30: "Yes, fix it", to making the newer LCS
the public one). LCS 1.2.0 was built and never published: it could match a series wrongly with no screen to fix it,
and its Licenses page showed only an error.

It doesn't wait for SpinRack 1.3. LCS tells people to tap "Scan the code in LCS", which SpinRack 1.2 has, and an annual's
number goes in `annual_number`, so 1.2 lists it last under its file name and not as a second "#1".

The steps: `make lcs-trial` from `roadmap-next` and the tries below; then `roadmap-next` into `main` in both repos, on
Ryan's yes; then `make lcs-release` and, on his next yes, `make lcs-publish`. Until SpinRack 1.3 is out, `main` is ahead of the
SpinRack in the App Store: a fix for 1.2 starts from `fc2bc8d`, not from `main`. The two share the version in `pubspec.yaml`,
but only LCS needs its build number to go up each time it is published.

Build loop entries (`tools/build-loop/roadmap.md`): 1 to 5 are merged. 6 is merged except ⌘K, which
nobody has built; it isn't needed for a download. 7 is this. 8 (`gutter-server/macapp`) is still
there and comes after 7.

## Once only (Ryan)

Done on Dec 29, 2026, on the Mac mini. Kept for a new Mac.

On the Mac mini, in `~/Projects/gutter`. No session should do these or see what you type.

1. **Developer ID certificate.** Xcode > Settings > Accounts > your team > Manage Certificates >
   **+** > **Developer ID Application**.

   Xcode can answer "This operation can only be performed by the Account Holder" even when you are
   (it did on Dec 29). Then make it on Apple's site: Keychain Access > Certificate Assistant >
   Request a Certificate From a Certificate Authority > Saved to disk; then developer.apple.com/account
   > Certificates > **+** > Developer ID Application, upload that file, download the certificate and
   double-click it.
2. **Notary login.** Make an app-specific password at account.apple.com, then run this and paste
   the password when it asks:

   ```sh
   xcrun notarytool store-credentials spinrack-notary --team-id N5CXCS4RMU
   ```

   It also asks for your Apple Account email: the one that owns the developer team, and the password must
   come from that account. If it first asks for an API key, press Return.

3. **Update key.** Run `make mac` first, which fetches Sparkle. This makes the key and prints its public half:

   ```sh
   build/macos/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_keys
   ```

   Then save a copy of the private half in your password manager and delete the file. Without it,
   a lost Mac means that installed copies can't be updated:

   ```sh
   build/macos/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_keys -x ~/Desktop/lcs-update-key.txt
   ```

The public half goes in `macos/Runner/Info.plist` as `SUPublicEDKey` and is committed. It isn't secret.

## Each release

Before: raise the version in `pubspec.yaml` (LCS and SpinRack share it; the number after `+` must
go up) and write `docs/lcs/releases/<version>.md`. People see it in the update window,
and once after the update LCS shows a short list from it: the lines under a heading that starts with "New" or
"What's new", else the first list (eight at most). So put what an update brings under such a heading.

```sh
make lcs-release-check   # says what's missing
make lcs-release         # tests, builds, signs, notarizes: build/lcs-release/LCS.dmg
make lcs-rehearse        # publishes it to a made-up GitHub on this Mac, and takes it back
make lcs-publish         # asks for the version, then puts it on GitHub for everyone
python3 macos/scripts/check_download.py --expect lcs-v<version>
```

The last one downloads LCS through both site addresses and the update feed, and says GOOD or BAD for
each. Run it again after the site changes. `make lcs-trial` makes the same thing from any branch, and
`make lcs-publish` refuses it.

**Tests come first.** `make lcs-release` runs the server's tests, the app's and the Mac app's before it
builds anything, and stops at the first that fails. It then has the finished app's own server open one comic of
every kind (`scripts/check-server.sh` in the server's repo, which works on any server or LCS.app). Only a trial can
skip the first part: `LCS_SKIP_TESTS=1 make lcs-trial`.

**Which server is inside** is `macos/server-version`: one commit, so the same LCS always has the same
server. `macos/scripts/server-version.sh origin/roadmap-next` changes it; commit the file with the app change
that needs it. A release stops when that commit isn't on the server's `main`, or when
`GUTTER_SERVER_REF` asks for another.

**GitHub is asked first too.** `make lcs-release-check` and `make lcs-release` stop before the build when `gh`
isn't signed in, or its account may not publish in this repo. They make nothing on GitHub.

**A crash can be read later.** `make lcs-publish` first keeps this LCS's debugging files in
`~/Library/Developer/LCS Debug Files/<version> (<build>)`. They can't be made again, so include that folder in
your backup. They name folders of this Mac: never put them on GitHub. With a report that someone sent, or one
from `~/Library/Logs/DiagnosticReports`:

```sh
python3 macos/scripts/read_crash.py LCS-2027-01-20.ips   # where it crashed, with names of functions
```

**The window of LCS.dmg** (arrow, two large icons) is `macos/dmg`, drawn by `tools/make_dmg_window.py` and
packed by `macos/scripts/make-dmg.sh`.

**Size.** Only the Apple silicon half is in the server, without its debug tables. Someone reading a crash
of the server still gets its function names.

After each release, add its library to the server's update tests, so that every later change is
tried on it: build the released server and run, in the server's repo,
`OLD_SERVER=<program> OLD_VERSION=<version> go test ./internal/wholeserver -run MakeOldLibrary`.

## Rehearse it

`make lcs-rehearse` runs the real `publish.sh`, `take-back.sh`, `check_download.py` and `gh` with the
files `make lcs-trial` or `make lcs-release` made. `gh` and `curl` are sent to a small web server on this Mac
(`rehearsal_github.py`), which plays GitHub at `github.localhost`, an address that never leaves the Mac. It has
a login of its own, so yours isn't used, and it fails if anything asked for another address. It takes a few seconds.

What it can't show: how fast the real GitHub changes "latest", and the website's own two addresses.

## Take a release back

```sh
macos/scripts/take-back.sh --check   # says what it would do, changes nothing
make lcs-take-back                   # asks for the version, then does it
```

| Step | What happens | Why |
|---|---|---|
| 1 | The release before it is "latest" again | Downloads and update checks both go to "latest". It's done first, so there is always something to download |
| 2 | The bad release becomes a draft | Only you see a draft. Its files and notes stay, to find out what was wrong |
| 3 | LCS.dmg and the update feed are downloaded, and must be the older ones, byte for byte | GitHub can take a minute, so it looks five times. BAD means look at the releases page |
| 4 | The fixed release starts in a new folder beside this one: branch `lcs-<next version>`, from the bad one's code, with a higher build number and a note that says TODO | Newer unfinished work stays out of the fix. A release with TODO in its note stops |

Then fix it, write the note, bring the branch into `main`, `make lcs-release`, `make lcs-publish`.

- **It can't take LCS back from people who have it.** Sparkle never goes back to an older version. They're offered
  the fixed one when it's out, which is why its build number is higher.
- **The first release has none before it.** Then step 1 stops all downloads, and the site's button leads
  nowhere: take the button off too.
- Run it from a checkout of `roadmap-next` or `main` that has it; which branch doesn't matter.

Someone who has to go back does it by hand, with the copy LCS made of their library before the
update: [docs/GOING-BACK.md](https://github.com/rthaines211/local-comic-server/blob/roadmap-next/docs/GOING-BACK.md)
in the server's repo. From the first version after 1.3.0 on, an older LCS that finds a newer
library stops and changes nothing.

## A test copy

`make lcs-test-copy` builds this commit as "LCS Dev Test" and opens it beside your own LCS, with its own
name, id, port (18090), library, settings and keychain items. `make lcs-test-copy-remove` quits it and deletes all of
that; your comics stay. It never starts at login or updates itself. For a comics folder, run
`macos/scripts/test-copy.sh open <folder>`.

## Try it

Use a new macOS user account on the Mac mini, so nothing touches the real LCS, its keychain or
port 8081. With the real LCS running, the test also shows what a taken port looks like.

1. Download LCS.dmg with a browser in that account (`python3 -m http.server --bind 127.0.0.1 8765`
   in `build/lcs-release`), so macOS treats it as a download.
2. Open it, drag LCS to a new `~/Applications` folder, and open it. macOS asks once and shows no
   "damaged" or "unidentified developer" message.
3. Go through first run with a few comics. Connect an iPad to it and read a page.
4. Quit and open it again: no keychain question, same password.
5. LCS > Licenses lists "LCS server", "LCS server (pdfium)" and "Sparkle", and each opens. LCS > Privacy is about LCS.
   Do this for every build that goes out: the 1.2.0 of Dec 30, 2026 had only an error there, and nobody had looked.
6. **An update:** in one folder run `make lcs-trial` and install that LCS in the test account. Raise the build
   number on a throwaway branch, run `make lcs-trial` again, then `macos/scripts/rehearse.sh --serve`: it publishes
   to the made-up GitHub, keeps serving, and prints the feed's address. In the test account run
   `defaults write com.ryanhaines.spinrack SUFeedURL <that address>`, then Check for Updates. It
   installs, comes back, serves comics, and doesn't ask for the keychain.
   (Sparkle documents that saved address as an old way to set the feed. Sparkle 2.9.6 still read it; 2.10 is untried.)
7. Change one byte of the served LCS.dmg (in `build/lcs-rehearsal/files`) and try again: Sparkle must refuse it. Do this before the
   good update in step 6: once that is installed, nothing newer is offered.

**Passed on Dec 29, 2026**, by hand in a separate "LCS Test" account on the Mac mini, builds 16 and 17:

| Time | Step | Result |
|---|---|---|
| 11:13 AM | 1, 2, 3 | Installed from the disk image and opened |
| 11:14 AM | 3 | A comic opened on the iPad |
| 11:16 AM | 5 | Licenses and Privacy are right |
| 11:20 AM | 4, 7 | Reopening asked no keychain question. The update changed by one byte was refused with an error |
| 11:22 AM | 6 | The good update installed |

Not seen: a taken port, because the real LCS server was off. The rest of the trial (signing, Apple's
check, tests) is in [#165](https://github.com/rthaines211/spinrack/pull/165).

**The real LCS on the Mac mini** is signed with another certificate today. The first Developer ID
build over it can ask for the keychain password once, or need the server's password saved again.
Replace it only after the test account passes, and with Ryan's yes.

## The robot

`macos/robot` does most of "Try it" by itself and keeps a picture of every step. It uses LCS's real settings
and keychain item, so it runs only in a Mac account that never had LCS, and stops in any other.

| Command | What it does |
|---|---|
| `make lcs-robot-start` | Installs the made `LCS.dmg`, chooses a folder of made-up comics, waits for the covers, sees the code, opens a comic |
| `make lcs-robot-update OLD=<older LCS.dmg>` | The same with the older LCS, then uses it, lets it update itself to `build/lcs-release` and compares: comics, places, bookmarks, collections, queues, matches, typed details, password, port. Needs a trial (`make lcs-trial`), whose feed is on this Mac |

Terminal must be allowed under System Settings > Privacy & Security > Accessibility and Screen Recording.

On GitHub's Macs nothing needs to be allowed: **Actions > LCS robot > Run workflow**, from any branch. It runs by
itself when a pull request changes what it walks through. For an update from an older LCS, give it that LCS's
commit and its server's (1.3.0: `8308bbe` and `559d58d`; on January 1, 2027 its update to `roadmap-next` lost nothing). Both get a certificate and an update key made on the spot (`stand-in.sh`), so two things
are only seen with a real release: macOS's own verdict, and that no keychain question comes.

## Watch it

Three jobs on GitHub, free for a public repo. The first two run only once they are on `main`:

- **LCS after a release** (`lcs-after-release.yml`): three clean Macs (macOS 15, 26 and 27) download the new LCS, ask
  macOS whether it would open it, and walk through the first start. One more installs the LCS before it and lets it
  update itself. The pictures are at the bottom of the run.
- **LCS download watch** (`lcs-watch.yml`), every day: the download page's links, the file and the update feed
  answer with the newest version. When they don't, it looks again after five minutes and then opens the issue "LCS can't
  be downloaded or updated", which anyone can see and GitHub mails to Ryan. It closes the issue once all is well.
- The same job writes down how often each version was downloaded and looked for updates, in `lcs-downloads.csv` on the
  branch `lcs-numbers`. `make lcs-downloads` shows it. These are GitHub's own public counts of files: LCS tells
  nobody anything, and nobody can see who it was. Downloads made by these jobs are taken off.

If the alarm comes: run `python3 macos/scripts/check_download.py` on the Mac. BAD at the site only: the site. BAD at
GitHub: see githubstatus.com first, then the release's page. Before anything was ever published they say so and
stay calm. GitHub stops a daily job after 60 days without a change in the repo, and mails about it.
## The two cover extensions

`LCS.app/Contents/PlugIns` holds LCS Cover Thumbnail and LCS Cover Preview, which show a comic's first page in Finder and
Quick Look. `sign-app.sh` signs both with the same Developer ID as the rest and `macos/Covers/Covers.entitlements` (a sandbox:
macOS runs no extension without one), before the app around them, and `check-release.sh` refuses a release without it. They
need no provisioning profile, App ID, app group or other change in the Apple account. Seen working on macOS 15 and 26 in an app
signed for this Mac only; a build signed with the Developer ID and notarized hasn't been tried. In the next `make lcs-trial`:
open LCS once, look at a folder of CBZs as icons, and press Space on one.

A test copy needs none of this: take `Contents/PlugIns` and `NSServices` out before signing it, or it competes with the real LCS.

## Choices made here

- **Signed by the scripts, not by Xcode.** Everyday builds stay as they are and need no team.
- **Built on the Mac mini, not by Woodpecker.** The December 14 spec has Woodpecker build the signed
  feed. Woodpecker runs in Linux containers, which can't sign Mac apps, and it would need a copy of
  the update key. `release.sh` writes the feed on the Mac, where the key already is.
- **GitHub releases hold the download and the feed**, in the app's repo, tagged `lcs-v<version>`.
  The feed address is built into every copy, so it can't depend on the site's domain, which is about
  to change. The app's repo must have no other kind of release marked "latest".
- **The feed is signed too** (`SURequireSignedFeed`), so a stolen GitHub login isn't enough to send
  people an update.
- **LCS asks before it checks for updates by itself.** That's Sparkle's own question, on the second
  launch. It fits the privacy text.
- **Apple silicon only at first.** Flutter 3.41 can't build for both kinds of Mac with Xcode 27 (`GUIDE.md`,
  "Build it"). **Flutter 3.50.4 can** (tried January 1, 2027, on GitHub's Macs with Xcode 27.1): every program in LCS has
  both halves, LCS.app grows from 147 to 189 MB before packing, and the same app went through the first start on an
  Intel Mac (macOS 15) and on macOS 27. macOS 27 itself needs Apple silicon, so this is for older Intel Macs. To switch:
  SpinRack shares the Flutter version, so decide it with SpinRack, not before its 1.3 is out; go through the app
  tests that fail with 3.50 (14 of about 3,470 in one run on Linux); then set `LCS_ARCHS="arm64 x86_64"`, and change "For Macs with Apple silicon" in `release.sh`
  and on the site.
- **Sparkle comes from its own repo through Swift Package Manager**, at one exact version
  (`Runner.xcodeproj` and `Package.resolved` in `Runner.xcworkspace`; the one Xcode also writes in the project is ignored). CocoaPods takes no new versions since December 2, 2026, and Sparkle
  2.10 isn't there. The other Mac plugins still come through CocoaPods, one of them (OrderedSet) from its frozen
  list, which keeps installing. A new Sparkle: change the version in Xcode, run the update try above, commit both files.

## Libraries laid out for Komga or Kavita

- **Komga** (a folder per series) works: LCS makes a series of any folder with comics in it.
- **Kavita** (a series folder with volume or Specials folders inside) works too, from the first
  build after Dec 29, 2026. "Volume 1", "Vol. 1", "v01", "Tome 1", "Season 1" and "Naruto v01"
  inside "Naruto" are volumes of it; "Specials", "Extras", "Omake" and "Artbooks" are its specials.
  - The order is volumes, then loose chapters, then specials.
  - The next scan joins folders an existing library had as separate series. Reading progress,
    bookmarks, queues, collections and matches move along, and no file is moved or renamed.
  - Some folders stay their own series: a year in the name ("Batman Vol. 2 (2011)" inside
    "Batman"), "Annuals" (its comics show as annuals on that series' page), a "Specials" with nothing else beside it, a folder matched to another
    book than the rest or with its own typed-in details, and the same series folder in a second
    library folder.
  - A joined series can't be renamed or organized yet.
  - Two things a device keeps by series don't move to the joined one: comics it downloaded before
    (they still open from Downloads, but the Library doesn't count them offline) and a series' own
    reading direction on the Mac.
  - An older LCS splits the folders again. Progress stays, but matches of those series can be lost,
    so copy the database before going back.

Still to do:

- **Reading progress** from Komga or Kavita is a separate import through their APIs, matched by file name.
