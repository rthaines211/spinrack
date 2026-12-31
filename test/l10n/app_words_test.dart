// The app's words in other languages: docs/translating.md.
import 'dart:convert';
import 'dart:io';

import 'package:comic_reader_app/config/app_theme.dart';
import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/config/languages.dart';
import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/config/pro_reasons.dart';
import 'package:comic_reader_app/config/scheme.dart';
import 'package:comic_reader_app/providers/connectivity_provider.dart';
import 'package:comic_reader_app/providers/local_import_provider.dart';
import 'package:comic_reader_app/providers/pro_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/screens/onboarding_screen.dart';
import 'package:comic_reader_app/services/device_lock.dart';
import 'package:comic_reader_app/services/purchase_intent_service.dart';
import 'package:comic_reader_app/services/widgets/widget_links.dart';
import 'package:comic_reader_app/widgets/import_sheet.dart';
import 'package:comic_reader_app/widgets/look_parts.dart';
import 'package:comic_reader_app/widgets/look_theme.dart';
import 'package:comic_reader_app/widgets/look_wall.dart';
import 'package:comic_reader_app/widgets/pro_sheet.dart';
import 'package:comic_reader_app/widgets/series_lock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/pro_provider_test.dart' show FakeProStore;

class _Online extends ConnectivityNotifier {
  @override
  bool build() => true;
}

Map<String, dynamic> _arb(String language) =>
    jsonDecode(File('lib/l10n/app_$language.arb').readAsStringSync())
        as Map<String, dynamic>;

/// The names in braces, `{price}` and `{left, plural, …}` alike.
Set<String> _names(String text) => {
      for (final m in RegExp(r'\{(\w+)(?=[},])').allMatches(text)) m[1]!,
    };

final _others = [
  for (final l in writtenLanguages)
    if (l != 'en') l
];

AppWords _words(String language) => lookupAppWords(Locale(language));

Future<void> _pump(WidgetTester t, Widget home, String language,
    {Size size = const Size(375, 667), double text = 1}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final locales = appLocales(drafts: true);
  await t.pumpWidget(ProviderScope(
    key: UniqueKey(),
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      proStoreProvider.overrideWithValue(FakeProStore()),
      connectivityProvider.overrideWith(_Online.new),
      wallCoversProvider.overrideWith((ref) async => const []),
    ],
    child: MaterialApp(
      locale: Locale(language),
      supportedLocales: locales,
      localizationsDelegates: appWordDelegates(locales),
      theme: AppTheme.themeData(Scheme.whitePaper),
      builder: (context, child) => Theme(
        data: lookTheme(Theme.of(context), AppTheme.shopYellow),
        child: MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(text)),
            child: child!),
      ),
      home: home,
    ),
  ));
  await t.pump();
  await t.pump(const Duration(milliseconds: 500));
}

