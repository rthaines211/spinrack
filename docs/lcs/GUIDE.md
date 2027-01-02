# LCS, the Mac app: the guide

LCS (Local Comic Server) is SpinRack's code built for the Mac, with a comic server inside. What the
two share is in `CLAUDE.md`, at the top of this repo; this is what only LCS has. Each part is short:
read the ones about what you change, and write a new rule in the part it belongs to. A part that no
longer fits on one screen is split in two (`test/lcs_guide_test.dart` says when).

| Part | Look here for |
|---|---|
| [The Mac app](#the-mac-app) | names, ids, versions of macOS, test traps |
| [The helper, its server](#the-helper-its-server) | how the server is built in, started and watched |
| [Comics folders](#comics-folders) | adding, moving, renaming |
| [Drives that go away](#drives-that-go-away) | network shares, ejecting, waiting |
| [The port, and a helper that stops](#the-port-and-a-helper-that-stops) | a busy port, restarts, `problem` |
| [Where things are kept](#where-things-are-kept) | files, the keychain |
| [What macOS keeps from LCS, and a start](#what-macos-keeps-from-lcs-and-a-start) | permissions, the firewall, login items, one copy |
| [Beside a running helper](#beside-a-running-helper) | new comics seen, App Nap, Bonjour |
| [Problems made easy to solve](#problems-made-easy-to-solve) | reports, a full disk, Start Over, file panels, what's new |
| [A good neighbor](#a-good-neighbor) | after a crash, notices, opening comics from Finder, resting while hidden |
| [In Finder and Shortcuts](#in-finder-and-shortcuts) | covers as icons, Add to LCS, three actions, the icon, opening fast |
| [The channel between Swift and Dart](#the-channel-between-swift-and-dart) | `app.spinrack/server`, `MacServer` |
| [Guests, backup and the old LCS](#guests-backup-and-the-old-lcs) | the second password, `-backup`, migration |
| [Icons and the menu bar item](#icons-and-the-menu-bar-item) | the comic house, the panel |
| [LCS for download](#lcs-for-download) | releases, updates, licenses, privacy |
| [The window](#the-window) | pages and what is on |
| [The Inbox and matching](#the-inbox-and-matching) | picking which series it is |
| [Matching, more](#matching-more) | fits, keys, data files, lookups |
| [How it looks](#how-it-looks) | colours, menus of a cover, resizing, boxes |
| [Seen clearly](#seen-clearly) | contrast, the light theme, sharp covers |
| [Settings](#settings) | its six tabs |
| [Series and its Filter panel](#series-and-its-filter-panel) | shelves with nothing on them, filters |
| [The sidebar](#the-sidebar) | its rows, its foot, the rail |
| [The arrows, back and forward](#the-arrows-back-and-forward) | `MacPlace`, `showSeries` |
| [The Server page](#the-server-page) | the sign, Needs attention |
| [The Server page: Read on your iPad](#the-server-page-read-on-your-ipad) | the scan code, networks, Check Connection |
| [The Server page: other ways in](#the-server-page-other-ways-in) | six digits, away from home with Tailscale |
| [The Server page: Folders, Just in](#the-server-page-folders-just-in) | scans, "Why?", what is new |
| [The Server page: more helpful](#the-server-page-more-helpful) | the folded connect card, who reads, words |
| [A key for each device](#a-key-for-each-device) | codes and links that let a device in, Remove… |
| [The menu bar](#the-menu-bar) | each menu and its keys |
| [First run](#first-run) | the steps |
| [A series on the desktop](#a-series-on-the-desktop) | cover, buttons, Covers and Files |
| [Details, and folders that are offline](#details-and-folders-that-are-offline) | Edit Details…, typed fields |
| [At home on the Mac](#at-home-on-the-mac) | window place, Reduce Motion, a damaged mirror |
| [Memory and disk](#memory-and-disk) | what LCS keeps, and for how long |
| [Selecting, typing and sorting](#selecting-typing-and-sorting) | ⌘-click, actions on several |
| [Many series, missing details](#many-series-missing-details) | editing several, the library table, last changes |
| [From other apps, and covers of your own](#from-other-apps-and-covers-of-your-own) | YACReader, ComicRack, reading lists, a dropped picture |
| [A series' page](#a-series-page) | what it remembers, swipes, New stickers |
| [Shelves that suit the reader](#shelves-that-suit-the-reader) | text and cover size, joined series, New Issues, queues |
| [Collections and smart lists](#collections-and-smart-lists) | the editors, dragging, own order |
| [Hidden series](#hidden-series) | not SpinRack's locked series |
| [Stars, and what LCS keeps of a series](#stars-and-what-lcs-keeps-of-a-series) | stars, right to left, how a new iPad starts |
| [The reader: pages](#the-reader-pages) | layouts, pairs, fit |
| [The reader: its own look](#the-reader-its-own-look) | the bar, side panel, Rotate Page, sharp PDFs |
| [The reader: keys, mouse and bars](#the-reader-keys-mouse-and-bars) | keys, clicks, right to left |
| [The reader: what happens around it](#the-reader-what-happens-around-it) | wheel, hidden window, quitting, failed pages |
| [The reader: Handoff](#the-reader-handoff) | the open comic in the iPad's Dock |
| [The reader: a layout per series](#the-reader-a-layout-per-series) | strips, Full zoom, speed |
| [The reader: more that only the Mac has](#the-reader-more-that-only-the-mac-has) | the page menu, page width, what is left out |
| [GitHub's pictures](#githubs-pictures) | `tools/lcs_pictures/` |
| [The clip and pictures of the Mac's reader](#the-clip-and-pictures-of-the-macs-reader) | `tools/lcs_clip/` |
| [Claude](#claude) | the reading server, Connect… |
| [What Claude may change](#what-claude-may-change) | queues and matches |
| [Claude: the login](#claude-the-login) | environment, signing |
| [Build it, and try it apart from the real one](#build-it-and-try-it-apart-from-the-real-one) | `make mac`, Swift tests, a test copy |

## The Mac app

- **macOS** (`macos/`, `com.ryanhaines.spinrack`, product `LCS` (the Mac app is **LCS: Local Comic
  Server**, Ryan's naming of Dec 16 2026; the iOS app is SpinRack; `appName` is `LCS` under `isMac`,
  `macAppFullName` is the window title; the Swift module stays `SpinRack` via `PRODUCT_MODULE_NAME`,
  and the bundle id, keychain service, `app.spinrack/server` channel, `spinrack` username and
  Application Support folder keep the old name), macOS 13+, store flavor, not sandboxed (the helper
  is signed with hardened runtime; the app gets it from `macos/scripts/sign-app.sh` when it's made
  for download), counts as Pro): the app bundles and runs its own Gutter server.
- Read `isMac` (`lib/config/platform.dart`), never `Platform.isMacOS`; `flutter_test_config.dart`
  sets it false so the suite stays iOS.
- `appDataDirectory()` is Application Support on the Mac (else ~/Documents, a TCC prompt) and every
  data path uses it, the drift mirror too (`DriftNativeOptions(databaseDirectory:)`).
- iOS-only channels (`files`, `open_url`) are skipped under `isMac`; `panels` runs on the Mac too
  (see Mac reader).
- The panel model needs macOS 14 (hence a build warning): on macOS 13 `onDevicePanels` is false, the
  model is never loaded and Aa has no ZOOM row (`offersZoom`).
- Gotchas: under XCTest there is no Flutter engine (`AppDelegate.underTest`, guard in
  `MainFlutterWindow.awakeFromNib`; Dart's keychain reads would prompt and hang the test host) and
  the supervisor isn't touched.
- `flutter_secure_storage` uses the legacy keychain (`MacOsOptions(useDataProtectionKeyChain:
  false)`, so no keychain-access-groups entitlement).
- `AppDelegate` must not call super in `applicationDidFinishLaunching`/`applicationWillTerminate`
  (FlutterAppDelegate doesn't implement them; the exception is swallowed and the rest silently
  skipped).

## The helper, its server

- **Helper**: the Xcode phase `macos/scripts/build-helper.sh` builds gutter-server from
  the commit in `macos/server-version` (an app change that needs a newer server changes it too:
  `macos/scripts/server-version.sh origin/roadmap-next`; `GUTTER_SERVER_REF` builds another one to
  try, which a release refuses) of `GUTTER_SERVER_DIR` (default `~/Projects/gutter-server`; it never
  fetches) via `git archive`, never its working tree, for the app's own kinds of Mac and stripped,
  as a CGO binary at `Contents/MacOS/LCS Server` (`helperName`;
  - that is the name in Activity Monitor and firewall questions;
  - `gutter-server` until 1.3, so whatever looks for a running one takes both, `helperNames`),
    signed hardened runtime with only `macos/Runner/Helper.entitlements` (machine code for the
    server's PDF engine;
  - without it PDF pages take 3-40 s);
  - `macos/scripts/check-helper.sh <app>` checks that it has the app's kinds of Mac,
    `codesign --verify --strict` and the `-bookmark`, `-offline`, `-mcp` and `-unpack` flags.
- **Supervisor** (`ServerSupervisor.swift`, `.shared`, started from `AppDelegate`, not Dart): comics
  folders are security-scoped bookmarks (UserDefaults `folderBookmarks`) resolved `.withoutUI,
  .withoutMounting`; a folder that doesn't resolve is passed as `-offline <path>` (the path in its
  bookmark) and the others are served: state `running`/`scanning`, problem `offline`.
- The helper deletes the series of a folder it isn't told about, so an offline folder whose path
  isn't known holds the start (state `offline`), as does having no folder online.

## Comics folders

- **Changed folders** (added, removed, moved, back again) go to the running helper with `PUT
  /library/folders` (`serveChanges`; header `X-LCS-App-Key` = env `LCS_APP_KEY`, which only the app
  knows), once for all of them, so no page or download is cut off.
- It is started again instead when a drive went away (the helper may be stuck on it), before it has
  answered once, or when it doesn't answer 204.
- `addFolders` takes several at once and says what was added, listed and refused (`Picked`;
  `ServerChannel.say` has the words).
- A folder renamed or moved in Finder, or on a renamed drive, is looked for with its bookmark
  (`seek` every `Patience.mind`, `didRenameVolume`) and told as `moved`, or as env `LCS_MOVED` at a
  start, so its series keep their places.
- UserDefaults `folderPaths` keeps each folder's last path beside its bookmark: a damaged bookmark
  is made again (`Drives.repair`), else its folder is served as offline under that path.
- A home folder, a whole disk or a folder of macOS is asked about first (`BroadFolder`).

## Drives that go away

- **Drives** (`Drives.swift`; tests put their own in place): a drive that is gone doesn't fail, it
  makes whoever asks wait, so nothing on the main thread may touch a comics folder: ask through
  `Asking` (`look()` waits 0.25 s at most, then goes on by itself; a drive that says nothing for 12
  s is served as offline).
- Shares are asked now and then (`mind`); a silent one goes offline but stays connected: LCS never
  disconnects a share.
- A lost share is connected again every 3 minutes, and by Reconnect, with the login macOS has saved
  (`NetFSMountURLSync` without a window; LCS never sees the password; addresses in UserDefaults
  `folderShares`).
- A refused login is never tried again by itself (a NAS can lock the Mac out), nor is a drive
  someone ejected.
- Before an eject (`EjectWatch`, `volumeLeaving`) the helper is ended at once and started without
  that folder.
- A folder's `why` in `status()` is `silent`, `login`, `unreachable`, `failed` or `ejected`.
- The times are in `Patience`, so tests can be short.

## The port, and a helper that stops

- Port = UserDefaults `port` (default 8081);
  - a port in use on any of the Mac's addresses (`Ports.free`; the helper would start beside an app
    that has just one of them) → `stopped`, detail names it, `suggestedPort` = next free,
    `portHolder` = the person in whose account another LCS has it, `''` for another LCS, and LCS
    starts by itself once it's free (`mind`);
  - a port the helper itself is refused counts the same and is tried again after a minute;
  - `choosePort` refuses a busy one while the server goes on (`setPort` doesn't look);
  - the supervisor never kills anything but the helper it spawned (the one other kill is the LCS
    migration's user-confirmed `terminate()` of a running LCS app) (SIGTERM, SIGKILL after 3 s,
    synchronous on quit).
- It writes only `port` and `db_path` into `config.yaml` (other keys kept). `writeback_disabled` is
  the server's own, off unless Settings turned it on; the first start of an LCS with that switch
  writes `true` once (`savingAskedKey`). `build-helper.sh` refuses a server without
  `writeback_originals`.
- It passes plain bookmark files as `-bookmark`, `GUTTER_PASSWORD` in the env, restarts a crashed
  helper with backoff (2^n s, max 60), at most five times in a row (then `gaveUp` in `status()`: the
  page offers Restore a Backup… and Copy Diagnostics, and only a restart, a changed setting or a
  drive that comes back tries again), polls `/library/refresh/status` every 5 s;
  - an app without its helper is `problem` `missing`, with a button to the download page
    (`lcsDownloadUrl`);
  - a server that has answered before and then doesn't for 8 polls is restarted as if it had crashed
    (`frozeAt`, a row until OK).
- One that never answered may be updating a big library and is left alone.
- An old helper of a force-quit LCS (`helper.pid`) is waited for, not taken for another app on the
  port.
- Waiting for a helper to end never holds up the window; quitting takes five seconds at most.
- `status()` also carries `problem` (`offline`/`port`/`crash`/`other`; null when the user stopped it
  or there are no folders; `crash` clears when the restarted helper answers a poll or the user
  restarts) and `matchingData` (`localcv_db_path` read from `config.yaml`, its only store; null =
  matching is off).
- The helper exits when the app dies (its parent-death watchdog).

## Where things are kept

- Data in `~/Library/Application Support/SpinRack` (`config.yaml`, `gutter.db`, `helper.log`, which
  the server empties into `helper.log.1` at 4 MB while it runs, with `[app]` lines).
- The helper is built with the app's own version (`gutter-server -version`; `check-helper.sh`
  compares them).
- Password in the login keychain: service `com.ryanhaines.spinrack.server` (UserDefaults
  `keychainService` overrides it), account `GUTTER_PASSWORD`, made only when the item doesn't exist
  (any other read error leaves the server `stopped`, never replaces it), as four words
  (`PasswordWords.swift`; keep that list free of words that are rude or easily misheard); Basic
  username `spinrack` (`macServerUsername`).

## What macOS keeps from LCS, and a start

- **What macOS keeps from LCS**: a folder in `status()` has `denied` (`privacy`: Files & Folders;
  `permissions`: the file system's own; checked again when the app comes to the front), a login item
  that waits for approval is `loginNeedsApproval`, a config.yaml that can't be read is moved to
  `config-unreadable-<date>.yaml` and named in `settingsAside`, and a keychain that won't give the
  password is `problem` `password` (`replacePassword` makes a new one).
- `openSettings` (`MacSettingsPane`) opens the page of System Settings; its addresses aren't
  documented by Apple.
- `macFirewallBlocksProvider` asks about the firewall when the server starts and on coming back to
  the app.
- `macSleepProvider` reads `pmset -g custom` at the same moments (`macSleepOf`): a Mac that sleeps
  while plugged in is a row under Needs attention, until the setting changes or the user says Let It
  Sleep (pref `mac_sleep_is_fine`, forgotten once the setting is right).
- Keep It Awake there, and Settings, General, Sleep (`setKeepAwake`, off by default): an activity
  that stops idle sleep, only while the helper runs and the Mac is plugged in (`BesideServer`).
- The questions macOS asks take their reasons from `Info.plist` (`NS…UsageDescription`).
- **Why the helper stopped**: gutter-server ends its log with `stopped because: <sentence>`
  (`stopreason.go`), and `StopReason.swift` reads that, or knows the older words; give a new
  start-up failure its sentence there.
- **Launch**: started by macOS at login (`AppDelegate.isLoginStart`) there is no window and no Dock
  icon, and Swift pushes nothing to Dart until Dart has asked for `status` once.
- `ApplicationMover` offers the move to Applications before anything else starts.
- Then `OneCopy`: a second LCS in this account (a lock on `lcs.lock` in the support folder, and an
  earlier app with the same bundle id) opens the first one's window and quits.
- `WindowClosedTip` shows once, when the window is first closed.

## Beside a running helper

- **Beside a running helper** (`BesideServer.swift`, stopped by `proc`'s `didSet`): `FolderWatch`
  (FSEvents, without the watch-root flag, which would hold a drive that's being ejected) tells the
  server of new, moved and deleted files with `POST /library/changed`, and the server decides when
  to scan (a few seconds after it goes quiet; never with scans set to by hand);
  - an activity that keeps App Nap off while the Mac may still sleep (`tools/measure_page_times.py`
    compares page times with the window open and closed);
  - and, only with Settings → Server → "Let devices find this Mac by name" on (UserDefaults
    `announced`, **off by default: macOS asks for the local network when an app announces
    something**), a Bonjour service `_lcs-comics._tcp` with nothing in it but the Mac's name and the
    port.
- `lastScan` in `status()` is how the window learns of a scan it didn't start (`macServerProvider`
  then syncs).

## Problems made easy to solve

- **Reports** (`ProblemReport.swift`, Foundation only; `tools/check_problem_tools.sh` runs its tests
  and Start Over's without Xcode): chip, memory, free space, counts and at least 200 log lines, from
  `helper.log.1` too. Use `copyReport(ref)`, never `copyDiagnostics` itself: it
  adds the window's last errors (`AppLogger.trouble`; on the Mac `debugPrint` is logged too, so
  a `catch` that says something on screen must print why). LCS's own log lines
  carry the server's clock (`ProblemReport.stamp`).
- **A full disk** is asked about every minute (`lowSpace`, `DiskSpace`).
- **The keychain**: items get a name people can read (`Keychain.label`; lookups don't use it). A
  ComicVine key that the keychain keeps back is `keyBlocked`.
- **Start Over** (`StartOver.swift`): the window sets `startOverAsked` and LCS opens again;
  `main.swift` then moves everything to `Before Starting Over/<date>` before anything is opened, and
  puts it back when that fails. A file or setting that should outlive it must be named in
  `StartOver`, as the devices' own keys are (`device_keys.json`).
- **File panels** go through `FilePanel.show`: a sheet on the window, one at a time. A menu item
  that opens something else calls `cancelFilePanel` first (`inFront` in `mac_menus.dart`).
- **What's new** (`whats_new.dart`): `build-helper.sh` puts `docs/lcs/releases/<version>.md` in the
  app, and `WhatsNewOnce` shows its list once per newer version (pref `mac_whats_new_seen`), never
  at a first run. A waiting update is `update` in the status the channel sends (from `Updater`, not
  the supervisor), one line on the Server page.

## A good neighbor

- **A good neighbor on the Mac** (`macos/RunnerTests/NeighborTests.swift`): **Crash**: the helper
  opens LCS again when the app died without quitting (env `LCS_REOPEN`, `Reopening.swift`;
  `--reopened`, no window unless one was open; not after the third time in ten minutes; Force Quit
  looks like a crash).
- **Notifications** (`Notices.swift` holds the rules, pure; `Notifier.swift` shows them): a folder
  away for ten minutes or a server that keeps stopping, once per problem, never for an ejected drive
  or a stop someone asked for; and new comics after a scan, one for all, with up to three covers
  (`GET /library/arrived`).
- Two switches in Settings → General; macOS is asked for permission at the first one.
- **Opened comics** (`openComicFile`): a comic file double-clicked or dropped on LCS opens in the
  reader without a folder or a server.
- The helper's `-unpack` writes its pages where a download's would be (`opened-<hash>`,
  `isOpenedComic`), the reader is in private reading, nothing of it goes to the server or the
  mirror, and `openedNow` keeps the launch sweep off it.
- One that is in the library opens there.
- `LCS_COMIC_RANK` is `None` but in a real release (`Alternate`), so no build of ours offers itself
  for anyone's comics.
- **Out of sight**: `ServerSupervisor.sees` knows whether the window or the panel is looked at; if
  not, both its checks run every 30 s, and Dart's own timers stop (`macWindowSeen`).
- A new timer must ask one of them; `tools/measure_wakeups.py` measures it.
- **Dock**: `keepDockIcon` keeps LCS a regular app with its window closed.
- **Time Machine**: `OutOfBackups` leaves out `covers` and `downloads`; a new folder of things that
  can be made again goes there.
- **iCloud**: `cloud_folders` in the scan's status are folders with comics that are only in the
  cloud; the server never downloads them.

## In Finder and Shortcuts

- **Covers** (`macos/RunnerTests/FinderTests.swift`): two Quick Look extensions in `macos/Covers`
  (`CoverThumbnail` and `CoverPreview`, sandboxed, no Pods, in `Contents/PlugIns`) show a CBZ's first
  page as its icon and in Quick Look. CBZ only.
- `ComicCover.swift` is the Swift twin of the server's page order (`archive/cbz.go`,
  `pageorder.go`): change them together.
- macOS knows the extensions once LCS has been opened, and asks them only for the types in their
  `Info.plist`: a new name for CBZ in `Runner/Info.plist` goes there too.
- **Add to LCS** in Finder's menu is a Mac service (`NSServices`, `FolderService.swift`). Only a real
  release offers it (`LCS_FOLDER_TYPE` follows `LCS_COMIC_RANK`), or a build of ours would take the
  click from the LCS someone uses.
- **Shortcuts** (`ShortcutActions.swift`): Start Comic Server, Stop Comic Server, Scan Comics Folders.
  What they answer is written there.
- **The icon**: macOS 26 draws it from `Runner/AppIcon.icon`, in every look and size, and Xcode 26
  makes the one for older macOS from it too. Xcode fills shapes and ignores strokes, so
  `tools/make_lcs_icons.py` writes lines as bars.
- **Opening**: what the first page doesn't need goes in `whenMacUsable` (Dart) or
  `AppDelegate.afterOpening` (Swift). helper.log says how long each start took (`LaunchClock`);
  `tools/measure_launch.sh` measures cold and warm.
- **Panel finder**: `PanelFinderTests` runs the real model on the sample comic and compares its boxes
  with the panels as measured on the pages.

## The channel between Swift and Dart

- **Channel** `app.spinrack/server` (`ServerChannel.swift`): `status`, `setAnnounced`, `start`,
  `stop`, `restart`, `retry` (every offline folder: connects its share and looks again),
  `reconnect`, `connectInFinder` (Finder asks for the login), `dismissFroze`, `addFolders` (`paths`,
  no panel), `takeDrops`, `sleepSettings`, `chooseCopiesFolder`, `showNetwork` (Finder's Network window), `addFolder` (folder panel, null
  on cancel;
  - `listed` = the picked folders that were here already, `refused` = title and text when some
    couldn't be added), `removeFolder`, `setPort`, `setPassword`, `setLaunchAtLogin`
    (`SMAppService`), `showLogs`, `chooseMatchingData` (file panel, SQLite header checked, cancel is
    a no-op), `clearMatchingData` (both can fail with a message to show), `startOver`,
    `showStartOverCopies`, `cancelFilePanel` and `copyDiagnostics`
    (`ServerSupervisor.diagnostics()`, secrets blanked by `redact`, and folders, drives, people and
    addresses named by `ReportNames.swift` as `‹folder 1›`, `‹name›`: a line that says a path or a
    name another way needs a case there; `tools/check_report_names.sh`);
  - every change is pushed back as `status`.
- Dart: `MacServer` (`lib/services/mac_server.dart`) behind `macServerClientProvider`, never
  `MacServer()` (a second instance steals the channel's one handler);
  - `macServerProvider` always shows this Mac's own server: the first status selects its source
    (`findMacOwnSource`, id in pref `mac_own_source_id`; added when the saved ones are all other
    servers) and while the server is up the source follows its port and password
    (`followLocalServer`).
- Other saved servers are never edited or removed, only not shown.
- Whenever the server isn't up, and at launch before the first status, that source carries no login
  (`withoutLogin`): another app can take the port and must not be sent the password.

## Guests, backup and the old LCS

- **Guests**: a second password (keychain account `GUTTER_GUEST_PASSWORD`, passed as that env var;
  never the same as the full one) that reads and gets 405 for every change; the server decides
  (`server/guest.go`, an allowlist).
- **Backup** (`LibraryBackup.swift`, `BackupRow` in Settings → Advanced): the helper does it in a
  run of its own, `-backup <file>` also while serving, `-restore <file>` with the server stopped and
  `restoring` holding every start; its one line of output is shown as it is, so write those
  sentences in the server's `backup.go`.
- **Copies on another disk** (`CopiesRow`): the folder that gets the nightly copies too, kept by the
  server (`GET` and `PUT /library/copies`), which makes the first copy before it answers and says
  itself when the disk is gone; no row with an older server.
- Restoring keeps the replaced library in `db-backups` and, unless unticked, reading places newer
  than the backup's.
- `LCS_APP=1` in the helper's environment turns `/_admin` into a page that says where things are in
  the app: a new page there that the app lacks has to be let through in the server's
  `admin.Register`.
- **LCS migration** (`LCSMigration.swift`, once, before the first start): with no folders and an old
  LCS install (`folder.bookmark`/`config.yaml` in its container or `~/Library/Application
  Support/Gutter`), asks to quit the older LCS menu bar app (gutter-server's `macapp`, bundle
  `com.ryanhaines.gutter.server`; "Not Now" asks next launch), imports folder, port and password
  (keychain `com.ryanhaines.gutter.server`), not the DB (the server rescans), then sets
  `migratedFromLCS`;
  - it never mounts, so an offline old folder sets `lcsFolderPending` and later launches retry just
    the folder;
  - it stays (looked at Jan 1, 2027): no release ever had that older app, but its code is on the
    server repo's public `main`, so somebody could have built it, and nobody can show that none did.

## Icons and the menu bar item

- **Icons**: the Mac app has its own mark, the comic house (Ryan's pick, Dec 16 2026), not the
  SpinRack rack: `tools/make_lcs_icons.py` writes `assets/brand/lcs-*.svg`, the macOS `AppIcon` set
  and the `MenuBarIcon` template image (dimmed only when stopped without a `problem`; while
  `problem` is set, `StatusMenu.icon(warning:)` draws a triangle beside the mark);
  - change them only through it (`LcsMark`, the sidebar's, is the same drawing in Dart).
- **Menu bar** (`StatusMenu.swift` is the item and its icon): a click opens `MenuPanel` (SwiftUI, in
  `StatusPanel`, an `NSPanel` that takes the keyboard without bringing LCS forward): the window's
  sign with Start/Stop/Retry/Use Port, tabs Shop, Devices and Folders, a … menu (Copy Server
  Address, Show Logs, Check for Updates…, About LCS), Open LCS, Settings…, Quit.
- `PanelFacts.swift` makes every word and number and `ShopPalette.swift` repeats `ShopColors` (both
  Foundation only, `MenuPanelTests`; `menu_panel_words_test.dart` keeps them equal to the window's):
  change the words and colours on both sides.
- `MenuPanelModel` asks the server `GET /now` (who reads what, by saved progress, so never a comic
  in private reading) every 4 s while open.
- A button that opens a place in the window sends `open` on the channel, and `openAsked`
  (`mac_menus.dart`) goes there;
  - closing the window keeps the server running (accessory policy, no Dock icon; reopen shows it);
  - quitting stops it, so `AppDelegate.applicationShouldTerminate` asks first while it serves, but
    never when the quit comes as an Apple event (logging out, a Sparkle update, a script's `quit
    app`, the Dock), which must not be held up;
  - folders opened with the app become comics folders.

## LCS for download

- **LCS for download** (`docs/lcs/shipping.md`): `make lcs-release-check`, `lcs-trial`,
  `lcs-release`, `lcs-publish` run `macos/scripts/release.sh` (the server's, the app's and the Mac
  app's tests first) and `publish.sh`; `python3 macos/scripts/test_release.py` tests them with
  stand-in tools on any OS.
- `check-promise.sh` compares a built app with its release notes (version, chip, oldest macOS),
  `check_claims.py` the download page with the app, and `macos/tool-versions` names the tools.
- `lcs-rehearse` publishes and takes back on a made-up GitHub on the Mac (`rehearse.sh`; only
  `github.sh` says where GitHub is), and `lcs-take-back` takes a bad release down and starts the
  fixed one.
- `debug-files.sh` keeps what `read_crash.py` needs to name the functions in a crash report;
  `build-helper.sh` leaves the server's (`LCS Server.names`) beside the app. They stay on the Mac.
- `macos/robot` walks LCS through its first start and an update on a clean Mac (`lcs-robot.yml`, and
  `lcs-after-release.yml` for a real release). It finds things by the words on screen: change a word of
  the first run and `start.sh` needs it too.
- `watch_download.py` checks the public download every day and counts it (`lcs-watch.yml`).
- Everyday builds aren't affected.
- **Updates**: `Updater.swift` (Sparkle, the one Swift package in `Runner.xcodeproj`; the
  other plugins are pods) starts only when `SUPublicEDKey` in `Info.plist`
  holds a key; the private half is Ryan's, in his keychain.
- The feed (`SUFeedURL`) is an asset of the latest GitHub release, so this repo must have no other
  release marked latest, and the address can't change once people have LCS.
- Sparkle compares the build number (after `+` in `pubspec.yaml`, shared with SpinRack).
- A waiting update shows in the menu bar item.
- Sparkle's "Check for updates automatically?" waits until first run is done (`mayAskToCheck`).
- **An update waits** (`UpdateHold.swift`): Sparkle asks before it restarts LCS, and `hold` lets it
  go on only once `GET /now` says it isn't `busy` (a page went to another device in the last 3
  minutes, or a scan runs), asked every 15 s.
  It says why once, with Update Now; Check for Updates… asks that again while it waits.
- **Licenses**: `build-helper.sh` runs `bundled-licenses.sh`, which writes
  `Resources/bundled-licenses.txt` (server, its Go modules, Sparkle) for LCS → Licenses
  (`bundled_licenses.dart`); a module without a license file stops the build, and so does a license
  that isn't UTF-8 (`check-release.sh` looks again): one Latin-1 "©" once left that page with only
  an error.
- **A new font, picture, sound, comic or model** goes in `NOTICE` with who made it and its license,
  read at its source (`test/notice_test.dart` fails until then); someone else's also in the app's
  own list (`assets/licenses.txt`, or `main.dart`).
- `bundledLicenses` never throws, because Flutter's page shows an error instead of the whole list.
- **Privacy**: LCS has its own text, `macPrivacyPolicyText`, also in `PRIVACY.md`; a new thing that
  goes online belongs in it.

## The window

- **Desktop (Mac)**: `LayoutBreakpoint.isDesktop` (`isMac` && width >= 900; the window's minimum is
  960×640, so narrower only in a full-screen split, which falls back to the rail).
- `libraryFeaturesProvider` = `gutterFeaturesProvider || (isMac && isCustomSourceProvider)` turns on
  Review (labelled **Inbox** on the Mac), Arcs, Creators and the review count for an LCS source;
  push, Remote and the other personal-only features stay on `gutterFeaturesProvider`.
- The window is server-first (`docs/adr/0001-*`, words in `GLOSSARY.md`): it opens on **Server**
  (`homeDestination`: `NavDestination.server` on the Mac, `read` elsewhere; hidden destinations land
  there) and has only Server, Inbox and Series (`macHiddenDestinations` hides the rest; Settings is
  a panel, from the sidebar's foot or ⌘,).

## The Inbox and matching

- **Inbox** shows only while matching is on (`macMatchingProvider`: a ComicVine key,
  `macHasKeyProvider`, or `matchingData`), so also not before the first status:
  `hiddenDestinationsProvider` is the one test for it (sidebar, rail, Go menu, review count, "Not
  matched yet.", scan banner), and nothing fetches the review queue while it's hidden.
- **Matching** (`docs/superpowers/specs/2026-12-30-lcs-pick-a-match-design.md`): the Inbox on the
  Mac is `MacInbox` (`mac_inbox.dart`, a list with the choices beside it; `ReviewScreen` hands over
  to it), and a series page's Change Match…/Find a Match… opens `showMatchPanel`; both use
  `MatchPicker` (`match_picker.dart`), which searches on Return, not per key, because ComicVine
  allows about 200 lookups an hour.
- The Inbox lists clear ones first, then unsure ones, then those with nothing found, has a search
  above twenty, and works by keyboard (`_onKey`: arrows, 1–9 pick, 0 No Match, S Keep Separate),
  whenever nobody types: its own `FocusNode` gets the focus back after each decision, and a decided
  series leaves the list at once (`_decided`), so a second key can't decide it again.
- The server orders the choices and says when the first is clearly ahead (`VolumeHit.likely`, the
  only one with the main button; `enrichment/fit.go`).
- Every change goes through `changeMatch`, which offers Undo.
- With a data file and a key (`macBothProvider`) the picker shows ComicVine's newer series under the
  file's (`searchOnlineVolumes`), and with nothing found it offers Type the Details….

## Matching, more

- A choice says how many of the reader's issues it fits (`VolumeHit.fitLine`; nothing while LCS
  doesn't have its list) and two lines of what it's about.
- **Pick Issue…** in one comic's menu (`pick_issue.dart`, `/comics/{id}/match`; only where
  `DetailSources.canPick`) says which published issue it is, over any match of its series, with
  Undo.
- A series' page also names other folders with the same match (`DetailSources.sameAs`) and offers
  the match's own name once (`offeredName`, `/series/{id}/match-name`).
- "Matched by LCS" in the Inbox (`matchedByItselfProvider`, `/review/matched`) lists what no one has
  looked at.
- `keyCardProvider` is Series' card about the key: only without a key and while a series has no
  writer, until it's closed.
- Guesses LCS is nearly sure of (`ReviewItem.likely`, the server decides) can be accepted together:
  `showAcceptLikely` (`accept_likely.dart`) sends them 25 at a time to `/review/accept`, exactly as
  shown, and its Undo takes back the ones that were done.
- The Inbox's line says what holds the ComicVine lookups up and until when (`macLookupsProvider`).
- A matching data file the server can't read is `macDataFileProvider`: the panel and the Inbox then
  show `DataFileProblem` (Choose Again…) instead of the key form, and Settings names the file.
- Every form that takes a ComicVine key (`MatchKeyForm`, `ComicVineKeyDialog`, first run) goes
  through `VineKeySaver`, which asks ComicVine first (`checkComicVineKey`, logs nothing: the key is
  in the address) and never saves a refused one.
- `macLookupsProvider` (`/enrichment/status`) says how far the lookups are and that a saved key was
  refused, for the Server page and Settings.
- Server side: `/review*` works from a key alone or from the matching data
  (`server/admin/series_match.go` in gutter-server).

## How it looks

- **Look**: comic shop, design in `docs/superpowers/specs/2026-12-23-lcs-comic-shop-design.md`.
- Colours come from `ShopColors.watch(ref, context)` (`lib/config/shop_colors.dart`; the sign and
  buttons are the accent darkened or lightened until text reads, tested for every preset) and parts
  from `lib/widgets/shop_parts.dart` (`ShopHeading`, `ShopCard`, `ShopButton`, `ShopPopup`,
  `showShopMenu`, `ShelfItem`, `ShelfCover`: whole covers, never cropped); don't hardcode either.
- **Menus of a cover, a file or a row** go through `ShopMenuTarget`, never `onSecondaryTap`:
  right-click, Control-click (Flutter sends that as a plain click), ⌃Return or ⇧F10, and a "Menu for
  …" button only VoiceOver sees.
- Nor does it pass on tooltips: `MacWidgetsBinding` (`mac_semantics.dart`) names a button that is only
  an icon by its tooltip.
- On the Mac Flutter 3.41 tells VoiceOver of taps only: hints, custom actions and long presses never
  reach it, so what matters goes in a label or a button.
- **Resizing**: covers on shelves are a `ShelfGrid` (`lib/widgets/shelf_grid.dart`, a sliver): a
  width change only lays out and paints, the comics at the top stay there (`_RenderShelves` corrects
  the scroll in the same frame), and a change in how many fit across glides (`_Motion`).
- A desktop page's build must not ask `MediaQuery` for the window's size, or it is built again for
  every point the window is dragged: `LayoutBreakpoint.isDesktop`/`isTablet` go through
  `MacWindowClass`, which only tells of a crossing, and what needs a width uses a `LayoutBuilder` as
  low down as it can.
- Dialogs go through `lib/widgets/shop_dialog.dart` (`showShopDialog`, `showShopPanel` for what the
  iPad shows as a bottom sheet, `confirmShop`): centred on the page beside the sidebar, not on the
  window (`overWindow` for one over Settings or the reader).
- They put `shopTheme` (`lib/config/shop_theme.dart`) over their contents, so a `FilledButton` in a
  box is LCS's main button and a `TextButton` a plain one: don't style those there.
- A box the iPad's old look has too goes through `showBox` with `boxAction`.
- The dark theme on the Mac is `Scheme.macInk` (shown as Ink, saved as `oledBlack`); Automatic is
  Sepia Paper or Ink with macOS, in the menu bar panel too (`ShopPalette`).
- `MacTitleBar` tells `MainFlutterWindow.swift` (`app.spinrack/window`, `titleBar`) which colours to
  paint the title bar: ink above the sidebar, the page's colour above the rest, black in the reader;
  content still starts below the bar.

## Seen clearly

- **Seen clearly on the Mac** (`test/mac/clearer_test.dart`; `PICTURES=<folder>` saves what each
  part looks like): the light theme is `Scheme.macPaper`, not the iPad's `sepiaPaper` (saved under
  the same name), and both Mac themes have `firmed`, used while the Mac's Increase Contrast is on
  (`macIncreaseContrastProvider`; `followMacDisplay` hears it, Reduce Motion and the closed window
  over `app.spinrack/window`).
- Words are at least 4.5:1 and what can be used has an outline of 3:1 (`ShopColors.buttonBorder`): a
  new color goes in `ShopColors` with its firm value, in `ShopPalette` too, and never as `t2` made
  see-through.
- `lcsTheme` is over the whole app, so a plain `SnackBar(content:)` is already LCS's small note and
  a text box, check box or `OutlinedButton` already has its outline: don't style them at a call
  site.
- A button that can't be used is flat (`well`), not half as strong.
- `MacTitleBar` dims the strip behind the window buttons with any route that has a barrier.
- An error from a stream goes on a page by `hasError`, not `when`: that shows loading while Riverpod
  tries again, for half a minute.

## Settings

- **Settings** (`MacSettingsScreen`, not the iPad's `SettingsScreen`; it opens on the tab it was
  left on, or a link's: `openMacSettings(context, section:)`, `settingsSectionProvider`;
  `macSettingsRoute`, a panel over the window with one tab per section; Esc, ⌘W, Close or a click
  outside closes it; it hangs from a fixed top, so the tabs stay put while a section's height
  changes): General (login item, theme, accent, updates),
  - Server (password, guest password, port; the dialog warns that every device needs the new value,
    and `showScanCode(changed:)` opens after it, as after Use port under Needs attention),
  - Metadata (ComicVine key, "Editions in" via `/admin/language`, which an older server lacks and
    then isn't shown, scan schedule and quiet hours via `/admin/scan/schedule`, `''` = by
    hand and sent as `off`, only while the server is up; "Save details in the comics", below),
  - Claude (reading server, Connect; see Claude), Reader (layout, direction),
  - Advanced (backup, matching data, disk space via `/library/storage`, logs, diagnostics).
- "Save details in the comics" (`save_details.dart`) is off until `askSaving` said what it does, how
  many comics wait and what changes in one. Turning it on always sends `keep_originals`, so each
  comic is first kept in `.lcs-originals` in its library folder. `savingStateProvider` asks again
  by itself while comics are being written. A line that promises the files stay as they are goes
  through `matchLeavesAlone`.

## Series and its Filter panel

- Series has no "On iPad" view on the Mac, offline included (`_onConnectivity`).
- With nothing to list, `SeriesEmpty` names what hides the comics and clears it; a scan that found
  nothing shows `NoComicsFound` (first run too): the file types, Scan Again, Show in Finder.
- On the Mac the one `ScanBanner` is in `AppShell`, over every page but Server, which says it
  itself; a second one would sync twice.
- The Filter panel is the Mac's own (`MacFilterPanel`, `mac_filter_panel.dart`; `FacetPickerSheet`
  and `SmartFilterEditorSheet` are the iPad's only): several names per kind
  (`LibraryFilter.valuesOf`, any of them fits), counts that leave out the kind's own ticks, a range
  of years or a decade as one filter (`chipCount`), every name built as it scrolls, one kind open at
  a time.
- It replaces the pill row, the A–Z index and the publisher grouping, which only the iPad and a
  narrow window have.

## The sidebar

- `DesktopSidebar` (`sidebarVisibleProvider`, pref `mac_sidebar`): the back and forward arrows and
  Hide Sidebar,
  - then Server (state dot, `macServerColor`), Inbox, Series, In Progress, Unread,
  - Read (counts from `allSeriesProvider`, unfiltered; a series with only a half-read issue is In
    Progress, not Unread: `Series.started`, which the mirror sets. The server's smart-list status
    rule says the same. The server answers a smart list's rules; on the Mac
    `shownSmartFilterProvider` then applies Sort, Filter and Search to it, and `_followReading` asks
    again after `progressSavedProvider` or a sync),
  - then Collections (right-click: Edit…, Lend for a Week…, Delete…) and Smart Lists (right-click: Edit…, Delete…),
    both always there with a + (dimmed while the server is off), then a foot that never scrolls
    (`_foot`: iPad and iPhone, Settings, About LCS, Quit LCS…).
- The menu bar has those too and both call `mac_actions.dart`, so put a new one there.
- Hidden, or in a window under 900, it is `DesktopRail` (ink, icons): the same places and foot,
  never nothing; `macSidebarWidth` gives the width of whichever shows.
- `DesktopSide` slides one into the other, and the title bar follows `macInkWidth`.

## The arrows, back and forward

- **Arrows**: `macHistoryProvider` follows `macPlaceProvider` (page, view, filters, search, open
  series; not the sort), so anything new that changes where the window is belongs in `MacPlace`, and
  no call site records a step.
- Filters and typing change the shelves you're on without a step, closing a series is a step back,
  and places that are gone are passed over.
- Every Series row goes through `showSeries`, which also closes an open series and drops the search
  and every filter, so each view opens whole.
- Each view starts at its top; the arrows go back to where one was left (`LibraryScreen._onPlace`,
  `MacHistoryNotifier.returnedTo`).
- The sort is kept over a restart (pref `mac_series_sort`, Mac only).

## The Server page

- **Server page** (`MacServerScreen`): the hanging sign (Open, Opening or Closed; VoiceOver hears
  "Server running") with Start/Stop/Restart, series count and last scan (`lastScanProvider`; the
  server forgets it on a restart, so it's kept in pref `mac_last_scan`),
- Needs attention (pure `serverProblems`: offline folders, port in use, crash, other stops, series
  to review; absent when empty),

## The Server page: Read on your iPad

- Read on your iPad (`ConnectDevice`, `lib/widgets/connect_device.dart`, also the first-run step and
  LCS → Show Scan Code…: scan code, address, password;
  - the user picks a code with the password, the default, or the address only
    (`passwordInCodeProvider`, pref `mac_code_has_password`);
  - one with the password isn't made until Show Code and hides after 2 minutes or when another page
    opens;
  - Get SpinRack swaps it for the App Store's code (`GetSpinRack`, `get_spinrack.dart`:
    `spinRackStoreUrl`, with LCS's campaign tag and Ryan's provider token for App Store Connect, and
    `spinRackMinimumOS`, what the version *in the store* runs on: change it once a new one is live),
    so only one code is ever on screen;
  - while the server can't be reached it says where the code will be, with Start Server or Add
    Folder…, or the reason it can't start with its button (`ServerProblemRow`,
    `lib/widgets/server_problem.dart`; the Server page has those in Needs attention instead);
  - on several networks the user picks one by name (`MacNetwork`; Swift keeps the pick in
    UserDefaults `network` and puts it first in `urls`; read `MacServerStatus.address`, never
    `urls`; the one this Mac goes online with comes first and VPNs last; after them all the Mac's
    own name, `http://<name>.local:<port>`, `lasting`, which goes on working when the router gives
    the Mac a new number, and is only used once picked: a SpinRack that connected by number and is
    given another address loses its downloads before 1.3. This Mac itself asks `numericAddress`,
    because looking up a `.local` name makes macOS ask for the local network), and the addresses
    follow the Mac's networks without a restart;
  - Check Connection (`connection_check.dart`) tries this Mac's own address and password, asks macOS
    about its firewall and names the first fault;
  - Can't connect? under the code lists the usual causes;
  - above it the devices that have connected, from `connectedDevicesProvider` (`GET /devices/seen`,
    asked every 4 s only while `ConnectDevice` is on screen; SpinRacks only, not this window, Claude
    or a browser), and the first-run step's heading turns to Connected;
  - SpinRack sends LCS its kind of device in `X-Device-Name`, `LayoutBreakpoint.deviceName`, never
    the owner's name for it; older ones show as SpinRack),

## The Server page: other ways in

`lib/widgets/other_ways_in.dart`, two links under the scan code. Needs the server of
local-comic-server PR 130.

- **No camera?** (`SixDigits`): digits the server makes (`POST /devices/code`) and its own page
  `/connect` takes. That page gives a key, so it works with every SpinRack.
  - They work once, for five minutes, for five wrong tries in all, and only while the panel is open
    (closing it is `DELETE`). The server holds all of that, not the panel.
  - Never log them or put them in a picture.
- **Away from Home** (`AwayFromHome`): with Tailscale on this Mac, its address and a code with a key
  of its own; without, how to get it.
  - `MacNetwork.tailscale` is a `utun` tunnel with an address in 100.64.0.0/10. A few other VPNs
    look the same, and the address works for those too.
  - It only looks. It changes no network, no Tailscale setting, and not the address in use
    (`useNetwork`), because a SpinRack before 1.3 loses its downloads with another address.
  - What a Mac can't see (Tailscale on the iPad, its rules) is said there: keep that line true.

## The Server page: Folders, Just in

- Folders (Scan Now, series per folder, a … menu whose Remove… asks first;
  - the server scans by itself only while its library is empty, so `MacServerNotifier` starts a scan
    when the folders differ from pref `mac_scanned_folders`, which is what makes a removed folder's
    series leave and an added one's appear;
  - removing the only folder stops the server, so those series stay until another is added;
  - a line under the folders says how many folders of annuals are shown inside other series,
    `tucked_annuals` in the scan status, and so does the problem report;
  - under them also what the last scan found, `scanFoundLine` in `scan_report.dart`;
  - a folder without series has "Why?", and "Why isn't a comic here?" opens a file panel
    (`chooseComic`): both show the server's own sentence from `GET /library/why`, so new reasons are
    written there;
  - "Check Every Page…" (`page_check.dart`, `/library/check`) has the server read every comic to the
    end, and what it finds joins the comics that can't be read in full;
  - folders the last scan skipped are under Needs attention),
- Just in (`justInProvider`: a series goes by when it came or by its newest issue, whichever is
  later, and a sticker says which issue, "#12" or "3 new"; an issue's `added_at` is there only when
  LCS first saw it after its first scan; a click opens the series through `desktopSeriesProvider`).
- With a folder offline the others are still served, and the page says so.

## The Server page: more helpful

- **The Server page, more helpful** (LCS tasks 173 to 236;
  `test/screens/mac_server_screen_test.dart`, `test/config/server_page_words_test.dart`): the
  connect card folds to one line once a device has read from this Mac (`connectFoldedProvider`, pref
  `mac_connect_folded`; it never folds while it is in use), and each device says what it read last
  (`SeenDevice.read` from `GET /now`, `lastReadLine`).
- A code with the password also carries the Mac's name (`macName` in `status()`,
  `serverCodeText(name:)`), which SpinRack then calls the server; the plain address has no room for
  one.
- A click on the code shows it large.
- **Stop** asks first while someone reads (`stopServer` in `mac_actions.dart`, `readingNow`;
  `MenuPanelModel` for the panel, same words in `PanelWords.stopQuestion`): a new Stop goes through
  those.
- **Scans**: Stop Scan (`DELETE /library/refresh`), Scan This Folder (`?folder=`, `FolderScan`) and
  "Next scan 7:12 PM."
- (`nextScanLine`; shows nothing with an LCS that doesn't say) need the server of local-comic-server
  PR 119.
- **Why it isn't open**: `portApp` names the app that has the port (`Ports.listener`, from macOS's
  `lsof`), `slowStart` says why a server that has been starting for a minute (`patience.slowStart`)
  is still busy, and an offline folder has `offlineSince` and `lastSeen` (`FolderTimes`).
- Paths shown go through `PathText`, numbers through `thousands`, and copy buttons are `CopyButton`.
- **Settings**: a password under 6 letters is warned about once, then taken ("Use It Anyway"), and
  Suggest One asks Swift for words (`suggestPassword`).
- **A new device** is a notification (`DeviceNotices`, switch `notifyNewDevices`): the devices of
  the first look count as known, and nothing is said while the window is looked at.

## A key for each device

Needs the server of local-comic-server PR 124.

- A code or link that lets a device in holds a key made for it (`ApiClient.makeDeviceKey`,
  `POST /devices/keys`) in the place of the password, so every SpinRack can use it.
- A 404 (an older server) puts the password in the code; any other trouble shows Try Again, never
  the password.
- The server gives the key to the first device that uses it, and forgets one nobody used in 15
  minutes.
- `ConnectDevice` makes one per Show Code, `MenuPanelModel.makeAccess` the panel's.
- `showDevices` (`mac_devices.dart`, from All Devices… and Settings → Devices) lists all devices;
  `SeenDevice.keyId` is there only for one with a key, and only those have Remove….
- Never log a key or put one in a picture.
- **Lend for a Week…** (`LendCollection`, `lend_collection.dart`) makes a guest code: a key from
  `POST /lending` that opens one collection for seven days and changes nothing. The panel keeps one
  code until a device has it, and lists who has the collection, with End Now. What a visitor may
  ask is the server's business (`lentReads` in its `lending.go`), so no SpinRack needs to know.
  `SeenDevice.guestOf` names the collection in All Devices….
- **Links that open SpinRack** (`spinRackLinks`, `--dart-define=SPINRACK_LINKS=true`, off): AirDrop…
  on the connect card (`lcs://connect`, only through `NSSharingService`'s AirDrop, never the share
  menu) and Open on iPad… in a series' menu (`series_code.dart`: server id, series id and name
  behind the `#` of getspinrack.app/open, no address or key).
- Turn it on only once the SpinRack in the store registers `lcs://` and that page is online.

## The menu bar

- `MacMenus` (`lib/widgets/mac_menus.dart`, wraps `MaterialApp.builder` so it covers every route;
  `useMenuBar: false` under test): LCS (About LCS: `openMacAbout`, the version, updates and Report a
  Problem by Email… and Report on GitHub…, which copy the diagnostics and open a mail draft
  (`macProblemEmail`) or GitHub; Check for Updates…, Privacy…, Licenses…, Show Scan Code…, Settings…
  ⌘,),
  - File (Add Folder… ⇧⌘O, New Collection…, New Smart List…, Scan for New Comics, the two tables, Bring Places…, Open Reading List…, Close Window: the
    server keeps running),
  - Edit (Undo/Redo/Cut/Copy/Paste/Select All as intents to the focused widget: a Flutter menu bar
    replaces the default one; Find ⌘F),
  - View (Toggle Sidebar ⌃⌘S, full screen: `MainFlutterWindow` renames the item Enter/Exit as the
    menu bar opens, because Flutter's menus aren't validated),
  - Go (Back ⌘[, Forward ⌘], ⌥⌘1–3: Server, Inbox, Series; ⌥⌘4–6: In Progress, Unread, Read),
    Series,
  - Comic (the open comic: pages, Next Issue, Go to Page…, All Pages…, Bookmark, Close), Window,
  - Help (`mac_help.dart`: LCS Help ⇧⌘/, Keyboard Shortcuts…, Report a Problem…, Get SpinRack…; the
    answers are in the app, and it links only to pages that are online. A new shortcut goes in
    `macShortcutGroups` too);
  - ⌘F opens Series and focuses `librarySearchFocusProvider` (closing an open detail).
- ⌘1–⌘3 are the reader's layouts (see Mac reader).
- LCS can stay in the Dock with no window: a new item opens its page through `_inFront`, which brings
  the window back.
- ⌘K is Quick Open (`quick_open.dart`; what fits best is `quickPlaces` in
  `lib/services/quick_open.dart`, pure): any series, collection, smart list or page.
- ⌘R scans (File).
- ⌘W pops the front route, whatever it is, then closes the window; the item says Close while
  `covered`.
- The Series menu (`SeriesActions`) is about the open series and all dimmed without one.
- The Comic menu and View's reader items follow `readerMenuProvider`: the reader on top says what it
  can do now (`ReaderMenu`), and with none, or something over it, they are dimmed.
- Flutter's menus have no ticks, so `menuTicks` sends the ticked items' titles on
  `app.spinrack/window` and `MainFlutterWindow.tick` sets them as the menu opens: a renamed item
  must be renamed there too.
- Edit's items follow what has focus (`EditItem`).
- Items dim by `atRootRoute`, which `MacMenus` listens to.

## First run

- **First run** (`macFirstRunProvider`, `MacFirstRunScreen`): shown when the server has no folders
  and pref `mac_first_run_done` isn't set, and again at its saved step (pref `mac_first_run_step`)
  after a quit before Done; Settings → General → Run Setup Again (`runAgain`; `again` then says
  devices may be connected already).
- Welcome → folders → scan → iPad → ComicVine key → You're ready; the four in the middle say "Step n
  of 4".
- Every step is a `FirstRunPage` (`first_run_parts.dart`): heading, a line that is the live region
  (`spoken` when it counts), body, Back and the main button, which Return presses while no button or
  field has the keyboard.
- What is typed or chosen lives in `_Kept`, so Back loses nothing.
- **Folders**: a folder of loose comics offers the one around it; NAS help is `showNetworkHelp`; the
  sample (`macSampleProvider`) is written to Application Support → `Sample Comic` and added like any
  folder; Open Backup… takes the library from another Mac's backup (`-restore`; then
  `mac_scanned_folders` is set to empty, because the server doesn't scan by itself once its library
  has something in it).
- **Scan**: words for looking, done, stopped early and server down, the time left from `ScanTimer`,
  and the Server page's rows (`serverProblems`, `ServerProblemRow`).
- **iPad**: "Do you have it yet?", then Get SpinRack or `ConnectDevice`, whose steps are drawn
  (`ScanSteps`, `drawn_steps.dart`; keep its button's words those of SpinRack).
- **Key**: `VineKeySteps`, the same in Settings and matching; `pickVineKey` finds the key in
  whatever was pasted; "Start LCS when I log in" is applied on Save and Skip.
- **Folders dropped from Finder**: `FolderDrop.swift` lies over Flutter's view and Dart's
  `FolderDrop` (setup's folder step and the Server page) says with `takeDrops` whether the page in
  front wants them; folders go through `addComicsFolder(paths:)`, a file gets an answer.
- All of setup is walked in `test/screens/mac_first_run_walk_test.dart`; null until the first status
  (3 s fallback to false).

## A series on the desktop

- Series on the desktop: it lists from the mirror while the server is down, under a "The server is
  stopped." banner that opens Server (the app-wide `ConnectivityOverlay` is off on the Mac);
  - a click on a shelf (`SeriesShelves`) sets `desktopSeriesProvider`, which swaps the shelves (kept
    mounted under `Offstage`) for `DesktopSeriesDetail` (the Series link or Esc return, and put
    focus back on that series' cover), not the split panel: on the left the cover, publisher,
    writers and artists (each a `ShopLink` to `showSeriesBy`; Series then shows the filter as a
    chip, `SeriesFilterChips`, and the sidebar's Series row drops all filters), progress,
  - Read #n (`resumeIssueOf`), … (`showSeriesMenu`, the menu a right-click on a cover has, Change
    Match… and Rescan included; Rescan, `rescanSeries` in `scan_report.dart`, is `POST
    /library/{id}/refresh`, which goes through that series' folders only, or everything when a comic
    was moved; marking a series or issues read or unread goes through `markWithUndo` (one request
    and one mirror transaction for any number), whose Undo puts back each page and its date; it
    doesn't warn about bookmarks, because neither LCS nor the mirror drops them) and Show in Finder;
  - "LCS isn't sure which series this is." banner from `reviewQueueProvider`, whose Choose… opens
    the picker;
  - `SameNumberLine` (`same_number.dart`) names two files with one number, until it's closed;
  - on the right Covers (issues on shelves, a click reads, right-click for the menu) or Files
    (`seriesFilesProvider`): the folder path and `IssuesTable` (file names, `WritebackBadge`; Title,
    Pages and Cover date drop out as it narrows; natural number sort, `TableSelection` click/⌘/⇧,
    ⌘A, Return/double-click open, right-click Mark as Read/Unread for the selection, Add to Queue,
    Show in Finder only for `http://127.0.0.1:`).

## Details, and folders that are offline

- **Edit Details…** (`mac_details_editor.dart`; a series' page and menu, one comic's menu) sends
  only what changed, to the server first and then to the mirror; the server marks it as typed, so no
  scan or match writes over it.
- `detailSourcesProvider` (`GET /series/{id}/details`; null with an older LCS) says which fields
  were typed (marked "Typed", with "Use the match's own": `handBackDetail`, `POST
  …/metadata/reset`), which issues are missing (`missingLine`) and the match's page: `MatchCredit`
  links it, on the series page and in the picker, because ComicVine asks for the credit.
- **Offline folders** (`mac_offline.dart`): series and issues in one are dimmed and say Offline, a
  click says which folder, and `_ServerStoppedBanner` names it; an issue kept in another library
  folder than its series has `library_folder`.
- A comic's pages are `issuePages` (the server's `file_pages`), never `totalPages`: a device that
  only marked it as read says 1.
- Channel methods added for these: `qrCode` (CoreImage PNG), `revealInFinder`,
  `setComicVineKey`/`hasComicVineKey` (keychain account `GUTTER_COMICVINE_KEY`, passed to the helper
  as that env var; saving restarts it), `closeWindow`, `openUrl` (https only); folder status entries
  carry `writable` and `hasComics` (null while the background check runs; cached until the folder
  list changes).

## At home on the Mac

- **At home on the Mac** (`test/mac/at_home_test.dart`): the window's place is kept by
  `MainFlutterWindow` (UserDefaults `windowFrame`, `openingFrame`; not while in full screen).
- Reduce Motion comes over `app.spinrack/window` (`macReduceMotion`), because Flutter's Mac engine
  doesn't report it.
- The opening picture is `LcsSplash` (0.7 s, over a window that's already built), not
  `SpinRackSplash`.
- The image cache goes by the Mac's memory (`macPageCacheBytes`).
- A mirror file SQLite calls damaged is moved to `<file>.damaged` before it is opened
  (`mirror_rescue.dart`, Mac only) and the next sync fills a new one; bookmarks that can be read
  come along.
- Keep reading on the Server page is `continueProvider`.
- All Pages asks for `pageThumbnail` on the Mac.

## Memory and disk

- **Memory and disk on the Mac**: `watchLibrary` keeps the list and reads again only the series
  whose progress changed (`_LibraryWatch`, temporary triggers);
  - shelf covers are decoded at `coverPixels`, which `evictCover` knows; closing the window empties
    the image cache but for what is on it;
  - `SourceImageCacheManager.ownServer` pages and covers are never copied to the disk; the cover
    sweep deletes covers of series that left.
- The iPad does none of this.

## Selecting, typing and sorting

- **Selecting on the Mac** (`seriesSelectionProvider`, `series_selection.dart`): ⌘-click, ⇧-click, ⇧
  with the arrows, ⌘A, or Select in a cover's menu; a plain click still opens.
- What can be done goes to `pickedSeriesProvider`, the selected ones that `shelfSeriesProvider`
  (what the shelves list, in order) shows.
- Another view clears it, a search or a filter doesn't.
- The toolbar turns into "3 selected", Actions… and Deselect.
- Both menus are in `series_menu.dart`: collections and queues open menus of their own
  (`ShopMenuItem.submenu`, `checked`), and each change says how it went through `sayDone`, with
  Undo.
- ⌘A and Esc are handled in `MacMenus`, because after a click in the sidebar nothing on the page has
  focus. A text field lets an action around it win: `_ShelfSelectAll` hands ⌘A back to it.
- **Typing** a name goes to that series: `LibraryScreen._onKey`, an early key handler, because the
  shelves often have no focus either; new text fields are left alone by themselves.
- **Save as Smart List…** beside the filter chips opens the editor with a `draft`.
- **Server off**: the sidebar's collections and smart lists are the last known ones (`fetchOrSaved`,
  `saved_lists.dart`, prefs `mac_collections_<id>` and `mac_smart_lists_<id>`), dimmed and without a
  menu; an open smart list shows `SeriesUnavailable` with Start Server, and asks again when
  `macServerUpProvider` turns true.
- **Sorting** on the Mac: ties are always A to Z and an unknown year or publisher is last both ways
  (`applyLibraryFilter`, `isMac`); SpinRack still turns both around.

## Many series, missing details

- **Many series, missing details, last changes** (Mac, needs the server of local-comic-server PR
  118; an older one answers 404 and the panel says so): Edit Details… in the menu of a selection is
  `editManySeries` (`mac_many_editor.dart`): only the fields that were changed go, in one `POST
  /series/metadata`, and its answer's `change` is what Undo takes back (`/changes/{id}/undo`).
- View → Missing Details… (`mac_missing.dart`) opens each editor with the cursor in the empty field
  (`at:`).
- View → Recent Changes… (`mac_changes.dart`, also a link in the Inbox) has the last fifty changes
  with Undo; the server decides `can_undo`.
- The Inbox's other lists are `_View`: Matched by LCS and Set aside.
- `matchingNowProvider` counts up while a data-file run goes on.
- File → Save Library as a Table… saves the server's .xlsx with the reader channel's `savePage`,
  which takes any file.

## From other apps, and covers of your own

- Needs the server of local-comic-server PR 128 and the one after it. An older one answers 404 or
  405, and `otherAppsError` says "This needs a newer LCS." Tests: `test/mac/other_apps_test.dart`,
  and the requests in `test/real_server`.
- File → Save Reading History as a Table… is `saveHistoryTable`. Comics of hidden series are left
  out, and the note says how many (`X-Left-Out`).
- File → Bring Places From Another App… (`mac_places.dart`): YACReader's `library.ydb` or
  ComicRack's `ComicDb.xml`. The server reads the file and answers what would change; nothing is
  changed before Bring In, and each time can be undone from the same panel. The rules (a newer or
  further place in LCS stays, one comic that fits or none) are the server's `otherapps/`.
- YACReader's library is in a hidden folder inside the comics folder, so a folder can be picked too.
  The server lists the comics folders that have one.
- A place whose day the other app doesn't know is dated 1970: show no date before 2000.
- File → Open Reading List… (`mac_comic_list.dart`): a ComicRack `.cbl`, with what is there and what
  is missing. Nothing is saved: story arcs, where it could go, show in no public app yet.
- **A cover of someone's own** (`cover_picture.dart`): `CoverDrop` round a cover takes a picture
  dropped on it; Choose a Cover… and Take My Cover Away are in a comic's menu
  and the series page's (… beside its buttons). It is in the server's
  library, never in the comic, and `own_cover` says there is one.
- A dragged picture: `FolderDrop.swift` tells Dart where it is (`pictureOver`), Dart answers whether
  a cover is under it, by a real hit test, so a cover behind a box or a header isn't one. It is on
  only while a page with covers is in front (`takePictures`). Browsers and Photos only promise a
  file; it is asked for, read and removed.

## A series' page

- **A series' page on the Mac** (`mac_series_page.dart`, `test/mac/series_page_test.dart`): what
  someone sets there is kept on this Mac: Covers or Files (`mac_series_files`), Hide Read per series
  (`mac_hide_read`), the empty frames for missing issues (`mac_missing_frames`, `missingFrom`: the
  match's list, else the holes in the numbers), and the file list's columns and sort
  (`filesLookProvider`; a column just picked gets its room first; sizes are `DetailSources.sizes`,
  from a server with local-comic-server PR 114, else blank).
- ⌘F goes to `seriesFindFocusProvider` with a series open: a number is looked for from its start,
  digits in a file's name don't count.
- Space shows a comic (`showIssuePreview`), the arrows go on.
- The back link is named after the place the ⌘[ arrow leads to and goes there (`placeName`,
  `MacHistoryNotifier.backTo`). `SwipeBack` (in `MacMenus`) turns a two-finger swipe, a mouse's side
  buttons and Swift's three-finger swipe (`app.spinrack/swipe`) into back and forward;
  - it leaves pinches, scrolls and sideways lists alone. `newSeriesProvider` says which series have
    the New sticker: never those of the first scan. `SayFound` tells VoiceOver how many were found
    once typing stops, a sidebar row is one phrase (`_Row.says`), and the server's mark has a shape
    per state (`_ServerMark`: dot, ring, triangle). A button that deletes passes `danger: true` to
    `confirmShop`;
  - Return is the main button, unless `onReturn: false` because it would lose what was typed. The
    rail's Series, clicked again, held or right-clicked, opens a menu of its views. Several comics
    in Finder: `revealAllInFinder`.

## Shelves that suit the reader

- Tests: `test/mac/shelves_test.dart`, over the whole window of `test/mac/window_fakes.dart`.
- **Text Size** (`mac_sizes.dart`) scales every word through `MacTextSize`, so a fixed height or
  width that holds words asks `grown(context, n)`. The reader is left out (`readerSized`, in every
  route to it). **Cover Size** works on a `ShelfGrid` with `sized: true`.
- **The walk**: `test/mac/whole_window_test.dart` goes through Server, Inbox, Series, a series,
  Settings and Reading Queues. It fails on a button without a name, and on anything cut off at
  960×640 with the largest text. Add a new page to its `walk`.
- **A list** instead of covers (`series_list.dart`, `seriesAsListProvider`): `SeriesLine` in the same
  `SeriesOnShelf`, so a click, a drag and the menus are one piece of code. A column is a key of
  `sortSeriesBy`.
- **Joined series** (`joined_series.dart`, local-comic-server PR 121): only a link for who reads, as
  with annuals: files, matches and places keep their own series. An issue from a joined one has
  `joinedSeriesId` and `libraryFolder`; editing or matching it goes to that series.
- **Cover**: Use as Series Cover in an issue's menu; `coverChanges` has `ShelfCover` load a replaced
  file again.
- **New Issues** is the status `new_issues` (`newIssueSeriesProvider`: an unread comic of the last
  90 days in a series that was begun). Like `on_device` it is a set of ids from
  `listedByStatusProvider`.
- **The iPad card** (`readyCardProvider`, pref `mac_ready_card`) shows once, after the first scan;
  `expect` marks a library as new.
- **Reading Queues…** (`mac_queues.dart`) has its own Undo line, because a small note is behind a
  panel.
- **Details** beside Files is `IssueDetailsPanel`; `IssueStory` is shared with Space's preview.
- **View menu**: `MacLook` says what is on; a ticked item in a submenu is sent as "Sort By/Name"
  (`menuTicks`, `MainFlutterWindow.tick`).

## Collections and smart lists

- **Collections and smart lists on the Mac**: `editSmartList` opens `MacSmartListEditor` (rules in
  words, names suggested from the library, the count from `POST /smart-filters/preview` while rules
  change, a reason while Save is dim); say "smart list" there, never "smart filter", which is the
  iPad's word.
- "Is any of" is the server's `any_of` with `A | B`.
- `askCollection` asks a name and one of the eight `listColors`.
- Covers are `DraggableSeries`, a collection's row in the sidebar is the target, and it and the
  menus add through `addToCollection`, with Undo.
- A deleted collection or smart list can be put back for ten seconds: the delete answers with what
  it deleted, `/collections/restore` and `/smart-filters/restore` take that back.
- All of this needs the server of local-comic-server PR 104.
- A name that can be cut off is a `CutText`: its tooltip exists only when it is (an empty `Tooltip`
  shows a gray box).
- **A collection's own order** (Mac): Custom Order in the Sort menu, only inside a collection,
  remembered per collection (`ownOrderProvider`, pref `mac_own_order`); the order itself is the
  server's `seriesIds`.
- `inCollection` orders, `OrderTarget` and `scrollAtEdges` (`series_drag.dart`) take the drops, and
  Move Earlier, Later, to Front and to End are in the menus.
- A reorder sends the whole list, also what a filter leaves out.

## Hidden series

- **Hidden series** (Mac, needs the server of local-comic-server PR 112): Hide Series in a cover's
  menu takes a series off every shelf and device; the files stay.
- The server leaves it out of everything it answers, so no list here filters for it, and the next
  sync drops it from the mirror.
- `putAwaySeriesProvider` lists them for the sidebar's Hidden row, `MacHidden` (also View → Hidden
  Series…) brings them back, `setSeriesHidden` changes it.
- Not SpinRack's locked series (`hiddenSeriesProvider`), which are about one device.
- Copies already downloaded on an iPad stay there.
- The server's "Why isn't a comic here?" names the Hidden row: rename both together.

## Stars, and what LCS keeps of a series

- `series_reading_provider.dart` (needs the server of local-comic-server PR 134): the stars and the
  direction of a series live in LCS. Mac only until `keepsSeriesReadingProvider` says otherwise:
  that is the one switch for SpinRack.
- They come with `/sync` (`with=reading`; `reading_since=0` the first time), sit as one JSON value in
  the mirror's `sync_state` (no table, so no new schema), and go out through `setSeriesReading`, or
  the outbox (`series_reading`) with the time they were chosen. A series with one waiting there isn't
  overwritten by a sync.
- `seriesDirectionProvider` is still what the reader asks: LCS's word goes before the Mac's own.
  `picked: false` is for what a book says about itself, which isn't sent. Directions from before go
  up once (`carryDirectionsUp`), dated 2000 so that any choice made since wins.
- Stars: `SeriesStars` on the series' page, Stars in a cover's menu (several at once too), before the
  line under a cover, and a sort, where a series without any comes last both ways.
- Settings → Reader → New iPads and iPhones is `/settings/starting`: only what is free in SpinRack.
- Tests run without it (`seriesReadingInLcs`); `test/mac/series_reading_test.dart` turns it on.

## The reader: pages

- **Mac reader** (all behind `isMac`, except that a sideways iPad has the two-page layout too, see
  Two pages on iPad): three layouts, ⌘1 single (`readingMode 'page'`, `pageLayout 'single'`), ⌘2
  double (`'page'` + `'double'`), ⌘3 continuous (`'scroll'`).
- `pageLayout` is a `ReaderSettings` field kept on the device (pref `reader_page_layout`, not in
  `toJson`).
- Double is `SpreadReader` (`lib/widgets/spread_reader.dart`): one `PageView` over units of 1–2
  pages from `pairPages` (`spread_pairing.dart`: cover alone, landscape page alone, the rest pair in
  order, a portrait page never pairs across a landscape one), fit to the window, pinch-zoomable;
  - sizes from `pageManifestProvider` (`GET /comics/{id}/manifest`, Gutter sources only; null
    elsewhere or on a wrong length → decoded sizes re-pair as they arrive, unknown = portrait).
- Progress in double = a unit's first page, the last unit's last page.
- Zoom steps, curl and guided view stay in single (`_recalculateTransforms` returns early in
  double); turning Panels/Bubbles on in double switches to single ("Panels zoom uses single
  pages.").
- `SpreadReader.onPageFailed` calls `CoverReveal.ready()`.
- Fit: `macFit` (`page_transform_calculator.dart`) treats fitScreen as fitHeight on the Mac (the
  whole page, so an arrow turns it) and `'original'` (100%, image px ÷ devicePixelRatio, Aa shows it
  on the Mac only) as fitScreen elsewhere.

## The reader: its own look

- **The Mac reader's own look** (all `isMac`; `test/reader/mac_look_test.dart`, with the iPad beside
  it): the buttons are a bar across the top (`ReaderTopBar._macBar`, `macHeight`), never the iPad's
  rail (`_hasRail` is false), and its menus hang under it.
- Credits and Chapters open in `showMacSidePanel` (340 wide, Esc or a click outside closes it), not
  in a bottom sheet: a new one goes there too.
- The comic's name opens LCS's series page *over* the reader (`seriesOverReaderRoute`): Back returns
  to the page, an issue opened there takes the reader's place (`openSeriesIssue`), and what leads to
  the shelves goes through `showSeries`, which closes the reader first;
  `SeriesOverReader.of(context)` says whether a widget is there.
- `readerWindowProvider` holds the open comic's name and the color around its pages; `MacTitleBar`
  sends them to the window (`title`, '' = LCS's own name).
- Reduce Motion (`_still`): pages, steps and Continuous jump, nothing slides.
- **Rotate Page** (page menu, Comic menu): `turnedPagesProvider` (pref `reader_turned_pages`, comic
  → page → quarter turns, on this Mac only) and `TurnedPageImage`, which goes *inside*
  `CleanPageImage`; every place that builds a page's image or uses its size must ask
  `_turnsOf`/`turnSizes` or `turned`.
- Copy Page and Save Page… give the file as it is.
- **A PDF zoomed in**: LCS's manifest says `zoom: 2` when it can draw pages twice as large, and once
  a page has shown larger than it came for 200 ms, `SharpPage` lays `?zoom=2` over it in the same
  place; the page under it stays, so turning costs nothing.
- **Continuous** has a space between pages (`scrollGap`, pref `reader_scroll_gap`).
- Settings → Reader has page fit, background, clean up and page turn for every comic.
- `warmPanels()` loads the panel model when a comic opens with guided view on.
- The thin progress line fills from the right in a right-to-left comic, on the iPad too.

## The reader: keys, mouse and bars

- Keys (reader focused): ←/→ page (flipped in RTL, the tap-edge path), space/⇧space, ⌘1–4, ⌘G opens
  `PageJumpPill` (continuous: `ScrollReaderState.jumpToPage`), Esc closes the pill/sheet first, else
  the reader; View menu items come from `readerMenuItems` (`lib/services/reader_intents.dart`:
  `ReaderLayoutIntent`, `GoToPageIntent`), handled only by the reader.
- Two-finger double tap: `MainFlutterWindow`'s `NSEvent` `.smartMagnify` monitor sends `smartZoom
  {x, y}` (view coords, top-left) on `app.spinrack/reader`; the reader toggles fit ↔ 100% at that
  point.
- Clicks: standard thirds, the middle third toggles chrome.
- Chrome shows on mouse move and hides after 2 s idle (cursor too), held while over the top
  bar/scrubber or a sheet, the pill or the one-hand menu is open.
- RTL per series: pref `reader_series_direction` (`{seriesId: 'ltr'|'rtl'}`,
  `seriesDirectionProvider`) over the global direction (on the iPad too, for a series that has one:
  see ePUBs); on the Mac Aa's direction sets this series' value; build settings through
  `effectiveReaderSettings` so a layout change doesn't overwrite it.
- Scrubber: `SourceUrls.pageThumbnail` (`/comics/{id}/pages/{n}/thumbnail` on a Gutter server, else
  the page), runs right to left in RTL, highlights the unit's pages in double.
- Guided view: `ios/Runner/PanelBridge.swift` and `PanelDetector.mlpackage` are in the macOS target
  by reference (one copy), started in `MainFlutterWindow`.

## The reader: what happens around it

- **Wheel**: `ZoomWrapper` takes back the zoom InteractiveViewer makes of every wheel turn (⌘ keeps
  it) and hands the turn to `_onWheel`: it moves a page bigger than the window, and at its edge, or
  on one that fits, does what an arrow does; Continuous scrolls.
- **Window**: a new size or pixel ratio refits the page (`_refit`).
- **Hidden**: `_setOutOfSight` stops the clock and the wakelock, from the app's `hidden` and from
  `visible` on the reader channel (the window's own, because the menu bar item keeps the app
  visible).
- **Quitting**: `AppDelegate.saveReading` asks Dart (`didRequestAppExit`) to save the page and the
  sitting, and waits at most 2 s.
- **End page**: Space, Return and the arrow that reads on open the next issue, not while held.
- **A page that failed**: `RetryPage`/`BrokenPage` say so with Try Again, and ask again once the
  server answers; the tap zones leave that button alone (`TapZoneOverlay.isButton`).
- "Another device is on page N." with Jump: `watchComicProgress` on the mirror, a change ≥2 pages
  from the current page that this reader didn't write.

## The reader: Handoff

- The comic open in the window is offered to the person's other devices (`Handoff.swift`,
  `lib/services/handoff.dart`): macOS shows SpinRack in the iPad's Dock, which opens it at the same page.
  Only once SpinRack knows the activity `com.ryanhaines.gutter.reading`; until then nothing shows anywhere.
  It carries `v` (1), `server` (`server_id` of LCS), `comic`, `page` (from 0), `pages` and `title`. Add
  fields; never rename one: a SpinRack that is out reads them.
- One activity while pages turn. Not in private reading, not for a comic opened from Finder, and not before
  a sync has said who this LCS is. The type isn't in LCS's own Info.plist: LCS takes nothing over.

## The reader: a layout per series

- **Quick to use** (all `isMac`; `test/reader/mac_quick_test.dart`, with the iPad beside it): a
  layout belongs to its series (`seriesLayoutProvider`, pref `reader_series_layout`); one without
  its own opens in Continuous when the manifest says it's a strip (`isStripComic`), else as Settings
  say.
- `_withLayout` puts it over the settings on the way out and `_keepLayout` takes it out again before
  a save, so read `_settingsNow`, never `settingsProvider`, in the reader.
- Two pages always win over zoom; ⌘4 (Guided View) goes to single pages.
- Page Up/Down, Home, End and F (full screen; Swift tells of every change with `fullScreen`); up and
  down move a page bigger than the window by a third before they turn it.
- In Continuous all pages are one sheet: a pinch, ⌘ with the wheel and ⌘+ past Full zoom it
  (`ScrollReader.zoomTo`), and quick Space presses count from where the last one was going
  (`_goal`).
- There is no left-edge exit.
- All Pages works by keyboard.
- `PageAhead` round a series page loads what Read opens, with `Sec-Purpose: prefetch`, so that LCS
  makes no copy of a comic nobody opened.
- `PagePrefetcher.behind` keeps the page before ready too.
- VoiceOver's words are the label, not a hint.

## The reader: more that only the Mac has

- **More that only the Mac has** (`test/reader/mac_fit_test.dart`, with the iPad as it was in each
  group): ⌘+, ⌘- and ⌘0 (`ReaderZoomIntent` → `_zoomBy`; in Continuous they step the page width,
  then the zoom).
- A right-click, Control-click or a `menuKeys` key opens `_openPageMenu`, about the page under the
  mouse (Copy Page and Save Page… hand the page's own file to `MainFlutterWindow.swift` on the
  reader channel: `copyPage`, `savePage`); `TapZoneOverlay.onMenu` keeps such a click from turning a
  page.
- Continuous has a page width (`scrollWidth`, pref `reader_scroll_width`) and keeps the same part of
  the page at the top when the width changes (`ScrollReader._keepPlace`, before layout).
- In two pages Fit makes steps too (`_fitPair`, `pairSteps`), again whenever `_PairKey` changes, and
  the pairs can be shifted by one for a comic (`shiftedPairsProvider`, `shiftPoint`: from the cover
  or the landscape page before).
- Tab brings the bar and goes to its buttons, which hold it there.
- Left out: brightness, thumb layout, holding hand, volume keys, page sound (`SettingsNotifier`
  forces them off), sleep timer and bedtime card; Bubbles in Aa needs `hasBalloons`.
- Clip a panel finds the panels itself when the server sends none.
- A comic without pages shows `_macDeadEnd`: the server's state first, then `ReaderState.problem`
  (LCS's `code`, in the Mac's own words), always with a button, and it opens by itself when the
  server is back.
- More → Read on iPad… and one line on the end page (unless `iPadLineProvider` is off) lead to
  SpinRack.

## GitHub's pictures

- `python3 tools/lcs_pictures/make_pictures.py <folder>` makes them in half a minute, on Linux too: LCS's window,
  SpinRack on an iPad, the moving picture (`lcs-moving.gif`), and a share picture of 1280 by 640 for each repository.
- `draw_test.dart` draws them with the real apps. Every comic is made up: the covers are the widgets' example, and
  `comic.dart` draws the pages of "Zephyr Kid". Keep it so, and the pictures can go anywhere.
- The server's README shows `lcs-moving.gif` and `spinrack-ipad.png` from its own `docs/images`. A page looks
  different now? Make them again and copy them there.

## The clip and pictures of the Mac's reader

- `python3 tools/lcs_clip/make_clip.py <folder>` makes the download page's ten second clip, its still
  and two pictures, in about 30 seconds on Linux or a Mac. `clip_test.dart` beside it drives the real
  `ReaderScreen` with the bundled Pepper&Carrot (CC BY 4.0: say so where they are shown).
- The panels are typed in there (`_found`), because the model runs only on a Mac.
- Make them again when the Mac's reader looks different, from the code of the release the page is about.

## Claude

- **Claude** (Mac only; design in
  `docs/superpowers/specs/2026-12-22-claude-reading-suggestions-design.md`): Claude Desktop suggests
  what to read from a **reading server**, the comic server the iPad reads from, usually on another
  machine.
- People read "comic server", never "reading server", in Settings, the dialog and what the helper
  says inside Claude (gutter-server's `mcpserver/client.go`): keep the words the same.
- **Use This Mac** saves this Mac's own server with nothing typed (`own`); `ReadingServer.follow`,
  called at each start of the server, then keeps the address and password right, with the switches
  as they were. An address of this Mac that was typed, with its password, counts as Use This Mac.
  A helper that Claude runs already goes on with the new login by itself (`relogin.go` in
  gutter-server's `mcpserver/`).
- The row asks `/healthz` whether the server is on each time the tab opens (`_reachProvider`).
- `claudeConnectedAt` and `claudeConnectedApp` are written when Claude opened the extension: the row
  says to press Install until Claude has used LCS, then offers `claudeQuestions`, and Connect Again…
  when LCS isn't where it was (`moved`).
- **Update…** shows when the extension Claude has is an older one (`outdated`): add one to
  `ClaudeExtension.revision` whenever the manifest or the launcher changes. New tools need no new
  extension, because they come from the helper.
- **Test** (`ClaudeTry` in `ClaudeExtension.swift`) starts `LCS --claude` and asks
  `reading_overview` as the client `lcs-test`, which the helper doesn't note as Claude having used
  LCS. What is wrong shows in the helper's own words, so each of its messages must say what to do.
- Everything grey there says why.
- Settings → Claude (`_ComicServerDialog` in `mac_settings_claude.dart`) runs `normalizeReadingUrl`
  and `checkReadingServer` (`lib/services/reading_server.dart`; one client per check from
  `readingHttpProvider`, closed to cancel) and saves through `MacServer.setReadingServer` only after
  a good check.
- The row says "Connected." only while the keychain gives LCS the password (`passwordReadable` in
  `ReadingServer.status()`; when false it asks to save again and Connect… is off), and never
  "Connected to Claude" (LCS can't know), only when Claude last used it.
- `ReadingServer.swift`: address and count in UserDefaults (`readingServerURL`,
  `readingServerIssuesRead`), password in the login keychain (account `LCS_READING_PASSWORD`, same
  service as the server's), and the folder `~/Library/Application Support/SpinRack/claude`:
  `reading-server.stamp` (new on every save, so a helper Claude already started knows its login is
  old), `claude-last-used` (written by the helper) and `lcs-reading.mcpb`.
- **Connect…** (`connectClaude`, error codes `noClaude`/`moveLCS`/`extension`) has
  `ClaudeExtension.swift` write that extension and Claude open it.
- It holds a manifest and a launcher with this app's path, never the address or password, so moving
  LCS means pressing Connect… again.
- **Chain**: Claude runs the launcher → `LCS --claude` (`main.swift`, before any window, supervisor
  or Flutter engine) → `execve` of the bundled `gutter-server -mcp`, which answers Claude
  (`mcpserver/` in gutter-server) with GETs and two writes, `PUT /queues/{id}` and `POST
  /review/{id}/volume`.

## What Claude may change

- **Changes** (`docs/superpowers/specs/2026-12-22-claude-reading-queue-design.md`): a tool that
  changes something isn't marked read-only, so Claude asks first; it takes the series name with its
  year, checked against the id, so the prompt shows what will change; and it has its own switch in
  Settings → Claude, off by default.
- The switches are files in the `claude` folder, `allow-queues` (`ReadingServer.setQueuesAllowed`)
  and `allow-matches` (`setMatchesAllowed`), which the helper checks on every call and right before
  writing; a new address or Remove deletes both.
- **Matches** (`docs/superpowers/specs/2026-12-23-claude-match-metadata-design.md`): `save_match`
  sends the exact source and id, never `confirm`. It may be the guess, another choice or one from a
  search, also in the place of a match (`replaces` names the old one).
- **Pages** (`allow-pages`, `setPagesAllowed`): while it is off the helper refuses `look_at_page`
  before it asks the server anything. A page goes to Anthropic, so the switch says that beside it
  (`claudePages`), and the privacy text does in all three places. Claude gets no page past the one
  the person is on unless they ask for it, and a comic read in private isn't told at all.
- The prompt also carries the file warning: with writeback on, a saved match is written into the
  comic files, and unconfirm doesn't restore them.

## Claude: the login

- Standard output belongs to the helper: print nothing there.
- `--claude` takes no other argument, because `-readingServerURL x` would override the saved address
  and be sent the password.
- That is the only route it closes: a program running as the same user can still change
  `readingServerURL` with `defaults write`, or read the helper's environment with `ps -E` (so can it
  `GUTTER_PASSWORD`).
- Accepted for now; keeping the address in the keychain item with the password would close the
  first.
- Environment: `LCS_READING_URL`, `LCS_READING_PASSWORD`, `LCS_READING_ERROR` (`keychain` when the
  password can't be read), `LCS_READING_STAMP`, `LCS_CLAUDE_DIR`; inherited `LCS_*` and `GUTTER_*`
  are dropped.
- The password is read with `Keychain.readSilently`, which fails instead of prompting: a hidden
  prompt would leave Claude waiting.
- **Signing**: sign every installed LCS with the same valid certificate.
- An ad hoc build gets a new identity each time, and the keychain then refuses it the saved password
  after every update.

## Build it, and try it apart from the real one

- Mac: `make mac` (release) / `make mac-debug` build
  `build/macos/Build/Products/<Release|Debug>/LCS.app` (the helper phase needs Go and a
  gutter-server clone that has the commit in `macos/server-version`); then `macos/scripts/check-helper.sh <app>`.
- With Xcode 27 and Flutter 3.41 a universal release fails in `release_unpack_macos` ("does not
  contain architectures"): Flutter runs `lipo <f> -verify_arch arm64 x86_64` and Xcode 27's lipo
  takes one arch.
- Flutter 3.50.4 builds both halves (tried Jan 1, 2027; shipping.md, "Choices made here"). Until we use it,
  `FLUTTER_XCODE_ARCHS=arm64 make mac` builds an arm64-only app (and the
  helper with it).
- Swift tests: `xcodebuild test -workspace macos/Runner.xcworkspace -scheme Runner -destination
  'platform=macOS'`.
- Dev/test runs must never touch the real LCS on 8081.
- `make lcs-test-copy` builds what is committed as "LCS Dev Test" and opens it (port 18090), and
  `make lcs-test-copy-remove` deletes every trace of it (`macos/scripts/test-copy.sh`;
  `LCS_TEST_NAME`, `LCS_TEST_PORT`).
- Its name, id, folder, keychain services and port come from `TestCopy.swift` and, in Dart,
  `macTestCopy`/`macKeychainAccount` (`flavor.dart`): never write `com.ryanhaines.spinrack`,
  `SpinRack` as a support folder or 8081 anywhere else, or a copy would use the real LCS's (the
  script refuses to build then).
- It isn't the Mac mini's "LCS Test". A test copy doesn't connect to Claude.
