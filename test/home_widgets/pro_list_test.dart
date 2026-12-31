import 'package:comic_reader_app/config/app_theme.dart';
import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/config/scheme.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/widgets/pro_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  tearDown(() {
    newLook = false;
    isAndroid = false;
  });

  Future<void> pump(WidgetTester t) async {
    t.view.physicalSize = const Size(834, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await t.pumpWidget(ProviderScope(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
      child: MaterialApp(
        theme: AppTheme.themeData(Scheme.whitePaper),
        home: const Scaffold(body: ProSheet()),
      ),
    ));
    await t.pump(const Duration(seconds: 1));
  }

  for (final look in [true, false]) {
    testWidgets('Pro lists the widgets, ${look ? 'look D' : 'old look'}',
        (t) async {
      newLook = look;
      await pump(t);
      expect(find.text(look ? 'Five widgets' : 'Home and Lock Screen widgets'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('not on Android, ${look ? 'look D' : 'old look'}', (t) async {
      newLook = look;
      isAndroid = true;
      await pump(t);
      expect(find.text(look ? 'Five widgets' : 'Home and Lock Screen widgets'), findsNothing);
      await t.pumpWidget(const SizedBox());
    });
  }
}
