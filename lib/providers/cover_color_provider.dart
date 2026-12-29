import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart' show compute, visibleForTesting;
import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../services/cover_color.dart';
import '../services/cover_color_store.dart';
import 'cache_providers.dart';
import 'connectivity_provider.dart';
import 'mirror_provider.dart';
import 'providers.dart';
import 'source_provider.dart';

/// The active source's saved cover colors. Null until the documents directory
/// is known.
final coverColorStoreProvider = Provider<CoverColorStore?>((ref) {
  final docsDir = ref.watch(docsDirProvider).value;
  if (docsDir == null) return null;
  final source = ref.watch(activeSourceProvider.select((s) => s.id));
  return CoverColorStore(
      p.join(docsDir, 'cache', source, 'cover_colors.json'));
});

/// A cover or page image by URL, with the source's login, from the cache the
/// rest of the app shows covers from. Tests override it.
final coverImageProvider = Provider.autoDispose
    .family<ImageProvider, String>((ref, url) => CachedNetworkImageProvider(url,
        headers: imageHeadersFor(ref.watch(activeSourceProvider), url)));

/// The Stripe color of an issue's cover ([pickCoverColor]). A saved answer is
/// there on the first frame; otherwise the cover comes through the image cache
/// and is read off the main thread. [CoverColor.none] when it can't be loaded
/// (not saved, and tried again when the server is back).
final coverColorProvider =
    FutureProvider.autoDispose.family<CoverColor, String>((ref, comicId) {
  final store = ref.watch(coverColorStoreProvider);
  final paths = ref.watch(issueCoverPathsProvider);
  if (store == null || (!paths.hasValue && !paths.hasError)) {
    // Rebuilt as soon as both are known: the synced cover URL, not the
    // unversioned one, is what the answer is saved under.
    return Completer<CoverColor>().future;
  }
  final url = ref.watch(issueCoverUrlProvider(comicId));
  final saved = store[url];
  if (saved != null) return saved;

  return () async {
    try {
      final pixels =
          await coverPixels(ref.read(coverImageProvider(url)));
      final color = await compute(pickCoverColor, pixels);
      unawaited(store.put(url, color));
      return color;
    } catch (_) {
      if (ref.mounted) {
        ref.listen(connectivityProvider, (was, online) {
          if (online && was == false) ref.invalidateSelf();
        });
      }
      return CoverColor.none;
    }
  }();
});

/// [cover] shrunk to the size [pickCoverColor] reads, as RGBA bytes.
@visibleForTesting
Future<Uint8List> coverPixels(ImageProvider cover) async {
  final done = Completer<ui.Image>();
  final stream = ResizeImage(cover,
          width: coverColorWidth, height: coverColorHeight)
      .resolve(ImageConfiguration.empty);
  final listener = ImageStreamListener((info, _) {
    if (done.isCompleted) {
      info.dispose();
    } else {
      done.complete(info.image);
    }
  }, onError: (e, st) {
    if (!done.isCompleted) done.completeError(e, st);
  });
  stream.addListener(listener);
  try {
    final image = await done.future.timeout(const Duration(seconds: 30));
    final data = await image.toByteData();
    image.dispose();
    return data!.buffer.asUint8List();
  } finally {
    stream.removeListener(listener);
  }
}
