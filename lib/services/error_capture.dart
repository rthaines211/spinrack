import 'package:flutter/foundation.dart';

import 'app_logger.dart';

typedef RestoreErrorCapture = void Function();

/// Puts errors nobody caught into the log. With [printed], also what the code
/// says with [debugPrint]: that is how the Mac app's pages tell why something
/// didn't work, and its problem report would miss it.
RestoreErrorCapture installErrorCapture({
  AppLogger? logger,
  FlutterExceptionHandler? originalFlutterError,
  bool printed = false,
}) {
  final log = logger ?? AppLogger.instance;
  final previousFlutterError = originalFlutterError ?? FlutterError.onError;
  final previousPlatformError = PlatformDispatcher.instance.onError;
  final previousPrint = debugPrint;
  var inFlutterError = false; // it is printed too, and is in the log already

  FlutterError.onError = (details) {
    log.error(
      level: LogLevel.error,
      message: 'FlutterError: ${details.exceptionAsString()}',
      context: {
        'library': details.library ?? '',
        'stack': details.stack?.toString() ?? '',
      },
    );
    inFlutterError = true;
    try {
      previousFlutterError?.call(details);
    } finally {
      inFlutterError = false;
    }
  };

  PlatformDispatcher.instance.onError = (error, stack) {
    log.error(
      level: LogLevel.error,
      message: 'PlatformDispatcher: $error',
      context: {'stack': stack.toString()},
    );
    return previousPlatformError?.call(error, stack) ?? false;
  };

  if (printed) {
    debugPrint = (message, {wrapWidth}) {
      if (!inFlutterError && message != null && message.trim().isNotEmpty) {
        log.error(level: LogLevel.warn, message: message);
      }
      previousPrint(message, wrapWidth: wrapWidth);
    };
  }

  return () {
    FlutterError.onError = previousFlutterError;
    PlatformDispatcher.instance.onError = previousPlatformError;
    debugPrint = previousPrint;
  };
}
