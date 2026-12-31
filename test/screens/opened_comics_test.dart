import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:comic_reader_app/app.dart' show navigatorKey;
import 'package:comic_reader_app/models/server_source.dart';
import 'package:comic_reader_app/providers/navigation_provider.dart';
import 'package:comic_reader_app/providers/source_provider.dart';
import 'package:comic_reader_app/screens/reader_screen.dart';
import 'package:comic_reader_app/services/app_logger.dart';
import 'package:comic_reader_app/services/comic_files.dart';
import 'package:comic_reader_app/services/opened_comics.dart';

import '../reader/harness.dart' show initReaderTestEnv;
import '../services/local_import_test.dart' show writeZip;
import 'local_source_test.dart'
    show FakeComicFiles, container, png, settle, shows, tmp;

const channel = MethodChannel('app.comic_reader/opened');

const komga = ServerSource(
    id: 'kom',
    name: 'Home',
    type: SourceType.komga,
    baseUrl: 'https://komga.test',
    authType: AuthType.none,
    isDefault: true);
const blank = ServerSource(
    id: 'blank',
    name: 'My Server',
    type: SourceType.custom,
    baseUrl: '',
    authType: AuthType.none,
    isDefault: true);

/// Comics waiting on the native side: each [opened] takes one lot.
class Waiting extends FakeComicFiles {
  Waiting() : super([]);
  final lots = <List<String>>[];

  @override
  Future<ComicPick?> opened() async =>
      lots.isEmpty ? null : FakeComicFiles.pickOf(lots.removeAt(0));
}

