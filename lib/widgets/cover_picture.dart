import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/shop_colors.dart';
import '../providers/mac_server_provider.dart';
import '../providers/mirror_provider.dart';
import '../providers/providers.dart';
import '../services/mac_server.dart';
import 'mac_places.dart' show otherAppsError;
import 'mark_with_undo.dart';

/// What gets a cover of someone's own: a comic, or a whole series.
typedef CoverOf = ({String id, String name, bool series});

/// The most LCS takes.
const _largest = 60 << 20;

/// Gives [of] the picture as its cover, or with null its usual one back, with
/// Undo. The comic's file stays as it is.
Future<void> setOwnCover(ProviderContainer container,
    ScaffoldMessengerState? messenger, CoverOf of, Uint8List? picture) async {
  Future<(bool, Uint8List?)> set(Uint8List? picture) async {
    try {
      final was = await container
          .read(apiClientProvider)
          .setCoverPicture(of.id, picture, series: of.series);
      return (true, was);
    } catch (e) {
      debugPrint('cover of ${of.id}: $e');
      sayDone(messenger, "Couldn't change the cover. ${otherAppsError(e)}");
      return (false, null);
    }
  }

  Future<void> sync() async {
    try {
      await container.read(syncEngineProvider)?.sync();
    } catch (_) {
      // It comes with the next one.
    }
  }

  final (done, was) = await set(picture);
  if (!done) return;
  sayDone(
      messenger,
      picture == null
          ? '${of.name} has its usual cover again.'
          : '${of.name} has a new cover.', undo: () async {
    if ((await set(was)).$1) await sync();
  });
  await sync();
}

/// Asks for a picture on this Mac and makes it the cover.
Future<void> chooseOwnCover(BuildContext context, CoverOf of) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    final path = await container
        .read(macServerClientProvider)
        .chooseFile(MacFileFor.cover);
    if (path != null) await _fromFile(container, messenger, of, path);
  } on PlatformException catch (e) {
    sayDone(messenger, e.message ?? "Couldn't change the cover.");
  }
}

Future<void> _fromFile(ProviderContainer container,
    ScaffoldMessengerState? messenger, CoverOf of, String path) async {
  final Uint8List picture;
  try {
    final file = File(path);
    if (await file.length() > _largest) {
      return sayDone(messenger,
          'This picture is too large. Choose one under 60 MB.');
    }
    picture = await file.readAsBytes();
  } on FileSystemException {
    return sayDone(messenger,
        "LCS can't read that picture. Copy it to your desktop and try again.");
  }
  await setOwnCover(container, messenger, of, picture);
}

/// A cover that takes a picture dropped on it, from Finder or a browser.
class CoverDrop extends ConsumerStatefulWidget {
  final CoverOf of;
  final Widget child;
  const CoverDrop({super.key, required this.of, required this.child});

  @override
  ConsumerState<CoverDrop> createState() => _CoverDropState();
}

class _CoverDropState extends ConsumerState<CoverDrop> {
  /// The covers that can be seen on the page in front.
  static final _ready = <_CoverDropState>{};
  static _CoverDropState? _under;

  late final MacServer _mac;
  late final ProviderContainer _container;
  ScaffoldMessengerState? _messenger;
  bool _over = false;

  @override
  void initState() {
    super.initState();
    _mac = ref.read(macServerClientProvider);
    _container = ProviderScope.containerOf(context, listen: false);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _messenger = ScaffoldMessenger.maybeOf(context);
    _be(Visibility.of(context) && (ModalRoute.isCurrentOf(context) ?? true));
  }

  void _be(bool ready) {
    final before = _ready.isNotEmpty;
    ready ? _ready.add(this) : _ready.remove(this);
    if (!ready && _under == this) {
      _under = null;
      _over = false;
    }
    if (_ready.isNotEmpty == before) return;
    _mac
      ..pictureOver = _ready.isEmpty ? null : _find
      ..pictureDropped = _ready.isEmpty ? null : _drop
      ..takePictures(_ready.isNotEmpty).ignore();
  }

  @override
  void dispose() {
    _be(false);
    super.dispose();
  }

  /// The cover that is seen at [at], and not one behind something else.
  static _CoverDropState? _at(Offset at) {
    final view = WidgetsBinding.instance.platformDispatcher.implicitView;
    if (view == null) return null;
    final hit = HitTestResult();
    WidgetsBinding.instance.hitTestInView(hit, at, view.viewId);
    for (final e in hit.path) {
      if (e.target case RenderMetaData(metaData: final _CoverDropState s)) {
        return _ready.contains(s) ? s : null;
      }
    }
    return null;
  }

  static bool _find(Offset? at) {
    final now = at == null ? null : _at(at);
    if (now != _under) {
      _under?._show(false);
      now?._show(true);
      _under = now;
    }
    return now != null;
  }

  static void _drop(Offset at, {String? path, Uint8List? bytes}) {
    final on = _at(at);
    _find(null);
    if (on == null) return;
    if (path != null) {
      _fromFile(on._container, on._messenger, on.widget.of, path).ignore();
    } else if (bytes != null) {
      setOwnCover(on._container, on._messenger, on.widget.of, bytes).ignore();
    }
  }

  void _show(bool over) {
    if (mounted && over != _over) setState(() => _over = over);
  }

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    return MetaData(
      metaData: this,
      behavior: HitTestBehavior.translucent,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          border: _over ? Border.all(color: c.accent, width: 4) : null,
          borderRadius: BorderRadius.circular(4),
        ),
        child: widget.child,
      ),
    );
  }
}
