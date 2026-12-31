// The Mac's smart list editor: status is picked, and a failed save says so.
import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/models/smart_filter.dart';
import 'package:comic_reader_app/providers/smart_filter_provider.dart';
import 'package:comic_reader_app/widgets/desktop_sidebar.dart';
import 'package:comic_reader_app/widgets/smart_filter_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:comic_reader_app/providers/providers.dart';

class _Lists extends SmartFilterNotifier {
  bool fail = false;
  final saved = <SmartFilter>[];
  @override
  Future<int> create(SmartFilter filter) async {
    if (fail) throw Exception('off');
    saved.add(filter);
    return 1;
  }

  @override
  Future<void> update(int id, SmartFilter filter) => create(filter);
}

SmartFilter _list(String field, String value) => SmartFilter(
    id: 3,
    name: 'Mine',
    icon: 'x',
    color: '#FF0000',
    conditions: [FilterCondition(field: field, op: 'eq', value: value)],
    position: 0,
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026));

void main() {
  setUp(() => isMac = true);
  tearDown(() => isMac = false);

  Future<_Lists> open(WidgetTester t, [SmartFilter? existing]) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final lists = _Lists();
    t.view.physicalSize = const Size(1280, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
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

  Finder value() => find.widgetWithText(TextField, 'Value');

  Future<void> pick(WidgetTester t, String shown, String choice) async {
    await t.tap(find.text(shown).last, warnIfMissed: false); // its hint
    await t.pumpAndSettle();
    await t.tap(find.text(choice).last);
    await t.pumpAndSettle();
  }

  testWidgets('status is picked, never typed', (t) async {
    final lists = await open(t);
    await t.enterText(find.widgetWithText(TextField, 'Name'), 'To read');
    await t.tap(find.text('Add condition'));
    await t.pumpAndSettle();
    expect(value(), findsNothing);
    await t.tap(find.text('Unread'));
    await t.pumpAndSettle();
    for (final s in ['Unread', 'In Progress', 'Read']) {
      expect(find.text(s), findsWidgets, reason: s);
    }
    await t.tap(find.text('In Progress').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(lists.saved.single.conditions.single.value, 'in_progress');
    expect(find.byType(SmartFilterEditor), findsNothing);
  });

  testWidgets('another rule is typed, without the status left in it',
      (t) async {
    await open(t);
    await t.tap(find.text('Add condition'));
    await t.pumpAndSettle();
    await pick(t, 'Status', 'Genre');
    expect(value(), findsOneWidget);
    expect(find.text('unread'), findsNothing);
    await t.enterText(value(), 'Horror');
    await pick(t, 'Genre', 'Status');
    expect(find.text('Unread'), findsOneWidget);
  });

  for (final (typed, shown, sent) in [
    ('In Progress', 'In Progress', 'in_progress'),
    ('completed', 'Read', 'completed'),
    (' read', 'Read', 'completed'),
  ]) {
    testWidgets('a list saved with "$typed" shows $shown', (t) async {
      final lists = await open(t, _list('status', typed));
      expect(find.text(shown), findsOneWidget);
      await t.tap(find.text('Update'));
      await t.pumpAndSettle();
      expect(lists.saved.single.conditions.single.value, sent);
    });
  }

  testWidgets('a word that was never a status has to be chosen again',
      (t) async {
    final lists = await open(t, _list('status', 'finito'));
    expect(find.text('Choose…'), findsOneWidget);
    await t.tap(find.text('Update'));
    await t.pumpAndSettle();
    expect(find.text('Choose a status.'), findsOneWidget);
    expect(lists.saved, isEmpty);
    await pick(t, 'Choose…', 'Read');
    await t.tap(find.text('Update'));
    await t.pumpAndSettle();
    expect(lists.saved.single.conditions.single.value, 'completed');
  });

  testWidgets('Save says what is missing', (t) async {
    await open(t);
    await t.tap(find.text('Save'));
    await t.pump();
    expect(find.text('Type a name.'), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, 'Name'), 'x');
    await t.tap(find.text('Save'));
    await t.pump();
    expect(find.text('Add a condition.'), findsOneWidget);
  });

  testWidgets('a failed save says so and keeps the text', (t) async {
    final lists = await open(t, _list('writer', 'Tom King'))
      ..fail = true;
    await t.enterText(find.text('Mine'), 'By Tom');
    await t.tap(find.text('Update'));
    await t.pumpAndSettle();
    expect(find.text("Couldn't save it. Try again."), findsOneWidget);
    expect(find.text('By Tom'), findsOneWidget);
    expect(find.text('Tom King'), findsOneWidget);
    lists.fail = false;
    await t.tap(find.text('Update'));
    await t.pumpAndSettle();
    expect(lists.saved.single.name, 'By Tom');
    expect(find.byType(SmartFilterEditor), findsNothing);
  });
}
