import 'package:comic_reader_app/providers/lock_provider.dart';
import 'package:comic_reader_app/models/reading_session.dart';
import 'package:comic_reader_app/models/sync_response.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/stats_provider.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

ReadingSession _s(DateTime at, String comic) => ReadingSession(
    id: 0,
    comicId: comic,
    seriesId: 's',
    seriesName: 'S',
    comicName: comic,
    coverUrl: '',
    startedAt: at,
    pagesRead: 1,
    durationS: 60);

class _Api extends Fake implements ApiClient {
  final List<ReadingSession> all;
  final asked = <int>[];
  _Api(this.all);
  @override
  Future<({List<ReadingSession> sessions, int total})> fetchStatsHistory(
      {int page = 1, int limit = 20}) async {
    asked.add(page);
    return (
      sessions: all.skip((page - 1) * limit).take(limit).toList(),
      total: all.length
    );
  }
}

Future<List<ReadingSession>> _recent(_Api api) async {
  final c = ProviderContainer(overrides: [
    hiddenSeriesProvider.overrideWithValue(HiddenSeries.none),
    isCustomSourceProvider.overrideWithValue(true),
    apiClientProvider.overrideWithValue(api),
  ]);
  addTearDown(c.dispose);
  final sub = c.listen(recentSessionsProvider, (_, _) {});
  addTearDown(sub.close);
  return c.read(recentSessionsProvider.future);
}

void main() {
  final now = DateTime.now();
  final old = now.subtract(const Duration(days: 60));

  test('a server is asked only as far back as the pages draw', () async {
    final api = _Api([
      for (var i = 0; i < 3; i++) _s(now, 'new$i'),
      for (var i = 0; i < 900; i++) _s(old, 'old$i'),
    ]);
    expect([for (final s in await _recent(api)) s.comicId],
        ['new0', 'new1', 'new2']);
    expect(api.asked, [1]);
  });

  test('a busy month takes as many requests as it needs', () async {
    final api = _Api([for (var i = 0; i < 450; i++) _s(now, 'c$i')]);
    expect(await _recent(api), hasLength(450));
    expect(api.asked, [1, 2, 3]);
  });

  test('issues are named from the mirror; unknown ones are left out', () async {
    final db = MirrorDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db.applySync(SyncResponse(
      serverTime: 1,
      series: [
        {
          'id': 's1',
          'name': 'Eerie',
          'folder_path': '',
          'issue_count': 1,
          'read_count': 0,
          'cover_url': '/x',
          'issues': [
            {
              'id': 'c1',
              'name': 'Eerie 009.cbz',
              'number': '9',
              'cover_url': '',
              'status': 'unread',
            },
          ],
        },
      ],
      progress: const [],
      seriesIds: const ['s1'],
      progressIds: const [],
    ));
    final c = ProviderContainer(
        overrides: [mirrorDbProvider.overrideWithValue(db)]);
    addTearDown(c.dispose);
    final key = sessionIssuesKey([_s(now, 'gone'), _s(now, 'c1'), _s(old, 'c1')]);
    expect(key, 'c1\ngone');
    final sub = c.listen(sessionIssuesProvider(key), (_, _) {});
    addTearDown(sub.close);
    final got = await c.read(sessionIssuesProvider(key).future);
    expect(got.keys, ['c1']);
    expect(got['c1']!.number, '9');
  });
}
