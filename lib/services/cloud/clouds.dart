import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../../config/cloud_keys.dart';
import '../../models/server_source.dart';
import '../download_manager.dart' show isDownloadComplete;
import '../local_pages.dart';
import 'cloud_client.dart' show cloudFileId, isCloudWholeFile;
import 'cloud_drive.dart';
import 'dropbox_drive.dart';
import 'google_drive.dart';
import 'network_drive.dart';
import 'onedrive_drive.dart';
import 'remote_zip.dart';

/// The open clouds, one per source, shared by everything that talks to it so
/// one token and one list of a comic's pages serve them all.
abstract final class Clouds {
  /// Tests put a stand-in cloud here.
  static http.Client client = http.Client();
  static CloudTokenStore tokens = const CloudTokenStore();
  static final _open = <String, CloudPages>{};

  /// [pick] and [account] are for a cloud where comics are picked
  /// ([SourceType.picksComics]).
  static CloudOAuth oauth(SourceType type,
      {bool pick = true, String? account}) {
    final key = cloudKeys[type] ?? '';
    return switch (type) {
      SourceType.dropbox => DropboxDrive.oauthFor(key),
      SourceType.oneDrive => OneDriveDrive.oauthFor(key),
      SourceType.googleDrive =>
        GoogleDrive.oauthFor(key, pick: pick, account: account),
      _ => throw ArgumentError(type),
    };
  }

  static CloudDrive drive(SourceType type, String sourceId,
      {CloudTokens? signedIn}) {
    final key = cloudKeys[type] ?? '';
    return switch (type) {
      SourceType.dropbox => DropboxDrive(
          appKey: key,
          sourceId: sourceId,
          client: client,
          tokens: tokens,
          signedIn: signedIn),
      SourceType.oneDrive => OneDriveDrive(
          clientId: key,
          sourceId: sourceId,
          client: client,
          tokens: tokens,
          signedIn: signedIn),
      SourceType.googleDrive => GoogleDrive(
          clientId: key,
          sourceId: sourceId,
          client: client,
          tokens: tokens,
          signedIn: signedIn),
      SourceType.networkDrive => NetworkDrive(
          sourceId: sourceId,
          client: client,
          tokens: tokens,
          signedIn: signedIn),
      _ => throw ArgumentError(type),
    };
  }

  /// The open drive of [sourceId], if any.
  static CloudDrive? opened(String sourceId) => _open[sourceId]?.drive;

  static CloudPages of(ServerSource source) =>
      _open[source.id] ??= CloudPages(drive(source.type, source.id));

  /// After signing in again, or out: the next use starts over.
  static void forget(String sourceId) => _open.remove(sourceId)?.drive.close();

  static void reset() {
    for (final p in _open.values) {
      p.drive.close();
    }
    _open.clear();
  }
}

/// Answers `<cloud>:/comics/<id>/pages/<n>` and `…/cover`, so every cover and
/// page widget works as with a server.
class CloudPages {
  CloudPages(this.drive);
  final CloudDrive drive;

  /// Where a source's downloads and saved covers are; set with the active
  /// source (`SourceAuthClient.use`).
  String? downloadsDir;
  String? coversDir;

  /// What each comic's file was when it was last listed, by comic id. Pages
  /// carry it, so one the app kept is asked about again and a replaced file's
  /// old pages go.
  final stamps = <String, String>{};

  final _zips = <String, Future<RemoteZip>>{};

  /// The comic's page list, kept for the last few opened. [fresh] asks again:
  /// the file may have been replaced.
  Future<RemoteZip> zip(String comicId, {bool fresh = false}) {
    if (fresh) _zips.remove(comicId);
    final known = _zips.remove(comicId);
    final id = cloudFileId(comicId);
    final zip = known ??
        RemoteZip.open(({start, required length}) =>
            drive.read(id, start: start, length: length));
    _zips[comicId] = zip; // newest last
    if (_zips.length > 6) _zips.remove(_zips.keys.first);
    if (known == null) {
      zip.then((_) {}, onError: (_) {
        if (identical(_zips[comicId], zip)) _zips.remove(comicId);
      });
    }
    return zip;
  }

