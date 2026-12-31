import 'package:comic_reader_app/models/stats_summary.dart';
import 'package:comic_reader_app/providers/read_tab_provider.dart';
import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/models/download_item.dart';
import 'package:comic_reader_app/providers/connectivity_provider.dart';
import 'package:comic_reader_app/providers/download_provider.dart';
import 'package:comic_reader_app/services/download_manager.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/queue_provider.dart';
import 'package:comic_reader_app/providers/reading_list_provider.dart';
import 'package:comic_reader_app/screens/more_screen.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Online extends ConnectivityNotifier {
  @override
  bool build() => true;
}

class _Offline extends ConnectivityNotifier {
  @override
  bool build() => false;
}

class _FakeApi extends ApiClient {
  _FakeApi(this.status) : super(baseUrl: 'http://t', deviceId: 'd');
  final int? status;
  @override
  Future<int?> probeStatus() async => status;
}

Future<void> _pump(WidgetTester t, int? status,
    {DownloadManagerState? downloads, bool online = true}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await t.pumpWidget(ProviderScope(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      connectivityProvider.overrideWith(online ? _Online.new : _Offline.new),
      apiClientProvider.overrideWithValue(_FakeApi(status)),
      queuesProvider.overrideWith((_) => Stream.value(const [])),
      readingListsProvider.overrideWithValue(const AsyncData([])),
      bookmarksProvider.overrideWithValue(const AsyncData([])),
      if (downloads != null)
        downloadStateProvider.overrideWith((_) => Stream.value(downloads)),
    ],
    child: const MaterialApp(home: MoreScreen()),
  ));
  await t.pump();
}

void main() {
  testWidgets('401 shows signed out / wrong password, not offline', (t) async {
    await _pump(t, 401);
    expect(find.text('Signed out'), findsOneWidget);
    expect(find.text('Wrong password'), findsOneWidget);
    expect(find.text('Offline'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('app offline shows offline', (t) async {
    await _pump(t, null, online: false);
    expect(find.text('Offline'), findsOneWidget);
    expect(find.text('Wrong password'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  // The app goes offline after 3 failed checks; one slow probe must not
  // make this tile disagree with Settings.
  testWidgets('one failed probe while the app is online shows online',
      (t) async {
    await _pump(t, null);
    expect(find.text('Online'), findsOneWidget);
    expect(find.text('Offline'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('Downloads row counts issues, not series', (t) async {
    DownloadItem done(String comic) => DownloadItem(
        comicId: comic,
        sourceId: 'a',
        seriesId: 's1',
        seriesName: 's1',
        comicName: comic,
        totalBytes: 1,
        downloadedBytes: 1,
        status: DownloadStatus.completed,
        addedAt: DateTime(2026));
    await _pump(t, 200,
        downloads: DownloadManagerState(completed: [done('c1'), done('c2')]));
    await t.pump();
    expect(find.text('2 issues'), findsOneWidget);
    expect(find.text('2 series'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('200 shows online', (t) async {
    await _pump(t, 200);
    expect(find.text('Online'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('look D: the week and the streak show here, not in the old look',
      (t) async {
    addTearDown(() => newLook = false);
    for (final look in [true, false]) {
      newLook = look;
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await t.pumpWidget(ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          connectivityProvider.overrideWith(_Online.new),
          apiClientProvider.overrideWithValue(_FakeApi(200)),
          queuesProvider.overrideWith((_) => Stream.value(const [])),
          readingListsProvider.overrideWithValue(const AsyncData([])),
          bookmarksProvider.overrideWithValue(const AsyncData([])),
          readTabProvider.overrideWith((ref) => Stream.value(ReadTabData(
                continueReading: const [],
                recentSeries: const [],
                stats: StatsSummary.fromJson({
                  'all_time': const <String, dynamic>{},
                  'this_week': const <String, dynamic>{},
                  'this_month': const <String, dynamic>{},
                  'pages_per_day': [
                    {'date': '2026-12-01', 'pages': 500},
                    for (var d = 11; d <= 17; d++)
                      {'date': '2026-12-$d', 'pages': 10},
                  ],
                  'streak': {'current': 3},
                })))),
        ],
        child: const MaterialApp(home: MoreScreen()),
      ));
      await t.pump();
      await t.pump();
      if (!look) await t.drag(find.byType(ListView), const Offset(0, -400));
      await t.pump();
      expect(find.text('70 pages this week, 3 day streak'),
          look ? findsOneWidget : findsNothing);
      await t.pumpWidget(const SizedBox());
    }
  });

  testWidgets('look D: a refused login is said on the Servers row', (t) async {
    newLook = true;
    addTearDown(() => newLook = false);
    await _pump(t, 401);
    expect(find.text('Signed out: wrong password'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(Duration.zero);
  });

  testWidgets('look D offline: no Stats or Remote, the rest stays', (t) async {
    newLook = true;
    addTearDown(() => newLook = false);
    await _pump(t, null, online: false);
    expect(find.text('Stats'), findsNothing);
    expect(find.text('Remote'), findsNothing);
    expect(find.text('Queues'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(Duration.zero);
  });
}
