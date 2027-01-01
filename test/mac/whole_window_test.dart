// Walks LCS's pages as VoiceOver and someone with large text would: every
// button has a name, and nothing is cut off in the smallest window.
import 'dart:io';

import 'package:comic_reader_app/config/mac_window.dart';
import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/models/review_item.dart';
import 'package:comic_reader_app/providers/mac_library_provider.dart';
import 'package:comic_reader_app/providers/mac_sizes.dart';
import 'package:comic_reader_app/providers/navigation_provider.dart';
import 'package:comic_reader_app/providers/review_provider.dart';
import 'package:comic_reader_app/screens/mac_settings_screen.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:comic_reader_app/widgets/mac_queues.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

import 'other_apps_fakes.dart';
import 'window_fakes.dart';

class _Inbox extends ReviewQueueNotifier {
  @override
  Future<ReviewQueueState> build() async => ReviewQueueState(items: [
        ReviewItem.fromJson(const {
          'series_id': 's2', 'series_name': 'Bone', 'issue_count': 3,
          'candidates': [
            {
              'id': '1', 'name': 'Bone', 'start_year': '1991', 'issue_count': 55,
              'description': 'Three cousins are run out of their town. ',
            },
          ],
        }),
      ]);
}

/// What VoiceOver would call only "button": what can be pressed and has no name.
List<String> nameless(WidgetTester t) {
  final found = <String>[];
  void look(SemanticsNode node, String around) {
    final d = node.getSemanticsData();
    final names = [d.label, d.tooltip, d.value, d.hint]
        .where((s) => s.trim().isNotEmpty);
    final pressed = d.flagsCollection.isButton ||
        d.flagsCollection.isLink ||
        d.hasAction(SemanticsAction.tap);
    final hidden = d.flagsCollection.isHidden;
    if (pressed && !hidden && names.isEmpty && !_says(node)) {
      found.add('at ${node.rect.size}, beside "$around"');
    }
    // A row whose parts are read as one.
    if (node.mergeAllDescendantsIntoThisNode) return;
    final here = names.isEmpty ? around : names.first;
    node.visitChildren((c) {
      look(c, here);
      return true;
    });
  }

  look(t.binding.rootPipelineOwner.semanticsOwner?.rootSemanticsNode ??
      t.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!, '');
  return found;
}

/// A row that can be pressed may leave its words to what is in it.
bool _says(SemanticsNode node) {
  var says = false;
  node.visitChildren((c) {
    says = says || c.label.trim().isNotEmpty || _says(c);
    return !says;
  });
  return says;
}

