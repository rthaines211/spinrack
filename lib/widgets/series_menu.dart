import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/spinrack_links.dart';
import '../models/collection.dart';
import '../models/reading_queue.dart';
import '../models/series.dart';
import '../providers/collection_provider.dart';
import '../providers/connectivity_provider.dart';
import '../providers/hidden_series_provider.dart';
import '../providers/mac_server_provider.dart';
import '../providers/mirror_provider.dart';
import '../providers/providers.dart';
import '../providers/queue_provider.dart';
import '../providers/series_reading_provider.dart';
import '../providers/series_selection.dart';
import '../providers/source_provider.dart';
import 'cover_picture.dart';
import 'joined_series.dart';
import 'mac_actions.dart';
import 'mac_details_editor.dart';
import 'mac_many_editor.dart';
import 'mac_queues.dart';
import 'mark_with_undo.dart';
import 'match_picker.dart';
import 'scan_report.dart';
import 'shop_dialog.dart';
import 'series_code.dart';
import 'shop_parts.dart';

typedef _Act = Future<void> Function();

/// The menu for one series, at [at] (global): a right-click on its cover, or the
/// … on its page. With [onSelect] it can pick the series out on its shelf.
Future<void> showSeriesMenu(BuildContext context, WidgetRef ref, Offset at,
    {required String id,
    required String name,
    required int issueCount,
    required String? enrichmentStatus,
    required String folderPath,
    required bool completed,
    required bool unread,
    SeriesDetail? detail,
    VoidCallback? onSelect}) async {
  final local =
      ref.read(activeSourceProvider).baseUrl.startsWith('http://127.0.0.1:');
  final shelf = _Shelving(context, at, [id], name);
  final container = shelf.container;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final db = ref.read(mirrorDbProvider);
  final serverUp = shelf.serverUp;
  final lists = await shelf.items();
  if (!context.mounted) return;
  final choice = await showShopMenu<_Act>(context, at, [
    if (!completed) ShopMenuItem(() => shelf.mark(true), 'Mark as Read'),
    if (!unread) ShopMenuItem(() => shelf.mark(false), 'Mark as Unread'),
    if (onSelect != null) ShopMenuItem(() async => onSelect(), 'Select'),
    ...lists,
    ...shelf.stars(),
    if (onSelect != null) ...shelf.order(),
    if (serverUp)
      ShopMenuItem(() async {
        if (!context.mounted) return;
        await showMatchPanel(context,
            seriesId: id, name: name, issueCount: issueCount);
      }, matchLabel(enrichmentStatus), divided: true),
    if (serverUp)
      ShopMenuItem(() async {
        final detail = await db.watchSeriesDetail(id).first;
        if (detail != null && context.mounted) {
          await showSeriesEditor(context, detail);
        }
      }, 'Edit Details…'),
    // On its own page: the menu on a shelf is long enough.
    if (serverUp && local && detail != null)
      ShopMenuItem(() async {
        if (context.mounted) {
          await chooseOwnCover(context, (id: id, name: name, series: true));
        }
      }, 'Choose a Cover…'),
    if (serverUp && detail != null && detail.ownCover)
      ShopMenuItem(
          () => setOwnCover(container, messenger,
              (id: id, name: name, series: true), null),
          'Take My Cover Away'),
    if (serverUp)
      ShopMenuItem(() async {
        if (context.mounted) await chooseJoin(context, id, name);
      }, 'Join With Another Series…'),
    if (serverUp && detail != null && detail.joined.isNotEmpty)
      ShopMenuItem(() async {
        if (context.mounted) await chooseApart(context, detail);
      }, 'Take Apart…'),
    if (serverUp && local)
      ShopMenuItem(() async {
        if (context.mounted) await rescanSeries(context, container, id, name);
      }, 'Rescan'),
    if (spinRackLinks && serverUp && local)
      ShopMenuItem(() async {
        if (context.mounted) await showSeriesCode(context, id: id, name: name);
      }, 'Open on iPad…'),
    if (local && folderPath.isNotEmpty)
      ShopMenuItem(
          () => container
              .read(macServerClientProvider)
              .revealInFinder(folderPath),
          'Show in Finder',
          divided: !serverUp),
    if (serverUp) ShopMenuItem(shelf.hide, 'Hide Series', divided: true),
  ]);
  await choice?.call();
}

