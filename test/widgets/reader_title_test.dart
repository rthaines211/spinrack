import 'dart:io';

import 'package:comic_reader_app/config/app_theme.dart';
import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/config/scheme.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/widgets/look_controls.dart';
import 'package:comic_reader_app/widgets/look_parts.dart';
import 'package:comic_reader_app/widgets/look_reader.dart';
import 'package:comic_reader_app/widgets/reader_toolbar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _short = 'Strange Worlds #12';
const _long =
    'The Extraordinary and Entirely True Adventures of the Moonlight Detective '
    'Agency #12';
const _endless =
    'The Extraordinary and Entirely True Adventures of the Moonlight Detective '
    'Agency and Their Remarkable Flying Submarine of the Northern Sea, '
    'Collected for the First Time #12';

/// A long comic name in look D's reader: a bit smaller, then two lines, then
/// shortened, with the issue number always there.
void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final font = File('assets/fonts/Bangers-Regular.ttf').readAsBytesSync();
    await (FontLoader('Bangers')
          ..addFont(Future.value(ByteData.sublistView(font))))
        .load();
  });
  setUp(() => newLook = true);
  tearDown(() => newLook = false);

  LookTitleFit fit(String title, double width, {double scale = 1}) =>
      fitLookTitle(title,
          issue: '#12',
          maxWidth: width,
          size: 24,
          minSize: 19,
          textScaler: TextScaler.linear(scale));

  group('fitLookTitle', () {
    test('a name with room keeps its size', () {
      final f = fit(_short, 480);
      expect(f.text, _short);
      expect(f.size, 24);
    });

    test('a bit too long: smaller, on one line', () {
      final full = fit(_long, 2000).width;
      final f = fit(_long, full * .9);
      expect(f.text, _long);
      expect(f.size, inInclusiveRange(19, 23));
      expect(f.width, lessThanOrEqualTo(full * .9));
    });

    test('longer: two even lines, all of it', () {
      final full = fit(_long, 2000).width;
      final f = fit(_long, full * .7);
      expect(f.text, _long);
      // Even lines, not a full one with the number alone under it.
      expect(f.width, lessThan(full * .62));
    });

    test('too long for two lines: the name is shortened, not the number', () {
      final f = fit(_endless, 340);
      expect(f.text, startsWith('The Extraordinary'));
      expect(f.text, endsWith('… #12'));
      expect(f.size, 19);
    });

    test('no number, no words to break, no room: still something to draw', () {
      expect(fitLookTitle(_endless, maxWidth: 200, size: 24, minSize: 19).text,
          endsWith('…'));
      final word = fit('${'Abracadabra' * 20} #12', 300).text;
      expect(word, endsWith('… #12'));
      expect(fit(_long, 10).text, '… #12');
      expect(fit('', 200).text, '');
    });
  });

  Future<void> pump(WidgetTester t, String title, Size size,
      {bool rail = false,
      bool left = false,
      bool private = false,
      String issue = '#12',
      double text = 1}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await t.pumpWidget(ProviderScope(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
      child: MaterialApp(
        theme: AppTheme.themeData(Scheme.whitePaper),
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(text)),
            child: child!),
        home: Scaffold(
          body: Stack(children: [
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              bottom: rail ? 0 : null,
              child: ReaderTopBar(
                title: title,
                issue: issue,
                private: private,
                pagesLeft: 10,
                isBookmarked: false,
                isSettingsOpen: false,
                isMoreOpen: false,
                onClose: () {},
                onBookmark: () {},
                onSettings: () {},
                onMore: () {},
                onTitleTap: () {},
                rail: rail,
                railOnLeft: left,
              ),
            ),
          ]),
        ),
      ),
    ));
  }

  String shown(WidgetTester t) => t
      .widget<Text>(find.descendant(
          of: find.byType(LookReaderTitle), matching: find.byType(Text)))
      .data!;

  for (final (name, size) in [
    ('upright', const Size(834, 1194)),
    ('sideways', const Size(1194, 834)),
    ('small, upright', const Size(768, 1024)),
  ]) {
    for (final left in [false, true]) {
      for (final text in [1.0, 2.5]) {
        testWidgets(
            'iPad $name, rail ${left ? 'left' : 'right'}, text $text: '
            'clear of Close and the rail', (t) async {
          for (final title in [_short, _long, _endless]) {
            await pump(t, title, size, rail: true, left: left, text: text);
            expect(t.takeException(), isNull);
            expect(shown(t), endsWith('#12'));
            // The largest text on the smallest iPad has no room for all 83
            // letters of [_long].
            if (title == _short || (title == _long && (size.width > 800 || text == 1))) {
              expect(shown(t), title);
            }
            final tag = t.getRect(find.byType(LookReaderTitle));
            expect(tag.height, greaterThanOrEqualTo(44));
            expect(tag.bottom, lessThan(ReaderTopBar.railTop));
            for (final key in ['reader.back', 'reader.aa', 'reader.more']) {
              expect(tag.overlaps(t.getRect(find.byKey(Key(key)))), isFalse,
                  reason: key);
            }
          }
        });
      }
    }
  }

  for (final size in const [Size(390, 844), Size(320, 568), Size(844, 390)]) {
    for (final text in [1.0, 2.5]) {
      testWidgets('iPhone ${size.width.round()} wide, text $text', (t) async {
        for (final title in [_short, _long, _endless]) {
          await pump(t, title, size, text: text);
          expect(t.takeException(), isNull);
          expect(shown(t), endsWith('#12'));
          final tag = t.getRect(find.byType(LookReaderTitle));
          expect(tag.right, lessThanOrEqualTo(size.width));
          expect(
              t.getRect(find.byType(ReaderTopBar)).bottom, greaterThan(tag.bottom));
          for (final key in ['reader.back', 'reader.aa', 'reader.more']) {
            expect(tag.overlaps(t.getRect(find.byKey(Key(key)))), isFalse,
                reason: key);
          }
        }
      });
    }
  }

  final mark = find.descendant(
      of: find.byType(LookReaderTitle),
      matching: find.byIcon(Icons.visibility_off_rounded));

  for (final (size, rail) in const [
    (Size(834, 1194), true),
    (Size(1194, 834), true),
    (Size(768, 1024), true),
    (Size(390, 844), false),
    (Size(320, 568), false),
    (Size(844, 390), false),
  ]) {
    for (final text in [1.0, 2.5]) {
      testWidgets(
          'read privately, ${size.width.round()} wide, text $text: the mark and '
          'the number both show', (t) async {
        for (final title in [_short, _long, _endless]) {
          await pump(t, title, size, rail: rail, private: true, text: text);
          expect(t.takeException(), isNull);
          expect(shown(t), endsWith('#12'));
          final tag = t.getRect(find.byType(LookReaderTitle));
          final eye = t.getRect(mark);
          final words = t.getRect(find.descendant(
              of: find.byType(LookReaderTitle), matching: find.byType(Text)));
          expect(tag.contains(eye.topLeft), isTrue);
          expect(eye.right, lessThan(words.left));
          expect(words.right, lessThanOrEqualTo(tag.right));
          expect(tag.right, lessThanOrEqualTo(size.width));
          for (final key in ['reader.back', 'reader.aa', 'reader.more']) {
            expect(tag.overlaps(t.getRect(find.byKey(Key(key)))), isFalse,
                reason: key);
          }
        }
        await pump(t, _short, size, rail: rail, text: text);
        expect(mark, findsNothing);
      });
    }
  }

  testWidgets('an annual keeps "Annual 2"', (t) async {
    await pump(t, _endless.replaceFirst('#12', 'Annual 2'),
        const Size(390, 844),
        issue: 'Annual 2', private: true);
    expect(shown(t), endsWith('… Annual 2'));
  });

  testWidgets('VoiceOver reads all of a shortened name', (t) async {
    final semantics = t.ensureSemantics();
    await pump(t, _endless, const Size(390, 844));
    expect(shown(t), isNot(_endless));
    expect(
        t.getSemantics(find.byType(LookReaderTitle)),
        matchesSemantics(
            label: _endless,
            hint: 'Issue details',
            isButton: true,
            hasTapAction: true));
    await pump(t, _endless, const Size(390, 844), private: true);
    expect(find.bySemanticsLabel('$_endless, reading privately'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('More\'s sheet keeps the number too', (t) async {
    final semantics = t.ensureSemantics();
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
        child: MaterialApp(
            theme: AppTheme.themeData(Scheme.whitePaper),
            home: const Scaffold(
                body: LookSheet(
                    title: _endless, issue: '#12', child: SizedBox())))));
    expect(t.takeException(), isNull);
    expect(t.widget<LookHeading>(find.byType(LookHeading)).text,
        endsWith('… #12'));
    expect(find.bySemanticsLabel(_endless), findsWidgets);
    semantics.dispose();
  });
}
