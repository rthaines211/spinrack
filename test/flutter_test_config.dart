import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/providers/series_reading_provider.dart';
import 'package:comic_reader_app/services/page_cleanup.dart';
import 'package:comic_reader_app/services/page_fetcher.dart';

/// `flutter test` passes no FLAVOR, which means store. Run the suite as the
/// personal app; store tests set `isStore = true` and reset it in tearDown.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  // No keychain under test: saving a source would throw MissingPluginException.
  FlutterSecureStorage.setMockInitialValues({});
  HttpFetcher.retryDelay = Duration.zero;
  isStore = false;
  isMac = false;
  macOSMajor = 99; // the host's own, on Linux or an old Mac
  newLook = false;
  // Its tests are test/mac/series_reading_test.dart and the pictures.
  seriesReadingInLcs = false;
  // The whole suite can be run with it on: --dart-define=CLEANUP=true.
  pageCleanupDefault = const bool.fromEnvironment('CLEANUP');
  await testMain();
}
