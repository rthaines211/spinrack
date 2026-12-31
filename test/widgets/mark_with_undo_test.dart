import 'dart:async';

import 'package:comic_reader_app/models/bookmark.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/providers/cache_providers.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:comic_reader_app/widgets/mark_with_undo.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Keeps what LCS would, in the order it is told.
class _Lcs extends ApiClient {
  _Lcs(this.pages) : super(baseUrl: 'http://t', deviceId: 't');
  final Map<String, int> pages;

  /// Holds the first request back, as a busy server does.
  Completer<void>? hold;

  int requests = 0;
  Future<void> _wait() async {
    requests++;
    final h = hold;
    hold = null;
    await h?.future;
  }

  @override
  Future<void> batchUpdateProgress(List<Map<String, dynamic>> items) async {
    await _wait();
    for (final i in items) {
      pages[i['comic_id'] as String] = i['current_page'] as int;
    }
  }

  @override
  Future<void> batchDeleteProgress(List<String> comicIds,
      {int? readAtMs}) async {
    await _wait();
    comicIds.forEach(pages.remove);
  }
}

SeriesIssue _issue(String n, String status, [int? page]) => SeriesIssue(
    id: 'c$n',
    name: 'Saga $n.cbz',
    number: n,
    coverUrl: '',
    status: status,
    currentPage: page,
    totalPages: 20);

const _day = '2026-11-02 10:00:00';

void main() {
  late MirrorDatabase db;
  late _Lcs lcs;
  late ProviderContainer c;
  final messenger = GlobalKey<ScaffoldMessengerState>();

  // Read, on page 5 and unread.
  final issues = [
    _issue('1', 'completed', 20),
    _issue('2', 'in_progress', 4),
    _issue('3', 'unread'),
  ];

  setUp(() async {
    db = MirrorDatabase(NativeDatabase.memory());
    lcs = _Lcs({'c1': 20, 'c2': 4});
    c = ProviderContainer(overrides: [
      mirrorDbProvider.overrideWithValue(db),
      apiClientProvider.overrideWithValue(lcs),
      syncQueueProvider.overrideWithValue(null),
      syncEngineProvider.overrideWithValue(null),
    ]);
    for (final (id, page) in [('c1', 20), ('c2', 4)]) {
      await db.restoreProgressLocal(
          comicId: id, currentPage: page, totalPages: 20, updatedAt: _day);
    }
  });
  tearDown(() async {
    c.dispose();
    await db.close();
  });

  Future<Map<String, (int, String)>> places() async => {
        for (final r in await db.select(db.progressRows).get())
          r.comicId: (r.currentPage, r.updatedAt),
      };

  Future<void> pump(WidgetTester t) => t.pumpWidget(MaterialApp(
      scaffoldMessengerKey: messenger, home: const Scaffold(body: SizedBox())));

  Future<void> undo(WidgetTester t) async {
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    await t.tap(find.text('Undo'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
  }

  testWidgets('a thousand comics: one request, and the lists told once',
      (t) async {
    await pump(t);
    await t.runAsync(() async {
      final many = [for (var i = 0; i < 1000; i++) _issue('m$i', 'unread')];
      var told = 0;
      final sub =
          db.select(db.progressRows).watch().listen((rows) => told++);
      await pumpEventQueue();
      expect(told, 1); // what is there
      await markWithUndo(c, messenger.currentState, many,
          read: true, name: 'Saga');
      await pumpEventQueue();
      expect(told, 2);
      expect(lcs.requests, 1);
      expect(lcs.pages.length, 1002);
      await sub.cancel();
    });
    await undo(t);
    for (var i = 0; i < 100 && lcs.requests < 2; i++) {
      await t.runAsync(pumpEventQueue);
      await t.pump();
    }
    expect(lcs.requests, 2);
    expect(lcs.pages, {'c1': 20, 'c2': 4});
    await t.pump(const Duration(seconds: 11));
  });

  for (final read in [true, false]) {
    testWidgets('${read ? 'read' : 'unread'}, then Undo: every page is back',
        (t) async {
      await pump(t);
      await markWithUndo(c, messenger.currentState, issues,
          read: read, name: 'Saga');
      final after = await places();
      expect({for (final e in after.entries) e.key: e.value.$1},
          read ? {'c1': 20, 'c2': 20, 'c3': 20} : isEmpty);
      expect(lcs.pages, read ? {'c1': 20, 'c2': 20, 'c3': 20} : isEmpty);

      await undo(t);
      // The day too, so Recently Read keeps its order.
      expect(await places(), {'c1': (20, _day), 'c2': (4, _day)});
      expect(lcs.pages, {'c1': 20, 'c2': 4});
    });
  }

  testWidgets('an Undo before LCS has answered still wins', (t) async {
    await pump(t);
    final hold = lcs.hold = Completer<void>();
    await markWithUndo(c, messenger.currentState, issues, read: true);
    await undo(t);
    expect((await places())['c2'], (4, _day)); // at once, here
    hold.complete();
    await t.pump();
    await t.pump();
    expect(lcs.pages, {'c1': 20, 'c2': 4});
    expect(await places(), {'c1': (20, _day), 'c2': (4, _day)});
  });

  testWidgets('it says what it marked, and nothing when nothing changed',
      (t) async {
    await pump(t);
    await markWithUndo(c, messenger.currentState, [issues[1]], read: true);
    await t.pump();
    expect(find.text('Marked #2 read.'), findsOneWidget);
    messenger.currentState!.removeCurrentSnackBar();
    await markWithUndo(c, messenger.currentState, issues, read: true);
    await t.pump();
    expect(find.text('Marked 2 issues read.'), findsOneWidget); // #1 was
    messenger.currentState!.removeCurrentSnackBar();
    await markWithUndo(c, messenger.currentState, [issues[0]], read: true);
    await t.pump();
    expect(find.byType(SnackBar), findsNothing);
  });

  // Why it doesn't warn about them.
  testWidgets('bookmarks survive being marked unread', (t) async {
    await db.saveBookmarks('c2', [
      Bookmark(
          id: '', comicId: 'c2', pageNum: 3, createdAt: DateTime.utc(2026)),
    ]);
    await pump(t);
    await markWithUndo(c, messenger.currentState, issues, read: false);
    expect((await db.bookmarksFor('c2')).single.pageNum, 3);
  });
}
