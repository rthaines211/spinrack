import 'package:flutter/widgets.dart';

import '../l10n/app_words.dart';
import '../l10n/app_words_en.dart';
import 'platform.dart';

export '../l10n/app_words.dart' show AppWords, lookupAppWords;

/// The languages SpinRack speaks besides English. Empty until a native speaker
/// has checked one and the rest of the app is translated too; what to do then
/// is in docs/translating.md. A language with a draft file can't go in
/// (`test/l10n/app_words_test.dart`).
const readyLanguages = <String>[];

/// Shows the drafts, to look at them: `--dart-define=DRAFT_LANGUAGES=true`.
const _drafts = bool.fromEnvironment('DRAFT_LANGUAGES');

/// Every language the app has words for, drafts too.
List<String> get writtenLanguages =>
    [for (final l in AppWords.supportedLocales) l.languageCode];

/// What `MaterialApp` may pick from, English first: it is the one for a device
/// in a language that isn't here. LCS is English only.
List<Locale> appLocales(
        {List<String> ready = readyLanguages, bool drafts = _drafts}) =>
    [
      const Locale('en', 'US'),
      if (!isMac)
        for (final l in writtenLanguages)
          if (l != 'en' && (drafts || ready.contains(l))) Locale(l),
    ];

/// Flutter's own words (Copy, Paste) come translated only along with ours, so
/// that an English-only build keeps the ones it has always had.
List<LocalizationsDelegate<dynamic>> appWordDelegates(List<Locale> locales) =>
    locales.length == 1
        ? const [AppWords.delegate]
        : AppWords.localizationsDelegates;

final _english = AppWordsEn();

extension WordsOf on BuildContext {
  /// The app's words in the language on screen; English where nobody said
  /// which (a widget test's bare `MaterialApp`).
  AppWords get words => AppWords.of(this) ?? _english;
}
