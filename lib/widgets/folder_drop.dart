import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/shop_colors.dart';
import '../providers/mac_server_provider.dart';
import '../services/mac_server.dart';
import 'mac_actions.dart';
import 'shop_dialog.dart';
import 'shop_parts.dart';

/// A page that takes comics folders dragged from Finder. While one is over the
/// window it says so; a file dropped instead gets told what to do. Only the
/// page in front takes them, and none while a box is open.
class FolderDrop extends ConsumerStatefulWidget {
  final Widget child;
  const FolderDrop({super.key, required this.child});

  @override
  ConsumerState<FolderDrop> createState() => _FolderDropState();
}

class _FolderDropState extends ConsumerState<FolderDrop> {
  late final MacServer _mac = ref.read(macServerClientProvider);
  late final StreamSubscription<MacDrag> _sub;
  bool _takes = false, _over = false;

  @override
  void initState() {
    super.initState();
    _sub = _mac.drags.listen(_onDrag);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Both depend on what's around the page, so this runs when they change.
    final takes = Visibility.of(context) &&
        (ModalRoute.isCurrentOf(context) ?? true);
    if (takes == _takes) return;
    _takes = takes;
    if (!takes) _over = false;
    _tell(takes);
  }

  void _tell(bool takes) => _mac.takeDrops(takes).ignore();

  @override
  void dispose() {
    _sub.cancel();
    if (_takes) _tell(false);
    super.dispose();
  }

  Future<void> _onDrag(MacDrag d) async {
    if (!mounted || !_takes) return;
    if (d.over != _over) setState(() => _over = d.over);
    if (d.folders.isNotEmpty) {
      await addComicsFolder(context, paths: d.folders);
    }
    if (d.files.isEmpty || !mounted) return;
    final one = d.files.length == 1;
    await tellShop(context,
        title: one ? "That's a file, not a folder" : 'Those are files, not folders',
        body: 'LCS adds whole folders. Drop the folder '
            '${one ? '“${d.files.single.split('/').last}” is' : 'they are'} in.');
  }

  @override
  Widget build(BuildContext context) {
    if (!_over) return Stack(fit: StackFit.expand, children: [widget.child]);
    final c = ShopColors.watch(ref, context);
    return Stack(fit: StackFit.expand, children: [
      widget.child,
      IgnorePointer(
        child: Container(
          margin: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: c.card.withValues(alpha: 0.94),
            border: Border.all(color: c.accent, width: 3),
            borderRadius: BorderRadius.circular(14),
          ),
          alignment: Alignment.center,
          child: Semantics(
            liveRegion: true,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.create_new_folder_outlined, size: 56, color: c.accent),
              const SizedBox(height: 12),
              const ShopHeading('Drop your comics folder here', size: 22),
            ]),
          ),
        ),
      ),
    ]);
  }
}
