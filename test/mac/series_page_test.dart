import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/models/review_item.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/providers/library_provider.dart';
import 'package:comic_reader_app/providers/mac_history_provider.dart';
import 'package:comic_reader_app/providers/mac_library_provider.dart';
import 'package:comic_reader_app/providers/mac_series_page.dart';
import 'package:comic_reader_app/providers/mac_server_provider.dart';
import 'package:comic_reader_app/providers/navigation_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/review_provider.dart';
import 'package:comic_reader_app/screens/reader_screen.dart';
import 'package:comic_reader_app/services/mac_server.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../widgets/desktop_series_detail_test.dart' show pumpDetail, series;

SeriesIssue _i(String n,
        {String status = 'unread',
        String? title,
        String? summary,
        String end = 'cbz',
        DateTime? added}) =>
    SeriesIssue(
      id: 'c$n',
      name: 'Saga ${n.padLeft(3, '0')} (2012).$end',
      number: n,
      coverUrl: '',
      status: status,
      title: title,
      summary: summary,
      filePages: 24,
      addedAt: added,
    );

final _sources = DetailSources.fromJson({
  'url': 'https://comicvine.gamespot.com/volume/4050-1/',
  'missing': [4, 7],
  'sizes': {'c1': 52000000, 'c2': 9100000, 'c10': 1230000000},
});

Object _from(DetailSources? s) =>
    detailSourcesProvider.overrideWith((ref, id) async => s);

final _run = [
  for (final n in [1, 2, 3, 5, 6, 8]) _i('$n', status: n < 3 ? 'completed' : 'unread'),
];

class _Reveals extends MacServer {
  final paths = <List<String>>[];
  @override
  Future<void> revealAllInFinder(List<String> asked) async => paths.add(asked);
}

