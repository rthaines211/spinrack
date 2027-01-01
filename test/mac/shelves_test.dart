// The shelves as each reader wants them, over a whole window: sizes, joined
// series, covers, new issues, queues, a file's details and the View menu.
import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/providers/library_provider.dart';
import 'package:comic_reader_app/providers/mac_library_provider.dart';
import 'package:comic_reader_app/providers/mac_sizes.dart';
import 'package:comic_reader_app/providers/navigation_provider.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/queue_provider.dart';
import 'package:comic_reader_app/providers/scan_status_provider.dart';
import 'package:comic_reader_app/providers/series_selection.dart';
import 'package:comic_reader_app/screens/mac_settings_screen.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:comic_reader_app/services/mirror/cover_syncer.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:comic_reader_app/widgets/connect_device.dart';
import 'package:comic_reader_app/widgets/cover_flight_route.dart';
import 'package:comic_reader_app/widgets/issue_details.dart';
import 'package:comic_reader_app/widgets/joined_series.dart';
import 'package:comic_reader_app/widgets/mac_menus.dart';
import 'package:comic_reader_app/widgets/shop_parts.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'window_fakes.dart';

const _card = 'Your comics are ready for your iPad and iPhone.';

String _ago(int days) => DateTime.now()
    .toUtc()
    .subtract(Duration(days: days))
    .toIso8601String();

