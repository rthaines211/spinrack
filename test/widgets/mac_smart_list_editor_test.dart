// The Mac's smart list editor: rules in words, the library's own names, how
// many series fit, and what is missing before it can be saved.
import 'dart:async';

import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/models/smart_filter.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/smart_filter_provider.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart'
    show MirrorSeries;
import 'package:comic_reader_app/widgets/mac_smart_list_editor.dart';
import 'package:comic_reader_app/widgets/shop_parts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Lists extends SmartFilterNotifier {
  bool fail = false;

  /// Why the server won't have it.
  String? refuse;
  final saved = <SmartFilter>[];
  @override
  Future<int> create(SmartFilter filter) async {
    if (fail) throw Exception('off');
    if (refuse case final why?) throw ApiException(400, '{"error":"$why"}');
    saved.add(filter);
    return 1;
  }

  @override
  Future<void> update(int id, SmartFilter filter) => create(filter);
}

/// Answers how many fit, when a test says so.
class _Api extends ApiClient {
  _Api() : super(baseUrl: 'http://t', deviceId: 'd');
  final asked = <String>[];
  final answers = <Completer<int>>[];
  @override
  Future<int> countSmartFilter(List<FilterCondition> conditions,
      {bool any = false}) {
    asked.add([for (final c in conditions) '${c.field} ${c.op} ${c.value}']
        .join(any ? ' or ' : ', '));
    answers.add(Completer());
    return answers.last.future;
  }
}

SmartFilter _list(String field, String value, [String op = 'eq']) =>
    SmartFilter(
        id: 3,
        name: 'Mine',
        icon: 'x',
        color: '#FF0000',
        conditions: [FilterCondition(field: field, op: op, value: value)],
        position: 0,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026));

final _library = [
  for (final (i, publisher) in [
    'Image Comics',
    'Image Comics',
    'DC Comics',
    'Marvel',
    'Éditions Imaginaires',
    'Titan & Image',
    'Optimage',
  ].indexed)
    MirrorSeries(
        series: Series.fromJson({
      'id': '$i',
      'name': 'S$i',
      'cover_url': '',
      'publisher': publisher,
    })),
];