void main() {
  setUp(() => isMac = true);
  tearDown(() => isMac = false);

  Finder cover(String n) => find.byKey(ValueKey('issue-c$n'));
  Finder row(String n) => find.byKey(ValueKey('issue-row-c$n'));

  testWidgets('missing issues have empty frames, which can be turned off',
      (t) async {
    final h = t.ensureSemantics();
    final c = await pumpDetail(t, series(_run), extra: [_from(_sources)]);
    await t.pump();
    expect(find.text('Missing 4 and 7'), findsOneWidget);
    expect(find.bySemanticsLabel('Issue 4, missing'), findsOneWidget);
    expect(find.bySemanticsLabel('Issue 7, missing'), findsOneWidget);
    // In its place: after #3, before #5.
    final x4 = t.getCenter(find.text('#4')).dx;
    expect(x4, greaterThan(t.getCenter(cover('3')).dx));
    expect(x4, lessThan(t.getCenter(cover('5')).dx));
    await t.tap(find.text('Hide empty frames'));
    await t.pump();
    expect(find.text('#4'), findsNothing);
    expect(find.text('Missing 4 and 7'), findsOneWidget);
    expect(c.read(sharedPrefsProvider).getBool('mac_missing_frames'), isFalse);
    h.dispose();
  });

  test('what is missing without a match, or with the server off', () {
    expect(missingFrom(series(_run), null), [4, 7]);
    // One file with two issues in it.
    final two = SeriesIssue(
        id: 'x', name: 'Saga 006-007.cbz', number: '6', coverUrl: '', status: 'unread');
    expect(missingFrom(series([for (final i in _run) i.number == '6' ? two : i]), null),
        [4]);
    // The match knows better: there never was a #4.
    expect(
        missingFrom(series(_run),
            DetailSources.fromJson({'url': 'https://x', 'missing': [7]})),
        [7]);
    // A series joined to this one has it.
    const joined = SeriesIssue(
        id: 'j', name: 'Saga (2012) 004.cbz', number: '4', coverUrl: '',
        status: 'unread', joinedSeriesId: 'other');
    expect(missingFrom(series([..._run, joined]), null), [7]);
    expect(
        missingFrom(series([..._run, joined]),
            DetailSources.fromJson({'url': 'https://x', 'missing': [4, 7]})),
        [7]);
  });

  testWidgets('read comics can be hidden, for one series, and stay so',
      (t) async {
    final c = await pumpDetail(t, series(_run), extra: [_from(null)]);
    await t.tap(find.text('Hide Read'));
    await t.pump();
    expect(cover('1'), findsNothing);
    expect(cover('3'), findsOneWidget);
    expect(find.text('Show 2 Read'), findsOneWidget);
    expect(c.read(sharedPrefsProvider).getStringList('mac_hide_read'), ['s1']);
    // Another start of LCS.
    c.invalidate(hideReadProvider);
    expect(c.read(hideReadProvider), {'s1'});
    await t.tap(find.text('Show 2 Read'));
    await t.pump();
    expect(cover('1'), findsOneWidget);
    expect(c.read(sharedPrefsProvider).getStringList('mac_hide_read'), isEmpty);
  });

  testWidgets('all read and hidden says so, with the way out', (t) async {
    await pumpDetail(
        t, series([for (final n in ['1', '2']) _i(n, status: 'completed')]),
        extra: [_from(null)]);
    await t.tap(find.text('Hide Read'));
    await t.pump();
    expect(find.text('2 read issues are hidden.'), findsOneWidget);
    await t.tap(find.text('Show Read Issues'));
    await t.pump();
    expect(cover('1'), findsOneWidget);
  });

  testWidgets('finding an issue by number or title; Esc shows all, then leaves',
      (t) async {
    var left = 0;
    final c = await pumpDetail(
        t,
        series([
          _i('21'),
          _i('212', status: 'completed', title: 'The Hunt'),
          _i('300', title: 'Peace'),
        ]),
        onBack: () => left++,
        extra: [_from(null)]);
    // Hidden, a read one is still found.
    c.read(hideReadProvider.notifier).toggle('s1');
    await t.enterText(find.byType(TextField), '212');
    await t.pump();
    expect(cover('212'), findsOneWidget);
    expect(cover('21'), findsNothing);
    await t.enterText(find.byType(TextField), 'hunt');
    await t.pump();
    expect(cover('212'), findsOneWidget);
    expect(cover('300'), findsNothing);
    await t.enterText(find.byType(TextField), 'zzz');
    await t.pump();
    expect(find.textContaining('“zzz”'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    expect(cover('300'), findsOneWidget);
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text, '');
    expect(left, 0);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(left, 1);
  });

  test('digits are a number before they are part of a file name', () {
    final all = [_i('2'), _i('20'), _i('12', title: 'Year 2012')];
    List<String?> found(String words) =>
        [for (final i in findIssues(all, words)) i.number];
    expect(found('2012'), ['12']); // not every file from 2012
    expect(found('2'), ['2', '20', '12']);
    expect(found('#20'), ['20']);
    expect(found('002'), ['2', '20']);
    expect(found(' '), ['2', '20', '12']);
    expect(found('YEAR'), ['12']);
  });

  testWidgets('Space looks at a comic, the arrows go on, Space closes',
      (t) async {
    await pumpDetail(
        t,
        series([
          _i('1', title: 'One', summary: 'It begins.'),
          _i('2', title: 'Two', summary: 'It goes on.'),
          _i('3', title: 'Three'),
        ]),
        extra: [_from(null)]);
    Future<void> press(LogicalKeyboardKey k) async {
      await t.sendKeyEvent(k);
      await t.pumpAndSettle();
    }

    for (var i = 0; i < 40; i++) {
      final on = FocusManager.instance.primaryFocus?.debugLabel;
      if (on == 'issue c1') break;
      await press(LogicalKeyboardKey.tab);
    }
    await press(LogicalKeyboardKey.space);
    expect(find.text('It begins.'), findsOneWidget);
    expect(find.text('24 pages · Unread'), findsOneWidget);
    expect(find.byType(ReaderScreen), findsNothing);
    await press(LogicalKeyboardKey.arrowRight);
    expect(find.text('It goes on.'), findsOneWidget);
    await press(LogicalKeyboardKey.arrowRight);
    await press(LogicalKeyboardKey.arrowRight); // the last one
    expect(find.text('No story text for this one.'), findsOneWidget);
    await press(LogicalKeyboardKey.arrowLeft);
    await press(LogicalKeyboardKey.space);
    expect(find.text('It goes on.'), findsNothing);
    // The keys go on from there.
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'issue c2');
  });

  group('files', () {
    Future<ProviderContainer> files(WidgetTester t, List<SeriesIssue> issues,
        {List<Object> extra = const []}) async {
      final c = await pumpDetail(t, series(issues),
          extra: [_from(_sources), ...extra]);
      await t.tap(find.byTooltip('Files'));
      await t.pump();
      await t.pump();
      return c;
    }

    List<String> order(WidgetTester t) => [
          for (final e in find
              .byWidgetPredicate((w) =>
                  w.key is ValueKey &&
                  '${(w.key as ValueKey).value}'.startsWith('issue-row-'))
              .evaluate())
            '${(e.widget.key as ValueKey).value}'.substring(10),
        ];

    Future<void> column(WidgetTester t, String name) async {
      await t.tap(find.byTooltip('Choose columns'));
      await t.pumpAndSettle();
      await t.tap(find.text(name).last);
      await t.pumpAndSettle();
    }

    testWidgets('columns for size, kind and when it came, kept and sorted',
        (t) async {
      final issues = [
        _i('1', added: DateTime(2026, 12, 30)),
        _i('2', end: 'cbr', added: DateTime(2026, 12, 2)),
        _i('10'),
      ];
      final c = await files(t, issues);
      expect(find.text('Size'), findsNothing);
      await column(t, 'Size');
      await column(t, 'Kind');
      await column(t, 'Added');
      for (final s in ['52.0 MB', '9.1 MB', '1.23 GB', 'CBR', '2026-12-30']) {
        expect(find.text(s), findsOneWidget, reason: s);
      }
      await t.tap(find.text('Size'));
      await t.pump();
      expect(order(t), ['c2', 'c1', 'c10']);
      await t.tap(find.text('Size'));
      await t.pump();
      expect(order(t), ['c10', 'c1', 'c2']);
      // One without a date is last either way.
      await t.tap(find.text('Added'));
      await t.pump();
      expect(order(t), ['c2', 'c1', 'c10']);
      await t.tap(find.text('Added'));
      await t.pump();
      expect(order(t), ['c1', 'c2', 'c10']);

      // LCS starts again: Files, these columns, sorted like this.
      c
        ..invalidate(seriesFilesProvider)
        ..invalidate(filesLookProvider);
      expect(c.read(seriesFilesProvider), isTrue);
      final look = c.read(filesLookProvider);
      expect((look.sort, look.ascending), (IssueSort.added, false));
      expect(look.columns.toSet(),
          containsAll([IssueSort.size, IssueSort.kind, IssueSort.added]));

      // Not sorted by a column that was taken away.
      await t.pump();
      await column(t, 'Added');
      expect(c.read(filesLookProvider).sort, IssueSort.number);
      expect(order(t), ['c1', 'c2', 'c10']);
    });

    testWidgets('a column just picked gets its room first', (t) async {
      await files(t, [_i('1', title: 'A long title')]);
      t.view.physicalSize = const Size(760, 700);
      await t.pump();
      await t.pump();
      expect(find.text('Status'), findsOneWidget);
      await column(t, 'Size');
      expect(find.text('Size'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.tap(find.byTooltip('Choose columns'));
      await t.pumpAndSettle();
      expect(find.text('Title (window too narrow)'), findsOneWidget);
    });

    testWidgets('Finder selects every comic that is selected', (t) async {
      final mac = _Reveals();
      await files(t, [_i('1'), _i('2'), _i('10')],
          extra: [macServerClientProvider.overrideWithValue(mac)]);
      await t.tap(row('1'));
      await t.pump(const Duration(milliseconds: 400));
      await t.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await t.tap(row('10'));
      await t.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await t.pump(const Duration(milliseconds: 400));
      final g = await t.startGesture(t.getCenter(row('10')),
          kind: PointerDeviceKind.mouse, buttons: kSecondaryMouseButton);
      await g.up();
      await t.pumpAndSettle();
      await t.tap(find.text('Show in Finder').last);
      await t.pumpAndSettle();
      expect(mac.paths, [
        ['/lib/Saga/Saga 001 (2012).cbz', '/lib/Saga/Saga 010 (2012).cbz'],
      ]);
    });

    testWidgets('Space looks at the row the keys are on', (t) async {
      await files(t, [_i('1', summary: 'First.'), _i('2', summary: 'Second.')]);
      // The details beside the files have the same words.
      await t.tap(find.text('Hide Details'));
      await t.pump();
      await t.tap(row('1'));
      await t.pump(const Duration(milliseconds: 400));
      await t.sendKeyEvent(LogicalKeyboardKey.space);
      await t.pumpAndSettle();
      expect(find.text('First.'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pumpAndSettle();
      expect(find.text('Second.'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.text('Second.'), findsNothing);
      // The next key goes on from the second one.
      await t.sendKeyEvent(LogicalKeyboardKey.space);
      await t.pumpAndSettle();
      expect(find.text('Second.'), findsOneWidget);
    });
  });

  group('the back link', () {
    Future<ProviderContainer> open(WidgetTester t, void Function(ProviderContainer) go,
        {VoidCallback? onBack}) async {
      SharedPreferences.setMockInitialValues({});
      final c = await pumpDetail(t, series(_run), onBack: onBack, extra: [
        _from(null),
        allSeriesProvider.overrideWithValue([
          for (final (id, name) in [('s1', 'Saga'), ('s2', 'Bone')])
            Series.fromJson({'id': id, 'name': name, 'cover_url': ''}),
        ]),
      ]);
      go(c);
      await t.pump();
      c.read(navigationProvider.notifier).go(NavDestination.library);
      c.read(desktopSeriesProvider.notifier).open('s1');
      await t.pump();
      await t.pump();
      return c;
    }

    testWidgets('says Inbox, and goes there, as Esc does', (t) async {
      for (final esc in [false, true]) {
        final c = await open(t,
            (c) => c.read(navigationProvider.notifier).go(NavDestination.review));
        expect(find.byTooltip('Back to Inbox'), findsOneWidget);
        esc
            ? await t.sendKeyEvent(LogicalKeyboardKey.escape)
            : await t.tap(find.text('Inbox'));
        await t.pump();
        expect(c.read(navigationProvider), NavDestination.review);
        await t.pumpWidget(const SizedBox());
      }
    });

    testWidgets('says Unread, and closes the series over it', (t) async {
      var left = 0;
      await open(t, (c) {
        c.read(navigationProvider.notifier).go(NavDestination.library);
        c.read(libraryFilterProvider.notifier).setStatus('unread');
      }, onBack: () => left++);
      await t.tap(find.text('Unread').first);
      expect(find.byTooltip('Back to Unread'), findsOneWidget);
      expect(left, 1);
    });

    testWidgets('from another series it names that one', (t) async {
      final c = await open(t, (c) {
        c.read(navigationProvider.notifier).go(NavDestination.library);
        c.read(desktopSeriesProvider.notifier).open('s2');
      });
      await t.tap(find.text('Bone'));
      await t.pump();
      expect(c.read(desktopSeriesProvider), 's2');
      expect(c.read(macHistoryProvider).forward, isNotEmpty);
    });
  });
}
