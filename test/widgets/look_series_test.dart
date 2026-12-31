import 'dart:async';

import 'package:comic_reader_app/config/app_theme.dart';
import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/config/scheme.dart';
import 'package:comic_reader_app/models/bookmark.dart';
import 'package:comic_reader_app/models/creator.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/providers/cache_providers.dart';
import 'package:comic_reader_app/providers/connectivity_provider.dart';
import 'package:comic_reader_app/providers/cover_color_provider.dart';
import 'package:comic_reader_app/providers/download_provider.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/library_provider.dart';
import 'package:comic_reader_app/screens/series_detail_screen.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:comic_reader_app/services/cover_color.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:comic_reader_app/widgets/look_controls.dart';
import 'package:comic_reader_app/widgets/look_cover_header.dart';
import 'package:comic_reader_app/widgets/look_motion.dart';
import 'package:comic_reader_app/widgets/look_parts.dart';
import 'package:comic_reader_app/widgets/look_series.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Net extends ConnectivityNotifier {
  _Net(this.online);
  final bool online;
  @override
  bool build() => online;
}

class _Quiet extends ApiClient {
  _Quiet() : super(baseUrl: 'http://x', deviceId: 't');
  @override
  Future<void> batchUpdateProgress(List<Map<String, dynamic>> items) async {}
  @override
  Future<void> batchDeleteProgress(List<String> comicIds,
      {int? readAtMs}) async {}
}

SeriesDetail _detail(List<(String?, String)> issues,
        {String name = 'Moth Season',
        String? about,
        List<Creator> creators = const [],
        List<String> genres = const []}) =>
    SeriesDetail(
      id: 's',
      name: name,
      folderPath: '',
      issueCount: issues.length,
      readCount: issues.where((i) => i.$2 == 'completed').length,
      coverUrl: '',
      publisher: 'Lantern Press',
      startYear: 2024,
      description: about,
      creators: creators,
      genres: genres,
      issues: [
        for (final (i, (number, status)) in issues.indexed)
          SeriesIssue(
            id: 'c$i',
            name: 'Moth Season $i.cbz',
            number: number,
            coverUrl: '',
            status: status,
            totalPages: 28,
            currentPage: switch (status) {
              'in_progress' => 13,
              'completed' => 28,
              _ => null,
            },
          ),
      ],
    );

final _opened = <(String, int?)>[];

Future<void> _pump(
  WidgetTester t,
  SeriesDetail detail, {
  Size size = const Size(600, 1400),
  double text = 1,
  bool online = true,
  bool local = false,
  Set<String> onDevice = const {},
  SeriesIssue? resume,
  VoidCallback? onClose,
  MirrorDatabase? db,
}) async {
  _opened.clear();
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await t.pumpWidget(ProviderScope(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      connectivityProvider.overrideWith(() => _Net(online)),
      isCustomSourceProvider.overrideWithValue(false),
      isLocalSourceProvider.overrideWithValue(local),
      onDeviceProvider.overrideWithValue(
          (comicIds: onDevice, perSeries: const <String, int>{})),
      issueCoverPathsProvider.overrideWith((ref) => Stream.value(const {})),
      coverColorProvider.overrideWith((ref, id) => CoverColor.none),
      apiClientProvider.overrideWithValue(_Quiet()),
      syncQueueProvider.overrideWithValue(null),
      syncEngineProvider.overrideWithValue(null),
      downloadManagerProvider.overrideWithValue(null),
      if (db != null) mirrorDbProvider.overrideWithValue(db),
    ],
    child: MaterialApp(
      theme: AppTheme.themeData(Scheme.whitePaper),
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(text)),
          child: child!),
      home: Scaffold(
        body: LookSeriesPage(
          detail: detail,
          resume: resume ?? (online ? detail.nextUnread : null),
          onClose: onClose,
          onOpen: (issue, {page}) => _opened.add((issue.id, page)),
          onDownload: () {},
        ),
      ),
    ),
  ));
  await _settle(t);
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 120));
  }
}

String _button(WidgetTester t) =>
    t.widget<LookButton>(find.byType(LookButton)).label;

MirrorDatabase _db() {
  final db = MirrorDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  return db;
}

Future<Map<String, int>> _pages(MirrorDatabase db) async => {
      for (final r in await db.select(db.progressRows).get())
        r.comicId: r.currentPage
    };

