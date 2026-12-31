import 'dart:async';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/reading_progress.dart';
import '../models/server_source.dart';
import '../services/cloud/cloud_client.dart';
import '../services/cloud/cloud_drive.dart';
import '../services/cloud/clouds.dart';
import 'lock_provider.dart';
import 'mirror_provider.dart';
import 'providers.dart';
import 'source_provider.dart';

/// Shows a cloud's sign-in page and gives the address it ends on, or null
/// when it was closed. Tests answer for the cloud.
typedef CloudWebSession = Future<Uri?> Function(Uri page, String scheme);

/// Apple's sign-in window (ASWebAuthenticationSession): the page is the
/// browser's, so the app never sees a password, and only this app gets the
/// answer.
final cloudWebSessionProvider = Provider<CloudWebSession>((ref) => _session);

Future<Uri?> _session(Uri page, String scheme) async {
  final done = Completer<Uri?>();
  final session = await WebAuthenticationSession.create(
    url: WebUri.uri(page),
    callbackURLScheme: scheme,
    onComplete: (url, error) async {
      if (done.isCompleted) return;
      if (url != null) {
        done.complete(url.uriValue);
      } else if (error == WebAuthenticationSessionError.CANCELED_LOGIN) {
        done.complete(null);
      } else {
        done.completeError(
            CloudException(CloudProblem.other, 'web session $error'));
      }
    },
  );
  try {
    if (!await session.start()) {
      throw const CloudException(CloudProblem.other, 'web session not started');
    }
    return await done.future;
  } finally {
    await session.dispose();
  }
}

/// A cloud that was just signed in to, not saved yet.
typedef SignedInCloud = ({
  CloudDrive drive,
  CloudAccount account,
  CloudTokens tokens
});

/// Signs in to a cloud for source [id]. Null when the person closed the page
/// or said no. [pick] and [account]: see [Clouds.oauth].
Future<SignedInCloud?> signInToCloud(
    CloudWebSession session, SourceType type, String id,
    {bool pick = true, String? account}) async {
  final signIn =
      CloudSignIn(Clouds.oauth(type, pick: pick, account: account));
  final back = await session(signIn.page, signIn.oauth.redirectScheme);
  if (back == null) return null;
  final tokens = await signIn.finish(back, Clouds.client);
  if (tokens == null) return null;
  final drive = Clouds.drive(type, id, signedIn: tokens);
  return (drive: drive, account: await drive.account(), tokens: tokens);
}

/// A comic of the cloud, as the Library has it.
typedef CloudShelfFile = ({
  CloudFile file,
  String comicId,
  String name,
  String? number,
  String seriesId,
  String seriesName
});

/// The active cloud's comics, as of its last sync: there at once, and
/// offline. Read again when a sync changes the library. Not the locked series,
/// nor a folder with nothing else in it.
final cloudFilesProvider = FutureProvider<List<CloudShelfFile>>((ref) async {
  final client = ref.watch(apiClientProvider);
  if (client is! CloudClient) return const [];
  ref.watch(mirrorLibraryProvider);
  final hidden = ref.watch(hiddenSeriesProvider).ids;
  final files = await client.files();
  final byId = {for (final f in files) cloudComicId(f): f};
  return [
    for (final s in cloudSeries(files, client.folder))
      if (!hidden.contains(s['id']))
        for (final i in (s['issues'] as List).cast<Map<String, dynamic>>())
        (
          file: byId[i['id']]!,
          comicId: i['id'] as String,
          name: i['name'] as String,
          number: i['number'] as String?,
          seriesId: s['id'] as String,
          seriesName: s['name'] as String,
        ),
  ];
});

/// The active cloud's library folder.
final cloudFolderProvider = Provider<CloudFolder?>((ref) =>
    CloudFolder.decode(ref.watch(activeSourceProvider).catalogPath));

final comicProgressProvider = StreamProvider.autoDispose
    .family<ReadingProgress?, String>((ref, comicId) =>
        ref.watch(mirrorDbProvider).watchComicProgress(comicId));
