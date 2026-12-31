import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../models/bookmark.dart';
import '../../models/chapter.dart';
import '../../models/comic_info.dart';
import '../../models/creator.dart';
import '../../models/series.dart';
import '../../models/sync_response.dart';
import '../api_client.dart';
import '../comic_files.dart' show PickedComic, importNames;
import '../comic_info_xml.dart';
import '../komga_client.dart' show LocalReaderData;
import '../local_client.dart' show NoServer;
import '../local_import.dart' show compareNatural, localId, parseComicFileName;
import '../local_session_store.dart';
import 'cloud_drive.dart';
import 'clouds.dart';
import 'remote_zip.dart';

/// The app's id for a cloud's file: how it is read, then the cloud's own id,
/// safe as a file name and in an address. The cloud's id stays when the file
/// is moved or renamed, so reading progress does too.
String cloudComicId(CloudFile f) {
  final whole = p.extension(f.name).toLowerCase() != '.cbz';
  final id = base64Url.encode(utf8.encode(f.id)).replaceAll('=', '');
  return '${whole ? 'w' : 'p'}$id';
}

/// The cloud's own id in [comicId].
String cloudFileId(String comicId) =>
    utf8.decode(base64Url.decode(base64Url.normalize(comicId.substring(1))));

/// Whether the comic can only be read once its file is here: a CBR,
/// CB7, CBT, PDF or ePUB.
/// A CBZ is read page by page from where it is.
bool isCloudWholeFile(String comicId) => comicId.startsWith('w');

/// A folder in Dropbox (or another [CloudDrive]) as a library. Like an OPDS
/// catalog it has files and nothing else: series come from the names, and
/// progress stays in the mirror.
class CloudClient extends ApiClient with LocalReaderData {
  CloudClient({
    required this.pages,
    required this.folder,
    required super.baseUrl,
    required super.deviceId,
    super.onRequestOutcome,
    this.sessions,
    this.indexPath,
    this.picked = false,
  }) : super(httpClient: NoServer()) {
    if (onRequestOutcome != null) pages.drive.onOutcome = onRequestOutcome;
    pages.drive.recall = files;
  }

  final CloudPages pages;
  final CloudFolder folder;

  /// Where the last listing is kept, so folders open at once and offline.
  final String? indexPath;

  /// The person picked each comic, so none is left out.
  final bool picked;

  @override
  final LocalSessionStore? sessions;

  List<CloudFile>? _files;

  /// The comics of the last sync.
  Future<List<CloudFile>> files() async => _files ??= _know(await _saved());

  List<CloudFile> _know(List<CloudFile> files) {
    pages.drive.learn(folder, files);
    pages.drive.sizes
      ..clear()
      ..addAll({for (final f in files) f.id: f.size});
    pages.stamps
      ..clear()
      ..addAll({for (final f in files) cloudComicId(f): f.stamp});
    return files;
  }

  /// Every comic this cloud ever listed. The mirror drops the progress of a
  /// comic it isn't told about, and one that is out of the library folder for
  /// now can come back.
  final _seen = <String>{};

  Future<List<CloudFile>> _saved() async {
    final last = await savedListing(indexPath);
    _seen.addAll(last.seen);
    return last.files;
  }

  /// What the sync that wrote [path] found; nothing when there was none.
  static Future<({List<CloudFile> files, List<String> seen})> savedListing(
      String? path) async {
    try {
      final j = jsonDecode(await File(path!).readAsString())
          as Map<String, dynamic>;
      return (
        files: [
          for (final e in j['files'] as List)
            CloudFile.fromJson(e as Map<String, dynamic>),
        ],
        seen: (j['seen'] as List).cast<String>(),
      );
    } catch (_) {
      return (files: const <CloudFile>[], seen: const <String>[]);
    }
  }

  Future<void> _save(List<CloudFile> files) async {
    final path = indexPath;
    if (path == null) return;
    final tmp = File('$path.tmp');
    await tmp.parent.create(recursive: true);
    await tmp.writeAsString(jsonEncode({
      'files': [for (final f in files) f.toJson()],
      'seen': [..._seen],
    }));
    await tmp.rename(path);
  }

  @override
  Future<SyncResponse> fetchSync(
      {required int since, void Function(int done, int total)? onSeries}) async {
    final before = {for (final f in await files()) f.id: f.stamp};
    final found = await pages.drive.comics(folder);
    // Somebody's whole cloud is mostly other people's PDFs: bills, manuals.
    // And novels, which only opening an ePUB tells from comics.
    if (folder.isWhole && !picked) {
      found.removeWhere((f) => const {'.pdf', '.epub'}
          .contains(p.extension(f.name).toLowerCase()));
    }
    for (final f in found) {
      final was = before[f.id];
      if (was != null && was != f.stamp) {
        await pages.forgetComic(cloudComicId(f));
      }
    }
    _files = _know(found);
    _seen.addAll(found.map(cloudComicId));
    await _save(found);
    final series = cloudSeries(found, folder);
    return SyncResponse(
      serverTime: DateTime.now().millisecondsSinceEpoch,
      series: series,
      progress: const [],
      seriesIds: [for (final s in series) s['id'] as String],
      progressIds: [..._seen],
      serverHasQueues: false,
    );
  }

  @override
  Future<Map<String, dynamic>> fetchSeriesRaw(String seriesId) async =>
      cloudSeries(await files(), folder).firstWhere((s) => s['id'] == seriesId,
          orElse: () => throw ApiException(404, 'No such series'));

