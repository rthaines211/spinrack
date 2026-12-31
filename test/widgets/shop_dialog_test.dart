import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/widgets/desktop_sidebar.dart';
import 'package:comic_reader_app/widgets/shop_dialog.dart';

void main() {
  setUp(() => isMac = true);
  tearDown(() => isMac = false);

  Future<BuildContext> pump(WidgetTester t, double width) async {
    t.view.physicalSize = Size(width, 700);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await t.pumpWidget(ProviderScope(
        overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
        child: const MaterialApp(home: Scaffold(body: SizedBox.expand()))));
    return t.element(find.byType(SizedBox).first);
  }

  testWidgets('with no sidebar, as in first run, it sits mid-window', (t) async {
    final context = await pump(t, 960);
    tellShop(context, title: 'No', body: 'Because');
    await t.pumpAndSettle();
    expect(t.getCenter(find.byType(AlertDialog)).dx, 480);
    await t.tap(find.text('OK'));
    await t.pumpAndSettle();
    expect(find.text('Because'), findsNothing);
  });

  for (final width in [960.0, 1440.0]) {
    testWidgets('at $width a panel and a question sit mid-page', (t) async {
      macInkWidth.value = desktopSidebarWidth; // the sidebar is on screen
      addTearDown(() => macInkWidth.value = null);
      final context = await pump(t, width);
      final page = (desktopSidebarWidth + width) / 2;
      showShopPanel<void>(context, child: const Text('panel'));
      await t.pumpAndSettle();
      Rect card() => t.getRect(find.descendant(
          of: find.byType(Dialog), matching: find.byType(Material)).first);
      expect(card().center, Offset(page, 350));
      expect(card().left, greaterThan(desktopSidebarWidth));

      // With the sidebar hidden the page starts at the slim rail.
      ProviderScope.containerOf(context)
          .read(sidebarVisibleProvider.notifier)
          .toggle();
      await t.pumpAndSettle();
      expect(card().center.dx, (DesktopRail.width + width) / 2);
      ProviderScope.containerOf(context)
          .read(sidebarVisibleProvider.notifier)
          .toggle();
      Navigator.pop(t.element(find.text('panel')));
      await t.pumpAndSettle();

      final answer = confirmShop(context,
          title: 'Remove this folder?', body: '/Comics', action: 'Remove');
      await t.pumpAndSettle();
      expect(card().center.dx, page);
      await t.tap(find.text('Remove'));
      await t.pumpAndSettle();
      expect(await answer, isTrue);
    });
  }

  testWidgets('a name is asked for until it saves', (t) async {
    final context = await pump(t, 960);
    final tried = <String>[];
    askShopName(context,
        title: 'Rename',
        action: 'Save',
        initial: 'Old',
        failed: "Didn't work.",
        save: (name) async {
          tried.add(name);
          if (tried.length == 1) throw Exception('no');
        });
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), '  ');
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(tried, isEmpty);
    expect(find.text('Type a name.'), findsOneWidget);
    await t.enterText(find.byType(TextField), ' New ');
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(find.text("Didn't work."), findsOneWidget);
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(tried, ['New', 'New']);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('a click outside answers no', (t) async {
    final context = await pump(t, 960);
    final answer =
        confirmShop(context, title: 'Delete?', body: '', action: 'Delete');
    await t.pumpAndSettle();
    await t.tapAt(const Offset(5, 5));
    await t.pumpAndSettle();
    expect(await answer, isFalse);
  });
}
