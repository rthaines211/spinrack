import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/shop_colors.dart';
import '../models/reading_queue.dart';
import '../providers/mac_library_provider.dart';
import '../providers/queue_provider.dart';
import 'shop_dialog.dart';
import 'shop_parts.dart';

bool _open = false;

/// The reading queues: their names, their order, and what is in each. They are
/// the iPad's too, after its next sync.
Future<void> openMacQueues(BuildContext context) async {
  if (_open) return;
  _open = true;
  try {
    await showShopPanel<void>(context, width: 520, child: const MacQueues());
  } finally {
    _open = false;
  }
}

class MacQueues extends ConsumerStatefulWidget {
  const MacQueues({super.key});

  @override
  ConsumerState<MacQueues> createState() => _MacQueuesState();
}

class _MacQueuesState extends ConsumerState<MacQueues> {
  /// The queue whose series are listed; null lists the queues.
  String? _in;
  String? _error;

  /// The order just made, until the saved one is back.
  List<String>? _order;

  /// The queue just deleted. Its Undo is in here: LCS's small notes are behind
  /// this window.
  ReadingQueue? _gone;

  QueueActions get _queues => ref.read(queueActionsProvider);

  void _show(String? queue) => setState(() {
        _in = queue;
        _order = null;
        _error = null;
        _gone = null;
      });

  Future<void> _do(Future<void> Function() act) async {
    setState(() {
      _error = null;
      _gone = null;
    });
    try {
      await act();
    } catch (e) {
      debugPrint('queues: $e');
      if (mounted) setState(() => _error = "That didn't work. Try again.");
    }
    if (mounted) setState(() => _order = null);
  }

  Future<void> _delete(ReadingQueue q) => _do(() async {
        await _queues.delete(q);
        if (mounted) setState(() => _gone = q);
      });

  void _rename(ReadingQueue q) => askShopName(context,
      title: 'Rename Queue',
      action: 'Rename',
      initial: q.name,
      failed: "Couldn't rename it. Try again.",
      save: (name) => _queues.rename(q, name));

  void _new() => askShopName(context,
      title: 'New Queue',
      action: 'Create',
      failed: "Couldn't make the queue. Try again.",
      save: (name) => _queues.create(name));

  /// [ids] with the one at [from] before what is at [to] now, saved by [save].
  void _move(List<String> ids, int from, int to,
      Future<void> Function(List<String>) save) {
    if (to < 0 || to >= ids.length || from == to) return;
    final order = [...ids];
    order.insert(to, order.removeAt(from));
    setState(() => _order = order);
    _do(() => save(order));
  }

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    final quiet = TextStyle(fontSize: 13, height: 1.4, color: c.t2);
    final loaded = ref.watch(queuesProvider);
    final queues = loaded.value ?? const <ReadingQueue>[];
    final open = queues.where((q) => q.id == _in).firstOrNull;
    final names = {
      for (final s in ref.watch(allSeriesProvider)) s.id: s.name,
    };

    final Widget list;
    if (open == null) {
      final byId = {for (final q in queues) q.id: q};
      final ids = _shown([for (final q in queues) q.id]);
      list = _list(
        ids,
        (order) => _queues.place([for (final id in order) ?byId[id]]),
        row: (id, i, up, down) {
          final q = byId[id]!;
          return _Row(
            index: i,
            title: q.name,
            line: q.seriesIds.length == 1
                ? '1 series'
                : '${q.seriesIds.length} series',
            onOpen: () => _show(id),
            onUp: up,
            onDown: down,
            more: (
              'More for ${q.name}',
              [
                ShopMenuItem(() => _rename(q), 'Rename…'),
                ShopMenuItem(() => _delete(q), 'Delete', divided: true),
              ]
            ),
          );
        },
      );
    } else {
      // One that isn't in the library now keeps its place.
      final ids = _shown(
          [for (final id in open.seriesIds) if (names.containsKey(id)) id]);
      list = _list(
        ids,
        (order) => _queues.reorder(open, [
          ...order,
          for (final id in open.seriesIds)
            if (!order.contains(id)) id,
        ]),
        row: (id, i, up, down) => _Row(
          index: i,
          title: names[id]!,
          onUp: up,
          onDown: down,
          more: (
            'More for ${names[id]}',
            [
              ShopMenuItem(() => _do(() => _queues.removeSeries(open, id)),
                  'Remove from ${open.name}'),
            ]
          ),
        ),
      );
    }

