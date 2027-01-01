import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/providers/mac_first_run_provider.dart';
import 'package:comic_reader_app/providers/mac_server_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/services/mac_server.dart';
import 'package:comic_reader_app/widgets/whats_new.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Up extends MacServerNotifier {
  @override
  MacServerStatus? build() => MacServerStatus.fromMap({'state': 'running'});
}

class _FirstRun extends MacFirstRunNotifier {
  _FirstRun(this.on);
  final bool on;
  @override
  bool? build() => on;
}

void main() {
  setUp(() => isMac = true);
  tearDown(() => isMac = false);

  Future<SharedPreferences> open(WidgetTester t,
      {required String version,
      String? seen,
      bool firstRun = false,
      List<String> news = const ['Scans are faster.']}) async {
    PackageInfo.setMockInitialValues(
        appName: 'LCS', packageName: 'x', version: version,
        buildNumber: '1', buildSignature: '');
    SharedPreferences.setMockInitialValues({whatsNewSeenPref: ?seen});
    final prefs = await SharedPreferences.getInstance();
    await t.pumpWidget(ProviderScope(
      key: UniqueKey(),
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        macServerProvider.overrideWith(_Up.new),
        macFirstRunProvider.overrideWith(() => _FirstRun(firstRun)),
        whatsNewProvider.overrideWith((ref) async => news),
      ],
      child: const MaterialApp(home: WhatsNewOnce(child: Scaffold())),
    ));
    await t.pumpAndSettle();
    return prefs;
  }

  final title = find.text("What's new in LCS 1.4.0");

  testWidgets('after an update it shows once', (t) async {
    final prefs = await open(t, version: '1.4.0', seen: '1.3.0');
    expect(title, findsOneWidget);
    expect(find.text('Scans are faster.'), findsOneWidget);
    expect(prefs.getString(whatsNewSeenPref), '1.4.0');
    await t.tap(find.text('Close'));
    await t.pumpAndSettle();
    expect(title, findsNothing);
    await open(t, version: '1.4.0', seen: '1.4.0');
    expect(title, findsNothing);
  });

  testWidgets('an LCS from before this list shows it too', (t) async {
    await open(t, version: '1.4.0');
    expect(title, findsOneWidget);
  });

  testWidgets('not to someone new, nor later on that version', (t) async {
    final prefs = await open(t, version: '1.4.0', firstRun: true);
    expect(title, findsNothing);
    expect(prefs.getString(whatsNewSeenPref), '1.4.0');
  });

  testWidgets('not after going back, nor without notes', (t) async {
    final prefs = await open(t, version: '1.3.0', seen: '1.4.0');
    expect(find.textContaining("What's new"), findsNothing);
    expect(prefs.getString(whatsNewSeenPref), '1.4.0');
    await open(t, version: '1.4.0', seen: '1.3.0', news: const []);
    expect(find.textContaining("What's new"), findsNothing);
  });
}
