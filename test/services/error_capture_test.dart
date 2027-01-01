import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:comic_reader_app/services/app_logger.dart';
import 'package:comic_reader_app/services/error_capture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => AppLogger.resetForTest());

  test('FlutterError hook forwards to AppLogger and original handler', () {
    final logger = AppLogger.forTest();
    var originalCalled = false;
    final restore = installErrorCapture(
      logger: logger,
      originalFlutterError: (_) => originalCalled = true,
    );

    FlutterError.reportError(FlutterErrorDetails(
      exception: StateError('boom'),
      library: 'test',
    ));

    final entries = logger.snapshot(category: LogCategory.error);
    expect(entries.length, 1);
    expect(entries.single.message, contains('boom'));
    expect(originalCalled, isTrue);

    restore();
  });

  test("with printed, what the code prints counts, and an error only once", () {
    final logger = AppLogger.forTest();
    final said = <String?>[];
    final before = debugPrint;
    debugPrint = (message, {wrapWidth}) => said.add(message);
    addTearDown(() => debugPrint = before);
    final restore = installErrorCapture(
      logger: logger,
      printed: true,
      originalFlutterError: (d) => debugPrint(d.exceptionAsString()),
    );
    debugPrint("queue not saved: connection refused");
    debugPrint('  ');
    FlutterError.reportError(FlutterErrorDetails(exception: StateError('boom')));
    restore();
    debugPrint('after');

    expect(logger.snapshot().map((e) => e.message), [
      'queue not saved: connection refused',
      contains('boom'),
    ]);
    expect(said, hasLength(4)); // everything is still printed
  });

  test('a problem report gets the newest errors, also from the last start',
      () async {
    final dir = Directory.systemTemp.createTempSync('trouble');
    addTearDown(() => dir.deleteSync(recursive: true));
    final old = AppLogger.forTest(logDir: dir);
    await old.openForTest();
    old.error(
        level: LogLevel.error,
        message: 'FlutterError: page\n  is gone',
        context: {
          'library': '',
          'stack': [for (var i = 0; i < 20; i++) '#$i  f$i'].join('\n'),
        });
    old.http(level: LogLevel.info, message: 'fine');
    await old.flushForTest();
    await old.closeFileForTest();
    File('${dir.path}/app.log').writeAsStringSync('{"ts":"20', mode: FileMode.append);
    final logger = AppLogger.forTest(logDir: dir);
    logger.error(
        level: LogLevel.warn,
        message: 'not saved: http://me:secret@nas.local/x ${'y' * 900}');

    final said = logger.trouble();
    expect(said, hasLength(8));
    expect(said.first, matches(r'^\d{4}/\d\d/\d\d \d\d:\d\d:\d\d FlutterError: page is gone$'));
    expect(said[1], '    #0  f0');
    expect(said.last, contains('http://…@nas.local'));
    expect(said.join(), isNot(contains('secret')));
    expect(said.last.length, lessThan(410));
    expect(logger.trouble(count: 1), hasLength(1));
    expect(AppLogger.forTest().trouble(), isEmpty);
  });
}
