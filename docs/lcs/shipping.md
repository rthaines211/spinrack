# Shipping LCS

How LCS becomes a download, and how installed copies update themselves. Everything a release
needs is here. As it is on January 1, 2027.

| | |
|---|---|
| Out for everyone | Nothing yet. LCS 1.3.0 will be the first |
| 1.3.0 | Made from app `8308bbe` and server `559d58d`, later code on purpose left out. Signed and accepted by Apple in a private trial on Dec 31, 2026. It waits for Ryan's yes. Its code has that day's scripts, without `macos/tool-versions`: run them with `GOTOOLCHAIN=go1.26.12` in front |
| The one after | Everything in `roadmap-next` since then |
| Never | LCS 1.2.0: it could match a series wrongly with no screen to fix it. 1.1.1 was never published either |

**Three things only Ryan says yes to**, each time: what goes into `main`, `make lcs-release` (it sends
the app to Apple), and `make lcs-publish` (it can't be taken back from people who got it).

## A release, step by step

On the Mac mini, in `~/Projects/gutter`, with `~/Projects/gutter-server` beside it.

1. **Say what it is**, in a pull request into `roadmap-next`:
   - `pubspec.yaml`: the version, and the number after `+`, which must go up every time. SpinRack shares both.
   - `docs/lcs/releases/<version>.md`: what is new, in plain words. People see it in the update window.
     After the update LCS shows a short list from it once: the lines under a heading that starts with "New" or
     "What's new", else the first list (eight at most). So put what an update brings under such a heading.
     One line says for which Macs it is, as 1.3.0's does ("a Mac with Apple silicon (M1 or later) and macOS 13
     or later, and SpinRack 1.2 or later"): the finished app and the download page are compared with it.
   - `macos/server-version`: which server is inside. `macos/scripts/server-version.sh origin/roadmap-next` writes it.
2. **Try it**: `make lcs-trial`, then ["Try it"](#try-it) and ["Rehearse it"](#rehearse-it).
3. **To `main`**, on Ryan's yes: the server's repo first, then this one. Then, here:

   ```sh
   git switch main && git pull
   git -C ~/Projects/gutter-server fetch origin
   make lcs-release-check
   ```

   It changes nothing and lists everything that is missing at once. A line that starts with "Note:" is no refusal: read it.
4. **Make it**, on Ryan's yes: `make lcs-release`. It tests, builds, signs, has Apple look twice and writes
   `build/lcs-release/LCS.dmg` with its update feed, and the text for GitHub (`notes.md`): your notes, then the file's
   fingerprint and how anyone can compare it. Nothing is public yet. Who has LCS already is offered it at their next
   check, unless you say otherwise ([How fast it reaches people](#how-fast-it-reaches-people)).
5. **Rehearse it**: `make lcs-rehearse` publishes that file to a made-up GitHub on this Mac and takes it back.
6. **Publish it**, on Ryan's yes: `make lcs-publish` asks for the version, then it's out for everyone.
7. **Look at it from outside**:

   ```sh
   python3 macos/scripts/check_download.py --expect lcs-v<version>   # the links give this file
   ```

8. **The download page**, on Ryan's yes: run `python3 tools/lcs_release.py` in the site's repo, which writes the version, date
   and size, and here `python3 macos/scripts/check_claims.py ../spinrack-site/lcs.html`. It names every line that isn't
   true any more. When the page is live, run it again without a file.
9. **For later**: add this release's library to the server's update tests, so every change is tried on it. Build the
   released server and run, in the server's repo,
   `OLD_SERVER=<program> OLD_VERSION=<version> go test ./internal/wholeserver -run MakeOldLibrary`.

Something is wrong with it: ["Take a release back"](#take-a-release-back).

## How fast it reaches people

| | Who is offered it |
|---|---|
| `make lcs-release` | Everyone, at their next check |
| `make lcs-release REACH=gradual` | A seventh of them each day, for 7 days. For a big change: if it is bad, [take it back](#take-a-release-back) before most have it |
| `make lcs-release REACH=urgent` | Everyone, and nobody can skip it. Only for a fix of something that loses data or lets a stranger in |

The download page and Check for Updates have a gradual one from the first minute. The next releases stay urgent, by
themselves, for anyone who still has an LCS from before the urgent one: the feed holds one release, so it has to say
that. Urgent goes before gradual. The marks are Sparkle's (`criticalUpdate`, `phasedRolloutInterval`), and only
LCS that were updated with Sparkle 2 know them: all of them do. An urgent one waits for people who are reading too.

## What stops a release

`make lcs-release` stops at the first of these, with a sentence that says what to do. Each has a test
(`python3 macos/scripts/test_release.py`, with stand-ins for Apple's, GitHub's and Flutter's tools).

| When | What |
|---|---|
| Before anything | Not the newest `main`, changes that aren't committed, no notes or notes with TODO, notes that don't say for which Macs; a server that isn't on its `main` or needs a newer Go than the file names; no certificate, **two certificates** (set `LCS_SIGN_IDENTITY`), no notary login, another update key; a GitHub account that may not publish; **an update feed that can't be read**, or a build number that isn't higher |
| Testing | The server's tests, the app's or the Mac app's fail. Only a trial can leave them out: `LCS_SKIP_TESTS=1 make lcs-trial` |
| Building | **The build changed files in the repo**; the server was made with another Go than the file says |
| Before Apple gets it | A program in LCS that isn't signed right or can be debugged, no licenses, a server from another commit, a test copy, covers without their sandbox; **the version, build, chip or oldest macOS isn't what the notes promise** (`check-promise.sh`); no debugging files; the finished server can't open one comic of each kind |
| After | Apple says no (its reasons are shown), macOS wouldn't open it, **the update isn't signed** |

`publish.sh` refuses a trial, a file that changed since it was made, and a version that is already out.

## The tools it is made with

`macos/tool-versions` names them exactly: Flutter, Go and Xcode. `make lcs-release-check` says when the Mac has
another one, and each release writes its own in `build/lcs-release/release.env` and at the end of its notes on GitHub.

- **Go is always the one in the file.** The release has Go fetch it (`GOTOOLCHAIN`), whatever is installed, and looks in
  the finished server. On January 1, 2027, Go's own list had 19 known holes in 1.27.2 that 1.26.12 doesn't have.
- **Flutter** is the one GitHub tests with (`FLUTTER_VERSION` in `.github/workflows`; a test keeps them alike). 3.41.9
  repairs a fault with damaged animated PNGs that 3.41.6 has.
- **Xcode** can't be had exactly on GitHub's Macs, so there it's whatever they have.
- Before a release, look for newer ones of what GitHub's monthly update can't do: these three, Sparkle and the pods.

## Worth knowing

**Which server is inside** is `macos/server-version`: one commit, so the same LCS always has the same
server. Commit the file with the app change that needs it. A release stops when `GUTTER_SERVER_REF` asks for another.

**A crash can be read later.** `make lcs-publish` first keeps this LCS's debugging files in
`~/Library/Developer/LCS Debug Files/<version> (<build>)`. They can't be made again, so include that folder in
your backup. They name folders of this Mac: never put them on GitHub. With a report that someone sent, or one
from `~/Library/Logs/DiagnosticReports`:

```sh
python3 macos/scripts/read_crash.py LCS-2027-01-20.ips   # where it crashed, with names of functions
```

**One file under two names.** A release has `LCS.dmg`, which the website and people use, and `LCS-update.dmg`, the same
file byte for byte, which the update feed names. GitHub counts each name by itself, so the count of `LCS.dmg` is new
people. 1.3.0 is made with older scripts: it has only `LCS.dmg`, its feed names that one, and both keep working. The
feed's own address never changes.

**The window of LCS.dmg** (arrow, two large icons) is `macos/dmg`, drawn by `tools/make_dmg_window.py` and
packed by `macos/scripts/make-dmg.sh`.

**Size.** Only the Apple silicon half is in the server, without its debug tables. Someone reading a crash
of the server still gets its function names.

## Once only (Ryan)

Done on Dec 29, 2026, on the Mac mini. Kept for a new Mac, in `~/Projects/gutter`. No session should do these or see what you type.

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
| 3 | LCS.dmg, LCS-update.dmg and the update feed are downloaded, and must be the older ones, byte for byte | GitHub can take a minute, so it looks five times. BAD means look at the releases page |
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
7. Change one byte of the served LCS-update.dmg (in `build/lcs-rehearsal/files`) and try again: Sparkle must refuse it. Do this before the
   good update in step 6: once that is installed, nothing newer is offered.

**Tried so far:** all of it on Dec 29, 2026, by hand in a separate account on the Mac mini, builds 16 and 17, a comic on an iPad
and the changed update included ([#165](https://github.com/rthaines211/spinrack/pull/165)). Since January 1, 2027 the robot does
most of it on GitHub's Macs. **Not tried yet:** how fast PDFs open in a signed build (open one in the next trial), a taken port,
another person's Mac, and an update with Sparkle 2.10 and the real key.

**The real LCS on the Mac mini** is signed with another certificate today. The first Developer ID
build over it can ask for the keychain password once, or need the server's password saved again.
Replace it only after the test account passes, and with Ryan's yes.

## A test copy

`make lcs-test-copy` builds this commit as "LCS Dev Test" and opens it beside your own LCS, with its own
name, id, port (18090), library, settings and keychain items. `make lcs-test-copy-remove` quits it and deletes all of
that; your comics stay. It never starts at login or updates itself. For a comics folder, run
`macos/scripts/test-copy.sh open <folder>`.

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
- The same job writes down how often each version was downloaded, taken as an update, and looked for updates, in `lcs-downloads.csv` on the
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
