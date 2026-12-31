// Look D's help: the guide, feedback, what's new and the words for a server
// in trouble.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:comic_reader_app/app.dart' show navigatorKey;
import 'package:comic_reader_app/config/app_theme.dart';
import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/config/scheme.dart';
import 'package:comic_reader_app/models/server_source.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:comic_reader_app/services/api_error.dart';
import 'package:comic_reader_app/services/feedback.dart';
import 'package:comic_reader_app/services/mirror/sync_progress.dart';
import 'package:comic_reader_app/services/whats_new.dart';
import 'package:comic_reader_app/widgets/look_help.dart';
import 'package:comic_reader_app/widgets/spinrack_splash.dart';
import 'package:comic_reader_app/widgets/sync_progress_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _server = ServerSource(
    id: 's',
    name: 'Secret Shelf',
    type: SourceType.komga,
    baseUrl: 'http://192.168.1.20:25600',
    username: 'ann@example.com',
    authType: AuthType.none);

class _Failed extends SyncProgressNotifier {
  _Failed(this.error);
  final Object error;
  @override
  SyncProgress build() => SyncProgress(
      stage: SyncStage.failed, initial: true, error: error);
}

late SharedPreferences _prefs;

Future<ProviderContainer> _pump(WidgetTester t, Widget home,
    {ServerSource? source = _server,
    String version = '1.4.0 (20)',
    Object error = '',
    Map<String, Object> prefs = const {},
    Future<bool> Function(Uri)? open}) async {
  t.view.physicalSize = const Size(600, 1100);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  SharedPreferences.setMockInitialValues({
    if (source != null) ...{
      'server_sources': jsonEncode([source.toJson()]),
      'active_source_id': source.id,
    },
    ...prefs,
  });
  _prefs = await SharedPreferences.getInstance();
  final c = ProviderContainer(overrides: [
    sharedPrefsProvider.overrideWithValue(_prefs),
    appVersionProvider.overrideWith((_) async => version),
    syncProgressProvider.overrideWith(() => _Failed(error)),
    syncEngineProvider.overrideWithValue(null),
    coverSyncerProvider.overrideWithValue(null),
    if (open != null) openOutsideProvider.overrideWithValue(open),
  ]);
  addTearDown(c.dispose);
  await t.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
          navigatorKey: navigatorKey,
          theme: AppTheme.themeData(Scheme.whitePaper),
          home: Scaffold(body: home))));
  await t.pump();
  return c;
}

Future<void> _settle(WidgetTester t) async {
  await t.pump();
  await t.pump(const Duration(milliseconds: 600));
}