void main() {
  // Real letters for the headings: the test font's are all as wide as an M.
  setUpAll(() => (FontLoader('Bangers')
        ..addFont(rootBundle.load('assets/fonts/Bangers-Regular.ttf')))
      .load());
  tearDown(() {
    newLook = false;
    isStore = false;
    isMac = false;
  });

  test('only English and the checked languages show; LCS is always English', () {
    expect(appLocales(ready: const [], drafts: false),
        const [Locale('en', 'US')]);
    expect(appLocales(ready: const ['de'], drafts: false),
        const [Locale('en', 'US'), Locale('de')]);
    expect(appLocales(drafts: true).length, writtenLanguages.length);
    isMac = true;
    expect(appLocales(ready: const ['de'], drafts: true),
        const [Locale('en', 'US')]);
  });

  test('a draft is never a ready language', () {
    for (final l in readyLanguages) {
      expect(_arb(l).containsKey('@@x-draft'), isFalse,
          reason: 'app_$l.arb is still marked as a draft');
    }
  });

  for (final l in _others) {
    test('$l has every text, with the same names in braces', () {
      final en = _arb('en'), other = _arb(l);
      final keys = en.keys.where((k) => !k.startsWith('@')).toSet();
      expect(other.keys.where((k) => !k.startsWith('@')).toSet(), keys);
      for (final k in keys) {
        expect(_names(other[k] as String), _names(en[k] as String), reason: k);
        expect((other[k] as String).trim(), isNotEmpty, reason: k);
      }
    });
  }

  test('each reason for the Pro page is known, and its English is unchanged',
      () {
    for (final unlock in ['Face ID', 'Touch ID', yourPasscode]) {
      for (final reason in [
        freeDownloadsUsed,
        'Guided zoom is part of Pro.', // reader_aa_panel.dart
        zoomTrialOver,
        zoomTrialLast,
        curlTrialOver,
        curlTrialLast,
        widgetsArePro,
        privateReadingIsPro,
        alreadyPro,
        ownedNotRestored,
        locksArePro(unlock),
        locksArePro(unlock, one: true),
      ]) {
        expect(proReason(_words('en'), reason, unlock: unlock), reason);
        for (final l in _others) {
          expect(proReason(_words(l), reason, unlock: unlock), isNot(reason),
              reason: '$l: $reason');
        }
      }
    }
    expect(proReason(_words('de'), 'Something new', unlock: 'Face ID'),
        'Something new');
    expect(_words('en').sampleCredit, sampleComicCredit);
  });

  testWidgets('a device in Portuguese gets it from any country; one in a '
      'language that is not here gets English', (t) async {
    for (final (device, connect) in const [
      (Locale('pt', 'PT'), 'Conectar'),
      (Locale('ja', 'JP'), 'Connect'),
    ]) {
      final locales = appLocales(drafts: true);
      t.platformDispatcher.localesTestValue = [device];
      addTearDown(t.platformDispatcher.clearLocalesTestValue);
      await t.pumpWidget(MaterialApp(
        key: UniqueKey(),
        supportedLocales: locales,
        localizationsDelegates: appWordDelegates(locales),
        home: Builder(builder: (context) => Text(context.words.serverConnect)),
      ));
      await t.pump();
      expect(find.text(connect), findsOneWidget);
    }
  });

  for (final l in _others) {
    for (final (name, size, text) in [
      ('the smallest iPhone', const Size(320, 568), 1.0),
      ('large text', const Size(390, 844), 2.4),
      ('an iPad on its side', const Size(1194, 834), 1.0),
    ]) {
      testWidgets('$l: the first screens and Pro fit $name', (t) async {
        newLook = true;
        isStore = true;
        final words = _words(l);
        void fits() {
          expect(t.takeException(), isNull);
          for (final p in t.renderObjectList<RenderParagraph>(find.descendant(
              of: find.byType(LookHeading), matching: find.byType(RichText)))) {
            expect(p.didExceedMaxLines, isFalse, reason: 'a heading is cut off');
          }
        }

        await _pump(t, const OnboardingScreen(), l, size: size, text: text);
        expect(find.text(words.welcomeTitle), findsOneWidget);
        fits();
        await _pump(
            t,
            OnboardingScreen(
                onConnected: (_) async {}, probe: (_) async => null),
            l,
            size: size,
            text: text);
        expect(find.text(words.serverAdd), findsOneWidget);
        fits();
        await _pump(
            t, const Scaffold(body: ImportSheet(look: true, leaves: true)), l,
            size: size, text: text);
        expect(find.text(words.importChoose), findsOneWidget);
        fits();
        await _pump(t, const ProSheet(reason: zoomTrialOver), l,
            size: size, text: text);
        await t.pump();
        expect(find.text(words.proUnlockFor(r'$12.99')), findsOneWidget);
        expect(find.text(words.whyZoomOver(zoomTrialIssues)), findsOneWidget);
        fits();
        await t.pumpWidget(const SizedBox());
        await t.pump(Duration.zero);
      });
    }
  }
}
