import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

/// The release notes of this version of LCS, `docs/lcs/releases/<version>.md`.
/// `macos/scripts/build-helper.sh` puts them in the app when they are written.
File whatsNewFile() => File(p.join(
    p.dirname(p.dirname(Platform.resolvedExecutable)),
    'Resources',
    'whats-new.md'));

/// The few lines of [notes] that say what an update brought: the list under a
/// heading that starts with "New" or "What's new", else the first list.
List<String> parseWhatsNew(String notes, {int most = 8}) {
  final lines = const LineSplitter().convert(notes);
  final heading = RegExp(r"^#+\s*(what[’']s new|new)\b", caseSensitive: false);
  final at = lines.indexWhere(heading.hasMatch);
  final found = at < 0 ? const <String>[] : _firstList(lines.skip(at + 1));
  return (found.isEmpty ? _firstList(lines) : found).take(most).toList();
}

/// The first run of `- ` lines, up to the next heading or paragraph.
List<String> _firstList(Iterable<String> lines) {
  final out = <String>[];
  for (final line in lines) {
    if (RegExp(r'^[-*]\s+(.+)$').firstMatch(line) case final m?) {
      out.add(m[1]!.trim());
    } else if (out.isNotEmpty) {
      if (line.trim().isEmpty) continue;
      // A line that goes on, set in under its "- ".
      if (!line.startsWith(' ')) break;
      out.last = '${out.last} ${line.trim()}';
    }
  }
  return [for (final l in out) _plain(l)];
}

/// Without Markdown's marks: "**LCS.dmg**" is LCS.dmg, a link its text.
String _plain(String s) => s
    .replaceAllMapped(RegExp(r'\[([^\]]+)\]\([^)]*\)'), (m) => m[1]!)
    .replaceAll(RegExp(r'\*\*|`'), '');

/// Those lines of the notes in [file]; empty when it has none.
Future<List<String>> readWhatsNew(File file) async {
  try {
    return parseWhatsNew(
        utf8.decode(await file.readAsBytes(), allowMalformed: true));
  } on FileSystemException catch (e) {
    debugPrint("what's new: $e");
    return const [];
  }
}

/// Whether version [a] came after [b]; a part that isn't a number counts as 0.
bool isNewerVersion(String a, String b) {
  List<int> parts(String v) =>
      [for (final n in v.split('.')) int.tryParse(n) ?? 0];
  final x = parts(a), y = parts(b);
  for (var i = 0; i < x.length || i < y.length; i++) {
    final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
    if (d != 0) return d > 0;
  }
  return false;
}