void main() {
  setUp(() => newLook = true);
  tearDown(() => newLook = false);

  group('the button says what it does', () {
    for (final (issues, label, opens) in [
      ([('1', 'unread'), ('2', 'unread')], 'Start #1', ('c0', null)),
      ([('1', 'completed'), ('2', 'in_progress')], 'Read #2', ('c1', null)),
      ([('1', 'completed'), ('2', 'unread')], 'Read #2', ('c1', null)),
      ([('1', 'completed'), ('2', 'completed')], 'Read again', ('c0', 0)),
      ([(null, 'unread')], 'Start reading', ('c0', null)),
      ([(null, 'in_progress')], 'Keep reading', ('c0', null)),
    ]) {
      testWidgets(label, (t) async {
        await _pump(t, _detail(issues));
        expect(_button(t), label);
        await t.tap(find.byType(LookButton));
        await _settle(t);
        expect(_opened, [opens]);
      });
    }

    testWidgets('offline with nothing here', (t) async {
      await _pump(t, _detail([('1', 'unread'), ('2', 'unread')]),
          online: false);
      expect(find.byType(LookButton), findsNothing);
      expect(find.textContaining('Offline.'), findsOneWidget);
      expect(find.text('Download'), findsNothing);
      // Issues that aren't here can't be opened.
      await t.tap(find.byType(LookIssueTile).first, warnIfMissed: false);
      expect(_opened, isEmpty);
    });
  });

  testWidgets('a summary keeps its paragraphs, once it is open', (t) async {
    const text = 'One.\n\nThe second one goes on for longer.';
    await t.pumpWidget(MaterialApp(
        theme: AppTheme.themeData(Scheme.whitePaper),
        home: const Material(child: LookSummary(text))));
    expect(find.text('One. The second one goes on for longer.'), findsOneWidget);
    await t.tap(find.text('More'));
    await t.pump();
    expect(find.text(text), findsOneWidget);
    expect(find.text('Less'), findsOneWidget);
  });

  testWidgets('facts: publisher, how far, and the time left', (t) async {
    await _pump(
        t, _detail([('1', 'completed'), ('2', 'in_progress'), ('3', 'unread')]));
    expect(find.text('Lantern Press, 2024'), findsOneWidget);
    expect(find.text('1 of 3 read'), findsOneWidget);
    // 15 pages of #2 and 28 of #3 at 30 seconds a page.
    expect(find.text('22 min to finish'), findsOneWidget);
    expect(find.text('Page 14'), findsOneWidget);
  });

  testWidgets('covers show gaps; the list says pages and ticks read',
      (t) async {
    final semantics = t.ensureSemantics();
    final db = _db();
    await _pump(t, _detail([('1', 'completed'), ('2', 'unread'), ('4', 'unread')]),
        db: db);
    expect(find.text('Missing'), findsOneWidget);
    expect(find.text('#3'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Show a list'));
    await _settle(t);
    expect(find.text('Missing'), findsNothing);
    expect(find.text('Unread, 28 pages'), findsNWidgets(2));
    await t.tap(find.byType(LookTick).at(1));
    await _settle(t);
    expect(await _pages(db), {'c1': 28});
    semantics.dispose();
  });

  testWidgets('unread first puts what is under way on top', (t) async {
    final semantics = t.ensureSemantics();
    await _pump(
        t, _detail([('1', 'completed'), ('2', 'unread'), ('3', 'in_progress')]));
    await t.tap(find.bySemanticsLabel('Show unread first'));
    await _settle(t);
    final order = [
      for (final e in find.byType(LookIssueTile).evaluate())
        (e.widget as LookIssueTile).issue.number
    ];
    expect(order, ['3', '2', '1']);
    semantics.dispose();
  });

  testWidgets('Mark read, then Undo puts every issue back where it was',
      (t) async {
    final db = _db();
    await db.saveProgressLocal(comicId: 'c0', currentPage: 28, totalPages: 28);
    await db.saveProgressLocal(comicId: 'c1', currentPage: 13, totalPages: 28);
    await _pump(
        t, _detail([('1', 'completed'), ('2', 'in_progress'), ('3', 'unread')]),
        db: db);
    await t.tap(find.text('Mark read'));
    await _settle(t);
    expect(await _pages(db), {'c0': 28, 'c1': 28, 'c2': 28});
    expect(find.text('All 3 issues marked read'), findsOneWidget);
    await t.tap(find.text('Undo'));
    await _settle(t);
    expect(await _pages(db), {'c0': 28, 'c1': 13});
  });

  testWidgets('Mark unread asks first when bookmarks would go', (t) async {
    final db = _db();
    await db.saveProgressLocal(comicId: 'c0', currentPage: 28, totalPages: 28);
    await db.saveBookmarks('c0', [
      Bookmark(
          id: '', comicId: 'c0', pageNum: 3, note: null, createdAt: DateTime(2024))
    ]);
    await _pump(t, _detail([('1', 'completed')]), db: db);
    await t.tap(find.text('Mark unread'));
    await _settle(t);
    expect(find.text('Mark unread?'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await _settle(t);
    expect(await _pages(db), {'c0': 28});
    await t.tap(find.text('Mark unread'));
    await _settle(t);
    await t.tap(find.text('Mark unread and remove them'));
    await _settle(t);
    expect(await _pages(db), isEmpty);
  });

  testWidgets('a hold on an issue marks it, and hides server-only rows',
      (t) async {
    final db = _db();
    await _pump(t, _detail([('1', 'unread'), ('2', 'unread')]), db: db);
    await t.longPress(find.byType(LookIssueTile).last);
    await _settle(t);
    expect(find.text('Moth Season #2'), findsOneWidget);
    expect(find.text('Rename the file'), findsNothing);
    await t.tap(find.text('Mark as read'));
    await _settle(t);
    expect(await _pages(db), {'c1': 28});
  });

  testWidgets('the hold menu downloads through the page under it', (t) async {
    await _pump(t, _detail([('1', 'unread'), ('2', 'unread')]));
    await t.longPress(find.byType(LookIssueTile).last);
    await _settle(t);
    await t.tap(find.text('Download').last);
    await _settle(t);
    expect(t.takeException(), isNull);
    expect(find.byType(LookIssueMenu), findsNothing);
  });

  testWidgets('comics on the device offer Delete, not Download', (t) async {
    await _pump(t, _detail([('1', 'unread'), ('2', 'unread')]), local: true);
    expect(find.text('Download'), findsNothing);
    await t.longPress(find.byType(LookIssueTile).last);
    await _settle(t);
    expect(find.textContaining('Delete from this'), findsOneWidget);
    expect(find.text('Download'), findsNothing);
  });

  testWidgets('everyone who made it is in the open, with the genres',
      (t) async {
    await _pump(
        t,
        _detail([('1', 'unread'), ('2', 'unread')],
            creators: const [
              // Older metadata: two people in one entry, one person twice.
              Creator(name: 'Ines Calder, Tomas Reyk', role: 'writer'),
              Creator(name: 'Ines Calder', role: 'cover'),
              Creator(name: 'Ada Quill', role: 'letterer'),
              Creator(name: 'Bo Lind', role: 'production'),
            ],
            genres: const ['Mystery', 'Sea']));
    for (final (label, words) in const [
      ('Written by', 'Ines Calder, Tomas Reyk'),
      ('Covers by', 'Ines Calder'),
      ('Letters by', 'Ada Quill'),
      ('Also by', 'Bo Lind'),
      ('Genres', 'Mystery, Sea'),
    ]) {
      expect(find.text(label), findsOneWidget);
      expect(find.text(words), findsOneWidget);
    }
    // Nothing is known, so nothing is said.
    expect(find.text('Art by'), findsNothing);
    expect(find.text('Published'), findsNothing);
  });

  testWidgets('an issue shows its title, and the hold menu what it is about',
      (t) async {
    final plain = _detail([('1', 'unread'), ('2', 'unread')]);
    await _pump(
        t,
        SeriesDetail(
          id: 's',
          name: 'Moth Season',
          folderPath: '',
          issueCount: 2,
          readCount: 0,
          coverUrl: '',
          issues: [
            SeriesIssue.fromJson(const {
              'id': 'a',
              'name': 'Moth Season 1.cbz',
              'number': '1',
              'title': 'The Lamp',
              'cover_date': '2024-03-01',
              'summary': 'A moth finds a lamp.',
              'writer': 'Ines Calder [12], Tomas Reyk [13]',
              'characters': ['Moth', 'Lamp'],
              'penciller': 'Ada Quill',
              'format': 'annual',
            }),
            // Komga gives the file's name as the title.
            SeriesIssue.fromJson(const {
              'id': 'b',
              'name': 'Moth Season 2.cbz',
              'number': '2',
              'title': 'Moth Season 2',
              'cover_date': '2025-01-01',
            }),
          ],
        ));
    expect(plain.issues.first.characters, isEmpty);
    expect(find.text('The Lamp'), findsOneWidget);
    expect(find.text('Moth Season 2'), findsNothing);
    expect(find.text('Mar 2024 to Jan 2025'), findsOneWidget);
    // Tiles match whether or not they have a title.
    final sizes = t.renderObjectList<RenderBox>(find.byType(LookIssueCover));
    expect({for (final b in sizes) b.size}, hasLength(1));
    await t.longPress(find.byType(LookIssueTile).first);
    await _settle(t);
    expect(find.text('A moth finds a lamp.'), findsOneWidget);
    expect(find.text('Ines Calder, Tomas Reyk'), findsOneWidget);
    expect(find.text('Moth, Lamp'), findsOneWidget);
    expect(find.textContaining('The Lamp, Mar 2024, Annual'), findsOneWidget);
    Navigator.pop(t.element(find.byType(LookIssueMenu)));
    await _settle(t);
    // The list says it too.
    await t.tap(find.bySemanticsLabel('Show a list'));
    await _settle(t);
    expect(find.text('Mar 2024, Annual'), findsOneWidget);
    expect(find.text('By Ines Calder, Tomas Reyk, art by Ada Quill'),
        findsOneWidget);
    expect(find.text('Jan 2025'), findsOneWidget);
  });

  testWidgets('the name moves to a bar once the cover has scrolled away',
      (t) async {
    await _pump(
        t, _detail([for (var i = 1; i <= 60; i++) ('$i', 'unread')]),
        size: const Size(600, 900));
    expect(find.text('Moth Season'), findsOneWidget);
    await t.drag(find.byType(CustomScrollView), const Offset(0, -700));
    await _settle(t);
    final bar = find.text('Moth Season').hitTestable();
    expect(bar, findsOneWidget);
    expect(t.getTopLeft(bar).dy, lessThan(60));
    await t.drag(find.byType(CustomScrollView), const Offset(0, 900));
    await _settle(t);
    expect(find.text('Moth Season'), findsOneWidget);
  });

  // Ahem's letters are square, far wider than the app's: what fits here fits.
  for (final (size, text) in const [
    (Size(600, 900), 1.0),
    (Size(430, 900), 1.0),
    (Size(430, 900), 3.1),
    (Size(1194, 834), 2.2),
    (Size(844, 390), 1.0),
  ]) {
    for (final issues in [1, 40]) {
      testWidgets('fits $size at text size $text with $issues issues',
          (t) async {
        await _pump(
          t,
          _detail(
            [for (var i = 1; i <= issues; i++) ('$i', 'unread')],
            name: 'The Amazing Adventures of the Uncanny Midnight Society: '
                'Deluxe Edition',
            about: 'Every June the moths come to Lantern Point. ' * 6,
            creators: const [Creator(name: 'Ines Calder', role: 'writer')],
          ),
          size: size,
          text: text,
          onClose: size.width == 430 ? () {} : null,
        );
        expect(t.takeException(), isNull);
        await t.drag(find.byType(CustomScrollView), const Offset(0, -600));
        await _settle(t);
        expect(t.takeException(), isNull);
      });
    }
  }

  testWidgets('a heading never breaks a word to be bigger', (t) async {
    await t.pumpWidget(const MaterialApp(
      home: Center(
        child: FitHeading('Extraordinary Moths',
            width: 260, height: 200, sizes: [42, 32, 24, 16]),
      ),
    ));
    final heading = t.widget<LookHeading>(find.byType(LookHeading));
    // 13 square letters: 13 × 16 is the first that fits 260.
    expect(heading.fontSize, 16);
  });

  testWidgets('before its issues are read, the page has its name and cover, '
      'and keeps that cover when they come', (t) async {
    // The Library's cover is in the air towards it by then.
    newLook = true;
    addTearDown(() => newLook = false);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final issues = StreamController<SeriesDetail>();
    addTearDown(issues.close);
    final detail = _detail(const [('1', 'completed'), ('2', 'in_progress'), ('3', 'unread')]);
    final known = Series.fromJson({
      'id': detail.id,
      'name': detail.name,
      'cover_url': '',
      'issue_count': detail.issueCount,
      'read_count': detail.readCount,
    });
    await t.pumpWidget(ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        connectivityProvider.overrideWith(() => _Net(true)),
        isCustomSourceProvider.overrideWithValue(false),
        onDeviceProvider.overrideWithValue(
            (comicIds: const <String>{}, perSeries: const <String, int>{})),
        downloadedComicIdsProvider.overrideWith((ref, id) async => const {}),
        issueCoverPathsProvider.overrideWith((ref) => Stream.value(const {})),
        coverColorProvider.overrideWith((ref, id) => CoverColor.none),
        mirrorLibraryProvider.overrideWith(
            (ref) => Stream.value([MirrorSeries(series: known)])),
        seriesDetailProvider.overrideWith((ref, id) => issues.stream),
      ],
      child: MaterialApp(
        theme: AppTheme.themeData(Scheme.whitePaper),
        home: Consumer(builder: (context, ref, _) {
          // The Library is under the page, so this is loaded.
          return ref.watch(mirrorLibraryProvider).hasValue
              ? SeriesDetailScreen(seriesId: detail.id)
              : const SizedBox();
        }),
      ),
    ));
    await t.pump();
    expect(find.text(detail.name), findsWidgets);
    expect(find.text('Issues'), findsNothing);
    final cover = t.element(find.byType(LookSeriesHero));
    issues.add(detail);
    await _settle(t);
    expect(find.text('Issues'), findsOne);
    expect(t.element(find.byType(LookSeriesHero)), same(cover));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