void main() {
  setUp(() => isStore = newLook = true);
  tearDown(() {
    isStore = newLook = isMac = false;
    feedbackEmail = '';
  });

  group('a server in trouble', () {
    ServerProblem of(Object? e, [String address = 'https://comics.example']) =>
        serverProblem(e, name: 'Home', address: address);

    test('each kind says what to do, and only a login leads to the login', () {
      expect(of(ApiException(401, '')).login, isTrue);
      expect(of(ApiException(403, '')).title, 'Sign in to Home again');
      expect(of(ApiException(502, '')).line, contains('502'));
      expect(of(ApiException(404, '')).line, contains('address'));
      expect(of(const HandshakeException()).line, contains('certificate'));
      expect(of(TimeoutException('')).title, 'Home is taking too long');
      final other = of(const SocketException('refused'));
      expect(other.title, "Couldn't reach Home");
      expect(other.line, isNot(contains('Local Network')));
      expect(other.login, isFalse);
    });

    test('a server at home also points at Local Network, never on the Mac', () {
      const home = 'http://192.168.1.20:25600';
      expect(of(null, home).line, contains('Local Network'));
      isMac = true;
      expect(of(null, home).line, isNot(contains('Local Network')));
    });

    test('which addresses are at home', () {
      for (final h in [
        '10.0.0.2', '192.168.1.5', '172.16.0.1', '172.31.9.9', //
        'nas.local', 'nas',
      ]) {
        expect(isHomeHost(h), isTrue, reason: h);
      }
      for (final h in [
        '8.8.8.8', '172.32.0.1', '192.169.1.1', 'comics.example', '', '::1', //
      ]) {
        expect(isHomeHost(h), isFalse, reason: h);
      }
    });

    testWidgets('a refused login puts the settings first', (t) async {
      await _pump(t, const FirstSyncCard(), error: ApiException(401, ''));
      expect(find.text('Sign in to Secret Shelf again'), findsOneWidget);
      final fix = t.getTopLeft(find.text('Check server settings'));
      expect(fix.dy, lessThan(t.getTopLeft(find.text('Try again')).dy));
    });

    testWidgets('anything else puts Try again first', (t) async {
      await _pump(t, const FirstSyncCard(), error: const SocketException(''));
      expect(find.text("Couldn't reach Secret Shelf"), findsOneWidget);
      final again = t.getTopLeft(find.text('Try again'));
      expect(again.dy,
          lessThan(t.getTopLeft(find.text('Check server settings')).dy));
    });
  });

  group('feedback', () {
    testWidgets('shows what goes with it, and nothing private', (t) async {
      Uri? opened;
      await _pump(t, const FeedbackSheet(), open: (a) async {
        opened = a;
        return true;
      });
      await t.pump();
      expect(find.textContaining('SpinRack 1.4.0 (20)'), findsOneWidget);
      expect(find.text('Write an email'), findsNothing);
      expect(opened, isNull); // nothing before a tap
      await t.tap(find.text('Write it on GitHub'));
      await t.pump();
      expect(opened!.host, 'github.com');
      final body = opened!.queryParameters['body']!;
      expect(body, contains('Comics from: Komga'));
      for (final secret in ['Secret Shelf', '192.168', 'ann@example.com']) {
        expect('$opened $body', isNot(contains(secret)));
      }
    });

    testWidgets('copies the facts when nothing opens', (t) async {
      String? copied;
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      });
      addTearDown(() => t.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));
      await _pump(t, const HelpRows(), open: (_) async => false);
      await t.tap(find.text('Send feedback'));
      await _settle(t);
      await t.tap(find.text('Write it on GitHub'));
      await _settle(t);
      expect(copied, contains('SpinRack 1.4.0 (20)'));
      expect(find.textContaining("GitHub didn't open"), findsOneWidget);
      expect(find.byType(FeedbackSheet), findsNothing);
    });

    testWidgets('an email address, once there is one, comes first', (t) async {
      feedbackEmail = 'hello@spinrack.example';
      Uri? opened;
      await _pump(t, const FeedbackSheet(), open: (a) async {
        opened = a;
        return true;
      });
      await t.tap(find.text('Write an email'));
      await t.pump();
      expect('$opened', startsWith('mailto:hello@spinrack.example?subject='));
    });
  });

  testWidgets('the guide names every way in and what opens', (t) async {
    await _pump(t, const HelpRows());
    await t.tap(find.text('How to add comics'));
    await _settle(t);
    for (final way in [
      'From Files or a cloud drive',
      'From Mail or another app',
      'From a computer',
      'From a comic server',
    ]) {
      expect(find.text(way), findsOneWidget);
    }
    expect(find.textContaining("Novels don't open"), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  group("what's new", () {
    Future<void> launch(WidgetTester t, ProviderContainer c) async {
      final done = WhatsNew(c).start();
      await t.pump();
      await t.pump(SpinRackSplash.duration);
      await _settle(t);
      unawaited(done);
    }

    test('is about the version it was written for', () {
      expect(isNewsFor('1.4.0 (20)'), isTrue);
      expect(isNewsFor('1.4 (20)'), isTrue);
      expect(isNewsFor('1.40.0 (20)'), isFalse);
      expect(isNewsFor('1.3.0 (19)'), isFalse);
      expect(isNewsFor(''), isFalse);
    });

    testWidgets('shows once after an update', (t) async {
      final c = await _pump(t, const SizedBox());
      await launch(t, c);
      expect(find.byType(WhatsNewSheet), findsOneWidget);
      await t.tap(find.text('Continue'));
      await _settle(t);
      expect(find.byType(WhatsNewSheet), findsNothing);
      await launch(t, c);
      expect(find.byType(WhatsNewSheet), findsNothing);
    });

    testWidgets('never to someone new, not at the next launch either',
        (t) async {
      final c = await _pump(t, const SizedBox(), source: null);
      await launch(t, c);
      expect(find.byType(WhatsNewSheet), findsNothing);
      expect(_prefs.getString(WhatsNew.seenKey), whatsNew.version);
    });

    testWidgets('not in another version', (t) async {
      final c = await _pump(t, const HelpRows(), version: '1.3.0 (19)');
      await launch(t, c);
      expect(find.byType(WhatsNewSheet), findsNothing);
      expect(find.text("What's new"), findsNothing);
      expect(_prefs.getString(WhatsNew.seenKey), isNull);
    });

    testWidgets('waits for the next launch when something is open', (t) async {
      final c = await _pump(t, const SizedBox());
      unawaited(navigatorKey.currentState!.push(MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('A comic')))));
      await _settle(t);
      await launch(t, c);
      expect(find.byType(WhatsNewSheet), findsNothing);
      expect(_prefs.getString(WhatsNew.seenKey), isNull);
    });
  });
}