void main() {
  late Waiting files;
  Object? started;

  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);
  setUp(() async {
    await AppLogger.init(logDirFactory: () async => null);
    tmp = Directory.systemTemp.createTempSync('opened_comics');
    final dir = await initReaderTestEnv();
    addTearDown(() => dir.deleteSync(recursive: true));
    files = Waiting();
    started = null;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      started = call.arguments;
      return files.lots.isNotEmpty;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<ProviderContainer> pump(WidgetTester t,
      {ServerSource start = blank}) async {
    final c = await container(files: files, start: start);
    await t.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
            navigatorKey: navigatorKey,
            home: const Scaffold(body: Text('home')))));
    return c;
  }

  /// What the native side says, and Dart's answer.
  Future<Object?> native(WidgetTester t, String method) async {
    final answer = Completer<Object?>();
    t.binding.defaultBinaryMessenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall(method)),
        (data) => answer.complete(
            data == null ? null : channel.codec.decodeEnvelope(data)));
    await t.pump();
    return answer.future;
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await settle(t);
    await t.pump(const Duration(seconds: 31));
  }

  String comic(String name) => writeZip(tmp, name, {'1.png': png});
  String read(WidgetTester t) {
    final r = t.widget<ReaderScreen>(find.byType(ReaderScreen));
    return r.seriesName!;
  }

  testWidgets('a comic that starts the app is imported and opens', (t) async {
    files.lots.add([comic('Saga 001.cbz')]);
    final c = await pump(t);
    OpenedComics(c).start().ignore();
    await settle(t, until: shows(find.byType(ReaderScreen)));
    expect(started, {'extensions': comicFileExtensions});
    expect(read(t), 'Saga');
    expect(c.read(activeSourceProvider).type, SourceType.local);
    expect(files.closed, 1, reason: 'the native side can delete its copy');
    await close(t);
  });

  testWidgets('one opened while reading takes its place, also one that is '
      'here already', (t) async {
    final saga = comic('Saga 001.cbz');
    files.lots.add([saga]);
    final c = await pump(t);
    OpenedComics(c).start().ignore();
    await settle(t, until: shows(find.byType(ReaderScreen)));

    files.lots.add([comic('Bone 001.cbz')]);
    await native(t, 'opened');
    await settle(t,
        until: () =>
            find.byType(ReaderScreen).evaluate().length == 1 &&
            read(t) == 'Bone');
    expect(read(t), 'Bone');

    files.lots.add([saga]);
    await native(t, 'opened');
    await settle(t,
        until: () =>
            find.byType(ReaderScreen).evaluate().length == 1 &&
            read(t) == 'Saga');
    expect(read(t), 'Saga');
    expect(files.fetched, ['Saga 001.cbz', 'Bone 001.cbz']);
    await close(t);
  });

  testWidgets('comics that come during an import follow it', (t) async {
    files
      ..lots.add([comic('Saga 001.cbz'), comic('Saga 002.cbz')])
      ..gate = Completer<void>();
    final c = await pump(t);
    OpenedComics(c).start().ignore();
    await settle(t);
    files.lots.add([comic('Bone 001.cbz')]);
    await native(t, 'opened');
    await settle(t);
    expect(files.fetched, isEmpty);
    files.gate!.complete();
    await settle(t, until: shows(find.byType(ReaderScreen)));
    expect(read(t), 'Bone');
    expect(files.fetched, hasLength(3));
    await close(t);
  });

  testWidgets('someone with a server gets a way back to it', (t) async {
    final c = await pump(t, start: komga);
    await OpenedComics(c).start();
    files.lots.add([comic('Saga 001.cbz'), comic('Saga 002.cbz')]);
    await native(t, 'opened');
    await settle(t, until: shows(find.text('Imported 2 comics')));
    await t.pump(const Duration(milliseconds: 750));
    expect(c.read(activeSourceProvider).type, SourceType.local);
    await t.tap(find.text('Back to server'));
    await settle(t);
    expect(c.read(activeSourceProvider).id, 'kom');
    await close(t);
  });

  testWidgets('comics can be dropped on the Library only', (t) async {
    final c = await pump(t, start: const ServerSource.local(id: 'loc', isDefault: true));
    await OpenedComics(c).start();
    final nav = c.read(navigationProvider.notifier);
    nav.go(NavDestination.read);
    expect(await native(t, 'canDrop'), false);
    nav.go(NavDestination.library);
    expect(await native(t, 'canDrop'), true);

    navigatorKey.currentState!
        .push(MaterialPageRoute<void>(builder: (_) => const Text('reader')));
    await t.pump();
    expect(await native(t, 'canDrop'), false, reason: 'a page is over it');
    navigatorKey.currentState!.pop();
    await t.pump(const Duration(seconds: 1));

    files
      ..lots.add([comic('Saga 001.cbz')])
      ..gate = Completer<void>();
    await native(t, 'opened');
    expect(await native(t, 'canDrop'), false, reason: 'an import runs');
    files.gate!.complete();
    await settle(t, until: shows(find.byType(ReaderScreen)));
    await close(t);
  });

  testWidgets('no drop before there is a library', (t) async {
    final c = await pump(t);
    await OpenedComics(c).start();
    c.read(navigationProvider.notifier).go(NavDestination.library);
    expect(await native(t, 'canDrop'), false);
    await close(t);
  });

  testWidgets('no way back over the next issue, only after it', (t) async {
    files.lots.add([comic('Saga 001.cbz')]);
    final c = await pump(t, start: komga);
    OpenedComics(c).start().ignore();
    await settle(t, until: shows(find.byType(ReaderScreen)));
    navigatorKey.currentState!
        .pushReplacement(MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('next issue'))))
        .ignore();
    await settle(t, until: shows(find.text('next issue')));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Back to server'), findsNothing);
    navigatorKey.currentState!.pop();
    await settle(t, until: shows(find.text('Back to server')));
    await close(t);
  });

  testWidgets('a second comic over the first keeps the way back', (t) async {
    files.lots.add([comic('Saga 001.cbz')]);
    final c = await pump(t, start: komga);
    OpenedComics(c).start().ignore();
    await settle(t, until: shows(find.byType(ReaderScreen)));
    files.lots.add([comic('Bone 001.cbz')]);
    await native(t, 'opened');
    await settle(t,
        until: () =>
            find.byType(ReaderScreen).evaluate().length == 1 &&
            read(t) == 'Bone');
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Back to server'), findsNothing);
    navigatorKey.currentState!.pop();
    await settle(t, until: shows(find.text('Back to server')));
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('Back to server'));
    await settle(t);
    expect(c.read(activeSourceProvider).id, 'kom');
    await close(t);
  });

  testWidgets('after the comic, the way back shows for a while', (t) async {
    files.lots.add([comic('Saga 001.cbz')]);
    final c = await pump(t, start: komga);
    OpenedComics(c).start().ignore();
    await settle(t, until: shows(find.byType(ReaderScreen)));
    navigatorKey.currentState!.pop();
    await settle(t, until: shows(find.text('Back to server')));
    expect(find.textContaining('Showing comics on this'), findsOneWidget);
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 9));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Back to server'), findsNothing);
    await close(t);
  });
}
