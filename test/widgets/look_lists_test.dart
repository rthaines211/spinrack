import 'dart:async';
import 'dart:convert';

import 'package:comic_reader_app/config/app_theme.dart';
import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/config/layout_breakpoint.dart';
import 'package:comic_reader_app/config/scheme.dart';
import 'package:comic_reader_app/models/download_item.dart';
import 'package:comic_reader_app/models/reading_queue.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/models/server_source.dart';
import 'package:comic_reader_app/providers/cache_providers.dart';
import 'package:comic_reader_app/providers/connectivity_provider.dart';
import 'package:comic_reader_app/providers/cover_color_provider.dart';
import 'package:comic_reader_app/providers/download_provider.dart';
import 'package:comic_reader_app/providers/library_provider.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/queue_provider.dart';
import 'package:comic_reader_app/providers/source_provider.dart';
import 'package:comic_reader_app/screens/downloads_screen.dart';
import 'package:comic_reader_app/screens/queue_detail_screen.dart';
import 'package:comic_reader_app/screens/queues_screen.dart';
import 'package:comic_reader_app/screens/servers_screen.dart';
import 'package:comic_reader_app/services/cover_color.dart';
import 'package:comic_reader_app/services/download_manager.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:comic_reader_app/widgets/look_queues.dart';
import 'package:comic_reader_app/widgets/look_servers.dart';
import 'package:comic_reader_app/widgets/look_shelf.dart';
import 'package:comic_reader_app/widgets/pro_sheet.dart' show ProSheet, ProTag;
import 'package:comic_reader_app/providers/pro_provider.dart' show proStoreProvider;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/pro_provider_test.dart' show FakeProStore;

final _pixel = MemoryImage(base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=='));

class _Net extends ConnectivityNotifier {
  final bool online;
  int checks = 0;
  _Net(this.online);
  @override
  bool build() => online;
  @override
  Future<void> check() async => checks++;
}

class _Queues extends Fake implements QueueActions {
  final log = <String>[];
  @override
  Future<ReadingQueue> create(String name) async {
    log.add('create $name');
    return _q('new', name, const []);
  }

  @override
  Future<void> rename(ReadingQueue q, String name) async =>
      log.add('rename ${q.id} $name');
  @override
  Future<void> delete(ReadingQueue q) async => log.add('delete ${q.id}');
  @override
  Future<void> removeSeries(ReadingQueue q, String id) async =>
      log.add('remove $id');
  @override
  Future<void> reorder(ReadingQueue q, List<String> order) async =>
      log.add('order ${order.join(' ')}');
  @override
  Future<void> place(List<ReadingQueue> order) async =>
      log.add('place ${order.map((q) => q.id).join(' ')}');
}

class _Downloads extends Fake implements DownloadManager {
  final log = <String>[];
  @override
  Future<void> delete(String comicId, String sourceId) async =>
      log.add('delete $comicId');
  @override
  void cancel(String comicId, String sourceId) => log.add('cancel $comicId');
  @override
  void retry(String comicId, String sourceId) => log.add('retry $comicId');
  @override
  void clearFailed() => log.add('clear');
  @override
  DownloadManagerState get currentState => const DownloadManagerState();
}

const _sources = [
  ServerSource(
      id: 'a',
      name: 'Attic',
      type: SourceType.custom,
      baseUrl: 'http://attic',
      authType: AuthType.none,
      isDefault: true),
  ServerSource(
      id: 'b',
      name: 'Office',
      type: SourceType.komga,
      baseUrl: 'http://nas.local',
      authType: AuthType.none),
  ServerSource.local(id: 'd'),
];

class _Sources extends SourceListNotifier {
  @override
  List<ServerSource> build() => _sources;
}

class _Active extends ActiveSourceNotifier {
  @override
  String build() => 'a';
  @override
  void select(String id) => state = id;
}

ReadingQueue _q(String id, String name, List<String> series) => ReadingQueue(
    id: id,
    name: name,
    seriesIds: series,
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026));

Series _s(int i, {int issues = 10, int read = 0}) => Series.fromJson({
      'id': 's$i',
      'name': 'Series $i',
      'cover_url': '',
      'issue_count': issues,
      'read_count': read,
    });

DownloadItem _d(String id, int series, DownloadStatus status,
        {String? error, int mb = 10, int got = 0}) =>
    DownloadItem(
        comicId: id,
        sourceId: 'a',
        seriesId: 's$series',
        seriesName: 'Series $series',
        comicName: 'Series $series $id.cbz',
        totalBytes: mb << 20,
        downloadedBytes: got << 20,
        status: status,
        addedAt: DateTime(2026),
        error: error);

late _Queues _queues;
late _Downloads _downloads;
late _Net _net;
late ProviderContainer _c;

