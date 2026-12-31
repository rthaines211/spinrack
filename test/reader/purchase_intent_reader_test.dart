import 'dart:async';
import 'dart:io';

import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/providers/pro_provider.dart';
import 'package:comic_reader_app/screens/reader_screen.dart';
import 'package:comic_reader_app/services/purchase_intent_service.dart';
import 'package:comic_reader_app/widgets/look_wall.dart';
import 'package:comic_reader_app/widgets/pro_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import '../providers/pro_provider_test.dart' show FakeProStore, purchase;
import '../services/purchase_intent_service_test.dart' show channel, fromNative, intent;
import 'fake_comic_server.dart';
import 'harness.dart';

/// Pro bought from the App Store's own page while a comic is open.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory env;
  late FakeComicServer server;
  setUpAll(() async => env = await initReaderTestEnv());
  useComicServer(
    () => FakeComicServer()
      ..comics['c1'] = List.filled(4, portraitPage)
      ..settings = {'page_fit': 'fitHeight'},
    (s) => server = s,
    () => server,
  );
  setUp(() => isStore = true);
  tearDown(() => isStore = newLook = false);

  for (final look in [false, true]) {
    testWidgets('${look ? 'look D' : 'old look'}: buys over the comic, which is '
        'still on its page after', (t) async {
      newLook = look;
      final store = FakeProStore();
      final h = await pumpReader(t,
          server: server,
          tempDir: env,
          initialPage: 2,
          extraOverrides: [
            proStoreProvider.overrideWithValue(store),
            wallCoversProvider.overrideWith((_) async => const []),
          ]);
      await settlePage(t);
      t.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async => null);
      addTearDown(() => t.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null));
      unawaited(PurchaseIntentService(h.containerOf(t)).start());
      await t.pump();

      await fromNative(intent());
      await settleImages(t);
      expect(find.byType(ProSheet), findsOneWidget);
      expect(store.buys, 1);

      store.controller.add([purchase(PurchaseStatus.purchased)]);
      await settleImages(t);
      expect(find.byType(ProSheet), findsNothing);
      expect(find.byType(ReaderScreen), findsOneWidget);
      expect(h.stateOf(t).currentPage, 2);
      await disposeReader(t);
    });
  }
}
