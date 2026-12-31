import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

/// The licenses of what the Mac app bundles outside Flutter: its server, what
/// that is built from, and Sparkle. `macos/scripts/bundled-licenses.sh` writes
/// the file while building.
File bundledLicensesFile() => File(p.join(
    p.dirname(p.dirname(Platform.resolvedExecutable)),
    'Resources',
    'bundled-licenses.txt'));

/// One entry per `=== <name>` line in [text]. Also reads `assets/licenses.txt`.
List<LicenseEntry> parseBundledLicenses(String text) => [
      for (final part in text.split(RegExp('^=== ', multiLine: true)).skip(1))
        LicenseEntryWithLineBreaks(
          [part.split('\n').first.trim()],
          part.substring(part.indexOf('\n') + 1).trim(),
        ),
    ];

/// For `LicenseRegistry.addLicense`; nothing when [file] is missing.
///
/// Never an error: Flutter's page then shows that instead of every license. A
/// byte that isn't UTF-8 becomes "\uFFFD" (the build refuses such a file), and a
/// file that can't be read leaves one entry that says where the licenses are.
Stream<LicenseEntry> bundledLicenses(File file) async* {
  if (!await file.exists()) return;
  List<LicenseEntry> entries;
  try {
    entries = parseBundledLicenses(
        utf8.decode(await file.readAsBytes(), allowMalformed: true));
  } on FileSystemException catch (e) {
    debugPrint('licenses: $e');
    entries = const [
      LicenseEntryWithLineBreaks(
        ['LCS server'],
        'This copy of LCS can\'t read its list of licenses. They are at '
            'https://github.com/rthaines211/local-comic-server',
      ),
    ];
  }
  yield* Stream.fromIterable(entries);
}
