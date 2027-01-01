# SpinRack and LCS

Two apps from one code: **LCS** shares the comics on your Mac, and **SpinRack** reads
them on your iPad and iPhone. Both are free to download, with no account, and nothing is uploaded.

## LCS: Local Comic Server, for your Mac

<a href="https://github.com/rthaines211/spinrack/releases/latest/download/LCS.dmg"><img alt="Download LCS for Mac" src="https://img.shields.io/badge/Download-LCS%20for%20Mac-0A84FF?logo=apple&logoColor=white&style=for-the-badge"></a>

![LCS on a Mac: shelves with covers of made-up comics, and the list of pages beside them](docs/images/lcs-window.png)

1. [Download LCS](https://github.com/rthaines211/spinrack/releases/latest/download/LCS.dmg), drag it to
   Applications and open it.
2. Pick the folders your comics are in.
3. On your iPad, open SpinRack, pick **LCS** and tap **Scan the code in LCS**.

It needs a Mac with Apple silicon (M1 or later) and macOS 13 or later. You can read on the Mac too.
[What it does](https://getspinrack.app/lcs) · [Help](https://getspinrack.app/lcs-help) ·
[Something is wrong](https://github.com/rthaines211/spinrack/issues/new?template=lcs-problem.yml) ·
[For a NAS, a PC or Docker](https://github.com/rthaines211/local-comic-server)

## SpinRack, for your iPad and iPhone

A comic reader for self-hosted comic libraries.
[Get SpinRack on the App Store](https://apps.apple.com/app/id6831270255). It was
called Gutter before version 1.0.9. The bundle id, Pro purchase and storage
keys keep the old name, so installs and purchases carry over.

- Connects to [Komga](https://komga.org), [Kavita](https://www.kavitareader.com)
  (0.9+) or [LCS: Local Comic Server](https://github.com/rthaines211/local-comic-server)
  (formerly Gutter Server),
  with two-way progress sync
- Local-first library mirror, so the library and reading progress work offline
- Fit modes, page or vertical scroll, left-to-right or right-to-left
- SpinRack Pro (one-time purchase): offline downloads, guided zoom panel by
  panel and through two-page spreads, more than one server, reading stats.
  Panels are found on the device, so guided zoom works with Komga and Kavita

## Build

Both are built with Flutter. An Android build is in preparation.

```sh
flutter pub get
flutter run
```

On a Mac, `make mac` builds the Mac app, LCS: Local Comic Server, as
`build/macos/Build/Products/Release/LCS.app`, which bundles and runs its own
server. The build needs Go and a clone of
[gutter-server](https://github.com/rthaines211/local-comic-server) at
`~/Projects/gutter-server` (or set `GUTTER_SERVER_DIR`); it builds that repo's
last-fetched `origin/main` (or `GUTTER_SERVER_REF`) and never fetches, so run
`git -C ~/Projects/gutter-server fetch` first for the latest. With Xcode 27, use
`FLUTTER_XCODE_ARCHS=arm64 make mac` (see CLAUDE.md). Check the bundled server with
`macos/scripts/check-helper.sh build/macos/Build/Products/Release/LCS.app`.
Making a copy other people can download is in [docs/lcs/shipping.md](docs/lcs/shipping.md).

Personal build settings (device IDs, a default server) can go in an untracked
`Makefile.local`; see the top of `Makefile`.

## Found a security hole?

Tell it privately: [SECURITY.md](SECURITY.md) says how.

## License

Source-available under the [PolyForm Noncommercial License 1.0.0](LICENSE).
You may read, modify and run it for noncommercial purposes. Commercial use,
including publishing builds to an app store, is reserved to the copyright holder.
Third-party assets are not covered by that license; see [NOTICE](NOTICE).
