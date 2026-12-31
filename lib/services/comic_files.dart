import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../config/platform.dart';
import 'local_import.dart' show parseComicFileName;

/// What the import opens: the files the picker offers, and the ones looked for
/// in a folder.
const comicFileExtensions = ['cbz', 'cbr', 'cb7', 'cbt', 'pdf', 'epub', 'zip'];

/// A comic picked in Files. It can be in Dropbox, Google Drive, OneDrive or
/// iCloud Drive and not on the device yet: [ComicFiles.fetch] gets it.
typedef PickedComic = ({
  int index,
  String name,

  /// The folders it was found in, from the picked one down ("Comics/Saga");
  /// empty for a file picked by itself.
  String folder,

  /// In bytes, when its cloud says.
  int? size,
});

typedef ComicPick = ({List<PickedComic> comics, List<String> unread});

/// Why a comic couldn't be fetched (a `ComicFiles.Failure` in
/// ComicFiles.swift). Only [read] is about the one file: the others would stop
/// the next comic too.
enum FetchProblem { stopped, network, signIn, space, read }

class ComicFetchException implements Exception {
  final FetchProblem problem;
  const ComicFetchException(this.problem);
  @override
  String toString() => 'ComicFetchException(${problem.name})';
}

/// The system Files picker (iOS only; `ComicPicker.swift`). The files stay
/// where they are, and [fetch] copies one at a time into the app's temp
/// directory, downloading it from its cloud first. [close] must follow every
/// [pick] that gave something; tests give their own.
class ComicFiles {
  const ComicFiles();

  static const _channel = MethodChannel('app.comic_reader/files');

  /// The comics picked, or every comic in one picked [folder] and the folders
  /// inside it. Null when the person cancels.
  Future<ComicPick?> pick({bool folder = false}) async {
    if (isMac) return null;
    final answer = await _call(() => _channel.invokeMapMethod<String, Object?>(
        'pickComics', {'folder': folder, 'extensions': comicFileExtensions}));
    return _picked(answer);
  }

  /// The comics opened with the app from Files, Mail or a share sheet, or
  /// dropped on it, since the last call. Null when there are none.
  Future<ComicPick?> opened() async =>
      _picked(await _call(() => _channel.invokeMapMethod<String, Object?>(
          'openedComics', {'extensions': comicFileExtensions})));

  static ComicPick? _picked(Map<String, Object?>? answer) {
    if (answer == null) return null;
    final files = (answer['files'] as List).cast<Map>();
    return (
      comics: [
        for (final (i, f) in files.indexed)
          (
            index: i,
            name: f['name'] as String,
            folder: f['folder'] as String,
            size: f['size'] as int?,
          ),
      ],
      unread: (answer['unread'] as List).cast<String>(),
    );
  }

  /// Copies [comic] to a temp file called [name] and returns its path. The
  /// caller deletes the copy.
  Future<String> fetch(PickedComic comic, {required String name}) async =>
      (await _call<String?>(() => _channel.invokeMethod<String>(
          'fetchComic', {'index': comic.index, 'name': name})))!;

  /// Ends the listing or fetch that is running with [FetchProblem.stopped].
  Future<void> stop() => _channel.invokeMethod<void>('stopComics');

  Future<void> close() => _channel.invokeMethod<void>('closeComics');

  static Future<T> _call<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on PlatformException catch (e) {
      final problem =
          FetchProblem.values.where((f) => f.name == e.code).firstOrNull;
      if (problem == null) rethrow; // the picker itself
      throw ComicFetchException(problem);
    }
  }
}

final _count = RegExp(
    r'(?<!\p{L})(?:issue|chapter|ch|c|episode|ep|part|book|no)(?!\p{L})\.?',
    caseSensitive: false,
    unicode: true);
final _volume = RegExp(r'(?<!\p{L})(?:volume|vol|v)(?!\p{L})\.?',
    caseSensitive: false, unicode: true);

/// Whether [stem] says which comic it is, and not only which number of it
/// ("001", "Issue 3", "Vol. 2 (2014)").
bool _hasTitle(String stem) => parseComicFileName('$stem.cbz')
    .series
    .replaceAll(_count, '')
    .replaceAll(_volume, '')
    .contains(RegExp(r'\p{L}', unicode: true));

/// The file names to import [comics] under, in order. The import reads series
/// and number from the name and tells comics apart by it, and in a folder
/// that's often not enough: `Saga/001.cbz` becomes "Saga 001.cbz". Two
/// different files (going by size) with one name get their folders in front
/// too; the same file twice stays one comic.
List<String> importNames(List<PickedComic> comics) {
  String named(PickedComic c, int folders) {
    final ext = p.extension(c.name);
    var stem = p.basenameWithoutExtension(c.name);
    if (folders == 0) return c.name;
    // "Saga" + "Issue 3" is Saga #3. A volume keeps its word.
    if (!_hasTitle(stem)) {
      stem = stem.replaceAll(_count, ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    }
    final path = c.folder.split('/');
    // ponytail: a name past the file system's 255 bytes fails to import.
    return '${path.sublist(path.length - folders).join(' ')} $stem$ext';
  }

  /// How many folders [c] needs in front to have a title; none when no folder
  /// above it has one either.
  int needed(PickedComic c) {
    if (c.folder.isEmpty || _hasTitle(p.basenameWithoutExtension(c.name))) {
      return 0;
    }
    final up = c.folder.split('/').reversed.toList().indexWhere(_hasTitle);
    return up + 1;
  }

  final folders = [for (final c in comics) needed(c)];
  while (true) {
    final groups = <String, List<int>>{};
    for (final (i, c) in comics.indexed) {
      final stem = p.basenameWithoutExtension(named(c, folders[i]));
      groups.putIfAbsent(stem.toLowerCase(), () => []).add(i);
    }
    var changed = false;
    for (final group in groups.values) {
      if ({for (final i in group) comics[i].size}.length < 2 ||
          {for (final i in group) comics[i].folder}.length < 2) {
        continue;
      }
      for (final i in group) {
        final folder = comics[i].folder;
        if (folder.isEmpty || folders[i] >= folder.split('/').length) continue;
        folders[i]++;
        changed = true;
      }
    }
    if (!changed) break;
  }
  return [for (final (i, c) in comics.indexed) named(c, folders[i])];
}
