import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/providers/pro_provider.dart';
import 'package:comic_reader_app/widgets/guided_zoom_preview.dart';
import 'package:comic_reader_app/widgets/look_wall.dart';
import 'package:comic_reader_app/widgets/pro_sheet.dart';

import '../providers/pro_provider_test.dart' show FakeProStore;
import 'fake_comic_server.dart';
import 'harness.dart';

/// The Pro page opened over a comic shows guided zoom on the page being read.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory env;
  late FakeComicServer server;
  final own = find.byKey(const Key('zoomPreview.ownPage'));

  setUpAll(() async => env = await initReaderTestEnv());
  useComicServer(
    () => FakeComicServer()
      ..comics['c1'] = List.filled(4, portraitPage)
      ..settings = {'page_fit': 'fitHeight', 'zoom_mode': 'panels'},
    (s) => server = s,
    () => server,
  );
  setUp(() => isStore = newLook = true);
  tearDown(() => isStore = newLook = false);

  /// Opens page 3 of a comic after the free ones, which opens the Pro page.
  /// The model finds [panels] on each page it is asked about.
  Future<ReaderHarness> open(WidgetTester t, List<double> Function() panels,
      {bool private = false}) async {
    const channel = MethodChannel('app.comic_reader/panels');
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        channel, (_) async => Float32List.fromList(panels()));
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final h = await pumpReader(t,
        server: server,
        tempDir: env,
        initialPage: 2,
        private: private,
        extraPrefs: {'zoom_trial_comics': ['a', 'b', 'd']},
        extraOverrides: [
          proStoreProvider.overrideWithValue(FakeProStore()),
          wallCoversProvider.overrideWith((_) async => const []),
        ]);
    await settleImages(t, rounds: 20);
    expect(find.byType(ProSheet), findsOneWidget);
    expect(find.byType(GuidedZoomPreview), findsOneWidget);
    return h;
  }

  const two = [
    213.0, 160.0, 400.0, 300.0, .98, .98, //
    213.0, 480.0, 400.0, 300.0, .98, .98,
  ];

  testWidgets('its own panels, and the frame goes from one to the next',
      (t) async {
    final h = await open(t, () => two);
    await settleUntil(t, () => own.evaluate().isNotEmpty);
    // A 2 by 3 page in the drawn page's place.
    final page = t.getSize(own);
    expect(page.width / page.height, closeTo(2 / 3, .01));
    for (var i = 0; i < 3; i++) {
      await t.pump(const Duration(milliseconds: 1700));
    }
    expect(t.takeException(), isNull);
    final source = h.containerOf(t).read(zoomSampleProvider);
    expect(source.ask, isNotNull);
    await disposeReader(t);
    expect(source.ask, isNull, reason: 'the comic is closed');
  });

  testWidgets('a page with nothing to step through: the page before it',
      (t) async {
    var asked = 0;
    await open(t, () => asked++ == 0 ? two.sublist(0, 6) : two);
    await settleUntil(t, () => own.evaluate().isNotEmpty);
    expect(asked, 2);
    await disposeReader(t);
  });

  testWidgets('no panels anywhere near: the drawing', (t) async {
    var asked = 0;
    await open(t, () {
      asked++;
      return const [];
    });
    await settleUntil(t, () => asked == 3);
    await settleImages(t);
    expect(own, findsNothing);
    await disposeReader(t);
  });

  testWidgets('private reading: the drawing, and nothing is looked for',
      (t) async {
    var asked = 0;
    await open(t, () {
      asked++;
      return two;
    }, private: true);
    await settleImages(t, rounds: 10);
    expect(own, findsNothing);
    expect(asked, 0);
    await disposeReader(t);
  });
}