void main() {
  setUp(() => isMac = true);
  tearDown(() => isMac = false);

  late MirrorDatabase db;
  setUp(() async {
    db = memory();
    await fill(db, [
      seriesJson('s1', 'Saga', [
        ...run('s1', 'Saga', 4),
        issueJson('s1-9', 'Saga 009.cbz', number: '9', more: {
          'title': 'A Very Long Title About a War That Goes On and On',
          'summary': 'It begins. ' * 30,
          'writer': 'Brian K. Vaughan',
          'characters': ['Alana', 'Marko'],
        }),
      ], more: {
        'publisher': 'Image', 'writer': 'Brian K. Vaughan', //
        'penciller': 'Fiona Staples', 'year': 2012,
        'description': 'Two soldiers from two sides. ' * 12,
      }),
      seriesJson('s2', 'Bone', run('s2', 'Bone', 3)),
      seriesJson('s3', 'The Adventures of a Comic with a Long Name',
          run('s3', 'Adventures', 12)),
    ], read: {'s1-1': '2026-01-02T00:00:00Z'});
  });

  /// Every page of the window, in turn.
  Future<void> walk(WidgetTester t, Window w, void Function(String) on) async {
    for (final (name, dest) in [
      ('Server', NavDestination.server),
      ('Inbox', NavDestination.review),
      ('Series', NavDestination.library),
    ]) {
      w.c.read(navigationProvider.notifier).go(dest);
      await settle(t);
      if (name == 'Inbox') expect(find.text('Use This'), findsOneWidget);
      on(name);
    }
    w.c.read(seriesAsListProvider.notifier).set(true);
    await settle(t);
    on('Series as a list');
    w.c.read(seriesAsListProvider.notifier).set(false);
    await settle(t);
    w.c.read(desktopSeriesProvider.notifier).open('s1');
    await settle(t);
    on('a series, covers');
    w.c.read(seriesFilesProvider.notifier).show(true);
    await settle(t);
    await t.tap(find.byKey(const ValueKey('issue-row-s1-9')));
    await settle(t);
    on('a series, files');
    w.menus().settings();
    await settle(t);
    expect(find.byType(MacSettingsScreen), findsOneWidget);
    for (final s in SettingsSection.values) {
      w.c.read(settingsSectionProvider.notifier).show(s);
      await settle(t);
      on('Settings, ${s.title}');
    }
    w.menus().closeWindow();
    await settle(t);
    w.menus().queues!();
    await settle(t);
    expect(find.byType(MacQueues), findsOneWidget);
    on('Reading Queues');
    await t.tap(find.text('Close'));
    await settle(t);
    w.lcs.answers['GET /imports/places'] = broughtJson;
    w.lcs.answers['POST /imports/places?folder=%2FUsers%2Fme%2FComics'] =
        placesJson;
    w.menus().bringPlaces!();
    await settle(t);
    on('Bring Places');
    await t.tap(find.text('Look'));
    await settle(t);
    expect(find.text('Bring In 3 places'), findsOneWidget);
    on('Bring Places, what would change');
    await t.tap(find.text('Back'));
    await settle(t);
    await t.tap(find.text('Close'));
    await settle(t);
    final file = File('${Directory.systemTemp.createTempSync('lists').path}/a.cbl')
      ..writeAsStringSync('x');
    addTearDown(() => file.parent.deleteSync(recursive: true));
    w.mac.nextFile = file.path;
    w.lcs.answers['POST /lists/read?name=a'] = comicListJson;
    w.menus().comicList!();
    // The file is read in its own time.
    for (var i = 0; i < 20 && find.text('Copy Missing').evaluate().isEmpty; i++) {
      await settle(t);
    }
    expect(find.text('You have 1 of 3.'), findsOneWidget);
    on('a reading list');
    await t.tap(find.text('Close'));
    await settle(t);
  }

  testWidgets('every button on every page has a name', (t) async {
    final h = t.ensureSemantics();
    final w = await pumpWindow(t, db,
        extra: [reviewQueueProvider.overrideWith(_Inbox.new)]);
    final found = <String>[];
    await walk(t, w, (page) {
      found.addAll([for (final one in nameless(t)) '$page: $one']);
    });
    expect(found.toSet(), isEmpty);
    await closeWindow(t);
    h.dispose();
  });

  testWidgets('a menu brings a closed window back', (t) async {
    final w = await pumpWindow(t, db);
    addTearDown(() => macWindowSeen.value = true);
    Future<void> shows(void Function() item) async {
      w.mac.calls.clear();
      macWindowSeen.value = false;
      item();
      macWindowSeen.value = true;
      await settle(t);
      expect(w.mac.calls.where((c) => c == 'show'), hasLength(1));
    }

    await shows(w.menus().settings);
    w.menus().closeWindow(); // Settings
    await settle(t);
    await shows(() => w.menus().go!(NavDestination.library));
    await shows(() => w.menus().view!('unread'));
    await shows(w.menus().find!);
    // With the window in front nothing has to come back.
    w.mac.calls.clear();
    w.menus().go!(NavDestination.server);
    await settle(t);
    expect(w.mac.calls, isNot(contains('show')));
    await closeWindow(t);
  });

  testWidgets('a button without a name is found', (t) async {
    final h = t.ensureSemantics();
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Row(children: [
      IconButton(icon: const Icon(Icons.add), onPressed: () {}),
      IconButton(icon: const Icon(Icons.add), tooltip: 'Add', onPressed: () {}),
    ]))));
    expect(nameless(t), hasLength(1));
    h.dispose();
  });

  for (final size in const [Size(960, 640), Size(1280, 800)]) {
    for (final text in ['normal', 'largest']) {
      testWidgets('$text text in ${size.width.toInt()} × ${size.height.toInt()}',
          (t) async {
        final w = await pumpWindow(t, db,
            size: size,
            saved: {'mac_text_size': text, 'mac_details_panel': true},
            extra: [reviewQueueProvider.overrideWith(_Inbox.new)]);
        final wrong = <String>[];
        await walk(t, w, (page) {
          if (t.takeException() case final e?) {
            wrong.add('$page: ${e is FlutterError ? e.toStringDeep() : e}');
          }
        });
        expect(wrong, isEmpty);
        await closeWindow(t);
      });
    }
  }
}