/// The menu for the [series] picked out on the shelves: what can be done to all
/// of them at once.
Future<void> showSelectionMenu(
    BuildContext context, Offset at, List<Series> series,
    {required VoidCallback onDeselect}) async {
  final one = series.length == 1;
  final shelf = _Shelving(context, at, [for (final s in series) s.id],
      one ? series.single.name : '${series.length} series');
  final lists = await shelf.items();
  if (!context.mounted) return;
  final choice = await showShopMenu<_Act>(context, at, [
    if (!series.every((s) => s.isCompleted))
      ShopMenuItem(() => shelf.mark(true), 'Mark as Read'),
    if (!series.every((s) => s.isUnread))
      ShopMenuItem(() => shelf.mark(false), 'Mark as Unread'),
    ...lists,
    ...shelf.stars(),
    ...shelf.order(),
    if (shelf.serverUp)
      ShopMenuItem(() async {
        if (!context.mounted) return;
        await editManySeries(context, series);
      }, 'Edit Details…', divided: true),
    if (shelf.serverUp)
      ShopMenuItem(shelf.hide, one ? 'Hide Series' : 'Hide ${series.length} Series',
          divided: true),
    ShopMenuItem(() async => onDeselect(), 'Deselect', divided: true),
  ]);
  await choice?.call();
}

/// The queues at [at], to put the series [id] in one or take it out.
Future<void> showQueuesMenu(
        BuildContext context, Offset at, String id, String name) =>
    _Shelving(context, at, [id], name)._queuesMenu();

/// Puts [series], dropped on [list] in the sidebar, in it.
Future<void> addToCollection(
        BuildContext context, Collection list, List<Series> series) =>
    _Shelving(
            context,
            Offset.zero,
            [for (final s in series) s.id],
            series.length == 1
                ? series.single.name
                : '${series.length} series')
        ._collect(list);

/// Puts [series] before or [after] the series [at] in the collection on the
/// shelves.
Future<void> moveInCollection(
        BuildContext context, List<Series> series, String at,
        {required bool after}) =>
    _Shelving(context, Offset.zero, [for (final s in series) s.id],
            series.length == 1 ? series.single.name : '${series.length} series')
        ._move(at, after: after);

/// Marks series, and puts them in collections and queues, each with a line that
/// says how it went and an Undo. Keeps what outlives the cover it was asked
/// from: the shelf can scroll that away under the open menu.
class _Shelving {
  final BuildContext context;
  final Offset at;
  final List<String> ids;

  /// What the lines call them: a name, or "10 series".
  final String what;
  final ProviderContainer container;
  final ScaffoldMessengerState? messenger;
  _Shelving(this.context, this.at, this.ids, this.what)
      : container = ProviderScope.containerOf(context, listen: false),
        messenger = ScaffoldMessenger.maybeOf(context);

  bool get serverUp =>
      container.read(libraryFeaturesProvider) &&
      container.read(connectivityProvider);

  List<Collection> get _collections =>
      container.read(collectionsProvider).value ?? const [];

  Future<void> mark(bool read) async {
    final db = container.read(mirrorDbProvider);
    final issues = [
      for (final id in ids)
        ...?(await db.watchSeriesDetail(id).first)?.issues,
    ];
    await markWithUndo(container, messenger, issues, read: read, name: what);
  }

  /// The two lines of a menu that open the collections and the queues.
  Future<List<ShopMenuItem<_Act>>> items() async {
    final queues = await queuesNow(container);
    return [
      if (serverUp)
        _collections.isEmpty
            ? ShopMenuItem(_newCollection, 'New Collection…', divided: true)
            : ShopMenuItem(_collectionsMenu, 'Collections',
                divided: true, submenu: true),
      queues.isEmpty
          ? ShopMenuItem(_newQueue, 'New Queue…', divided: !serverUp)
          : ShopMenuItem(_queuesMenu, 'Queues',
              divided: !serverUp, submenu: true),
    ];
  }