void main() {
  setUp(() => isMac = true);
  tearDown(() => isMac = false);

  late _Api api;

  Future<_Lists> open(WidgetTester t, [SmartFilter? existing]) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final lists = _Lists();
    api = _Api();
    t.view.physicalSize = const Size(1280, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        apiClientProvider.overrideWithValue(api),
        mirrorLibraryProvider.overrideWith((ref) => Stream.value(_library)),
        smartFilterNotifierProvider.overrideWith(() => lists),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (c) => TextButton(
                onPressed: () => editSmartList(c, existing),
                child: const Text('open')),
          ),
        ),
      ),
    ));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    return lists;
  }

  Finder name() => find.byType(TextField).first;
  Finder value() => find.byType(TextField).last;
  bool canSave(WidgetTester t) =>
      t.widget<ShopButton>(find.widgetWithText(ShopButton, 'Save')).onPressed !=
      null;
  Future<void> save(WidgetTester t) async {
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
  }

  Future<void> pick(WidgetTester t, String shown, String choice) async {
    await t.tap(find.text(shown).last);
    await t.pumpAndSettle();
    await t.tap(find.text(choice).last);
    await t.pumpAndSettle();
  }

  testWidgets('a new one starts with a rule, and its status is picked',
      (t) async {
    final lists = await open(t);
    expect(find.text('New Smart List'), findsOneWidget);
    await t.enterText(name(), 'To read');
    expect(find.byType(TextField), findsOneWidget); // none for the status
    await t.tap(find.text('Unread'));
    await t.pumpAndSettle();
    for (final s in ['Unread', 'In Progress', 'Read']) {
      expect(find.text(s), findsWidgets, reason: s);
    }
    await t.tap(find.text('In Progress').last);
    await t.pumpAndSettle();
    await save(t);
    expect(lists.saved.single.conditions.single.value, 'in_progress');
    expect(find.byType(MacSmartListEditor), findsNothing);
  });

  testWidgets('another kind of rule starts empty', (t) async {
    await open(t);
    await pick(t, 'Status', 'Genre');
    expect(find.text('unread'), findsNothing);
    await t.enterText(value(), 'Horror');
    await pick(t, 'Genre', 'Status');
    expect(find.text('Unread'), findsOneWidget);
    await pick(t, 'Status', 'Artist');
    expect(find.text('Type an artist.'), findsNothing); // the name comes first
    await t.enterText(name(), 'x');
    await t.pump();
    expect(find.text('Type an artist.'), findsOneWidget);
    expect(find.text('Horror'), findsNothing);
  });

  for (final (typed, shown, sent) in [
    ('In Progress', 'In Progress', 'in_progress'),
    ('completed', 'Read', 'completed'),
    (' read', 'Read', 'completed'),
  ]) {
    testWidgets('a list saved with "$typed" shows $shown', (t) async {
      final lists = await open(t, _list('status', typed));
      expect(find.text('Edit Smart List'), findsOneWidget);
      expect(find.text(shown), findsOneWidget);
      await save(t);
      expect(lists.saved.single.conditions.single.value, sent);
    });
  }

  testWidgets('a word that was never a status has to be chosen again',
      (t) async {
    final lists = await open(t, _list('status', 'finito'));
    expect(find.text('Choose…'), findsOneWidget);
    expect(find.text('Choose a status.'), findsOneWidget);
    expect(canSave(t), isFalse);
    await pick(t, 'Choose…', 'Read');
    await save(t);
    expect(lists.saved.single.conditions.single.value, 'completed');
  });

  testWidgets('Save is dim until all is there, and it says what is missing',
      (t) async {
    await open(t);
    expect(canSave(t), isFalse);
    expect(find.text('Type a name.'), findsOneWidget);
    await t.enterText(name(), 'x');
    await t.pump();
    expect(canSave(t), isTrue);
    await t.tap(find.byTooltip('Remove This Rule'));
    await t.pump();
    expect(canSave(t), isFalse);
    expect(find.text('Add a rule.'), findsOneWidget);
    await t.tap(find.text('Add Rule'));
    await t.pumpAndSettle();
    await pick(t, 'Status', 'Year');
    expect(find.text('Type a year.'), findsOneWidget);
    await t.enterText(value(), 'x1');
    await t.pump();
    expect(find.text('Type a year.'), findsNothing); // the letter is refused
    await pick(t, 'Year', 'Publisher');
    expect(find.text('Type a publisher.'), findsOneWidget);
  });

  testWidgets('a failed save says so and keeps the text', (t) async {
    final lists = await open(t, _list('writer', 'Tom King'))
      ..fail = true;
    await t.enterText(find.text('Mine'), 'By Tom');
    await t.pump();
    await save(t);
    expect(find.text("Couldn't save it. Try again."), findsOneWidget);
    expect(find.text('By Tom'), findsOneWidget);
    expect(find.text('Tom King'), findsOneWidget);
    lists.fail = false;
    await save(t);
    expect(lists.saved.single.name, 'By Tom');
    expect(find.byType(MacSmartListEditor), findsNothing);
  });

  testWidgets("typing offers the library's own names", (t) async {
    final lists = await open(t, _list('publisher', ''));
    await t.enterText(value(), 'ima');
    await t.pumpAndSettle();
    double y(String s) => t.getTopLeft(find.text(s)).dy;
    // Whole names that start so, then words, then anywhere; accents or not.
    expect(y('Image Comics'), lessThan(y('Éditions Imaginaires')));
    expect(y('Éditions Imaginaires'), lessThan(y('Optimage')));
    expect(find.text('DC Comics'), findsNothing);
    await t.tap(find.text('Image Comics'));
    await t.pumpAndSettle();
    expect(find.text('Optimage'), findsNothing);
    await save(t);
    expect(lists.saved.single.conditions.single.value, 'Image Comics');
  });

  testWidgets('Return takes the first, but never changes a "contains"',
      (t) async {
    await open(t, _list('publisher', ''));
    await t.enterText(value(), 'dc');
    await t.pumpAndSettle();
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(find.text('DC Comics'), findsOneWidget);
    await pick(t, 'is', 'contains');
    await t.enterText(value(), 'ima');
    await t.pumpAndSettle();
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(t.widget<TextField>(value()).controller!.text, 'ima');
  });

  testWidgets('one rule takes several names', (t) async {
    final lists =
        await open(t, _list('publisher', 'DC Comics | Marvel', 'any_of'));
    expect(find.text('DC Comics'), findsOneWidget);
    expect(find.text('Marvel'), findsOneWidget);
    await t.enterText(value(), 'ima');
    await t.pumpAndSettle();
    await t.tap(find.text('Image Comics'));
    await t.pumpAndSettle();
    expect(t.widget<TextField>(value()).controller!.text, '');
    await t.tap(find.text('Marvel'));
    await t.pumpAndSettle();
    // One that isn't here, still being typed, counts too.
    await t.enterText(value(), 'Vault');
    await t.pumpAndSettle();
    await save(t);
    final rule = lists.saved.single.conditions.single;
    expect((rule.op, rule.value), ('any_of', 'DC Comics | Image Comics | Vault'));
  });

  testWidgets('it counts the series before the list is saved', (t) async {
    await open(t);
    await t.pump(const Duration(milliseconds: 300));
    expect(api.asked, ['status eq unread']);
    api.answers.last.complete(12);
    await t.pump();
    await t.pump();
    expect(find.text('12 series fit'), findsOneWidget);
    // Typing its name asks nothing.
    await t.enterText(name(), 'x');
    await t.pump(const Duration(milliseconds: 300));
    expect(api.asked, hasLength(1));

    await pick(t, 'Status', 'Year');
    expect(find.textContaining('fit'), findsNothing); // half a rule
    await t.enterText(value(), '19');
    await t.pump(const Duration(milliseconds: 100));
    await t.enterText(value(), '1990');
    await t.pump(const Duration(milliseconds: 300));
    expect(api.asked.last, 'year eq 1990');
    expect(api.asked, hasLength(2));
    // An answer that comes late is about other rules.
    await t.enterText(value(), '1991');
    await t.pump(const Duration(milliseconds: 300));
    api.answers.last.complete(1);
    await t.pump();
    api.answers[1].complete(99);
    await t.pump();
    await t.pump();
    expect(find.text('1 series fits'), findsOneWidget);

    await t.enterText(value(), '1992');
    await t.pump(const Duration(milliseconds: 300));
    api.answers.last.completeError(Exception('off'));
    await t.pump();
    await t.pump();
    expect(find.textContaining('fit'), findsNothing);
    expect(canSave(t), isTrue);
  });

  testWidgets('all or any of the rules', (t) async {
    final lists = await open(t);
    await t.enterText(name(), 'x');
    expect(find.text('any'), findsNothing); // one rule
    await t.tap(find.text('Add Rule'));
    await t.pumpAndSettle();
    expect(find.text('of these fit'), findsOneWidget);
    await pick(t, 'all', 'any');
    expect(find.text('of these fits'), findsOneWidget);
    await t.pump(const Duration(milliseconds: 300));
    expect(api.asked.last, 'status eq unread or status eq unread');
    await save(t);
    expect(lists.saved.single.any, isTrue);

    await t.pumpWidget(const SizedBox());
    final again = await open(t, lists.saved.single);
    expect(find.text('any'), findsOneWidget);
    // With one rule left there is nothing to choose.
    await t.tap(find.byTooltip('Remove This Rule').last);
    await t.pumpAndSettle();
    expect(find.text('any'), findsNothing);
    await save(t);
    expect(again.saved.single.any, isFalse);
  });

  testWidgets('rules about the name, the folder, the file and the last read',
      (t) async {
    final lists = await open(t);
    await t.enterText(name(), 'x');
    String rule() {
      final r = lists.saved.last.conditions.single;
      return '${r.field} ${r.op} ${r.value}';
    }

    await pick(t, 'Status', 'Name');
    expect(find.text("Type a series' name."), findsOneWidget);
    expect(find.text('contains'), findsOneWidget);
    await t.enterText(value(), 'bat');
    await t.pumpAndSettle();
    await save(t);
    expect(rule(), 'name contains bat');

    await open(t, _list('folder', 'Marvel/Star Wars'));
    expect(find.text('Folder'), findsOneWidget);
    await pick(t, 'is', 'is any of');
    await t.enterText(value(), 'Marvel');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    await t.enterText(value(), 'DC');
    await t.pumpAndSettle();
    expect(canSave(t), isTrue);

    await pick(t, 'Folder', 'File type');
    expect(find.text('PDF'), findsOneWidget);
    await pick(t, 'PDF', 'ePUB');
    await pick(t, 'is', 'is not');
    expect(canSave(t), isTrue);

    await pick(t, 'File type', 'Last read');
    expect(find.text('Type how many days.'), findsOneWidget);
    await t.enterText(value(), '0');
    await t.pump();
    expect(find.text('Type how many days.'), findsOneWidget);
    await t.enterText(value(), '90');
    await t.pump();
    await pick(t, 'in the last', 'not in the last');
    expect(find.text('days'), findsOneWidget);
    expect(canSave(t), isTrue);
  });

  testWidgets("the server's own reason, while typing and on saving", (t) async {
    final lists = await open(t, _list('year', '1990'));
    await t.enterText(value(), '199');
    await t.pump();
    expect(find.text('Type the year with four digits.'), findsOneWidget);
    await t.enterText(value(), '1991');
    await t.pump(const Duration(milliseconds: 300));
    api.answers.last.completeError(
        ApiException(400, '{"error":"No year is like that.","rule":0}'));
    await t.pump();
    await t.pump();
    expect(find.text('No year is like that.'), findsOneWidget);
    expect(canSave(t), isFalse);
    await t.enterText(value(), '1992');
    await t.pump();
    expect(canSave(t), isTrue);
    lists.refuse = 'That can never work.';
    await save(t);
    expect(find.text('That can never work.'), findsOneWidget);
  });
}
