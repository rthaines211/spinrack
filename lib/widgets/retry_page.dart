import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/providers.dart';

/// A page from the server. One that couldn't load is asked for again when the
/// way to the server changes, as when LCS restarts its server while a comic is
/// open. Its [builder] shows a [BrokenPage] for a page that failed.
class RetryPage extends ConsumerStatefulWidget {
  const RetryPage({super.key, required this.builder});
  final WidgetBuilder builder;

  @override
  ConsumerState<RetryPage> createState() => _RetryPageState();
}

class _RetryPageState extends ConsumerState<RetryPage> {
  bool _failed = false;
  int _try = 0;

  @override
  Widget build(BuildContext context) {
    ref.listen(apiClientProvider, (_, _) {
      if (!_failed) return;
      setState(() {
        _failed = false;
        _try++;
      });
    });
    return KeyedSubtree(
      key: ValueKey(_try),
      child: Builder(builder: widget.builder),
    );
  }
}

/// What shows for a page that couldn't load.
class BrokenPage extends StatefulWidget {
  const BrokenPage({super.key});

  @override
  State<BrokenPage> createState() => _BrokenPageState();
}

class _BrokenPageState extends State<BrokenPage> {
  @override
  void initState() {
    super.initState();
    context.findAncestorStateOfType<_RetryPageState>()?._failed = true;
  }

  @override
  Widget build(BuildContext context) => const Center(
        child: Icon(Icons.broken_image, size: 64, color: Colors.grey),
      );
}