void main() {
  setUp(() => isMac = true);
  tearDown(() => isMac = false);

  late MirrorDatabase db;
  setUp(() => db = memory());

  void go(Window w, [NavDestination to = NavDestination.library]) =>
      w.c.read(navigationProvider.notifier).go(to);

  Future<void> tap(WidgetTester t, Finder what) async {
    await t.tap(what);
    await settle(t);
  }

  group('sizes', () {
    Future<Window> open(WidgetTester t, [Map<String, Object> saved = const {}]) async {
      await fill(db, [
        for (var i = 0; i < 60; i++)
          seriesJson('s$i', 'Series ${'$i'.padLeft(2, '0')}', run('s$i', 'S', 2)),
      ]);
      final w = await pumpWindow(t, db, saved: {'mac_ready_card': 'done', ...saved});
      go(w);
      await settle(t);
      return w;
    }

    testWidgets('Text Size makes words, rows and labels larger, and is kept',
        (t) async {
      final w = await open(t);
      final name = t.getSize(find.text('Series 00')).height;
      final row = t.getSize(find.bySemanticsLabel(RegExp('^Unread'))).height;
      w.menus().settings();
      await settle(t);
      await tap(t, find.text('Normal'));
      await tap(t, find.text('Largest'));
      w.menus().closeWindow();
      await settle(t);
      expect(t.getSize(find.text('Series 00')).height, greaterThan(name * 1.2));
      expect(t.getSize(find.bySemanticsLabel(RegExp('^Unread'))).height,
          greaterThan(row * 1.2));
      expect(w.prefs.getString('mac_text_size'), 'largest');
      await closeWindow(t);

      final again = await open(t, {'mac_text_size': 'largest'});
      expect(again.c.read(textSizeProvider), TextSize.largest);
      expect(t.getSize(find.text('Series 00')).height, greaterThan(name * 1.2));
      await closeWindow(t);
    });

    testWidgets('a comic opens with the bars as they were', (t) async {
      double? scale;
      Widget reader() => readerSized(Builder(builder: (context) {
            scale = MediaQuery.textScalerOf(context).scale(1);
            return const SizedBox();
          }));
      for (final (mac, want) in [(true, 1.0), (false, 1.3)]) {
        isMac = mac;
        await t.pumpWidget(MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
            child: reader()));
        expect(scale, want);
      }
    });

    testWidgets('Cover Size changes the shelves, keeps the place and is kept',
        (t) async {
      final w = await open(t);
      Finder shown(int i) => find.byWidgetPredicate((w) =>
          w is ShelfItem && w.title == 'Series ${'$i'.padLeft(2, '0')}');
      final medium = t.getSize(shown(0)).width;
      await t.drag(find.byType(CustomScrollView).first, const Offset(0, -900));
      await settle(t);
      List<String> inView() => [
            for (final e in find.byType(ShelfItem).evaluate())
              if (t.getRect(find.byWidget(e.widget)).bottom > 120)
                (e.widget as ShelfItem).title!,
          ];
      final first = inView().first;
      await tap(t, find.byTooltip('Cover size'));
      await tap(t, find.text('Large').last);
      await settle(t);
      expect(inView().take(8), contains(first));
      expect(w.prefs.getString('mac_cover_size'), 'large');
      await closeWindow(t);

      await open(t, {'mac_cover_size': 'large'});
      expect(t.getSize(shown(0)).width, greaterThan(medium * 1.2));
      await closeWindow(t);
      await open(t, {'mac_cover_size': 'small'});
      expect(t.getSize(shown(0)).width, lessThan(medium * 0.85));
      await closeWindow(t);
    });
  });

  group('New Issues', () {
    Map<String, dynamic> batman(int n, {int? freshFrom}) =>
        seriesJson('bat', 'Batman', [
          for (var i = 1; i <= n; i++)
            issueJson('bat-$i', 'Batman $i.cbz', number: '$i', more: {
              if (freshFrom != null && i >= freshFrom) 'added_at': _ago(0),
            }),
        ]);

    testWidgets('shows a series being read once issue 26 comes, until it is read',
        (t) async {
      final read = {for (var i = 1; i <= 25; i++) 'bat-$i': _ago(5)};
      final bone = seriesJson('bone', 'Bone', [
        ...run('bone', 'Bone', 2),
        issueJson('bone-3', 'Bone 3.cbz', number: '3', more: {'added_at': _ago(0)}),
      ]);
      await fill(db, [batman(25), bone], read: read);
      final w = await pumpWindow(t, db, saved: {'mac_ready_card': 'done'});
      go(w);
      await settle(t);
      await tap(t, find.text('New Issues'));
      expect(w.c.read(libraryFilterProvider).status, 'new_issues');
      // Bone got one too, but nobody reads it.
      expect(w.c.read(shelfSeriesProvider), isEmpty);

      await fill(db, [batman(26, freshFrom: 26), bone], read: read);
      await settle(t);
      expect([for (final s in w.c.read(shelfSeriesProvider)!) s.id], ['bat']);

      await fill(db, [batman(26, freshFrom: 26), bone],
          read: {...read, 'bat-26': _ago(0)});
      await settle(t);
      expect(w.c.read(shelfSeriesProvider), isEmpty);
      await closeWindow(t);
    });

    testWidgets('a series that is new as a whole is not news', (t) async {
      Map<String, dynamic> at(int i, int days) => issueJson(
          'x-$i', 'X $i.cbz', number: '$i', more: {'added_at': _ago(days)});
      await fill(db, [
        seriesJson('x', 'X', [at(1, 9), at(2, 9), at(3, 9)]),
        seriesJson('y', 'Y', [
          issueJson('y-1', 'Y 1.cbz', number: '1', more: {'added_at': _ago(9)}),
          issueJson('y-2', 'Y 2.cbz', number: '2', more: {'added_at': _ago(3)}),
        ]),
      ], read: {'x-1': _ago(1), 'y-1': _ago(1)});
      final w = await pumpWindow(t, db, saved: {'mac_ready_card': 'done'});
      final heard = w.c.listen(newIssueSeriesProvider, (_, _) {});
      await settle(t);
      expect(heard.read().value, {'y'});
      await closeWindow(t);
    });
  });

  group('the card about the iPad', () {
    final some = [seriesJson('s1', 'Saga', run('s1', 'Saga', 2))];

    testWidgets('comes once, on Series, when the first scan is over', (t) async {
      final w = await pumpWindow(t, db);
      final scan = w.c.read(scanStatusProvider.notifier) as FakeScan;
      scan.become(ScanPhase.scanning);
      await settle(t);
      await fill(db, some);
      await settle(t);
      go(w);
      await settle(t);
      expect(find.text(_card), findsNothing); // still looking
      scan.become(ScanPhase.idle);
      await settle(t);
      expect(find.text(_card), findsOneWidget);
      await tap(t, find.text('Show Scan Code…'));
      expect(find.byType(ConnectDevice), findsWidgets);
      expect(find.text(_card), findsNothing);
      await closeWindow(t);

      final again =
          await pumpWindow(t, db, saved: {'mac_ready_card': w.prefs.getString('mac_ready_card')!});
      go(again);
      await settle(t);
      expect(find.text(_card), findsNothing);
      await closeWindow(t);
    });

    testWidgets('seen and left alone, it does not come back either', (t) async {
      await fill(db, some);
      final w = await pumpWindow(t, db, saved: {'mac_ready_card': 'waiting'});
      // Waits for someone to open Series.
      expect(w.prefs.getString('mac_ready_card'), 'waiting');
      go(w);
      await settle(t);
      expect(find.text(_card), findsOneWidget);
      expect(w.prefs.getString('mac_ready_card'), 'done');
      await closeWindow(t);
    });

    testWidgets('someone who had comics before never sees it', (t) async {
      await fill(db, some);
      final w = await pumpWindow(t, db);
      go(w);
      await settle(t);
      expect(find.text(_card), findsNothing);
      await closeWindow(t);
    });
  });

  group('joined series', () {
    final apart = [
      seriesJson('bat', 'Batman', run('bat', 'Batman', 2)),
      seriesJson('bat2', 'Batman (2016)', run('bat2', 'Batman', 1)),
      seriesJson('saga', 'Saga', run('saga', 'Saga', 1)),
    ];
    final together = [
      seriesJson('bat', 'Batman', [
        ...run('bat', 'Batman', 2),
        issueJson('bat2-1', 'Batman 003.cbz', number: '3', more: {
          'joined_series_id': 'bat2',
          'library_folder': '/Users/me/Comics/Batman (2016)',
        }),
      ], more: {
        'joined': [
          {'id': 'bat2', 'name': 'Batman (2016)'}
        ],
      }),
      apart.last,
    ];

    testWidgets('Join asks which one, tells LCS and can be undone', (t) async {
      await fill(db, apart);
      final w = await pumpWindow(t, db, saved: {'mac_ready_card': 'done'});
      w.c.read(desktopSeriesProvider.notifier).open('bat2');
      go(w);
      await settle(t);
      chooseJoin(t.element(find.byType(Scaffold).last), 'bat2', 'Batman (2016)');
      await settle(t);
      expect(find.text('Join Batman (2016) With Another Series'), findsOneWidget);
      await tap(t, find.text('Batman').last);
      expect(w.lcs.asked, ['join bat2 bat']);
      expect(w.c.read(desktopSeriesProvider), 'bat');
      expect(find.text('Batman (2016) is now part of Batman.'), findsOneWidget);
      await tap(t, find.text('Undo'));
      expect(w.lcs.asked.last, 'join bat2 null');
      await closeWindow(t);
    });

    testWidgets('one page shows both, what was read stays, and it comes apart',
        (t) async {
      await fill(db, together, read: {'bat2-1': '2026-05-01T00:00:00Z'});
      final w = await pumpWindow(t, db, saved: {'mac_ready_card': 'done'});
      w.c.read(desktopSeriesProvider.notifier).open('bat');
      go(w);
      await settle(t);
      expect(find.text('With the comics of Batman (2016)'), findsOneWidget);
      final shown = [for (final s in w.c.read(allSeriesProvider)) s];
      expect([for (final s in shown) s.id], unorderedEquals(['bat', 'saga']));
      final bat = shown.firstWhere((s) => s.id == 'bat');
      expect((bat.readCount, bat.issueCount), (1, 3));
      await tap(t, find.text('Take apart…'));
      await tap(t, find.text('Batman (2016)').last);
      expect(w.lcs.asked, ['join bat2 null']);
      await tap(t, find.text('Undo'));
      expect(w.lcs.asked.last, 'join bat2 bat');
      await closeWindow(t);
    });

    testWidgets('an older LCS is named as the reason', (t) async {
      await fill(db, apart);
      final w = await pumpWindow(t, db, saved: {'mac_ready_card': 'done'});
      go(w);
      await settle(t);
      w.lcs.refuses = ApiException(405, 'Method Not Allowed');
      chooseSeriesCover(t.element(find.byType(Scaffold).last), 'bat', 'bat-2');
      await settle(t);
      expect(find.text("Couldn't change the cover. This needs a newer LCS."),
          findsOneWidget);
      await closeWindow(t);
    });

    test('its files are where they were', () {
      final d = SeriesDetail.fromJson(together.first);
      expect([for (final j in d.joined) (j.id, j.name)],
          [('bat2', 'Batman (2016)')]);
      expect(d.issues.last.joinedSeriesId, 'bat2');
      expect(d.issues.first.joinedSeriesId, isNull);
    });
  });

  testWidgets('another cover for a series, and back to the one before', (t) async {
    await fill(db, [seriesJson('s1', 'Saga', run('s1', 'Saga', 3))]);
    final covers = _Covers();
    final w = await pumpWindow(t, db,
        saved: {'mac_ready_card': 'done'},
        extra: [coverSyncerProvider.overrideWithValue(covers)]);
    w.lcs.cover = 's1-3';
    go(w);
    await settle(t);
    chooseSeriesCover(t.element(find.byType(Scaffold).last), 's1', 's1-2');
    await settle(t);
    expect(find.text('The series has a new cover.'), findsOneWidget);
    // At once, not with the next regular sync.
    expect(covers.fetched, 1);
    await tap(t, find.text('Undo'));
    expect(w.lcs.asked, ['cover s1 s1-2', 'cover s1 s1-3']);
    expect(covers.fetched, 2);
    await closeWindow(t);
  });

  testWidgets('⌘A in the search field takes its words, not the series', (t) async {
    await fill(db, [seriesJson('s1', 'Saga', run('s1', 'Saga', 3))]);
    final w = await pumpWindow(t, db, saved: {'mac_ready_card': 'done'});
    go(w);
    await settle(t);
    Future<void> all() async {
      await t.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyA);
      await t.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await settle(t);
    }

    final field = find.byType(EditableText).first;
    await t.tap(field);
    await t.enterText(field, 'sag');
    await settle(t);
    await all();
    final words = t.widget<EditableText>(field).controller;
    expect(words.selection.textInside(words.text), 'sag');
    expect(w.c.read(seriesSelectionProvider), isEmpty);
    await closeWindow(t);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  group('reading queues', () {
    Future<Window> open(WidgetTester t) async {
      await fill(db, [
        for (final n in ['Akira', 'Bone', 'Chew'])
          seriesJson(n.toLowerCase(), n, run(n, n, 1)),
      ]);
      final w = await pumpWindow(t, db, saved: {'mac_ready_card': 'done'});
      final q = w.c.read(queueActionsProvider);
      w.c.listen(queuesProvider, (_, _) {});
      q.create('Next', seriesIds: ['akira', 'bone', 'gone', 'chew']).ignore();
      await settle(t);
      q.create('Later', seriesIds: ['bone']).ignore();
      await settle(t);
      w.menus().queues!();
      await settle(t);
      return w;
    }

    List<(String, List<String>)> saved(Window w) => [
          for (final q in w.c.read(queuesProvider).value!) (q.name, q.seriesIds),
        ];

    testWidgets('rename, move, delete and undo', (t) async {
      final w = await open(t);
      await tap(t, find.byTooltip('Move Later up'));
      expect([for (final q in saved(w)) q.$1], ['Later', 'Next']);

      await tap(t, find.byTooltip('More for Later'));
      await tap(t, find.text('Rename…'));
      await t.enterText(find.byType(EditableText).last, 'This Summer');
      await tap(t, find.text('Rename'));
      expect([for (final q in saved(w)) q.$1], ['This Summer', 'Next']);

      await tap(t, find.byTooltip('More for This Summer'));
      await tap(t, find.text('Delete'));
      expect([for (final q in saved(w)) q.$1], ['Next']);
      await tap(t, find.text('Undo'));
      expect('${saved(w)}', '[(This Summer, [bone]), (Next, [akira, bone, gone, chew])]');
      await tap(t, find.text('Close'));
      await closeWindow(t);
    });

    testWidgets('the order of what is in one; a series that is away is kept',
        (t) async {
      final w = await open(t);
      await tap(t, find.text('Next'));
      await tap(t, find.byTooltip('Move Chew up'));
      expect(saved(w).first.$2, ['akira', 'chew', 'bone', 'gone']);
      await tap(t, find.byTooltip('More for Akira'));
      await tap(t, find.text('Remove from Next'));
      expect(saved(w).first.$2, ['chew', 'bone', 'gone']);
      await tap(t, find.text('Close'));
      await closeWindow(t);
    });
  });

  group("a file's details", () {
    Future<Window> open(WidgetTester t,
        {Map<String, Object> saved = const {}, Size size = const Size(1280, 800)}) async {
      await fill(db, [
        seriesJson('s1', 'Saga', [
          issueJson('a', 'Saga 001.cbz', number: '1', more: {
            'summary': 'A child is born.', 'writer': 'Brian K. Vaughan',
            'characters': ['Alana', 'Marko'], 'cover_date': '2012-03-14',
          }),
          issueJson('b', 'Saga 002.cbz', number: '2'),
        ]),
      ]);
      final w = await pumpWindow(t, db,
          size: size, saved: {'mac_ready_card': 'done', ...saved});
      w.c.read(desktopSeriesProvider.notifier).open('s1');
      w.c.read(seriesFilesProvider.notifier).show(true);
      go(w);
      await settle(t);
      return w;
    }

    Finder inPanel(String text) => find.descendant(
        of: find.byType(IssueDetailsPanel), matching: find.textContaining(text));

    testWidgets('show what is known of the chosen one', (t) async {
      await open(t);
      expect(inPanel('Choose a file'), findsOneWidget);
      await tap(t, find.byKey(const ValueKey('issue-row-a')));
      for (final known in [
        'A child is born.', 'Brian K. Vaughan', 'Alana, Marko', //
        '24 pages', '2012-03-14',
      ]) {
        expect(inPanel(known), findsOneWidget, reason: known);
      }
      await tap(t, find.byKey(const ValueKey('issue-row-b')));
      expect(inPanel('No story text'), findsOneWidget);
      for (final unknown in ['Characters', 'Writer', 'null', 'Teams']) {
        expect(inPanel(unknown), findsNothing, reason: unknown);
      }
      await closeWindow(t);
    });

    testWidgets('can be put away, and stay so', (t) async {
      final w = await open(t);
      await tap(t, find.text('Hide Details'));
      expect(find.byType(IssueDetailsPanel), findsNothing);
      expect(w.prefs.getBool('mac_details_panel'), isFalse);
      await closeWindow(t);
      await open(t, saved: {'mac_details_panel': false});
      expect(find.byType(IssueDetailsPanel), findsNothing);
      await tap(t, find.text('Show Details'));
      expect(find.byType(IssueDetailsPanel), findsOneWidget);
      await closeWindow(t);
    });

    testWidgets('fit the smallest window', (t) async {
      await open(t, size: const Size(960, 640));
      expect(find.byType(IssueDetailsPanel), findsNothing); // no room unasked
      await tap(t, find.text('Show Details'));
      await tap(t, find.byKey(const ValueKey('issue-row-a')));
      expect(inPanel('A child is born.'), findsOneWidget);
      expect(t.takeException(), isNull);
      await closeWindow(t);
    });
  });

  testWidgets('the View menu sorts, switches and ticks what is on', (t) async {
    await fill(db, [
      seriesJson('a', 'Akira', run('a', 'A', 1), more: {'year': 1990}),
      seriesJson('b', 'Bone', run('b', 'B', 1), more: {'year': 1985}),
    ]);
    final w = await pumpWindow(t, db, saved: {'mac_ready_card': 'done'});
    List<String> ticks() => menuTicks(null, w.menus().look);
    // On the Server page there is nothing to sort.
    expect(ticks().where((s) => s.startsWith('Sort By')), isEmpty);

    go(w);
    await settle(t);
    expect(ticks(), contains('Sort By/Name'));
    final year =
        w.menus().look.sorts.firstWhere((s) => s.$2.contains('Year')).$1;
    w.menus().look.sortBy!(year);
    await settle(t);
    expect(ticks().where((s) => s.startsWith('Sort By')), isNot(contains('Sort By/Name')));
    final before = [for (final s in w.c.read(shelfSeriesProvider)!) s.id];
    expect(before.toSet(), {'a', 'b'});
    expect(ticks(), isNot(contains('Covers')));

    w.c.read(desktopSeriesProvider.notifier).open('a');
    await settle(t);
    expect(ticks(), contains('Covers'));
    w.menus().look.showFiles!(true);
    await settle(t);
    expect(ticks(), allOf(contains('Files'), isNot(contains('Covers'))));
    expect(find.byKey(const ValueKey('issue-row-a-1')), findsOneWidget);

    w.menus().look.setCovers!(CoverSize.small);
    w.menus().look.setText!(TextSize.large);
    await settle(t);
    expect(ticks(), containsAll(['Cover Size/Small', 'Text Size/Large']));
    // Settings is in front: the shelves can't be sorted behind it.
    w.menus().settings();
    await settle(t);
    expect(find.byType(MacSettingsScreen), findsOneWidget);
    expect(w.menus().look.sortBy, isNull);
    await closeWindow(t);
  });
}

class _Covers extends Fake implements CoverSyncer {
  int fetched = 0;
  @override
  Future<void> syncCovers() async => fetched++;
}
