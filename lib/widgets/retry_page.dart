import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/platform.dart';
import '../providers/mac_server_provider.dart';
import '../providers/providers.dart';

/// A page from the server. One that couldn't load is asked for again when the
/// way to the server changes, as when LCS restarts its server while a comic is
/// open. On the Mac also once the server answers again, and with a button. Its
/// [builder] shows a [BrokenPage] for a page that failed.
class RetryPage extends ConsumerStatefulWidget {
  const RetryPage({super.key, required this.builder});
  final WidgetBuilder builder;

  @override
  ConsumerState<RetryPage> createState() => _RetryPageState();
}

class _RetryPageState extends ConsumerState<RetryPage> {
  bool _failed = false;
  int _try = 0;

  /// Mac: asks the server whether it answers, less often as it stays away.
  Timer? _ask;
  int _asked = 0;

  /// Asked for again after the server answered. Failing still, it's the page
  /// itself (a damaged file, a drive that is away), and asking on is no use.
  bool _askedAgain = false;

  @override
  void dispose() {
    _ask?.cancel();
    super.dispose();
  }

  void _again({bool alone = false}) {
    _ask?.cancel();
    if (!_failed || !mounted) return;
    setState(() {
      _failed = false;
      _askedAgain = alone;
      _asked = 0;
      _try++;
    });
  }

  void _didFail() {
    _failed = true;
    if (isMac && !_askedAgain) _askLater();
  }

  void _askLater() {
    _ask?.cancel();
    _ask = Timer(Duration(seconds: math.min(2 << _asked, 30)), () async {
      _asked = math.min(_asked + 1, 4);
      final answers = await ref.read(apiClientProvider).checkConnection();
      if (!mounted || !_failed) return;
      answers ? _again(alone: true) : _askLater();
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(apiClientProvider, (_, _) => _again());
    if (isMac) {
      // A drive that comes back restarts the server with the same login.
      ref.listen(macServerProvider.select((s) => s?.isUp ?? false),
          (_, up) => up ? _again() : null);
    }
    return KeyedSubtree(
      key: ValueKey(_try),
      child: Builder(builder: widget.builder),
    );
  }
}

/// What shows for a page that couldn't load.
class BrokenPage extends StatefulWidget {
  const BrokenPage({super.key});

  /// Whether a Try Again button is at [global]. The reader's tap zones lie
  /// over the page and leave that place alone.
  static bool buttonAt(Offset global) => _buttons.any((key) {
        final box = key.currentContext?.findRenderObject();
        return box is RenderBox &&
            box.attached &&
            box.hasSize &&
            box.size.contains(box.globalToLocal(global));
      });
  static final _buttons = <GlobalKey>{};

  @override
  State<BrokenPage> createState() => _BrokenPageState();
}

class _BrokenPageState extends State<BrokenPage> {
  _RetryPageState? _page;
  final _button = GlobalKey();

  @override
  void initState() {
    super.initState();
    _page = context.findAncestorStateOfType<_RetryPageState>();
    _page?._didFail();
    BrokenPage._buttons.add(_button);
  }

  @override
  void dispose() {
    BrokenPage._buttons.remove(_button);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const icon = Icon(Icons.broken_image, size: 64, color: Colors.grey);
    if (!isMac) return const Center(child: icon);
    // On its own dark card: the page behind can be black, white or sepia.
    return Center(
      child: Container(
        margin: const EdgeInsets.all(16),
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: const Color(0xFF1C1C1E),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            icon,
            const SizedBox(height: 12),
            const Text("This page didn't load.",
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white, fontSize: 16)),
            if (_page != null) ...[
              const SizedBox(height: 16),
              FilledButton(
                key: _button,
                onPressed: _page!._again,
                child: const Text('Try Again'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
