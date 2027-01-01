// Places and reading lists from other apps, and covers of someone's own.
import 'dart:io';

import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/models/other_apps.dart';
import 'package:comic_reader_app/providers/mac_library_provider.dart';
import 'package:comic_reader_app/providers/navigation_provider.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:comic_reader_app/widgets/cover_picture.dart';
import 'package:comic_reader_app/widgets/mac_comic_list.dart';
import 'package:comic_reader_app/widgets/mac_places.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'other_apps_fakes.dart';
import 'window_fakes.dart';

void main() {
  setUp(() => isMac = true);
  tearDown(() => isMac = false);

  late MirrorDatabase db;
  late Directory disk;
  setUp(() async {
    disk = Directory.systemTemp.createTempSync('other_apps');
    addTearDown(() => disk.deleteSync(recursive: true));
    db = memory();
    await fill(db, [
      seriesJson('s1', 'Saga', [
        ...run('s1', 'Saga', 2),
        issueJson('s1-3', 'Saga 003.cbz', number: '3', more: {'own_cover': true}),
      ]),
      seriesJson('s2', 'Bone', run('s2', 'Bone', 2), more: {'own_cover': true}),
    ]);
  });

  String file(String name, [String text = 'x']) =>
      (File('${disk.path}/$name')
            ..parent.createSync(recursive: true)
            ..writeAsStringSync(text))
          .path;

  /// A file is read in its own time, so look until it was.
  Future<void> settleTo(WidgetTester t, bool Function() done) async {
    for (var i = 0; i < 50 && !done(); i++) {
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await settle(t);
    }
    expect(done(), true);
  }

  bool shows(String text) => find.text(text).evaluate().isNotEmpty;

  group('places', () {
    Future<Window> open(WidgetTester t) async {
      final w = await pumpWindow(t, db);
      w.lcs.answers['GET /imports/places'] = broughtJson;
      w.menus().bringPlaces!();
      await settle(t);
      expect(find.byType(MacPlaces), findsOneWidget);
      return w;
    }

    testWidgets('a look first, then in, then undone', (t) async {
      final w = await open(t);
      w.lcs.answers.addAll({
        'POST /imports/places?folder=%2FUsers%2Fme%2FComics': placesJson,
        'POST /imports/places/abc': {'id': 7, 'brought': 3},
        'DELETE /imports/places/7': {'back': 2, 'left': 1},
      });
      await t.tap(find.text('Look'));
      await settle(t);
      expect(find.text('From YACReader'), findsOneWidget);
      expect(find.text('Saga #1'), findsOneWidget);
      expect(find.text('Read, now page 4'), findsOneWidget);
      expect(find.text('Page 5 of 24'), findsOneWidget);
      expect(find.textContaining('2 comics have a newer place in LCS'),
          findsOneWidget);
      expect(find.textContaining('1 comic of hidden series comes along'),
          findsOneWidget);
      expect(find.text('Bone 001.cbz'), findsNothing);
      await t.tap(find.text('Show').last);
      await settle(t);
      expect(find.text('Bone 001.cbz'), findsOneWidget);

      await t.tap(find.text('Bring In 3 places'));
      await settle(t);
      expect(find.textContaining('3 places came in.'), findsOneWidget);
      await t.tap(find.text('Undo').last);
      await settle(t);
      expect(
          find.text('2 places are as before. '
              'You read on in 1 comic since: left alone.'),
          findsOneWidget);
      await t.tap(find.text('Close'));
      await settle(t);
      await closeWindow(t);
    });

    testWidgets("YACReader's library is found in the folder that was chosen",
        (t) async {
      final w = await open(t);
      w.mac.nextFile = disk.path;
      await t.tap(find.text('Choose…'));
      await settleTo(
          t,
          () => find
              .textContaining('There is no YACReader library in')
              .evaluate()
              .isNotEmpty);

      file('.yacreaderlibrary/library.ydb', 'four');
      w.lcs.answers['POST /imports/places'] = placesJson;
      await t.tap(find.text('Choose…'));
      await settleTo(t, () => w.lcs.asked.isNotEmpty);
      await settle(t);
      expect(w.lcs.asked, ['POST /imports/places 4']);
      expect(find.text('From YACReader'), findsOneWidget);
      await t.tap(find.text('Back'));
      await settle(t);
      await t.tap(find.text('Close'));
      await settle(t);
      await closeWindow(t);
    });

    testWidgets("LCS's own sentence, or that LCS is too old", (t) async {
      final w = await open(t);
      w.mac.nextFile = file('a.txt');
      await t.tap(find.text('Choose…'));
      await settleTo(t, () => shows('This needs a newer LCS.'));
      w.lcs.refuses = ApiException(422, '{"error":"This is not a library."}');
      await t.tap(find.text('Choose…'));
      await settleTo(t, () => shows('This is not a library.'));
      await t.tap(find.text('Close'));
      await settle(t);
      await closeWindow(t);
    });
  });

  testWidgets('a reading list: what is there, and the missing to copy',
      (t) async {
    final w = await pumpWindow(t, db);
    String? copied;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    w.menus().comicList!(); // cancelled
    await settle(t);
    expect(find.byType(MacComicList), findsNothing);

    w.mac.nextFile = file('Civil War.cbl');
    w.lcs.answers['POST /lists/read?name=Civil+War'] = comicListJson;
    w.menus().comicList!();
    await settleTo(t, () => shows('You have 1 of 3.'));
    expect(find.text('Saga #1 (2012)'), findsOneWidget);
    await t.tap(find.text('Show Missing Only'));
    await settle(t);
    expect(find.text('Saga #1 (2012)'), findsNothing);
    await t.tap(find.text('Copy Missing'));
    await settle(t);
    expect(copied, 'Civil War #2 (2006)');
    await t.tap(find.text('Close'));
    await settle(t);
    await closeWindow(t);
  });

  test('a comic is named by its file, whatever its slashes', () {
    final f = PlacesFound.fromJson(placesJson);
    expect(f.unclear, ['Bone 001.cbz']);
    expect(f.count, 3);
  });

  group('a cover of their own', () {
    Future<Window> shelf(WidgetTester t) async {
      final w = await pumpWindow(t, db);
      w.c.read(navigationProvider.notifier).go(NavDestination.library);
      await settle(t);
      return w;
    }

    Finder cover(String id) =>
        find.byWidgetPredicate((x) => x is CoverDrop && x.of.id == id);

    testWidgets('a picture dropped on a series, and Undo', (t) async {
      final w = await shelf(t);
      expect(w.mac.takesPictures, true);
      final at = t.getCenter(cover('s1'));
      expect(w.mac.pictureOver!(const Offset(5, 5)), false);
      expect(w.mac.pictureOver!(at), true);
      await t.pump();
      w.mac.pictureDropped!(at, bytes: Uint8List(9));
      await settle(t);
      expect(w.lcs.asked, ['picture s1 series 9']);
      expect(find.text('Saga has a new cover.'), findsOneWidget);
      await t.tap(find.text('Undo'));
      await settle(t);
      expect(w.lcs.asked.last, 'picture s1 series null');
      await closeWindow(t);
    });

    testWidgets('a picture from Finder dropped on a comic', (t) async {
      final w = await shelf(t);
      w.c.read(desktopSeriesProvider.notifier).open('s1');
      await settle(t);
      final path = file('cover.png', 'seven..');
      w.mac.pictureDropped!(t.getCenter(cover('s1-2')), path: path);
      await settleTo(t, () => w.lcs.asked.isNotEmpty);
      expect(w.lcs.asked, ['picture s1-2 comic 7']);
      w.mac.pictureDropped!(const Offset(5, 5), path: path); // beside a cover
      await settle(t);
      expect(w.lcs.asked, hasLength(1));
      await closeWindow(t);
    });

    testWidgets('nothing is taken under an open box, or on other pages',
        (t) async {
      final w = await shelf(t);
      w.menus().settings();
      await settle(t);
      expect(w.mac.takesPictures, false);
      w.menus().closeWindow();
      await settle(t);
      expect(w.mac.takesPictures, true);
      w.c.read(navigationProvider.notifier).go(NavDestination.review);
      await settle(t);
      expect(w.mac.takesPictures, false);
      await closeWindow(t);
      expect(w.mac.pictureOver, isNull);
    });

    testWidgets('the menus: choose one, or take it away', (t) async {
      final w = await shelf(t);
      w.mac.nextFile = file('a.jpg', 'abc');
      w.c.read(desktopSeriesProvider.notifier).open('s2');
      await settle(t);
      await t.tap(find.byTooltip('More for Bone'));
      await settle(t);
      await t.tap(find.text('Choose a Cover…'));
      await settleTo(t, () => w.lcs.asked.isNotEmpty);
      await settle(t);
      expect(w.lcs.asked, ['picture s2 series 3']);
      await t.tap(find.byTooltip('More for Bone'));
      await settle(t);
      await t.tap(find.text('Take My Cover Away'));
      await settle(t);
      expect(w.lcs.asked.last, 'picture s2 series null');

      w.c.read(desktopSeriesProvider.notifier).open('s1');
      await settle(t);
      await t.tap(cover('s1-1'), buttons: kSecondaryButton);
      await settle(t);
      expect(find.text('Choose a Cover…'), findsOneWidget);
      expect(find.text('Take My Cover Away'), findsNothing);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(t);
      w.lcs.refuses = ApiException(405, '');
      await t.tap(cover('s1-3'), buttons: kSecondaryButton);
      await settle(t);
      await t.tap(find.text('Take My Cover Away'));
      await settle(t);
      expect(find.text("Couldn't change the cover. This needs a newer LCS."),
          findsOneWidget);
      await closeWindow(t);
    });
  });
}