  /// The line that opens the stars, where LCS keeps them.
  List<ShopMenuItem<_Act>> stars() => [
        if (container.read(keepsSeriesReadingProvider))
          ShopMenuItem(_starsMenu, 'Stars', submenu: true),
      ];

  Future<void> _starsMenu() async {
    if (!context.mounted) return;
    final has = container.read(seriesStarsProvider);
    final choice = await showShopMenu<_Act>(context, at, [
      for (var n = 5; n >= 0; n--)
        ShopMenuItem(
            () => setSeriesReading(container, ids, stars: n),
            n == 0 ? 'None' : '★' * n,
            divided: n == 0,
            checked: ids.every((id) => (has[id] ?? 0) == n)),
    ]);
    await choice?.call();
  }

  /// Takes them off the shelves here and on every device; the files stay.
  Future<void> hide() => _tell(() => setSeriesHidden(container, ids, true),
      done: ids.length == 1
          ? 'Hid $what. It is under Hidden in the sidebar.'
          : 'Hid $what. They are under Hidden in the sidebar.',
      failed: "Couldn't hide $what.",
      undo: () => setSeriesHidden(container, ids, false));

  /// The lines that move them in a collection shown in its own order, for who
  /// doesn't drag. They go past what is on the shelves: a search or a filter
  /// can leave some out.
  List<ShopMenuItem<_Act>> order() {
    if (!serverUp || !container.read(inOwnOrderProvider)) return const [];
    final shown = [
      for (final s in container.read(shelfSeriesProvider) ?? const <Series>[])
        s.id,
    ];
    final first = shown.indexWhere(ids.contains),
        last = shown.lastIndexWhere(ids.contains);
    if (first < 0) return const [];
    final more = first > 0, less = last < shown.length - 1;
    ShopMenuItem<_Act> line(String label, String at, bool after,
            {bool divided = false}) =>
        ShopMenuItem(() => _move(at, after: after, say: true), label,
            divided: divided);
    return [
      if (more) line('Move Earlier', shown[first - 1], false, divided: true),
      if (less) line('Move Later', shown[last + 1], true, divided: !more),
      if (more) line('Move to Front', shown.first, false),
      if (less) line('Move to End', shown.last, true),
    ];
  }

  Future<void> _move(String at, {required bool after, bool say = false}) async {
    final id = container.read(activeCollectionProvider);
    final list = _collections.where((c) => c.id == id).firstOrNull;
    if (list == null) return;
    final next = movedTo(list.seriesIds, ids.toSet(), at, after: after);
    try {
      await container
          .read(collectionsProvider.notifier)
          .reorder(list.id, next);
    } catch (e) {
      debugPrint('reorder: $e');
      return sayDone(messenger, "Couldn't move $what. Try again.");
    }
    if (!say) return;
    final shown = [
      for (final s in container.read(shelfSeriesProvider) ?? const <Series>[])
        s.id,
    ];
    final place = shown.indexWhere(ids.contains) + 1;
    if (place > 0) sayDone(messenger, 'Moved $what to $place of ${shown.length}.');
  }

  Future<void> _collectionsMenu() async {
    if (!context.mounted) return;
    final choice = await showShopMenu<_Act>(context, at, [
      for (final c in _collections)
        if (ids.every(c.seriesIds.contains))
          ShopMenuItem(() => _uncollect(c), c.name, checked: true)
        else
          ShopMenuItem(() => _collect(c), c.name, checked: false),
      ShopMenuItem(_newCollection, 'New Collection…',
          divided: true, checked: false),
    ]);
    await choice?.call();
  }

  Future<void> _queuesMenu() async {
    final queues = await queuesNow(container);
    if (!context.mounted) return;
    final choice = await showShopMenu<_Act>(context, at, [
      for (final q in queues)
        if (ids.every(q.seriesIds.contains))
          ShopMenuItem(() => _unqueue(q), q.name, checked: true)
        else
          ShopMenuItem(() => _queue(q), q.name, checked: false),
      ShopMenuItem(_newQueue, 'New Queue…', divided: true, checked: false),
      ShopMenuItem(() => openMacQueues(context), 'Change Queues…',
          checked: false),
    ]);
    await choice?.call();
  }

