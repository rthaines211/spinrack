import 'dart:async';
import 'dart:convert';


import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/models/server_source.dart';
import 'package:comic_reader_app/providers/server_actions.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/source_provider.dart';
import 'package:comic_reader_app/screens/onboarding_screen.dart';
import 'package:comic_reader_app/services/server_code_scanner.dart';

const _secureStorage =
    MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

final _url = find.widgetWithText(TextField, 'Server address');

/// Pumps onboarding; [gutter] picks the Gutter server type first. [probe]
/// sees each candidate URL.
Future<ProviderContainer> _pump(
    WidgetTester t, Future<int?> Function(String, Map<String, String>) probe,
    {bool gutter = true,
    void Function(ServerSource)? onProbe,
    ServerSource? initial,
    Future<String?> Function(ServerSource)? kavitaLogin,
    Future<String?> Function()? scan,
    Future<void> Function(ServerSource)? onConnected}) async {
  // Tall enough that Connect is on screen with four server types (the
  // segment labels wrap in the test font).
  t.view.physicalSize = const Size(800, 800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  // No plugin implementation under flutter_test.
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_secureStorage,
          (call) async => call.method == 'readAll' ? <String, String>{} : null);
  addTearDown(() => TestDefaultBinaryMessengerBinding
      .instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_secureStorage, null));
  final container = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        if (scan != null) serverCodeScannerProvider.overrideWithValue(scan),
      ]);
  addTearDown(container.dispose);
  await t.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
        home: OnboardingScreen(
            initial: initial,
            onConnected: onConnected,
            kavitaLogin: kavitaLogin,
            probe: (source) {
              onProbe?.call(source);
              return probe(source.baseUrl, source.authHeaders);
            })),
  ));
  if (gutter && initial == null) {
    await t.tap(find.text('LCS'));
    await t.pump();
  }
  return container;
}

