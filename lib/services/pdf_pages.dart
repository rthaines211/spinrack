import 'package:flutter/services.dart';

import 'local_import.dart' show LocalImportError;

/// Turns a PDF's pages into pictures. The app uses [PdfPages.new], Apple's
/// PDF engine through `PdfBridge.swift`; tests give their own.
class PdfPages {
  const PdfPages();

  static const _channel = MethodChannel('app.comic_reader/pdf');

  Future<int> pageCount(String path) async =>
      await _channel.invokeMethod<int>('pageCount', {'path': path}) ?? 0;

  /// Draws 0-based page [index] to a JPEG at [out].
  Future<void> render(String path, int index, String out) => _channel
      .invokeMethod<void>('render', {'path': path, 'index': index, 'out': out});
}

/// What went wrong, from the code `PdfBridge.swift` answers with (a
/// `PdfPages.Failure`). Null for what isn't the file's fault, as a full disk.
LocalImportError? pdfImportError(PlatformException e) => switch (e.code) {
      'locked' => LocalImportError.encrypted,
      'damaged' || 'page' => LocalImportError.damagedPdf,
      _ => null,
    };
