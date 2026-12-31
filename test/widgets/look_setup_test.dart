// Look D's setup, Pro page and edit sheets.
import 'dart:async';

import 'package:comic_reader_app/config/app_theme.dart';
import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/config/scheme.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/models/server_source.dart';
import 'package:comic_reader_app/models/smart_filter.dart';
import 'package:comic_reader_app/models/template_rename_result.dart';
import 'package:comic_reader_app/providers/connectivity_provider.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/pro_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/source_provider.dart';
import 'package:comic_reader_app/screens/onboarding_screen.dart';
import 'package:comic_reader_app/screens/rename_templates_screen.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:comic_reader_app/services/server_code_scanner.dart';
import 'package:comic_reader_app/services/server_finder.dart';
import 'package:comic_reader_app/widgets/look_controls.dart';
import 'package:comic_reader_app/widgets/look_parts.dart';
import 'package:comic_reader_app/widgets/look_pro.dart';
import 'package:comic_reader_app/widgets/look_theme.dart';
import 'package:comic_reader_app/widgets/look_wall.dart';
import 'package:comic_reader_app/widgets/metadata_edit_sheet.dart';
import 'package:comic_reader_app/widgets/pro_sheet.dart';
import 'package:comic_reader_app/widgets/rename_preview_sheet.dart';
import 'package:comic_reader_app/widgets/series_action_sheet.dart';
import 'package:comic_reader_app/widgets/smart_filter_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/pro_provider_test.dart' show FakeProStore, purchase;

class _Api extends ApiClient {
  _Api() : super(baseUrl: 'http://t', deviceId: 'd');
  final sent = <Object>[];

  @override
  Future<Map<String, String>> fetchRenameTemplates() async =>
      {'single': '{series} ', 'default': '{series}'};

  @override
  Future<void> saveRenameTemplates(Map<String, String> templates) async =>
      sent.add(templates);

  @override
  Future<Map<String, String>> renameComic(String id, String name) async {
    sent.add('$id $name');
    return {'name': '$name.cbz'};
  }

  @override
  Future<Map<String, String>> renameSeriesFolder(String id, String name) async =>
      throw ApiException(409, 'taken');

  @override
  Future<List<TemplateRenameResult>> applyTemplate(String id,
          {bool dryRun = false}) async =>
      [
        for (final (old, now, taken) in [
          ('Moth 1.cbz', 'Moth 001.cbz', false),
          ('Moth 2.cbz', 'Moth 002.cbz', true),
          ('Moth 003.cbz', 'Moth 003.cbz', false),
        ])
          TemplateRenameResult.fromJson({
            'issue_id': old,
            'old_name': old,
            'new_name': now,
            'conflict': taken,
            'applied': false,
          }),
      ];
}

class _Online extends ConnectivityNotifier {
  @override
  bool build() => true;
}

late _Api _api;
late FakeProStore _store;

Future<ProviderContainer> _pump(WidgetTester t, Widget home,
    {Size size = const Size(600, 1100),
    double text = 1,
    Future<String?> Function()? scan}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => call.method == 'readAll' ? <String, String>{} : null);
  final container = ProviderContainer(overrides: [
    sharedPrefsProvider.overrideWithValue(prefs),
    apiClientProvider.overrideWithValue(_api = _Api()),
    connectivityProvider.overrideWith(_Online.new),
    syncEngineProvider.overrideWithValue(null),
    proStoreProvider.overrideWithValue(_store = FakeProStore()),
    wallCoversProvider.overrideWith((ref) async => const []),
    if (scan != null) serverCodeScannerProvider.overrideWithValue(scan),
  ]);
  addTearDown(container.dispose);
  await t.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      theme: AppTheme.themeData(Scheme.whitePaper),
      builder: (context, child) => Theme(
        data: lookTheme(Theme.of(context), AppTheme.shopYellow),
        child: MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(text)),
            child: child!),
      ),
      home: home,
    ),
  ));
  await t.pump();
  return container;
}

/// A page whose one button runs [open].
Widget _button(void Function(BuildContext, WidgetRef) open) => Scaffold(
      body: Consumer(
          builder: (context, ref, _) => TextButton(
              onPressed: () => open(context, ref), child: const Text('go'))),
    );