void main() {
  test('normalizeServerUrl', () {
    expect(normalizeServerUrl(' comics.example.com/ '),
        'https://comics.example.com');
    expect(normalizeServerUrl('192.168.1.5:8080'), 'https://192.168.1.5:8080');
    expect(normalizeServerUrl('http://nas.local:8080/'), 'http://nas.local:8080');
    expect(normalizeServerUrl('https://x.example.com/api//'),
        'https://x.example.com/api');
  });

  testWidgets('unreachable server: error shown, URL not saved', (t) async {
    final c = await _pump(t, (_, _) async => null);
    await t.enterText(_url, 'nope.example.com');
    await t.pump(); // enable Connect
    await t.tap(find.text('Connect'));
    await t.pump();
    expect(find.textContaining("Couldn't reach"), findsOneWidget);
    expect(c.read(activeSourceProvider).baseUrl, isEmpty);
  });

  group('iOS asks about the local network at the first try', () {
    void app(WidgetTester t, AppLifecycleState s) =>
        t.binding.handleAppLifecycleStateChanged(s);

    Future<ProviderContainer> connect(WidgetTester t, bool Function() allowed,
        List<String> tried) async {
      addTearDown(() => app(t, AppLifecycleState.resumed));
      final c = await _pump(t, (url, _) async {
        tried.add(url);
        return allowed() ? 200 : null;
      });
      await t.enterText(_url, 'http://192.168.1.5:8080');
      await t.pump();
      await t.tap(find.text('Connect'));
      await t.pump();
      return c;
    }

    testWidgets('allowed: connects by itself', (t) async {
      var allowed = false;
      final tried = <String>[];
      final c = await connect(t, () => allowed, tried);
      await t.pump(const Duration(milliseconds: 150));
      app(t, AppLifecycleState.inactive); // the question is up
      await t.pump(const Duration(seconds: 5));
      expect(tried, hasLength(1));
      allowed = true;
      app(t, AppLifecycleState.resumed);
      await t.pump();
      expect(tried, hasLength(2));
      expect(c.read(activeSourceProvider).baseUrl, 'http://192.168.1.5:8080');
    });

    testWidgets('refused: one more try, then the error', (t) async {
      final tried = <String>[];
      await connect(t, () => false, tried);
      app(t, AppLifecycleState.inactive);
      await t.pump(const Duration(seconds: 1));
      app(t, AppLifecycleState.resumed);
      await t.pump(const Duration(seconds: 1));
      await t.pump();
      expect(tried, hasLength(2));
      expect(find.textContaining("Couldn't reach"), findsOneWidget);
    });

    testWidgets('answered while the first try still waits: tries again',
        (t) async {
      addTearDown(() => app(t, AppLifecycleState.resumed));
      final first = Completer<int?>();
      var tries = 0;
      final c = await _pump(
          t, (url, _) => ++tries == 1 ? first.future : Future.value(200));
      await t.enterText(_url, 'http://192.168.1.5:8080');
      await t.pump();
      await t.tap(find.text('Connect'));
      await t.pump();
      app(t, AppLifecycleState.inactive);
      app(t, AppLifecycleState.resumed);
      await t.pump();
      expect(tries, 1);
      first.complete(null);
      await t.pump();
      await t.pump();
      expect(tries, 2);
      expect(c.read(activeSourceProvider).baseUrl, 'http://192.168.1.5:8080');
    });
  });

  testWidgets('reachable server: saved as the default source', (t) async {
    String? probed;
    final c = await _pump(t, (url, _) async {
      probed = url;
      return 200;
    });
    await t.enterText(_url, 'comics.example.com/');
    await t.pump(); // enable Connect
    await t.tap(find.text('Connect'));
    await t.pump();
    expect(probed, 'https://comics.example.com');
    expect(c.read(activeSourceProvider).baseUrl, 'https://comics.example.com');
    // Covers and series detail build URLs from ServerConfig, not the source.
    expect(c.read(serverConfigProvider).serverUrl, 'https://comics.example.com');
  });

  test('serverUrlCandidates: no scheme tries https, then http', () {
    expect(serverUrlCandidates('nas.local:8080/'),
        ['https://nas.local:8080', 'http://nas.local:8080']);
    expect(serverUrlCandidates('http://nas.local:8080'), ['http://nas.local:8080']);
  });

  testWidgets('plain-http LAN server typed without a scheme connects',
      (t) async {
    final probed = <String>[];
    final c = await _pump(t, (url, _) async {
      probed.add(url);
      return url.startsWith('http://') ? 200 : null;
    });
    await t.enterText(_url, '192.168.1.5:8080');
    await t.pump(); // enable Connect
    await t.tap(find.text('Connect'));
    await t.pump();
    expect(probed, ['https://192.168.1.5:8080', 'http://192.168.1.5:8080']);
    expect(c.read(activeSourceProvider).baseUrl, 'http://192.168.1.5:8080');
  });

  testWidgets('Komga is the default and needs a login', (t) async {
    await _pump(t, (_, _) async => 200, gutter: false);
    await t.enterText(_url, 'komga.example.com');
    await t.pump();
    expect(t.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull,
        reason: 'no username/password yet');
  });

  testWidgets('Komga connect saves a komga source with basic auth', (t) async {
    ServerSource? probed;
    final c = await _pump(t, (_, _) async => 200,
        gutter: false, onProbe: (s) => probed = s);
    await t.enterText(_url, 'https://komga.example.com');
    await t.enterText(find.widgetWithText(TextField, 'Username'), 'reader');
    await t.enterText(find.widgetWithText(TextField, 'Password'), 'pw');
    await t.pump();
    await t.tap(find.text('Connect'));
    await t.pump();
    expect(probed!.type, SourceType.komga);
    expect(probed!.authHeaders['Authorization'], startsWith('Basic '));
    final saved = c.read(activeSourceProvider);
    expect(saved.type, SourceType.komga);
    expect(saved.baseUrl, 'https://komga.example.com');
    expect(saved.username, 'reader');
    expect(saved.password, 'pw');
  });

  testWidgets('Komga with an API key', (t) async {
    final c = await _pump(t, (_, _) async => 200, gutter: false);
    await t.enterText(_url, 'https://komga.example.com');
    await t.tap(find.text('Use an API key'));
    await t.pump();
    await t.enterText(find.widgetWithText(TextField, 'API key'), 'k1');
    await t.pump();
    await t.tap(find.text('Connect'));
    await t.pump();
    expect(c.read(activeSourceProvider).authHeaders, {'X-API-Key': 'k1'});
  });

  testWidgets('Komga login never falls back to plain http on its own', (t) async {
    final probed = <String>[];
    await _pump(t, (url, _) async {
      probed.add(url);
      return null;
    }, gutter: false);
    await t.enterText(_url, 'komga.example.com');
    await t.enterText(find.widgetWithText(TextField, 'Username'), 'reader');
    await t.enterText(find.widgetWithText(TextField, 'Password'), 'pw');
    await t.pump();
    await t.tap(find.text('Connect'));
    await t.pump();
    expect(probed, ['https://komga.example.com']);
  });

  group('a home server without https', () {
    Future<void> fill(WidgetTester t, String address) async {
      await t.enterText(_url, address);
      await t.enterText(find.widgetWithText(TextField, 'Username'), 'reader');
      await t.enterText(find.widgetWithText(TextField, 'Password'), 'pw');
      await t.pump();
      await t.tap(find.text('Connect'));
      await t.pump();
    }

    testWidgets('is offered http, which sends the login only once picked',
        (t) async {
      final probed = <String>[];
      final c = await _pump(t, (url, _) async {
        probed.add(url);
        return url.startsWith('http://') ? 200 : null;
      }, gutter: false);
      await fill(t, '192.168.1.5:25600');
      expect(probed, ['https://192.168.1.5:25600']);
      expect(find.textContaining('use http, not https'), findsOneWidget);
      expect(find.textContaining('unencrypted'), findsOneWidget);

      await t.ensureVisible(find.text('Try http'));
      await t.tap(find.text('Try http'));
      await t.pump();
      expect(probed.last, 'http://192.168.1.5:25600');
      expect(c.read(activeSourceProvider).baseUrl, 'http://192.168.1.5:25600');
    });

    testWidgets('no offer when https answered, or was typed', (t) async {
      int? status = 401;
      await _pump(t, (_, _) async => status, gutter: false);
      await fill(t, 'komga.example.com');
      expect(find.textContaining("didn't accept that username and password"),
          findsOneWidget);
      expect(find.text('Try http'), findsNothing);
      status = 404;
      await fill(t, 'komga.example.com');
      expect(find.textContaining("it isn't Komga"), findsOneWidget);
      status = 502;
      await fill(t, 'komga.example.com');
      expect(find.textContaining('answered with an error (502)'),
          findsOneWidget);
      expect(find.text('Try http'), findsNothing);
      status = null;
      await fill(t, 'https://komga.example.com');
      expect(find.text('Try http'), findsNothing);
    });

    testWidgets('Kavita: offered beside the advice to check the login',
        (t) async {
      await _pump(t, (_, _) async => null,
          gutter: false, kavitaLogin: (_) async => null);
      await t.tap(find.text('Kavita'));
      await t.pump();
      await fill(t, '192.168.1.5:5000');
      expect(find.text('Try http'), findsOneWidget);
      expect(find.textContaining("Couldn't sign in to Kavita"), findsOneWidget);
    });

    testWidgets('a new address drops the offer', (t) async {
      await _pump(t, (_, _) async => null, gutter: false);
      await fill(t, '192.168.1.5:25600');
      expect(find.text('Try http'), findsOneWidget);
      await t.enterText(_url, '192.168.1.6:25600');
      await t.pump();
      expect(find.text('Try http'), findsNothing);
    });
  });

  testWidgets('Kavita login is traded for the auth key, which is saved',
      (t) async {
    ServerSource? loggedIn, probed;
    final c = await _pump(t, (_, _) async => 200,
        gutter: false,
        onProbe: (s) => probed = s,
        kavitaLogin: (s) async {
          loggedIn = s;
          return 'ak';
        });
    await t.tap(find.text('Kavita'));
    await t.pump();
    await t.enterText(_url, 'https://kavita.example.com');
    await t.enterText(find.widgetWithText(TextField, 'Username'), 'reader');
    await t.enterText(find.widgetWithText(TextField, 'Password'), 'pw');
    await t.pump();
    await t.tap(find.text('Connect'));
    await t.pump();
    expect(loggedIn!.username, 'reader');
    expect(loggedIn!.password, 'pw');
    expect(probed!.authHeaders, {'X-API-Key': 'ak'});
    final saved = c.read(activeSourceProvider);
    expect(saved.type, SourceType.kavita);
    expect(saved.name, 'Kavita');
    expect(saved.authType, AuthType.apiKey);
    expect(saved.password, isNull);
  });

  testWidgets('Kavita refused login shows an error and probes nothing',
      (t) async {
    var probes = 0;
    final c = await _pump(t, (_, _) async => 200,
        gutter: false,
        onProbe: (_) => probes++,
        kavitaLogin: (_) async => null);
    await t.tap(find.text('Kavita'));
    await t.pump();
    await t.enterText(_url, 'kavita.example.com');
    await t.enterText(find.widgetWithText(TextField, 'Username'), 'reader');
    await t.enterText(find.widgetWithText(TextField, 'Password'), 'bad');
    await t.pump();
    await t.tap(find.text('Connect'));
    await t.pump();
    expect(probes, 0);
    expect(find.textContaining("Couldn't sign in to Kavita"), findsOneWidget);
    expect(c.read(activeSourceProvider).baseUrl, isEmpty);
  });

  testWidgets('Kavita with an auth key skips the login', (t) async {
    var logins = 0;
    final c = await _pump(t, (_, _) async => 200,
        gutter: false, kavitaLogin: (_) async {
      logins++;
      return null;
    });
    await t.tap(find.text('Kavita'));
    await t.pump();
    await t.enterText(_url, 'https://kavita.example.com');
    await t.tap(find.text('Use an API key'));
    await t.pump();
    await t.enterText(find.widgetWithText(TextField, 'API key'), 'k1');
    await t.pump();
    await t.tap(find.text('Connect'));
    await t.pump();
    expect(logins, 0);
    expect(c.read(activeSourceProvider).authHeaders, {'X-API-Key': 'k1'});
  });

  testWidgets('200 connects without asking for credentials', (t) async {
    await _pump(t, (_, _) async => 200);
    await t.enterText(find.byType(TextField), 'comics.example.com');
    await t.pump();
    await t.tap(find.text('Connect'));
    await t.pump();
    expect(find.text('Password'), findsNothing);
  });

  final basic = 'Basic ${base64Encode(utf8.encode('me:pw'))}';
  Future<int?> authed(String url, Map<String, String> h) async =>
      h['Authorization'] == basic ? 200 : 401;

  Future<void> typeUrlAndConnect(WidgetTester t) async {
    await t.enterText(find.byType(TextField), 'comics.example.com');
    await t.pump();
    await t.tap(find.text('Connect'));
    await t.pump();
  }

  testWidgets('401 asks for a password only, then connects with Basic',
      (t) async {
    final probed = <String>[];
    // As LCS does: any username, the password must match.
    final c = await _pump(t, (u, h) async {
      probed.add(u);
      final auth = h['Authorization'];
      if (auth == null) return 401;
      return utf8.decode(base64Decode(auth.substring(6))).endsWith(':pw')
          ? 200
          : 401;
    });
    await typeUrlAndConnect(t);
    expect(find.textContaining('needs a password'), findsOneWidget);
    expect(find.text('Username'), findsNothing);
    expect(probed, ['https://comics.example.com']); // http not tried
    expect(c.read(activeSourceProvider).baseUrl, isEmpty);
    await t.enterText(find.widgetWithText(TextField, 'Password'), 'pw');
    await t.pump();
    await t.tap(find.text('Connect'));
    await t.pump();
    final s = c.read(activeSourceProvider);
    expect(s.authType, AuthType.basic);
    expect(s.username, 'spinrack');
    expect(s.password, 'pw');
    expect(s.baseUrl, 'https://comics.example.com');
  });

  testWidgets('a proxy with its own login: a username can be added', (t) async {
    final c = await _pump(t, authed);
    await typeUrlAndConnect(t);
    await t.tap(find.text('Use a username too'));
    await t.pump();
    await t.enterText(find.widgetWithText(TextField, 'Username'), 'me');
    await t.enterText(find.widgetWithText(TextField, 'Password'), 'pw');
    await t.pump();
    await t.tap(find.text('Connect'));
    await t.pump();
    final s = c.read(activeSourceProvider);
    expect(s.authType, AuthType.basic);
    expect(s.username, 'me');
    expect(s.password, 'pw');
    expect(s.baseUrl, 'https://comics.example.com');
  });

  testWidgets('401 again says what is wrong', (t) async {
    final c = await _pump(t, (_, _) async => 401);
    await typeUrlAndConnect(t);
    await t.enterText(find.widgetWithText(TextField, 'Password'), 'bad');
    await t.pump();
    await t.tap(find.text('Connect'));
    await t.pump();
    expect(find.text('Wrong password'), findsOneWidget);
    await t.tap(find.text('Use a username too'));
    await t.pump();
    await t.enterText(find.widgetWithText(TextField, 'Username'), 'me');
    await t.pump();
    await t.tap(find.text('Connect'));
    await t.pump();
    expect(find.text('Wrong username or password'), findsOneWidget);
    expect(c.read(activeSourceProvider).baseUrl, isEmpty);
  });

  testWidgets('editing the URL after a 401 probes the new address', (t) async {
    final probed = <String>[];
    final c = await _pump(t, (u, h) async {
      probed.add(u);
      return u.contains('a.example.com') ? 401 : 200;
    });
    await t.enterText(find.byType(TextField), 'a.example.com');
    await t.pump();
    await t.tap(find.text('Connect'));
    await t.pump();
    expect(find.text('Password'), findsOneWidget);
    await t.enterText(
        find.widgetWithText(TextField, 'Server address'), 'b.example.com');
    await t.pump();
    expect(find.text('Password'), findsNothing);
    expect(find.textContaining('needs a password'), findsNothing);
    await t.tap(find.text('Connect'));
    await t.pump();
    expect(probed.last, 'https://b.example.com');
    expect(c.read(activeSourceProvider).baseUrl, 'https://b.example.com');
  });

  testWidgets('first probe sends the default source\'s existing auth',
      (t) async {
    builtInApiKey = 'baked';
    addTearDown(() => builtInApiKey = '');
    final c = await _pump(t, (_, h) async =>
        h['Authorization'] == 'Bearer baked' ? 200 : 401);
    await typeUrlAndConnect(t);
    expect(find.text('Password'), findsNothing);
    final s = c.read(activeSourceProvider);
    expect(s.baseUrl, 'https://comics.example.com');
    expect(s.authHeaders, {'Authorization': 'Bearer baked'});
  });

  group('scan the code', () {
    const lan = 'http://192.168.1.5:8081';
    final button = find.text('Scan the code in LCS');

    testWidgets('fills in the address, then asks for the password only',
        (t) async {
      final c = await _pump(t, (_, h) async => h.isEmpty ? 401 : 200,
          scan: () async => lan);
      await t.tap(button);
      await t.pumpAndSettle();
      expect(find.text(lan), findsOneWidget);
      expect(find.text('This server needs a password'), findsOneWidget);
      expect(find.text('Username'), findsNothing);
      await t.enterText(find.widgetWithText(TextField, 'Password'), 'pw');
      await t.pump();
      await t.tap(find.text('Connect'));
      await t.pump();
      final s = c.read(activeSourceProvider);
      expect((s.type, s.baseUrl, s.password), (SourceType.custom, lan, 'pw'));
    });

    testWidgets('a scanned address never gets a saved login', (t) async {
      final sent = <Map<String, String>>[];
      await _pump(t, (_, h) async {
        sent.add(h);
        return null;
      },
          initial: const ServerSource(
              id: 'g',
              name: 'My Server',
              type: SourceType.custom,
              baseUrl: 'https://comics.example.com',
              authType: AuthType.basic,
              username: 'me',
              password: 'secret'),
          scan: () async => 'http://10.0.0.9:8081',
          onConnected: (_) async {});
      await t.tap(button);
      await t.pumpAndSettle();
      // Unreachable at first: trying again must not send it either.
      await t.ensureVisible(find.text('Connect'));
      await t.tap(find.text('Connect'));
      await t.pumpAndSettle();
      expect(sent, [isEmpty, isEmpty]);
    });

    testWidgets('some other code: says so, address left alone', (t) async {
      var probes = 0;
      await _pump(t, (_, _) async {
        probes++;
        return 200;
      }, scan: () async => 'WIFI:S:home;T:WPA;P:pw;;');
      await t.enterText(_url, 'typed.example.com');
      await t.tap(button);
      await t.pumpAndSettle();
      expect(find.textContaining("isn't a server address"), findsOneWidget);
      expect(find.text('typed.example.com'), findsOneWidget);
      expect(probes, 0);
    });

    testWidgets('Cancel changes nothing', (t) async {
      await _pump(t, (_, _) async => 200, scan: () async => null);
      await t.enterText(_url, 'typed.example.com');
      await t.tap(button);
      await t.pumpAndSettle();
      expect(find.text('typed.example.com'), findsOneWidget);
      expect(find.textContaining('camera', findRichText: true), findsNothing);
    });

    testWidgets('camera access off: offers Settings, typing still works',
        (t) async {
      const channel = MethodChannel('app.comic_reader/scan');
      final calls = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'scanCode') throw PlatformException(code: 'denied');
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final c = await _pump(t, (_, _) async => 200);
      await t.tap(button);
      await t.pumpAndSettle();
      expect(find.textContaining('Camera access is off'), findsOneWidget);
      await t.tap(find.text('Open Settings'));
      expect(calls, ['scanCode', 'openSettings']);
      await t.enterText(_url, lan);
      await t.pump();
      expect(find.text('Open Settings'), findsNothing);
      await t.tap(find.text('Connect'));
      await t.pump();
      expect(c.read(activeSourceProvider).baseUrl, lan);
    });

    testWidgets('no camera: says to type, no Settings button', (t) async {
      await _pump(t, (_, _) async => 200,
          scan: () async => throw PlatformException(code: 'unavailable'));
      await t.tap(button);
      await t.pumpAndSettle();
      expect(find.textContaining("camera isn't available"), findsOneWidget);
      expect(find.text('Open Settings'), findsNothing);
    });

    testWidgets('only for LCS, and not on Android', (t) async {
      await _pump(t, (_, _) async => 200, gutter: false);
      expect(button, findsNothing); // Komga
      await t.tap(find.text('LCS'));
      await t.pump();
      expect(button, findsOneWidget);
      isAndroid = true;
      addTearDown(() => isAndroid = false);
      await t.tap(find.text('Kavita'));
      await t.pump();
      await t.tap(find.text('LCS'));
      await t.pump();
      expect(button, findsNothing);
    });

    testWidgets('a code with the password connects in one scan', (t) async {
      final sent = <String?>[];
      final c = await _pump(t, (_, h) async {
        sent.add(h['Authorization']);
        return h['Authorization'] ==
                'Basic ${base64Encode(utf8.encode('spinrack:p w&+%'))}'
            ? 200
            : 401;
      }, scan: () async => serverCodeText(lan, 'p w&+%'));
      await t.tap(button);
      await t.pump(); // no settling: the spinner stays until the app moves on
      await t.pump();
      expect(sent, hasLength(1));
      final s = c.read(activeSourceProvider);
      expect((s.type, s.baseUrl, s.password), (SourceType.custom, lan, 'p w&+%'));
    });

    testWidgets("a code with an old password says so and doesn't show it",
        (t) async {
      final c = await _pump(t, (_, _) async => 401,
          scan: () async => serverCodeText(lan, 'old-pw'));
      await t.tap(button);
      await t.pumpAndSettle();
      expect(find.text('Wrong password'), findsOneWidget);
      expect(find.text(lan), findsOneWidget);
      expect(
          t
              .widget<TextField>(find.widgetWithText(TextField, 'Password'))
              .obscureText,
          isTrue);
      expect(c.read(activeSourceProvider).baseUrl, isEmpty);
    });

    test('scannedServer takes LCS codes only', () {
      expect(scannedServer(' $lan/ '), (url: lan, password: null));
      expect(scannedServer('https://x.example.com/lcs'),
          (url: 'https://x.example.com/lcs', password: null));
      expect(scannedServer(serverCodeText(lan, 'p w&+%#')),
          (url: lan, password: 'p w&+%#'));
      for (final bad in [
        '',
        'hello',
        '192.168.1.5:8081',
        'ftp://192.168.1.5',
        'http://',
        'http://me:pw@192.168.1.5:8081',
        '$lan?x=1',
        '$lan#x',
        'lcs://connect',
        'lcs://other?url=$lan',
        'lcs://connect?url=%zz',
        serverCodeText('ftp://192.168.1.5', 'pw'),
        serverCodeText('http://me:pw@192.168.1.5', 'pw'),
      ]) {
        expect(scannedServer(bad), isNull, reason: bad);
      }
    });

    test('a code with the password is no web address', () {
      // SpinRack before this format refuses it, and a camera app has nothing
      // to open.
      expect(serverCodeText(lan, 'pw'), startsWith('lcs://connect?'));
    });
  });

  group('OPDS', () {
    Future<ProviderContainer> pumpOpds(WidgetTester t,
        {void Function(ServerSource)? onProbe, int? status = 200}) async {
      final c = await _pump(t, (_, _) async => status,
          gutter: false, onProbe: onProbe);
      await t.tap(find.text('OPDS'));
      await t.pump();
      return c;
    }

    testWidgets('a catalog URL connects without a login and is saved as an '
        'OPDS source: origin + catalog path', (t) async {
      ServerSource? probed;
      final c = await pumpOpds(t, onProbe: (s) => probed = s);
      expect(find.text('Use an API key'), findsNothing);
      await t.enterText(_url, 'kavita.example.com/api/opds/abc123/');
      await t.pump();
      await t.tap(find.text('Connect'));
      await t.pump();
      expect(probed!.type, SourceType.opds);
      expect(probed!.baseUrl, 'https://kavita.example.com');
      expect(probed!.catalogPath, '/api/opds/abc123');
      expect(probed!.authHeaders, isEmpty);
      final saved = c.read(activeSourceProvider);
      expect(saved.type, SourceType.opds);
      expect(saved.name, 'OPDS');
      expect(saved.address, 'https://kavita.example.com/api/opds/abc123');
      expect(c.read(apiClientProvider).baseUrl, 'https://kavita.example.com');
      // Not a Gutter server: no server-only features.
      expect(c.read(isCustomSourceProvider), isFalse);
      expect(c.read(gutterFeaturesProvider), isFalse);
    });

    testWidgets('a username and password become Basic auth', (t) async {
      ServerSource? probed;
      await pumpOpds(t, onProbe: (s) => probed = s);
      await t.enterText(_url, 'https://komga.example.com/opds/v1.2/catalog');
      await t.enterText(find.widgetWithText(TextField, 'Username'), 'reader');
      await t.enterText(find.widgetWithText(TextField, 'Password'), 'pw');
      await t.pump();
      await t.tap(find.text('Connect'));
      await t.pump();
      expect(probed!.authHeaders['Authorization'],
          'Basic ${base64Encode(utf8.encode('reader:pw'))}');
      expect(probed!.catalogPath, '/opds/v1.2/catalog');
    });

    testWidgets('a page that is not a feed says to use the catalog address',
        (t) async {
      final c = await pumpOpds(t, status: null);
      await t.enterText(_url, 'comics.example.com');
      await t.pump();
      await t.tap(find.text('Connect'));
      await t.pump();
      expect(find.textContaining('OPDS catalog address'), findsOneWidget);
      expect(c.read(activeSourceProvider).baseUrl, isEmpty);
    });

    testWidgets('every PDF and ePUB is a choice, off until it is made, and is '
        'saved', (t) async {
      final c = await pumpOpds(t);
      final all = find.byType(SwitchListTile);
      expect(find.text('Show all PDFs and ePUBs'), findsOneWidget);
      expect(t.widget<SwitchListTile>(all).value, isFalse);
      await t.tap(find.text('Komga'));
      await t.pump();
      expect(all, findsNothing, reason: 'only a catalog mixes in other books');
      await t.tap(find.text('OPDS'));
      await t.pump();
      await t.ensureVisible(all);
      await t.tap(all);
      await t.enterText(_url, 'https://books.example.com/opds');
      await t.pump();
      await t.ensureVisible(find.text('Connect'));
      await t.tap(find.text('Connect'));
      await t.pump();
      expect(c.read(activeSourceProvider).allBooks, isTrue);
    });

    testWidgets('edit mode keeps that choice', (t) async {
      await _pump(t, (_, _) async => 200,
          initial: const ServerSource(
              id: 'o',
              name: 'OPDS',
              type: SourceType.opds,
              baseUrl: 'https://books.example.com',
              catalogPath: '/opds',
              allBooks: true,
              authType: AuthType.none),
          onConnected: (_) async {});
      expect(t.widget<SwitchListTile>(find.byType(SwitchListTile)).value, isTrue);
    });

    testWidgets('edit mode prefills the whole catalog address', (t) async {
      await _pump(t, (_, _) async => 200,
          initial: const ServerSource(
              id: 'o',
              name: 'OPDS',
              type: SourceType.opds,
              baseUrl: 'https://komga.example.com',
              catalogPath: '/opds/v1.2/catalog',
              authType: AuthType.none),
          onConnected: (_) async {});
      expect(find.text('https://komga.example.com/opds/v1.2/catalog'),
          findsOneWidget);
    });
  });

  group('edit / add mode', () {
    const komga = ServerSource(
        id: 'k',
        name: 'Komga',
        type: SourceType.komga,
        baseUrl: 'https://komga.example.com',
        authType: AuthType.basic,
        username: 'reader',
        password: 'old');

    testWidgets('edit mode prefills Komga login', (t) async {
      await _pump(t, (_, _) async => 200,
          initial: komga, onConnected: (_) async {});
      expect(find.text('Edit server'), findsOneWidget);
      expect(find.text('https://komga.example.com'), findsOneWidget);
      expect(find.text('reader'), findsOneWidget);
      expect(t.widget<FilledButton>(find.byType(FilledButton)).onPressed,
          isNotNull);
    });

    testWidgets('edit mode shows the password for a Gutter server, and keeps '
        'its username',
        (t) async {
      const gutter = ServerSource(
          id: 'g',
          name: 'My Server',
          type: SourceType.custom,
          baseUrl: 'https://comics.example.com',
          authType: AuthType.basic,
          username: 'me',
          password: 'pw');
      ServerSource? got;
      await _pump(t, (_, _) async => 200,
          initial: gutter, onConnected: (s) async => got = s);
      expect(find.widgetWithText(TextField, 'Username'), findsNothing);
      await t.enterText(find.widgetWithText(TextField, 'Password'), 'new');
      await t.pump();
      await t.ensureVisible(find.text('Connect'));
      await t.tap(find.text('Connect'));
      await t.pump();
      expect((got!.username, got!.password), ('me', 'new'));
    });

    testWidgets('onConnected receives the probed source; default source '
        'untouched', (t) async {
      ServerSource? got;
      final c = await _pump(t, (_, _) async => 200,
          initial: komga, onConnected: (s) async => got = s);
      final before = c.read(sourceListProvider);
      await t.enterText(find.widgetWithText(TextField, 'Password'), 'new');
      await t.pump();
      await t.ensureVisible(find.text('Connect'));
      await t.tap(find.text('Connect'));
      await t.pump();
      expect(got!.password, 'new');
      expect(got!.type, SourceType.komga);
      expect(c.read(sourceListProvider), same(before));
    });

    testWidgets('add mode is titled Add server', (t) async {
      await _pump(t, (_, _) async => 200,
          gutter: false, onConnected: (_) async {});
      expect(find.text('Add server'), findsOneWidget);
    });
  });

  group('read files on this device', () {
    final action = find.text('Import comics from Files');
    final sample = find.text('Try a sample comic');

    for (final store in [true, false]) {
      testWidgets('sets up the local source (store: $store)', (t) async {
        isStore = store;
        addTearDown(() => isStore = false);
        final c = await _pump(t, (_, _) async => null, gutter: false);
        final blankId = c.read(activeSourceProvider).id;
        expect(c.read(activeSourceProvider).baseUrl, isEmpty);

        expect(action, findsOneWidget);
        expect(sample, findsOneWidget);
        expect(find.textContaining('CC BY 4.0'), findsOneWidget);
        // Once a file is picked, the import calls this.
        c.read(serverActionsProvider).useLocal();
        await t.pump();

        final s = c.read(activeSourceProvider);
        expect(s.type, SourceType.local);
        // Not empty, so the app leaves onboarding; same id, still default.
        expect(s.baseUrl, isNotEmpty);
        expect((s.id, s.isDefault), (blankId, true));
        expect(c.read(sourceListProvider).length, 1);
      });
    }

    testWidgets('not offered on Android', (t) async {
      isAndroid = true;
      addTearDown(() => isAndroid = false);
      isStore = true;
      addTearDown(() => isStore = false);
      await _pump(t, (_, _) async => null, gutter: false);
      expect(action, findsNothing);
      expect(sample, findsNothing);
    });

    testWidgets('not in the Servers add/edit form', (t) async {
      await _pump(t, (_, _) async => null,
          gutter: false, onConnected: (_) async {});
      expect(action, findsNothing);
    });
  });
}