    final line = _error ??
        (loaded.hasError
            ? "LCS couldn't list them. Close this and try again."
            : open != null
                ? open.seriesIds.isEmpty
                    ? 'Nothing in it yet. Right-click a cover and choose '
                        'Queues to add it.'
                    : 'Drag a series to change what comes next.'
                : queues.isEmpty && !loaded.isLoading
                    ? 'A queue is a list of series to read next. SpinRack '
                        'shows yours too.'
                    : 'Drag a queue to move it. SpinRack shows the change '
                        'after its next sync.');
    return Padding(
      padding: const EdgeInsets.all(22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ShopHeading(open?.name ?? 'Reading Queues', size: 20),
          const SizedBox(height: 10),
          if (_gone case final q?)
            Semantics(
              liveRegion: true,
              child: Wrap(spacing: 8, children: [
                Text('Deleted ${q.name}. Its series stay in your library.',
                    style: quiet),
                ShopLink('Undo', onTap: () => _do(() => _queues.restore(q))),
              ]),
            )
          else
            Semantics(liveRegion: true, child: Text(line, style: quiet)),
          const SizedBox(height: 12),
          Flexible(child: list),
          const SizedBox(height: 16),
          Row(children: [
            if (open == null)
              ShopButton('New Queue…', onPressed: _new)
            else ...[
              ShopButton('All Queues',
                  onPressed: () => _show(null)),
              const SizedBox(width: 10),
              ShopButton('Rename…', onPressed: () => _rename(open)),
            ],
            const Spacer(),
            ShopButton('Close', onPressed: () => Navigator.pop(context)),
          ]),
        ],
      ),
    );
  }

  /// [ids] as they were just put, while that is saved.
  List<String> _shown(List<String> ids) {
    final order = _order;
    return order != null &&
            order.length == ids.length &&
            order.toSet().containsAll(ids)
        ? order
        : ids;
  }

  Widget _list(List<String> ids, Future<void> Function(List<String>) save,
          {required Widget Function(
                  String id, int i, VoidCallback? up, VoidCallback? down)
              row}) =>
      ReorderableListView.builder(
        key: ValueKey(_in),
        shrinkWrap: true,
        buildDefaultDragHandles: false,
        itemCount: ids.length,
        // Counted with the dragged one still in its old place.
        onReorder: (from, to) =>
            _move(ids, from, to > from ? to - 1 : to, save),
        proxyDecorator: (child, _, _) =>
            Material(type: MaterialType.transparency, child: child),
        itemBuilder: (_, i) => KeyedSubtree(
          key: ValueKey(ids[i]),
          child: row(
              ids[i],
              i,
              i == 0 ? null : () => _move(ids, i, i - 1, save),
              i == ids.length - 1 ? null : () => _move(ids, i, i + 1, save)),
        ),
      );
}

class _Row extends ConsumerWidget {
  final int index;
  final String title;
  final String? line;
  final VoidCallback? onOpen, onUp, onDown;
  final (String, List<ShopMenuItem<VoidCallback>>) more;
  const _Row(
      {required this.index,
      required this.title,
      this.line,
      this.onOpen,
      required this.onUp,
      required this.onDown,
      required this.more});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    final name = TextStyle(
        fontSize: 13.5, fontWeight: FontWeight.w600, color: c.tx);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(children: [
        Expanded(
          child: ReorderableDragStartListener(
            index: index,
            child: MouseRegion(
              cursor: SystemMouseCursors.grab,
              child: Row(children: [
                Icon(Icons.drag_indicator_rounded, size: 17, color: c.t2),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      onOpen == null
                          ? Text(title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: name)
                          : ShopLink(title,
                              tooltip: 'What is in it', onTap: onOpen!),
                      if (line != null)
                        Text(line!,
                            style: TextStyle(fontSize: 12.5, color: c.t2)),
                    ],
                  ),
                ),
              ]),
            ),
          ),
        ),
        const SizedBox(width: 8),
        ShopIconButton(Icons.arrow_upward_rounded, 'Move $title up',
            onPressed: onUp == null ? null : (_) => onUp!()),
        ShopIconButton(Icons.arrow_downward_rounded, 'Move $title down',
            onPressed: onDown == null ? null : (_) => onDown!()),
        ShopIconButton(Icons.more_horiz_rounded, more.$1,
            onPressed: (at) async =>
                (await showShopMenu<VoidCallback>(context, at, more.$2))
                    ?.call()),
      ]),
    );
  }
}