Future<void> _open(WidgetTester t) async {
  await t.tap(find.text('go'));
  await t.pumpAndSettle();
}

SeriesIssue _issue() => SeriesIssue.fromJson({
      'id': 'c1',
      'name': 'Moth 1.cbz',
      'number': '1',
      'cover_url': '',
      'status': 'unread',
    });

void main() {
  setUp(() => newLook = true);
  tearDown(() {
    newLook = false;
    isStore = false;
  });

  testWidgets('first launch: the welcome opens the form, which saves the '
      'server and closes', (t) async {
    final container = await _pump(
        t,
        Consumer(
            builder: (context, ref, _) =>
                ref.watch(activeSourceProvider).baseUrl.isEmpty
                    ? OnboardingScreen(probe: (_) async => 200)
                    : const Text('the app')));
    expect(find.text('Import comics from Files'), findsOneWidget);
    expect(find.text('Try a sample comic'), findsOneWidget);
    await t.tap(find.text('Connect a server'));
    await t.pumpAndSettle();
    expect(find.text('Add server'), findsOneWidget);

    await t.tap(find.text('Pick the kind yourself'));
    await t.pumpAndSettle();
    // Nothing to connect with yet.
    expect(t.widget<LookButton>(find.byType(LookButton)).onTap, isNull);
    await t.enterText(find.byType(TextField).at(0), 'komga.home');
    await t.enterText(find.byType(TextField).at(1), 'reader');
    await t.enterText(find.byType(TextField).at(2), 'made-up');
    await t.pump();
    await t.tap(find.text('Connect'));
    await t.pumpAndSettle();
    expect(container.read(activeSourceProvider).baseUrl, 'https://komga.home');
    expect(find.text('the app'), findsOneWidget);
  });

  testWidgets('the form offers http for a home server', (t) async {
    ServerSource? found;
    await _pump(
        t,
        OnboardingScreen(
            probe: (s) async => s.baseUrl.startsWith('http://') ? 200 : null,
            onConnected: (s) async => found = s));
    await t.tap(find.text('Pick the kind yourself'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).at(0), '192.168.1.5:25600');
    await t.enterText(find.byType(TextField).at(1), 'reader');
    await t.enterText(find.byType(TextField).at(2), 'made-up');
    await t.pump();
    await t.tap(find.text('Connect'));
    await t.pumpAndSettle();
    expect(found, isNull);
    await t.tap(find.text('Try http'));
    await t.pumpAndSettle();
    expect(found!.baseUrl, 'http://192.168.1.5:25600');
  });

  for (final look in [true, false]) {
    testWidgets(
        'a password app can fill the login, and is asked to save one that '
        'works${look ? '' : ' (old look)'}', (t) async {
      newLook = look;
      int? answer = 401;
      await _pump(t,
          OnboardingScreen(probe: (_) async => answer, onConnected: (_) async {}));
      if (look) {
        await t.tap(find.text('Pick the kind yourself'));
        await t.pumpAndSettle();
      }
      List<Iterable<String>?> fills() => [
            for (final f in t.widgetList<TextField>(find.byType(TextField)))
              f.autofillHints,
          ];
      expect(fills(), [
        [AutofillHints.url],
        [AutofillHints.username],
        [AutofillHints.password],
      ]);
      expect(find.byType(AutofillGroup), findsOneWidget);

      Iterable<Object?> saves() => t.testTextInput.log
          .where((c) => c.method == 'TextInput.finishAutofillContext')
          .map((c) => c.arguments);
      Future<void> connect() async {
        await t.tap(find.text('Connect'));
        await t.pumpAndSettle();
      }

      await t.enterText(find.byType(TextField).at(0), 'https://komga.home');
      await t.enterText(find.byType(TextField).at(1), 'reader');
      await t.enterText(find.byType(TextField).at(2), 'made-up');
      await t.pump();
      await connect();
      expect(saves(), isEmpty);
      answer = 200;
      await connect();
      expect(saves(), [true]);

      // An API key is not a password to save.
      await t.tap(find.text('Use an API key'));
      await t.pumpAndSettle();
      expect(fills().last, isEmpty);
      await t.enterText(find.byType(TextField).last, 'made-up-key');
      await t.pump();
      await connect();
      expect(saves(), [true]);

      // LCS asks for its password only once it wants one.
      await t.tap(find.text('LCS'));
      await t.pumpAndSettle();
      answer = 401;
      await connect();
      expect(fills(), [
        [AutofillHints.url],
        [AutofillHints.password],
      ]);
      // Leaving saves nothing.
      await t.pumpWidget(const SizedBox());
      expect(saves(), [true, false]);
    });
  }

  testWidgets('the form says what went wrong, and forgets it for a new address',
      (t) async {
    await _pump(
        t,
        OnboardingScreen(
          initial: const ServerSource(
              id: 'x',
              name: 'n',
              type: SourceType.komga,
              baseUrl: 'https://komga.home',
              authType: AuthType.basic,
              username: 'reader',
              password: 'made-up'),
          onConnected: (_) async {},
          probe: (_) async => 401,
        ));
    expect(find.text('Edit server'), findsOneWidget);
    await t.tap(find.text('Connect'));
    await t.pumpAndSettle();
    expect(find.textContaining("Couldn't sign in to Komga"), findsOneWidget);
    await t.enterText(find.byType(TextField).first, 'https://other.home');
    await t.pumpAndSettle();
    expect(find.textContaining("Couldn't sign in"), findsNothing);
    // An LCS server asks for a login only once it wants one.
    await t.tap(find.text('LCS'));
    await t.pumpAndSettle();
    expect(find.text('Password'), findsNothing);
    await t.tap(find.text('Connect'));
    await t.pumpAndSettle();
    expect(find.text('This server needs a password'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    // LCS takes any name, so it isn't asked for.
    expect(find.text('Username'), findsNothing);
    await t.tap(find.text('Use a username too'));
    await t.pumpAndSettle();
    expect(find.text('Username'), findsOneWidget);
  });

  for (final size in const [Size(834, 1194), Size(1194, 834)]) {
    testWidgets('the form is in the middle at $size', (t) async {
      await _pump(t, OnboardingScreen(onConnected: (_) async {}), size: size);
      final name = t.getRect(find.text('Add server'));
      final button = t.getRect(find.byType(LookButton));
      expect(button.center.dx, size.width / 2);
      expect(name.left, closeTo(button.left, 1));
      final last = t.getRect(find.text('Pick the kind yourself'));
      expect((name.top + last.bottom) / 2, closeTo(size.height / 2, 12));
    });
  }

  testWidgets('the form scans the code in LCS, for LCS only', (t) async {
    ServerSource? got;
    await _pump(
        t,
        OnboardingScreen(
          onConnected: (s) async => got = s,
          probe: (s) async => s.password == 'made-up' ? 200 : 401,
        ),
        scan: () async =>
            serverCodeText('http://192.168.1.5:8081', 'made-up'));
    await t.tap(find.text('Pick the kind yourself'));
    await t.pumpAndSettle();
    expect(find.text('Scan the code in LCS'), findsNothing);
    await t.tap(find.text('LCS'));
    await t.pumpAndSettle();
    await t.tap(find.text('Scan the code in LCS'));
    await t.pumpAndSettle();
    expect((got!.type, got!.baseUrl, got!.password),
        (SourceType.custom, 'http://192.168.1.5:8081', 'made-up'));
  });

  testWidgets('camera access off: the form offers Settings', (t) async {
    await _pump(
        t,
        OnboardingScreen(onConnected: (_) async {}, probe: (_) async => 200),
        scan: () async => throw PlatformException(code: 'denied'));
    await t.tap(find.text('Scan the code in LCS'));
    await t.pumpAndSettle();
    expect(find.textContaining('Camera access is off'), findsOneWidget);
    expect(find.text('Open Settings'), findsOneWidget);
    await t.enterText(find.byType(TextField).first, 'http://192.168.1.5:8081');
    await t.pumpAndSettle();
    expect(find.text('Open Settings'), findsNothing);
  });

  group('the address alone', () {
    late List<ServerSource> tried;
    ServerSource? got;
    setUp(() {
      tried = [];
      got = null;
    });

    Future<void> form(WidgetTester t, FindServer find,
            {Future<int?> Function(ServerSource)? probe}) =>
        _pump(
            t,
            OnboardingScreen(
                find: find,
                probe: (s) {
                  tried.add(s);
                  return probe?.call(s) ?? Future.value(200);
                },
                onConnected: (s) async => got = s));

    Future<void> connect(WidgetTester t, [String? address]) async {
      if (address != null) {
        await t.enterText(find.byType(TextField).first, address);
        await t.pump();
      }
      await t.tap(find.text('Connect'));
      await t.pumpAndSettle();
    }

    testWidgets('Komga: found, then only the login is asked', (t) async {
      final asked = <String>[];
      await form(t, (a) async {
        asked.add(a);
        return const ServerFind('https://komga.home', type: SourceType.komga);
      });
      expect(find.byType(TextField), findsOneWidget);
      expect(find.byType(LookSegments<SourceType>), findsNothing);
      await connect(t, 'komga.home');
      expect(asked, ['komga.home']);
      expect(tried, isEmpty);
      expect(find.text('Found Komga. Sign in to connect.'), findsOneWidget);
      expect(find.text('https://komga.home'), findsOneWidget);
      await t.enterText(find.byType(TextField).at(1), 'reader');
      await t.enterText(find.byType(TextField).at(2), 'made-up');
      await t.pump();
      await connect(t);
      expect((got!.type, got!.baseUrl, got!.username),
          (SourceType.komga, 'https://komga.home', 'reader'));
    });

    testWidgets('only http answers: says the login goes unencrypted', (t) async {
      await form(
          t,
          (_) async =>
              const ServerFind('http://10.0.0.5:5000', type: SourceType.kavita));
      await connect(t, '10.0.0.5:5000');
      expect(find.textContaining('Your login is sent unencrypted'),
          findsOneWidget);
      expect(tried, isEmpty);
    });

    testWidgets('LCS and an open catalog connect at once', (t) async {
      await form(
          t,
          (a) async => a.startsWith('lcs')
              ? const ServerFind('http://lcs.home:8081', type: SourceType.custom)
              : const ServerFind('https://books.home/opds',
                  type: SourceType.opds));
      await connect(t, 'lcs.home:8081');
      expect((got!.type, got!.baseUrl),
          (SourceType.custom, 'http://lcs.home:8081'));
      await connect(t, 'books.home');
      expect((got!.type, got!.address, got!.authType),
          (SourceType.opds, 'https://books.home/opds', AuthType.none));
    });

    testWidgets('a login typed for one address never goes to the next',
        (t) async {
      await form(
          t,
          (a) async => a.startsWith('one')
              ? const ServerFind('https://one.home/opds',
                  type: SourceType.opds, needsLogin: true)
              : const ServerFind('https://two.home/opds',
                  type: SourceType.opds));
      await connect(t, 'one.home');
      expect(find.text('Found an OPDS catalog. Sign in to connect.'),
          findsOneWidget);
      await t.enterText(find.byType(TextField).at(1), 'reader');
      await t.enterText(find.byType(TextField).at(2), 'made-up');
      await connect(t, 'two.home');
      expect(tried.single.authHeaders, isEmpty);
      expect(got!.address, 'https://two.home/opds');
    });

    testWidgets('a catalog address goes straight to OPDS, over https only',
        (t) async {
      await form(t, (_) => throw StateError('nothing to find out'),
          probe: (_) async => null);
      await connect(t, 'kavita.home/api/opds/made-up-key');
      expect(tried.map((s) => s.address),
          ['https://kavita.home/api/opds/made-up-key']);
      expect(find.text('Try http'), findsOneWidget);
    });

    testWidgets('unknown brings the tabs; silence keeps the one box',
        (t) async {
      var answered = false;
      await form(
          t, (_) async => ServerFind('https://nas.home', answered: answered));
      await connect(t, 'nas.home');
      expect(find.textContaining("Couldn't reach a server at https://nas.home"),
          findsOneWidget);
      expect(find.byType(LookSegments<SourceType>), findsNothing);
      answered = true;
      await connect(t);
      expect(find.textContaining('Pick the kind of server'), findsOneWidget);
      expect(find.byType(LookSegments<SourceType>), findsOneWidget);
      expect(tried, isEmpty);
    });

    testWidgets('an address changed while looking is not connected to',
        (t) async {
      final answer = Completer<ServerFind>();
      await form(t, (_) => answer.future);
      await t.enterText(find.byType(TextField).first, 'old.home');
      await t.pump();
      await t.tap(find.text('Connect'));
      await t.pump();
      await t.enterText(find.byType(TextField).first, 'new.home');
      answer.complete(
          const ServerFind('http://old.home', type: SourceType.custom));
      await t.pumpAndSettle();
      expect(tried, isEmpty);
      expect(find.text('new.home'), findsOneWidget);
      expect(find.text('Connect'), findsOneWidget);
    });

    testWidgets('the local network question: looks again once', (t) async {
      var looks = 0;
      await form(t, (_) async {
        looks++;
        return looks == 1
            ? const ServerFind('https://lcs.home', answered: false)
            : const ServerFind('http://lcs.home', type: SourceType.custom);
      });
      await connect(t, 'lcs.home');
      expect(got, isNull);
      for (final s in [
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        t.binding.handleAppLifecycleStateChanged(s);
      }
      await t.pumpAndSettle();
      expect(looks, 2);
      expect(got!.baseUrl, 'http://lcs.home');
    });

    for (final (size, text) in [
      (const Size(320, 568), 1.0),
      (const Size(390, 844), 2.4),
    ]) {
      testWidgets('fits $size at $text', (t) async {
        await _pump(
            t,
            OnboardingScreen(
                find: (_) async => const ServerFind('http://10.0.0.5:5000',
                    type: SourceType.kavita),
                onConnected: (_) async {}),
            size: size,
            text: text);
        await t.enterText(find.byType(TextField).first, '10.0.0.5:5000');
        await t.pump();
        await t.ensureVisible(find.text('Connect'));
        await t.pump();
        await connect(t);
        expect(find.textContaining('Found Kavita'), findsOneWidget);
        expect(t.takeException(), isNull);
      });
    }
  });

  testWidgets('Pro: the reason, the price, Restore, and it closes once '
      'unlocked', (t) async {
    isStore = true;
    await _pump(t, _button((c, _) => showProSheet(c, reason: 'Stats are Pro.')));
    await _open(t);
    expect(find.byType(LookProPage), findsOneWidget);
    expect(find.text('Stats are Pro.'), findsOneWidget);
    expect(find.text(r'Unlock for $12.99'), findsOneWidget);
    await t.tap(find.text('Restore purchases'));
    await t.pump();
    expect(_store.restores, 2, reason: 'one at launch, one for the tap');
    _store.controller.add([purchase(PurchaseStatus.restored)]);
    await t.pumpAndSettle();
    expect(find.byType(LookProPage), findsNothing);
    await t.pump(const Duration(seconds: 6));
  });

  for (final (name, size, text) in [
    ('a small phone', const Size(320, 568), 1.0),
    ('large text', const Size(390, 844), 2.4),
    ('an iPad on its side', const Size(1194, 834), 1.0),
    ('an upright iPad', const Size(834, 1194), 1.0),
  ]) {
    testWidgets('Pro and the welcome fit $name', (t) async {
      isStore = true;
      await _pump(t, const ProSheet(), size: size, text: text);
      await t.pump();
      expect(t.takeException(), isNull);
      expect(find.text(r'Unlock for $12.99'), findsOneWidget);
      await _pump(t, const OnboardingScreen(), size: size, text: text);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.pump(Duration.zero);
    });
  }

  testWidgets('a file is renamed; a slash is refused', (t) async {
    await _pump(
        t,
        _button((c, ref) => showRenameDialog(
            context: c,
            ref: ref,
            issue: _issue(),
            seriesId: 's',
            accent: Colors.blue)));
    await _open(t);
    expect(find.text('.cbz'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'a/b');
    await t.pump();
    expect(find.text(r'Name cannot contain / or \'), findsOneWidget);
    await t.tap(find.text('Save'));
    await t.pump();
    expect(_api.sent, isEmpty);
    await t.enterText(find.byType(TextField), 'Moth 001');
    await t.pump();
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(_api.sent, ['c1 Moth 001']);
    expect(find.text('Renamed to Moth 001.cbz'), findsOneWidget);
  });

  testWidgets('a folder name that is taken keeps the sheet open and says so',
      (t) async {
    await _pump(
        t,
        _button((c, ref) => showRenameFolderDialog(
            context: c,
            ref: ref,
            seriesId: 's',
            seriesName: 'Moth',
            accent: Colors.blue)));
    await _open(t);
    await t.enterText(find.byType(TextField), 'Tidewall');
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(find.text('A folder with that name already exists'), findsOneWidget);
  });

  testWidgets('new file names: what changes, what is taken, how many',
      (t) async {
    await _pump(
        t,
        _button((c, _) => showAppSheet<void>(
            c,
            (_) => const RenamePreviewSheet(
                seriesId: 's', accent: Colors.blue))));
    await _open(t);
    expect(find.text('Moth 001'), findsOneWidget);
    expect(find.text('Was Moth 1'), findsOneWidget);
    expect(find.text('That name is taken, so Moth 2 stays'), findsOneWidget);
    expect(find.text('Rename 1 file'), findsOneWidget);
  });

  testWidgets('a rename template takes a part where the cursor is', (t) async {
    await _pump(t, const RenameTemplatesScreen(), size: const Size(600, 1600));
    await t.pump();
    await t.tap(find.byType(TextField).first);
    await t.pump();
    t.widget<TextField>(find.byType(TextField).first).controller!.selection =
        const TextSelection.collapsed(offset: 9);
    await t.tap(find.text('{year}'));
    await t.pump();
    expect(
        t.widget<TextField>(find.byType(TextField).first).controller!.text,
        '{series} {year}');
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect((_api.sent.single as Map)['single'], '{series} {year}');
  });

  testWidgets('editing an issue: the format is picked from a menu', (t) async {
    await _pump(
        t,
        _button((c, ref) => showMetadataEditSheet(
            context: c,
            ref: ref,
            issue: _issue(),
            seriesId: 's',
            accent: Colors.blue)));
    await _open(t);
    expect(find.text('Edit issue'), findsOneWidget);
    await t.tap(find.text('Not set'));
    await t.pumpAndSettle();
    await t.tap(find.text('Omnibus'));
    await t.pumpAndSettle();
    expect(find.text('Omnibus'), findsOneWidget);
    expect(find.text('Not set'), findsNothing);
  });

  testWidgets('a smart filter reads in words, and waits for a name', (t) async {
    await _pump(
        t,
        _button((c, _) =>
            showAppSheet<void>(c, (_) => const SmartFilterEditor())));
    await _open(t);
    LookButton save() => t.widget<LookButton>(find.byType(LookButton));
    expect(save().onTap, isNull);
    await t.tap(find.text('Add condition'));
    await t.pumpAndSettle();
    // Status starts as something, so it can't be saved empty.
    expect(find.text('is'), findsOneWidget);
    expect(find.text('Unread'), findsOneWidget);
    expect(save().onTap, isNull);
    await t.enterText(find.byType(TextField).first, 'To read');
    await t.pump();
    expect(save().onTap, isNotNull);
    await t.tap(find.text('Status'));
    await t.pumpAndSettle();
    await t.tap(find.text('Added'));
    await t.pumpAndSettle();
    expect(find.text('in the last'), findsOneWidget);
    expect(find.text('days'), findsOneWidget);
  });

  testWidgets('sheets use the look they are opened in', (t) async {
    newLook = false;
    await _pump(
        t,
        _button((c, _) =>
            showAppSheet<void>(c, (_) => SmartFilterEditor(existing: _filter))));
    await _open(t);
    expect(find.text('Edit Smart Filter'), findsOneWidget);
    expect(find.byType(LookButton), findsNothing);
  });
}

final _filter = SmartFilter(
    id: 1,
    name: 'Short',
    icon: 'x',
    color: '#fff',
    position: 0,
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
    conditions: const []);