Future<void> _pump(WidgetTester t, Widget page,
    {Size size = const Size(600, 900),
    double text = 1,
    bool online = true,
    List<ReadingQueue>? queues,
    List<Series>? library,
    List<DownloadItem> done = const [],
    List<DownloadItem> queue = const [],
    Future<bool> Function(String id)? answers}) async {
  newLook = true;
  addTearDown(() => newLook = false);
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  _queues = _Queues();
  _downloads = _Downloads();
  _net = _Net(online);
  await t.pumpWidget(ProviderScope(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      proStoreProvider.overrideWithValue(FakeProStore()),
      connectivityProvider.overrideWith(() => _net),
      sourceListProvider.overrideWith(_Sources.new),
      activeSourceIdProvider.overrideWith(_Active.new),
      docsDirProvider.overrideWith((ref) => Completer<String>().future),
      coverImageProvider.overrideWith((ref, url) => _pixel),
      coverColorProvider.overrideWith((ref, id) => CoverColor.none),
      issueCoverPathsProvider.overrideWith((_) => Stream.value(const {})),
      queueActionsProvider.overrideWithValue(_queues),
      queuesProvider.overrideWith((ref) => Stream.value(queues ??
          [
            _q('q1', 'Holiday', ['s1', 's2', 's3']),
            _q('q2', 'Short ones', ['s2']),
            _q('q3', 'Someday', const []),
          ])),
      mirrorLibraryProvider.overrideWith((ref) => Stream.value([
            for (final s in library ??
                [_s(1), _s(2, read: 4), _s(3, issues: 5, read: 5)])
              MirrorSeries(series: s),
          ])),
      seriesDetailProvider.overrideWith((ref, id) => Stream.value(
            SeriesDetail.fromJson({
              'id': id,
              'name': 'Series ${id.substring(1)}',
              'cover_url': '',
              'folder_path': '',
              'issue_count': 10,
              'read_count': 0,
              'issues': [
                for (var n = 1; n <= 2; n++)
                  {
                    'id': '$id-$n',
                    'name': '$n.cbz',
                    'number': '$n',
                    'cover_url': '',
                    'status': 'unread',
                  },
              ],
            }),
          )),
      downloadManagerProvider.overrideWithValue(_downloads),
      downloadStateProvider.overrideWith((ref) =>
          Stream.value(DownloadManagerState(queue: queue, completed: done))),
      onDeviceProvider.overrideWithValue(
          (comicIds: const <String>{}, perSeries: const <String, int>{})),
      serverAnswersProvider.overrideWith(
          (ref, id) => answers?.call(id) ?? Future.value(true)),
    ],
    child: MaterialApp(
      theme: AppTheme.themeData(Scheme.whitePaper),
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(text)),
          child: child!),
      home: page,
    ),
  ));
  _c = ProviderScope.containerOf(t.element(find.byWidget(page)));
  await _settle(t);
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 5; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.tap(f);
  await _settle(t);
}

Future<void> _close(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 6));
}

String get _device => LayoutBreakpoint.deviceNoun;

