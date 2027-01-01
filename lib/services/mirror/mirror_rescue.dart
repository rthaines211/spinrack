import 'dart:io';
import 'dart:isolate';

import 'package:sqlite3/sqlite3.dart';

import '../app_logger.dart';

const rescuedBookmarkColumns = ['comic_id', 'page_num', 'note', 'created_at'];

/// Moves the database at [path] aside, to `<path>.damaged`, when SQLite says it
/// is damaged, so that a new one can take its place. Returns the bookmarks that
/// could still be read; nothing else in a mirror is only there.
Future<List<Map<String, Object?>>> setAsideIfDamaged(String path) async {
  final rescued = await Isolate.run(() => _setAside(path));
  if (rescued == null) return const [];
  AppLogger.instance.sync(
      level: LogLevel.warn,
      message: 'the copy of the library was damaged: made again',
      context: {'bookmarks': rescued.length});
  return rescued;
}

/// Null when the database is fine, or something else is wrong with it.
List<Map<String, Object?>>? _setAside(String path) {
  final file = File(path);
  if (!file.existsSync() || file.lengthSync() == 0) return null;
  final Database db;
  try {
    db = sqlite3.open(path);
  } on SqliteException {
    return null; // a missing permission or a full disk: a new file won't help
  }
  final rescued = <Map<String, Object?>>[];
  try {
    if (!_damaged(db)) return null;
    try {
      final all = db.prepare(
          'SELECT ${rescuedBookmarkColumns.join(', ')} FROM bookmark_rows');
      final rows = all.selectCursor();
      while (rows.moveNext()) {
        rescued.add({for (final c in rescuedBookmarkColumns) c: rows.current[c]});
      }
    } on SqliteException {
      // As far as they can be read.
    }
  } finally {
    db.close();
  }
  for (final end in ['', '-wal', '-shm']) {
    final part = File('$path$end');
    if (part.existsSync()) part.renameSync('$path.damaged$end');
  }
  return rescued;
}

bool _damaged(Database db) {
  try {
    return db.select('PRAGMA quick_check(1)').first.values.first != 'ok';
  } on SqliteException catch (e) {
    return e.resultCode == 11 /* CORRUPT */ || e.resultCode == 26 /* NOTADB */;
  }
}
