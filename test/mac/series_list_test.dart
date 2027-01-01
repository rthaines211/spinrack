// Series as a list: its columns, sorting by them, and what a row does.
import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/providers/library_provider.dart';
import 'package:comic_reader_app/providers/mac_library_provider.dart';
import 'package:comic_reader_app/providers/navigation_provider.dart';
import 'package:comic_reader_app/providers/series_selection.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:comic_reader_app/widgets/series_list.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'window_fakes.dart';

void main() {
  setUp(() => isMac = true);
  tearDown(() => isMac = false);

  late MirrorDatabase db;
  setUp(() => db = memory());

  Future<Window> open(WidgetTester t,
      {int more = 0, Map<String, Object> saved = const {}, Size? size}) async {
    await fill(db, [
      seriesJson('s1', 'Saga', run('s1', 'Saga', 3), more: {
        'publisher': 'Image Comics',
        'year': 2012,
        'folder_path': '/Volumes/Media/Comics/Image/Saga',
      }),
      seriesJson('s2', 'Bone', run('s2', 'Bone', 5), more: {
        'publisher': 'Cartoon Books',
        'year': 1991,
        'folder_path': '/Volumes/Media/Comics/Zines/Bone',
      }),
      seriesJson('s3', 'Akira', run('s3', 'Akira', 1)),
      for (var i = 0; i < more; i++)
        seriesJson('m$i', 'More ${'$i'.padLeft(3, '0')}', run('m$i', 'M', 2)),
    ]);
    final w = await pumpWindow(t, db,
        saved: {'mac_ready_card': 'done', 'mac_series_list': true, ...saved});
    w.c.read(navigationProvider.notifier).go(NavDestination.library);
    await settle(t);
    return w;
  }

  Future<void> tap(WidgetTester t, Finder what) async {
    await t.tap(what);
    await settle(t);
  }

  List<String> names(WidgetTester t) => [
        for (final r in t.widgetList<SeriesLine>(find.byType(SeriesLine)))
          r.series.name
      ];
  Finder inRow(String id, String text) => find.descendant(
      of: find.byKey(ValueKey('series-$id')), matching: find.text(text));
  Finder head(String name) => find.descendant(
      of: find.byType(SeriesListHeader), matching: find.text(name));

  testWidgets('a button and the View menu switch, and it is kept', (t) async {
    final w = await open(t, saved: {'mac_series_list': false});
    expect(find.byType(SeriesLine), findsNothing);
    await tap(t, find.byTooltip('Show as a list'));
    expect(names(t), ['Akira', 'Bone', 'Saga']);
    expect(w.prefs.getBool('mac_series_list'), isTrue);
    expect(w.menus().look.list, isTrue);
    w.menus().look.setList!(false);
    await settle(t);
    expect(find.byType(SeriesLine), findsNothing);
    await closeWindow(t);
  });

  testWidgets('each row says what its columns hold', (t) async {
    await open(t);
    for (final text in ['Saga', 'Image Comics', '2012', '3']) {
      expect(inRow('s1', text), findsOneWidget, reason: text);
    }
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('series-s1')),
            matching: find.textContaining('Saga')),
        findsNWidgets(2)); // its folder ends with it
    await closeWindow(t);
  });

  testWidgets('a column sorts, and turns around', (t) async {
    final w = await open(t);
    await tap(t, head('Issues'));
    expect(names(t), ['Akira', 'Saga', 'Bone']);
    await tap(t, head('Issues'));
    expect(names(t), ['Bone', 'Saga', 'Akira']);
    await tap(t, head('Year'));
    expect(names(t), ['Bone', 'Saga', 'Akira']); // without one: last
    await tap(t, head('Publisher'));
    expect(names(t), ['Bone', 'Saga', 'Akira']);
    await tap(t, head('Folder'));
    expect(names(t).skip(1), ['Saga', 'Bone']); // Image before Zines
    expect(w.c.read(libraryFilterProvider).sort, 'folder');
    await closeWindow(t);
  });

  testWidgets('a click opens, ⌘-click picks, a right-click has the menu',
      (t) async {
    final w = await open(t);
    await t.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tap(t, inRow('s1', 'Saga'));
    await tap(t, inRow('s3', 'Akira'));
    await t.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    expect(w.c.read(seriesSelectionProvider), {'s1', 's3'});
    await tap(t, find.text('Deselect'));
    await t.tap(inRow('s2', 'Bone'), buttons: kSecondaryButton);
    await settle(t);
    expect(find.text('Edit Details…'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(t);
    await tap(t, inRow('s2', 'Bone'));
    expect(w.c.read(desktopSeriesProvider), 's2');
    await closeWindow(t);
  });

  testWidgets('typing a name goes to it, far down too', (t) async {
    await open(t, more: 400);
    expect(find.text('More 399'), findsNothing);
    for (final k in 'saga'.split('')) {
      await t.sendKeyEvent(LogicalKeyboardKey(k.codeUnitAt(0)), character: k);
    }
    await settle(t);
    expect(inRow('s1', 'Saga').hitTestable(), findsOneWidget);
    await t.pump(const Duration(seconds: 2));
    await closeWindow(t);
  });

  testWidgets('a narrow list leaves the folder out, then the publisher',
      (t) async {
    late BuildContext at;
    await t.pumpWidget(Builder(builder: (context) {
      at = context;
      return const SizedBox();
    }));
    expect(seriesColumns(at, 1000), SeriesColumn.values.toSet());
    expect(seriesColumns(at, 700), isNot(contains(SeriesColumn.folder)));
    expect(seriesColumns(at, 500), {
      SeriesColumn.name,
      SeriesColumn.year,
      SeriesColumn.issues,
      SeriesColumn.read,
    });
  });
}