  Future<http.StreamedResponse> respond(http.BaseRequest request) async {
    final seg = request.url.pathSegments;
    final stamp = seg.length > 3 ? stamps[seg[1]] : null;
    http.StreamedResponse answer(int status, [Uint8List? body, String? type]) =>
        http.StreamedResponse(
            body == null ? const Stream.empty() : Stream.value(body), status,
            request: request,
            contentLength: body?.length ?? 0,
            headers: {
              'content-type': ?type,
              if (stamp != null && status < 400) ...{
                'etag': '"$stamp"',
                'cache-control': 'max-age=60',
              },
            });
    if (seg.length < 3 || seg[0] != 'comics') return answer(404);
    final id = seg[1];
    try {
      if (seg[2] == 'cover') {
        final cover = await _cover(id);
        return cover == null ? answer(404) : answer(200, cover, 'image/png');
      }
      final n = seg.length == 4 ? int.tryParse(seg[3]) : null;
      if (seg[2] != 'pages' || n == null || isCloudWholeFile(id)) {
        return answer(404);
      }
      if (stamp != null && request.headers['If-None-Match'] == '"$stamp"') {
        return answer(304);
      }
      final zip = await this.zip(id);
      if (n < 0 || n >= zip.pages.length) return answer(404);
      final page = zip.pages[n];
      final ext = p.extension(page.name).toLowerCase().replaceFirst('.', '');
      return answer(200, await zip.bytes(page),
          'image/${ext == 'jpg' ? 'jpeg' : ext}');
    } on NotRemoteZip {
      return answer(404);
    } on CloudException catch (e) {
      return answer(switch (e.problem) {
        CloudProblem.signIn => 401,
        CloudProblem.gone => 404,
        _ => 503,
      });
    }
  }

  final _making = <String, Future<Uint8List?>>{};
  final _gate = _Gate(3);

  /// A comic's cover: its first page, made small and kept, because a cloud has
  /// only the full-size one. A file that must be fetched whole has a cover
  /// once it has been opened ([keepCover]).
  Future<Uint8List?> _cover(String id) async {
    final dir = coversDir;
    final saved = dir == null ? null : File(p.join(dir, '$id.png'));
    if (saved != null && await saved.exists()) return saved.readAsBytes();
    return _making[id] ??= _gate.run(() async {
      final downloads = downloadsDir;
      // Asked only of a finished one: localPageFile remembers what it finds.
      final here =
          downloads == null || !isDownloadComplete(p.join(downloads, id))
              ? null
              : localPageFile(p.join(downloads, id, 'pages'), 0);
      final Uint8List page;
      if (here != null) {
        page = await here.readAsBytes();
      } else if (isCloudWholeFile(id)) {
        return null;
      } else {
        final zip = await this.zip(id);
        if (zip.pages.isEmpty) return null;
        page = await zip.bytes(zip.pages.first);
      }
      return _keep(saved, page);
    }).whenComplete(() {
      // Not an arrow: that would return this very future, to be waited for.
      _making.remove(id);
    });
  }

  /// The file changed: its page list and cover are made again.
  Future<void> forgetComic(String id) async {
    _zips.remove(id);
    final dir = coversDir;
    if (dir == null) return;
    try {
      await File(p.join(dir, '$id.png')).delete();
    } catch (_) {
      // It had none.
    }
  }

  /// Saves [page] as the cover of a comic that was fetched whole.
  Future<void> keepCover(String id, File page) async {
    final dir = coversDir;
    if (dir == null) return;
    final saved = File(p.join(dir, '$id.png'));
    if (await saved.exists()) return;
    try {
      await _keep(saved, await page.readAsBytes());
    } catch (_) {
      // No cover, as before.
    }
  }

  static Future<Uint8List> _keep(File? saved, Uint8List page) async {
    final small = await smallCover(page);
    if (saved != null) {
      try {
        await saved.parent.create(recursive: true);
        final tmp = File('${saved.path}.tmp');
        await tmp.writeAsBytes(small, flush: true);
        await tmp.rename(saved.path);
      } catch (_) {
        // A full disk: shown, not kept.
      }
    }
    return small;
  }
}

/// [page] at cover size, or as it is when that is no smaller. Decoded off the
/// UI thread by the engine.
Future<Uint8List> smallCover(Uint8List page, {int width = 480}) async {
  if (page.length < 300 * 1024) return page;
  final codec = await ui.instantiateImageCodec(page,
      targetWidth: width, allowUpscaling: false);
  try {
    final image = (await codec.getNextFrame()).image;
    try {
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      return png == null || png.lengthInBytes >= page.length
          ? page
          : png.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

/// Lets [most] jobs run at once: a wall of covers must not hold up the page
/// being read.
class _Gate {
  _Gate(this.most);
  final int most;
  int _running = 0;
  final _waiting = <Completer<void>>[];

  Future<T> run<T>(Future<T> Function() job) async {
    if (_running >= most) {
      final turn = Completer<void>();
      _waiting.add(turn);
      await turn.future;
    } else {
      _running++;
    }
    try {
      return await job();
    } finally {
      if (_waiting.isEmpty) {
        _running--;
      } else {
        _waiting.removeAt(0).complete();
      }
    }
  }
}