  @override
  Future<SeriesDetail> fetchSeriesDetail(String seriesId) async =>
      SeriesDetail.fromJson(await fetchSeriesRaw(seriesId));

  /// The page count, and what the comic's own ComicInfo.xml says. Asks the
  /// cloud each time a comic opens, so a replaced file is seen. Throws
  /// [NotRemoteZip] for a file that has to be fetched whole after all.
  @override
  Future<ComicInfo> getComicInfo(String comicId) async {
    if (isCloudWholeFile(comicId)) {
      throw ApiException(404, 'Read from the file');
    }
    final zip = await pages.zip(comicId, fresh: true);
    if (zip.pages.isEmpty) throw const NotRemoteZip('no pages');
    final said = await _said(zip);
    return ComicInfo(
      title: said['title'] as String? ?? '',
      writer: said['writer'] as String?,
      penciller: said['penciller'] as String?,
      summary: said['summary'] as String?,
      publisher: said['publisher'] as String?,
      pageCount: zip.pages.length,
    );
  }

  static Future<Map<String, dynamic>> _said(RemoteZip zip) async {
    final entry = zip.comicInfo;
    if (entry == null) return const {};
    try {
      return parseComicInfo(
          utf8.decode(await zip.bytes(entry), allowMalformed: true));
    } catch (_) {
      return const {}; // A comic opens without it.
    }
  }

  @override
  Future<List<Creator>?> fetchIssueCredits(String comicId) async {
    if (isCloudWholeFile(comicId)) return null;
    final said = await _said(await pages.zip(comicId));
    final credits = [
      for (final c in said['creators'] as List? ?? const [])
        Creator(
            name: (c as Map)['name'] as String, role: c['role'] as String),
    ];
    return credits.isEmpty ? null : credits;
  }

  @override
  Future<void> updateProgress({
    required String comicId,
    required int currentPage,
    required int totalPages,
    List<Bookmark>? bookmarks,
    List<Chapter>? chapters,
    int? readAtMs,
  }) async {}

  @override
  Future<void> batchUpdateProgress(List<Map<String, dynamic>> items) async {}

  @override
  Future<void> batchDeleteProgress(List<String> comicIds) async {}

  /// 200 while the cloud answers, 401 once its permission is gone.
  @override
  Future<int?> probeStatus() async {
    try {
      await pages.drive.account();
      return 200;
    } on CloudException catch (e) {
      return switch (e.problem) {
        CloudProblem.network => null,
        CloudProblem.signIn => 401,
        CloudProblem.busy => 200, // It is there, and asked for a break.
        _ => 500,
      };
    }
  }
}

/// [files] as `/sync`-shaped series with their issues inline, in reading order.
///
/// Names are read as an import reads them ([importNames]): "001.cbz" in Saga
/// is Saga 1. A folder that is the series ("Batman (2016)" around "Batman
/// 001.cbz") gives it its name, which keeps two runs of one title apart.
List<Map<String, dynamic>> cloudSeries(
    List<CloudFile> files, CloudFolder folder) {
  final names = importNames([
    for (final (i, f) in files.indexed)
      (
        index: i,
        name: f.name,
        folder: [folder.name, f.folder].where((s) => s.isNotEmpty).join('/'),
        size: f.size,
      ) as PickedComic,
  ]);
  final bySeries = <String, ({String name, List<(CloudFile, String, String?)> issues})>{};
  for (final (i, f) in files.indexed) {
    final parsed = parseComicFileName(names[i]);
    var name = parsed.series;
    final around = f.folder.isEmpty ? folder.name : p.posix.basename(f.folder);
    if (around.isNotEmpty &&
        parseComicFileName('$around.cbz').series.toLowerCase() ==
            name.toLowerCase()) {
      name = around;
    }
    bySeries
        .putIfAbsent(name.toLowerCase(), () => (name: name, issues: []))
        .issues
        .add((f, p.basenameWithoutExtension(names[i]), parsed.number));
  }
  return [
    for (final s in bySeries.values)
      () {
        final issues = s.issues
          ..sort((a, b) {
            final x = num.tryParse(a.$3 ?? ''), y = num.tryParse(b.$3 ?? '');
            final c = x != null && y != null
                ? x.compareTo(y)
                : (x == null ? 1 : 0) - (y == null ? 1 : 0);
            return c != 0 ? c : compareNatural(a.$2, b.$2);
          });
        final times = [
          for (final (f, _, _) in issues) ?f.modified?.toUtc().toIso8601String()
        ]..sort();
        String cover(CloudFile f) =>
            '/comics/${cloudComicId(f)}/cover?v=${Uri.encodeQueryComponent(f.stamp)}';
        // One that has a cover without being fetched, if any does.
        final front = issues
                .where((i) => !isCloudWholeFile(cloudComicId(i.$1)))
                .firstOrNull ??
            issues.first;
        return <String, dynamic>{
          'id': localId('s', s.name),
          'name': s.name,
          'updated_at': times.lastOrNull,
          'created_at': times.firstOrNull,
          'folder_path': '',
          'issue_count': issues.length,
          'cover_url': cover(front.$1),
          'genres': const <String>[],
          'issues': [
            for (final (f, name, number) in issues)
              {
                'id': cloudComicId(f),
                'name': name,
                'number': number,
                'cover_url': cover(f),
                // No total_pages: known once it is opened.
              },
          ],
        };
      }(),
  ];
}