void main() {
  group('queues', () {
    testWidgets('each says what is next in it', (t) async {
      final handle = t.ensureSemantics();
      await _pump(t, const QueuesScreen());
      expect(find.bySemanticsLabel('Holiday, 3 series, next is Series 1 #1'),
          findsOne);
      expect(find.text('Next: Series 2 #1'), findsOne);
      expect(find.text('Nothing in it yet'), findsOne);
      handle.dispose();
      await _close(t);
    });

    testWidgets('a new one takes its name from the sheet', (t) async {
      await _pump(t, const QueuesScreen());
      await _tap(t, find.byTooltip('New queue'));
      await t.enterText(find.byType(TextField), '  For the plane ');
      await _tap(t, find.text('Make it'));
      expect(_queues.log, ['create For the plane']);
      await _close(t);
    });

    testWidgets('Edit renames, and asks before it deletes', (t) async {
      final handle = t.ensureSemantics();
      await _pump(t, const QueuesScreen());
      await _tap(t, find.text('Edit'));
      await _tap(t, find.bySemanticsLabel('Rename Short ones'));
      await t.enterText(find.byType(TextField), 'Quick ones');
      await _tap(t, find.text('Save'));
      await _tap(t, find.bySemanticsLabel('Remove Someday'));
      await _tap(t, find.text('Cancel'));
      expect(_queues.log, ['rename q2 Quick ones']);
      await _tap(t, find.bySemanticsLabel('Remove Someday'));
      await _tap(t, find.text('Delete'));
      expect(_queues.log.last, 'delete q3');
      handle.dispose();
      await _close(t);
    });

    testWidgets('dragging a handle changes their order', (t) async {
      await _pump(t, const QueuesScreen());
      await _tap(t, find.text('Edit'));
      final drag = await t.startGesture(
          t.getCenter(find.byIcon(Icons.drag_handle_rounded).first));
      await t.pump(const Duration(milliseconds: 100));
      for (var i = 0; i < 6; i++) {
        await drag.moveBy(const Offset(0, 15));
        await t.pump(const Duration(milliseconds: 50));
      }
      await drag.up();
      await _settle(t);
      expect(_queues.log, ['place q2 q1 q3']);
      await _close(t);
    });

    testWidgets('on an iPad on its side the open one is beside the list',
        (t) async {
      await _pump(t, const QueuesScreen(), size: const Size(1194, 834));
      expect(find.text('First of 3 series, 10 issues'), findsOne);
      await _tap(t, find.text('Short ones'));
      expect(find.byType(LookQueuesPage), findsOne);
      expect(find.text('The only series, 10 issues'), findsOne);
      await _close(t);
    });

    testWidgets('an open one lists the rest, and a removal can be undone',
        (t) async {
      final handle = t.ensureSemantics();
      await _pump(t, const QueueDetailScreen(queueId: 'q1'));
      expect(find.text('Start #1'), findsOne);
      expect(find.text('4 of 10 read'), findsOne);
      expect(find.text('5 issues, all read'), findsOne);
      await _tap(t, find.text('Edit'));
      await _tap(t, find.bySemanticsLabel('Remove Series 2'));
      await _tap(t, find.text('Undo'));
      expect(_queues.log, ['remove s2', 'order s1 s2 s3']);
      handle.dispose();
      await _close(t);
    });

    testWidgets('offline, one that is not here cannot be opened', (t) async {
      await _pump(t, const QueueDetailScreen(queueId: 'q1'), online: false);
      expect(find.text('Start #1'), findsNothing);
      expect(find.textContaining("Offline. This one isn't on your $_device."),
          findsOne);
      await _close(t);
    });

    testWidgets('empty, and deleted', (t) async {
      await _pump(t, const QueueDetailScreen(queueId: 'q3'));
      expect(find.text('Open Library'), findsOne);
      await _pump(t, const QueueDetailScreen(queueId: 'gone'));
      await _settle(t);
      expect(find.text('This queue is gone'), findsOne);
      await _close(t);
    });
  });

  group('downloads', () {
    final here = [
      _d('a1', 1, DownloadStatus.completed, mb: 30),
      _d('a2', 1, DownloadStatus.completed, mb: 30),
      _d('c1', 3, DownloadStatus.completed),
    ];

    testWidgets('each series with its size, and Remove asks first', (t) async {
      final handle = t.ensureSemantics();
      await _pump(t, const DownloadsScreen(), done: here);
      expect(find.text('3 comics'), findsOne);
      expect(find.text('70 MB on this $_device'), findsOne);
      expect(find.text('Series 1 takes the most'), findsOne);
      expect(find.text('2 issues, 60 MB'), findsOne);
      expect(find.text('1 issue, 10 MB, all read'), findsOne);
      await _tap(t, find.bySemanticsLabel('Remove Series 1'));
      expect(find.textContaining('Your reading progress stays.'), findsOne);
      await _tap(t, find.text('Cancel'));
      expect(_downloads.log, isEmpty);
      await _tap(t, find.bySemanticsLabel('Remove Series 1'));
      await _tap(t, find.text('Remove').last);
      expect(_downloads.log, ['delete a1', 'delete a2']);
      handle.dispose();
      await _close(t);
    });

    testWidgets('what is coming in, and what did not', (t) async {
      final handle = t.ensureSemantics();
      await _pump(t, const DownloadsScreen(), queue: [
        _d('x', 1, DownloadStatus.downloading, mb: 20, got: 9),
        _d('y', 2, DownloadStatus.queued),
        _d('z', 2, DownloadStatus.queued),
      ], done: [
        _d('bad', 3, DownloadStatus.failed,
            error: 'Exception: Comic info failed: 500'),
      ]);
      expect(find.text('3 to go'), findsOne);
      expect(find.text('45%'), findsOne);
      expect(find.text('Waiting'), findsOne);
      expect(find.text("Couldn't download"), findsOne);
      await _tap(t, find.bySemanticsLabel('Cancel Series 2 y'));
      await _tap(t, find.text('Retry'));
      await _tap(t, find.text('Clear'));
      await _tap(t, find.text('Cancel all'));
      expect(_downloads.log,
          ['cancel y', 'retry bad', 'clear', 'cancel z', 'cancel y', 'cancel x']);
      handle.dispose();
      await _close(t);
    });

    testWidgets('full: offers the series that is all read', (t) async {
      await _pump(t, const DownloadsScreen(), done: [
        ...here,
        _d('bad', 2, DownloadStatus.failed,
            error: 'Not enough storage on this device'),
      ]);
      expect(find.text('This $_device is full'), findsOne);
      expect(find.text("You've read all of Series 3"), findsOne);
      await _tap(t, find.text('Remove 1 issue'));
      await _tap(t, find.text('Remove').last);
      expect(_downloads.log, ['delete c1']);
      await _close(t);
    });

    testWidgets('nothing', (t) async {
      await _pump(t, const DownloadsScreen());
      expect(find.text('Pack for the trip'), findsOne);
      await _close(t);
    });

    testWidgets('nothing, and the server is out of reach: Pro takes them along',
        (t) async {
      isStore = true;
      addTearDown(() => isStore = false);
      await _pump(t, const DownloadsScreen(), online: false);
      expect(find.text('Take comics along'), findsOne);
      expect(find.textContaining('Your first 3 are free. Pro downloads'),
          findsOne);
      await _tap(t, find.text('See SpinRack Pro'));
      expect(find.byType(ProSheet), findsOne);
      await _close(t);
    });
  });

  group('servers', () {
    testWidgets('a sign on each, and Use switches', (t) async {
      await _pump(t, const ServersScreen(), answers: (id) async => false);
      expect(find.widgetWithText(LookSign, 'Open'), findsOne);
      expect(find.widgetWithText(LookSign, 'No answer'), findsOne);
      expect(find.widgetWithText(LookSign, 'Always open'), findsOne);
      expect(find.text('LCS, 3 series. In use now.'), findsOne);
      expect(find.text('Komga, nas.local'), findsOne);
      await _tap(t, find.text('Use'));
      expect(_c.read(activeSourceIdProvider), 'd');
      await _close(t);
    });

    for (final (size, text) in const [
      (Size(320, 568), 1.0),
      (Size(320, 568), 2.6),
      (Size(834, 1194), 1.0),
    ]) {
      testWidgets('without Pro, adding one more says Pro: $size ×$text',
          (t) async {
        isStore = true;
        addTearDown(() => isStore = false);
        await _pump(t, const ServersScreen(), size: size, text: text);
        expect(find.widgetWithText(ProTag, 'Pro'), findsOne);
        expect(t.takeException(), isNull);
        await _close(t);
      });
    }

    testWidgets('with Pro, no tag', (t) async {
      await _pump(t, const ServersScreen());
      expect(find.text('Pro'), findsNothing);
      await _close(t);
    });

    testWidgets('Try again asks that server again', (t) async {
      final asked = <String>[];
      await _pump(t, const ServersScreen(), answers: (id) async {
        asked.add(id);
        return asked.length > 1;
      });
      expect(asked, ['b']);
      await _tap(t, find.text('Try again'));
      expect(asked, ['b', 'b']);
      expect(find.widgetWithText(LookSign, 'Open'), findsNWidgets(2));
      await _close(t);
    });

    testWidgets('the one in use, when it is away', (t) async {
      await _pump(t, const ServersScreen(), online: false);
      expect(find.widgetWithText(LookSign, 'No answer'), findsOne);
      await _tap(t, find.text('Try again'));
      expect(_net.checks, 1);
      await _close(t);
    });

    testWidgets('signing out asks first', (t) async {
      final handle = t.ensureSemantics();
      await _pump(t, const ServersScreen());
      await _tap(t, find.bySemanticsLabel('More about Office'));
      await _tap(t, find.text('Sign out'));
      expect(find.text('Sign out of Office?'), findsOne);
      await _tap(t, find.text('Cancel'));
      expect(find.text('Office'), findsOne);
      handle.dispose();
      await _close(t);
    });
  });

  for (final (name, size) in const [
    ('small phone', Size(320, 568)),
    ('iPad upright', Size(834, 1194)),
    ('iPad on its side', Size(1194, 834)),
  ]) {
    for (final text in [1.0, 2.6]) {
      testWidgets('all four fit a $name at text ×$text', (t) async {
        for (final page in const [
          QueuesScreen(),
          QueueDetailScreen(queueId: 'q1'),
          DownloadsScreen(),
          ServersScreen(),
        ]) {
          await _pump(t, page, size: size, text: text, done: [
            _d('a', 1, DownloadStatus.completed),
            _d('bad', 2, DownloadStatus.failed,
                error: 'Not enough storage on this device'),
          ], queue: [
            _d('x', 1, DownloadStatus.downloading, got: 3),
            _d('y', 1, DownloadStatus.queued),
          ]);
          expect(t.takeException(), isNull, reason: '$page');
          await t.drag(find.byType(Scrollable).last, const Offset(0, -400));
          await t.pump();
          expect(t.takeException(), isNull, reason: '$page, scrolled');
          await _close(t);
        }
      });
    }
  }
}
