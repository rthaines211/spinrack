# SpinRack in other languages

**Today everyone still sees English.** The first screens and the Pro page can be
translated, and there are drafts in German, French, Spanish and Brazilian
Portuguese. No native speaker has checked them, and the rest of the app is English
only, so they stay off.

## Where the words are

- `lib/l10n/app_en.arb`: the English, with a note for translators on each text.
- `lib/l10n/app_de.arb`, `app_fr.arb`, `app_es.arb`, `app_pt.arb`: the drafts.
  Each starts with `@@x-draft`.
- `lib/l10n/app_words*.dart` are made from those files. Don't edit them: run
  `flutter gen-l10n` after a change to an `.arb` file (a build does it too), and
  commit both. After a rebase, run it again instead of merging them by hand.

In a widget it is `context.words.serverConnect`. After an `await`, take `context.words`
before it.

`es` is written for Latin America and `pt` for Brazil, like the store page. Readers in
Spain and Portugal get them too.

## Looking at the drafts

Build or run with `--dart-define=DRAFT_LANGUAGES=true` on a device set to that
language. Never in a build for the App Store.

## What is translated, and what isn't

Done, in look D: the welcome screen, the server form and its errors, the import
sheet, the import, sample and cloud buttons, the Pro page, and every reason it opens
with (`lib/config/pro_reasons.dart`).

Still English: everything after the first screens (Library, series, reader, Stats,
Settings), what an import says when it ends, cloud sign-in errors, the widgets, iOS's
permission questions (`Info.plist`), and the old look, which only the personal build
and the Mac show. LCS stays English.

`importLeavesPad` and `importLeavesPhone` name places in the app (Library, Settings,
More, Servers). They are in English until those screens are translated.

## Turning a language on

1. A native speaker reads the whole `.arb` file, best with the app open beside it.
   Ask about: *panel*, *issue*, *page curl*, *guided zoom* and the welcome heading.
   Check that words for Apple's own places (Files, Settings, Home Screen) are Apple's.
2. Translate the rest of the app, or the switch from one language to the other in the
   middle will look broken.
3. Delete `@@x-draft` from the file and add the language to `readyLanguages` in
   `lib/config/languages.dart`. A test fails if only one of the two is done.
4. Add the languages to `CFBundleLocalizations` in `ios/Runner/Info.plist`, English
   first, and to `knownRegions` in the Xcode project. The App Store page then lists
   them, and iOS offers the choice in Settings → SpinRack. Not before: it would promise
   a language the app doesn't speak.
5. In that language's store page, change the button names it quotes in English
   ("Try a sample comic", "Import comics from Files").
