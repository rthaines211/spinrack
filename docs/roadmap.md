# Long-term roadmap

Written 2026-11-07 from an assessment session. Estimates are for one developer
and are rough.

| Priority | Item | Why |
|---|---|---|
| Now | Xcode 27.x build (macOS 27.2 installed; install Xcode 27.2) | Fills the iPhone Duo inner screen; App Store will require the SDK |
| Done | PDFs through Komga and Kavita | Both serve PDF pages as pictures; see PDF below |
| Next | Android app | Biggest new audience; Komga/Kavita users need no Gutter server |
| Done, deployed | OPDS + KOReader sync in gutter-server (gutter-server PR #2, merged 2026-11-08) | Deployed 2026-11-09; OPDS checked on iPhone; kosync API checked |
| Built, on `roadmap` | PDF support in LCS | Some DRM-free sales ship only PDF; Humble comic bundles usually offer CBZ too |
| Built, on `roadmap-next` | Comic ePUBs, in SpinRack and LCS | Some manga is sold only as ePUB; see ePUB below |
| Later | Mac server app (DMG first, App Store after a spike) | Only helps Gutter server users |
| Done | Two-page mode | Mac since Dec 2026; iPad, tablets and an unfolded Duo when held sideways (Aa → Pages) |
| Later | Windows app | Same Go server and Flutter code; wrapper differs |
| Skip | Kobo Sync, Send to Kindle | Brittle or one-way; Komga and KCC cover them |
| Skip | Humble Bundle library integration | No official customer API; see below |

## Parallel work (waves)

- Wave 1 (started 2026-11-08): cloud sessions for OPDS + KOReader sync
  (gutter-server, merged as PR #2, not yet deployed or tested) and Android
  (gutter). Mac server app spike waits for Xcode 27.
- Wave 2: install Xcode 27 with no local agents running; Mac app spike;
  Android device test; deploy OPDS.
- Wave 3: full Mac app, two-page mode (after Android merges), Windows.
- Limit: review and device tests. About 3 lanes at once.

## iPhone Duo

- Inner screen 626×890pt (portrait), outer 466pt. Apps fill the inner screen
  only when built with the iOS 27.1+ SDK; older builds letterbox at ~402pt.
- Fold/unfold is a size change; the reader already keeps place on it
  (`_recalculateTransforms(keepPlace: true)`).
- Done (PR #34): `deviceNoun` cutoff 700pt; reader sessions end only on
  `paused`, so Split View reading counts.
- Flutter fills `MediaQuery.displayFeatures` only on Android. Build any fold
  logic on it (works on Android foldables now, iOS when the engine PR lands);
  don't add UIKit-only plugins.

## Android (~5–8 weeks)

- No `Platform.isIOS` checks, no Cupertino widgets; all plugins support Android.
- Native work: `files` channel (~30 lines Kotlin); panel model: export
  `panel-ft-r2.pt` to TFLite/ONNX + Kotlin bridge (2–4 days). `push` and
  `open_url` are personal-only, skip.
- Also: cleartext HTTP network security config for local servers, Play
  Billing product for Pro, back gesture and edge-to-edge insets, device range.
- Play Store: new personal accounts need a closed test with 12 testers for
  14 days before production.
- First step: run on the emulator against the demo Komga (ask first, heavy build).
- Started (Lane 2, Wave 1): `android/` exists (`com.ryanhaines.gutter`,
  "Gutter"). Done: cleartext + user-CA network config, Kotlin `files` channel
  (free space; backup exclusion via `res/xml` rules), edge-to-edge,
  predictive back, platform-neutral copy (`isAndroid` in
  `lib/config/platform.dart`; `deviceNoun` says tablet/phone), hinge-aware
  split views (`splitPanelFraction`), Play Billing launch restore +
  acknowledge. Sleep "Run Shortcut" rows hidden (iOS Shortcuts).
- TODO: port the panel model (TFLite/ONNX + Kotlin `panels` channel). Until
  then `onDevicePanels` is false on Android: Komga/Kavita get no ZOOM row,
  Gutter servers keep server-side Panels/Bubbles.
- Built and run 2026-11-09 (JDK 21 from Homebrew, SDK in
  `/opt/homebrew/share/android-commandlinetools`, `flutter config` points at
  both). On a Pixel Tablet emulator (API 36) against the demo Komga:
  onboarding, first sync, Read tab and the reader work. Icon, launch colour
  and upload-key signing are in (`android/key.properties`, untracked).
- TODO: Play Console app + `com.ryanhaines.gutter.pro` one-time product (see
  `docs/app-store/play-console.md`), closed test, personal flavor (if wanted).
  The signed release bundle builds (2026-11-10, 57 MB). Checked on
  emulators (debug build): tablet and phone layouts, the Pro sheet, a
  4-issue download and reading it in airplane mode. Not checked yet: a real
  device, the release build on a device, Play Billing.

## PDF

- **LCS** (local-comic-server, `archive/pdf.go`): the scanner lists PDFs, and
  every page endpoint serves them as JPEGs drawn on request. Limits are in its
  `docs/CONFIG.md`. SpinRack needs nothing for it.
- **Renderer**: PDFium compiled to WebAssembly (go-pdfium, wazero). It is part
  of the binary, permissively licensed and sandboxed. Not MuPDF: its AGPL would
  bind the server for good. Not poppler: the Mac app would have to bundle and
  sign it. It compiles itself to machine code, which macOS allows only with
  `macos/Runner/Helper.entitlements`; without it a page takes 3 to 40 s.
- **Not tried yet**: on a Mac (the signed helper, first PDF, a page turn), on a
  real iPad, and the built Docker image. On the Mac, `helper.log` must not say
  "drawing pages the slow way".
- **Komga** 1.30.3 (checked Dec 29, 2026): pages and covers come as JPEG. It
  answers `Accept: */*`, which iOS background downloads send, with a one-page
  PDF per page, so an offline copy was unreadable. `DownloadManager` now asks
  for `image/*`; a PDF book downloaded before that has to be downloaded again.
- **Kavita** 0.9.2 (same day): pages come as PNG, reader and download, 1080
  pixels wide unless its PDF resolution setting is raised. It took both test
  PDFs for one series because their built-in titles match; that is Kavita's own
  scan.

## ePUB

- SpinRack reads them from Files, folders and the connected clouds
  (`lib/services/epub.dart`), LCS serves them (`archive/epub.go`). Same rules,
  same test files. Limits for LCS are in its `docs/CONFIG.md`.
- **Not tried yet**: an ePUB from a shop (the test files are made here, after
  how shops, Kindle Comic Converter and calibre pack them), a real iPad, the Mac.
- OPDS catalogs that serve whole files still skip ePUBs: theirs are mostly
  novels. Komga serves the pages of its comic ePUBs itself.

## OPDS + KOReader sync (deployed)

- Status: merged in gutter-server PR #2 (2026-11-08), deployed 2026-11-09.
  kosync checked by hand with curl (login, push, pull). No KOReader device, so
  the KOReader steps below stay untested. OPDS checked on iPhone 2026-11-09
  with the login in the URL (`https://me:<password>@host/opds/`); the app's
  own sign-in form kept failing. Free clients: Panels needs Panels+ for OPDS,
  Chunky has no OPDS. Setup and known limits: gutter-server
  `docs/OPDS-KOREADER.md`.
- Built: OPDS 1.2 catalog at `/opds/` (series, recent, in-progress, search,
  raw CBZ/CBR download, OPDS-PSE page streaming) and a kosync server at
  `/kosync/` that maps KOReader pages to Gutter's reading progress both ways.
- To test after deploy (Wave 2):
  - KOReader on Kobo: add the catalog, download an issue, stream an issue.
  - KOReader sync: read a few pages, check the Gutter app shows the same page;
    then read further in Gutter and check KOReader picks it up.
  - Panels and Chunky on iPad: browse, stream pages, check the last page read.
  - A large library: the first sync of an unknown book scans for KOReader
    digests (capped at 10s per request).
- Known risks: page order can differ between KOReader and Gutter on oddly
  named archives; KOReader may not open CBR.
- Komga already has OPDS, Kobo Sync and KOReader Sync.
- OPDS (+ OPDS-PSE page streaming) reaches KOReader on Kobo and jailbroken
  Kindles, plus Panels/Chunky and similar apps.
- Test first: Kobo on the demo Komga + Gutter on iPad. If progress syncs both
  ways, Komga users already have Kobo support.

## Mac server app (~3–5 weeks)

- gutter-server already builds and runs natively on macOS (go-sqlite3 and
  go-unarr compile; only external program is `tesseract`).
- DMG (Developer ID + notarization) and Mac App Store are separate routes from
  one Xcode project. The App Store does not take DMGs.
- App Store risk: sandbox. The Go binary as an embedded helper inherits the
  sandbox but not folder access; the app must pass an implicit security-scoped
  bookmark that Go resolves via a CGO shim. Spike this first (1–2 days).
  Fallback: link Go as a `c-archive` (~1 extra week).
- Cheapest first step: Homebrew formula + `brew services` (~1 day).

## Skipped

- Humble Bundle: no official customer library API. Community tools use a
  reverse-engineered API (session cookie, `X-Requested-By: hb_android_app`)
  that can break and may break Humble's terms; a store app logging into it is
  an App Review risk. Instead: users download with Humble's site or a
  community downloader into their comics folder, and the server scans it.
  Humble comic bundles usually offer CBZ, which works today.

- Kobo Sync: reverse-engineered Kobo store API, 3–6 weeks, breaks when Kobo
  changes it. Komga handles it.
- Kindle: no model opens CBZ/CBR; needs KCC conversion to EPUB and Send to
  Kindle. One-way, no progress sync.