  /// Does [change] and says so, or says it [failed].
  Future<void> _tell(Future<void> Function() change,
      {required String done,
      required String failed,
      Future<void> Function()? undo}) async {
    try {
      await change();
    } catch (e) {
      debugPrint('$failed: $e');
      return sayDone(messenger, '$failed Try again.');
    }
    sayDone(messenger, done,
        undo: undo == null
            ? null
            : () async {
                try {
                  await undo();
                } catch (e) {
                  debugPrint('undo: $e');
                  sayDone(messenger, "Couldn't undo that. Try again.");
                }
              });
  }

  Future<void> _collect(Collection c) {
    final lists = container.read(collectionsProvider.notifier);
    final added = [
      for (final id in ids)
        if (!c.seriesIds.contains(id)) id,
    ];
    if (added.isEmpty) {
      sayDone(
          messenger,
          ids.length == 1
              ? '${this.what} is in ${c.name} already.'
              : 'They are all in ${c.name} already.');
      return Future.value();
    }
    // Some of several can be in it already.
    final what = added.length == ids.length
        ? this.what
        : '${added.length} more series';
    return _tell(() => lists.addAll(c.id, added),
        done: 'Added $what to ${c.name}.',
        failed: "Couldn't add $what to ${c.name}.",
        undo: () => lists.removeAll(c.id, added));
  }

  Future<void> _uncollect(Collection c) {
    final lists = container.read(collectionsProvider.notifier);
    return _tell(() => lists.removeAll(c.id, ids),
        done: 'Removed $what from ${c.name}.',
        failed: "Couldn't remove $what from ${c.name}.",
        undo: () => lists.addAll(c.id, ids));
  }

  Future<void> _newCollection() async {
    if (!context.mounted) return;
    final made = await newCollection(context, seriesIds: ids);
    if (made == null) return;
    final lists = container.read(collectionsProvider.notifier);
    await _tell(() async {},
        done: 'Added $what to ${made.name}.',
        failed: '',
        undo: () => lists.delete(made.id));
  }

  Future<void> _newQueue() async {
    if (!context.mounted) return;
    final queues = container.read(queueActionsProvider);
    ReadingQueue? made;
    await askShopName(context,
        title: 'New Queue',
        action: 'Create',
        failed: "Couldn't make the queue. Try again.",
        save: (name) async =>
            made = await queues.create(name, seriesIds: ids));
    final queue = made;
    if (queue == null) return;
    await _tell(() async {},
        done: 'Added $what to ${queue.name}.',
        failed: '',
        undo: () => queues.delete(queue));
  }

  /// The queue as it is by now: Undo can come after other changes to it.
  Future<ReadingQueue?> _now(ReadingQueue q) async =>
      (await queuesNow(container)).where((x) => x.id == q.id).firstOrNull;

  Future<void> _queue(ReadingQueue q) {
    final queues = container.read(queueActionsProvider);
    final added = [
      for (final id in ids)
        if (!q.seriesIds.contains(id)) id,
    ];
    return _tell(() => queues.addAll(q, added),
        done: 'Added $what to ${q.name}.',
        failed: "Couldn't add $what to ${q.name}.",
        undo: () async {
      final now = await _now(q);
      if (now != null) await queues.removeAll(now, added);
    });
  }

  Future<void> _unqueue(ReadingQueue q) {
    final queues = container.read(queueActionsProvider);
    return _tell(() => queues.removeAll(q, ids),
        done: 'Removed $what from ${q.name}.',
        failed: "Couldn't remove $what from ${q.name}.",
        undo: () async {
      final now = await _now(q);
      if (now == null) return;
      // Back in their places, with what was added since at the end.
      await queues.reorder(now, [
        for (final id in q.seriesIds)
          if (ids.contains(id) || now.seriesIds.contains(id)) id,
        for (final id in now.seriesIds)
          if (!q.seriesIds.contains(id)) id,
      ]);
    });
  }
}
