import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/layout_breakpoint.dart';
import '../config/scheme.dart';
import '../config/string_utils.dart';
import '../models/download_item.dart';
import '../models/series.dart';
import '../providers/connectivity_provider.dart';
import '../providers/download_provider.dart';
import '../providers/mirror_provider.dart';
import '../providers/navigation_provider.dart';
import '../providers/providers.dart';
import '../providers/source_provider.dart';
import '../screens/reader_screen.dart';
import '../screens/series_detail_screen.dart';
import '../services/download_manager.dart';
import '../services/mirror/mirror_database.dart' show MirrorSeries;
import 'cover_flight_route.dart';
import 'look_controls.dart';
import 'look_library.dart' show lookMargin;
import 'look_motion.dart';
import 'look_parts.dart';
import 'look_shelf.dart';
import 'look_stats.dart' show LookPageHead;
import 'pro_sheet.dart';

/// "902 MB", "1.1 GB".
String formatDownloadBytes(int bytes) {
  final mb = bytes / (1024 * 1024);
  return mb >= 1000
      ? '${(mb / 1024).toStringAsFixed(1)} GB'
      : '${bytes > 0 && mb < 1 ? 1 : mb.toStringAsFixed(0)} MB';
}

String _n(int n, String one) => '$n ${n == 1 ? one : '${one}s'}';

/// One series' comics on the device.
typedef _Held = ({String id, String name, Series? series, List<DownloadItem> items, int bytes});

/// Tries a failed download again. Failing gave its free one back
/// ([returnFreeDownload]), so without Pro this asks for one like any other.
void retryDownload(BuildContext context, WidgetRef ref, DownloadItem item) {
  if (!requireProDownloads(context, ref, ['${item.sourceId}/${item.comicId}'])) {
    return;
  }
  ref.read(downloadManagerProvider)?.retry(item.comicId, item.sourceId);
}

/// Look D's Downloads: what's on the device as one shelf, each series as wide
/// as the room it takes, then what is coming in, and each series to open or
/// remove. `DownloadsScreen` hands over to it.
class LookDownloadsPage extends ConsumerStatefulWidget {
  const LookDownloadsPage({super.key});

  @override
  ConsumerState<LookDownloadsPage> createState() => _LookDownloadsPageState();
}

class _LookDownloadsPageState extends ConsumerState<LookDownloadsPage> {
  int? _free;
  String? _seen;

  /// Free space changes when a download lands, fails or is removed.
  void _checkFree(DownloadManagerState state) {
    final key = '${state.completed.length} ${state.queue.length}';
    if (key == _seen) return;
    _seen = key;
    deviceFreeBytes().then((free) {
      if (mounted && free != _free) setState(() => _free = free);
    });
  }

  static bool _isFull(DownloadItem i) =>
      i.error?.startsWith('Not enough storage') ?? false;

  @override
  Widget build(BuildContext context) {
    final (:state, :lockedBytes) = ref.watch(shownDownloadsProvider);
    _checkFree(state);
    // Only the active source's comics: rows open, name and order through it
    // (comic and series ids can collide across servers).
    final sourceId = ref.watch(activeSourceIdProvider);
    final mine = state.completed.where((i) => i.sourceId == sourceId);
    final done =
        mine.where((i) => i.status == DownloadStatus.completed).toList()
          ..sort((a, b) => b.addedAt.compareTo(a.addedAt));
    final failed =
        mine.where((i) => i.status == DownloadStatus.failed).toList();
    final byId = {
      for (final m
          in ref.watch(mirrorLibraryProvider).value ?? const <MirrorSeries>[])
        m.series.id: m.series,
    };
    // In order of the newest download in each series.
    final groups = <String, List<DownloadItem>>{};
    for (final i in done) {
      groups.putIfAbsent(i.seriesId, () => []).add(i);
    }
    final held = <_Held>[
      for (final e in groups.entries)
        (
          id: e.key,
          name: byId[e.key]?.name ??
              (e.value.first.seriesName.isEmpty
                  ? stripComicExtension(e.value.first.comicName)
                  : e.value.first.seriesName),
          series: byId[e.key],
          items: e.value,
          bytes: e.value.fold(0, (n, i) => n + i.totalBytes),
        ),
    ];
    return Scaffold(
      backgroundColor: context.scheme.bg,
      body: held.isEmpty &&
              state.queue.isEmpty &&
              failed.isEmpty &&
              lockedBytes == 0
          ? _empty(context)
          : LayoutBuilder(
              builder: (context, box) =>
                  _page(context, box, state.queue, failed, held, lockedBytes)),
    );
  }

  String get _device => LayoutBreakpoint.deviceNoun;

  Widget _empty(BuildContext context) {
    final margin = lookMargin(context), free = _free;
    final along = takeAlong(ref);
    return ListView(children: [
      const LookPageHead('Downloads'),
      Padding(
        padding: EdgeInsets.fromLTRB(margin, 6, margin, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LookBlank(4, height: 120),
            if (free != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('${formatDownloadBytes(free)} free',
                    textAlign: TextAlign.end,
                    style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: context.scheme.t2)),
              ),
          ],
        ),
      ),
      LookMessage(
        title: along == null ? 'Pack for the trip' : 'Take comics along',
        line: along ??
            'Download comics from a series page, and they open with no '
                'internet.',
        actions: [
          if (along != null)
            LookPlainButton('See SpinRack Pro',
                icon: Icons.chevron_right_rounded,
                onTap: () => showProSheet(context,
                    reason: 'Take your comics anywhere, with no internet.',
                    feature: ProFeature.downloads)),
          LookButton(
              label: 'Open Library',
              colors: highlightStripe(ref),
              onTap: () {
                Navigator.of(context).popUntil((r) => r.isFirst);
                ref
                    .read(navigationProvider.notifier)
                    .go(NavDestination.library);
              }),
        ],
      ),
    ]);
  }

  Widget _page(BuildContext context, BoxConstraints box,
      List<DownloadItem> queue, List<DownloadItem> failed, List<_Held> held,
      int locked) {
    final margin = lookMargin(context);
    final side = EdgeInsets.symmetric(horizontal: margin);
    final full = failed.any(_isFull);
    final now = [
      if (queue.isNotEmpty) _queue(context, queue),
      if (failed.isNotEmpty) _failed(context, failed),
    ];
    final here = held.isEmpty && locked == 0
        ? null
        : _here(context, held, locked);
    final auto = Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Column(children: [
        const LookRule(),
        LookSwitchRow(
          'Delete issues when I finish them',
          subtitle: 'Frees space, and your progress is kept',
          value: ref.watch(autoCleanupDownloadsProvider),
          onChanged: (v) =>
              ref.read(autoCleanupDownloadsProvider.notifier).set(v),
        ),
      ]),
    );
    final columns = box.maxWidth >= 700 && now.isNotEmpty && here != null;
    return ListView(
      padding: EdgeInsets.only(
          bottom: MediaQuery.paddingOf(context).bottom + 28),
      children: [
        LookPageHead('Downloads', actions: [
          if (queue.length > 1)
            LookWord('Cancel all', onTap: () {
              final manager = ref.read(downloadManagerProvider);
              for (final i in queue.reversed) {
                manager?.cancel(i.comicId, i.sourceId);
              }
            }),
        ]),
        Padding(padding: side, child: _top(context, queue, failed, held, full)),
        if (full && held.isNotEmpty)
          Padding(padding: side, child: _room(context, held)),
        Padding(
          padding: side,
          child: columns
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: Column(children: [...now, auto])),
                    const SizedBox(width: 28),
                    Expanded(child: here),
                  ],
                )
              : Column(children: [...now, ?here, auto]),
        ),
      ],
    );
  }

  Widget _top(BuildContext context, List<DownloadItem> queue,
      List<DownloadItem> failed, List<_Held> held, bool full) {
    final s = context.scheme;
    final count = held.fold(0, (n, h) => n + h.items.length);
    final bytes = held.fold(0, (n, h) => n + h.bytes);
    final online = ref.watch(connectivityProvider);
    final biggest = [...held]..sort((a, b) => b.bytes.compareTo(a.bytes));
    final free = _free;
    final (big, line) = full
        ? (
            'This $_device is full',
            '${stripComicExtension(failed.firstWhere(_isFull).comicName)} '
                "didn't fit."
          )
        : queue.isNotEmpty
            ? (
                '${queue.length} to go',
                online
                    ? '${stripComicExtension(queue.first.comicName)} is coming '
                        'in now'
                    : 'Waiting for a connection'
              )
            : held.isEmpty
                ? (
                    'Nothing here yet',
                    failed.isEmpty
                        ? 'Nothing that is not locked'
                        : '${_n(failed.length, 'comic')} failed'
                  )
                : (
                    _n(count, 'comic'),
                    '${formatDownloadBytes(bytes)} on this $_device'
                  );
    final foot = TextStyle(
        fontSize: 14.5, fontWeight: FontWeight.w600, color: s.tx);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.35,
          child: Text(big,
              style: lookDisplayStyle(big,
                  fontSize: 48, color: full ? _bad(context) : s.tx)),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 1, bottom: 10),
          child: Text(line,
              style: TextStyle(fontSize: 15.5, height: 1.35, color: s.t2)),
        ),
        if (biggest.isEmpty)
          LookBlank(4, height: 116)
        else
          InkFrame(
            width: 3,
            color: full ? _bad(context) : null,
            child: LookShelf(
              height: LayoutBreakpoint.isTablet(context) ? 170 : 116,
              weights: [
                for (final h in biggest.take(7)) math.max(h.bytes, 1).toDouble()
              ],
              pictures: [
                for (final h in biggest.take(7)) LookSeriesPicture(h.series),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 7),
          // One line, or two when the text is large.
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 10,
            children: [
              Text(
                  queue.isNotEmpty || full
                      ? biggest.isEmpty
                          ? ''
                          : '${_n(count, 'comic')}, '
                              '${formatDownloadBytes(bytes)}'
                      : biggest.length > 1
                          ? '${biggest.first.name} takes the most'
                          : '',
                  style: foot),
              if (free != null)
                Text('${formatDownloadBytes(free)} free',
                    style: foot.copyWith(color: s.t2)),
            ],
          ),
        ),
      ],
    );
  }

  static Color _bad(BuildContext context) =>
      context.scheme.dark ? const Color(0xFFFF8A80) : LookSign.red;

  /// No room left: the series to let go of first. One that is all read, when
  /// there is one.
  Widget _room(BuildContext context, List<_Held> held) {
    bool read(_Held h) {
      final s = h.series;
      return s != null && s.issueCount > 0 && s.readCount >= s.issueCount;
    }

    final pick = ([...held]..sort((a, b) {
            final r = (read(b) ? 1 : 0).compareTo(read(a) ? 1 : 0);
            return r != 0 ? r : b.bytes.compareTo(a.bytes);
          }))
        .first;
    final colors = highlightStripe(ref);
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
                color: colors.fill, border: Border.all(color: lookInk, width: 3)),
            child: Row(children: [
              SizedBox(
                  width: 46,
                  height: 70,
                  child: InkFrame(
                      color: lookInk,
                      child: SizedBox.expand(
                          child: LookSeriesPicture(pick.series)))),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        read(pick)
                            ? "You've read all of ${pick.name}"
                            : '${pick.name} takes the most room',
                        style: TextStyle(
                            fontSize: 17,
                            height: 1.25,
                            fontWeight: FontWeight.w700,
                            color: colors.text)),
                    Text(
                        'Removing it frees '
                        '${formatDownloadBytes(pick.bytes)}',
                        style: TextStyle(
                            fontSize: 15, height: 1.35, color: colors.text)),
                  ],
                ),
              ),
            ]),
          ),
          const SizedBox(height: 10),
          LookButton(
              label: 'Remove ${_n(pick.items.length, 'issue')}',
              colors: colors,
              onTap: () => _remove(pick)),
        ],
      ),
    );
  }

  Widget _section(BuildContext context, String title, List<Widget> rows,
          {Widget? action}) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 18, bottom: 4),
            child: Row(children: [
              Expanded(
                child: MediaQuery.withClampedTextScaling(
                    maxScaleFactor: 1.5,
                    child: LookHeading(title, fontSize: 25)),
              ),
              action ?? const SizedBox(height: 44),
            ]),
          ),
          const LookRule(),
          ...rows,
        ],
      );

  Widget _queue(BuildContext context, List<DownloadItem> queue) {
    final online = ref.watch(connectivityProvider);
    final active = ref.watch(activeSourceIdProvider);
    return _section(context, online ? 'Now' : 'Waiting for a connection', [
      for (final (i, item) in queue.indexed)
        LookRow(
          stripComicExtension(item.comicName),
          subtitle: item.status == DownloadStatus.downloading
              ? item.progress > 0
                  ? '${(item.progress * 100).round()}%'
                  : 'Starting'
              : i <= 1
                  ? 'Next'
                  : 'Waiting',
          onTap: null,
          leading: _Arriving(item, known: item.sourceId == active),
          trailing: LookIconButton(Icons.close_rounded,
              label: 'Cancel ${stripComicExtension(item.comicName)}',
              onTap: () => ref
                  .read(downloadManagerProvider)
                  ?.cancel(item.comicId, item.sourceId)),
        ),
    ]);
  }

  /// Only errors written for people: the rest name an exception.
  static String _why(DownloadItem i) {
    final e = i.error ?? '';
    return e.isEmpty || e.contains(':') ? "Couldn't download" : e;
  }

  Widget _failed(BuildContext context, List<DownloadItem> failed) => _section(
        context,
        failed.any(_isFull) ? 'Waiting for room' : "Didn't download",
        action: LookWord('Clear',
            semanticLabel: 'Clear the failed downloads',
            onTap: () => ref.read(downloadManagerProvider)?.clearFailed()),
        [
          for (final item in failed)
            LookRow(
              stripComicExtension(item.comicName),
              subtitle: _why(item),
              onTap: null,
              leading: _Arriving(item, known: true),
              trailing: LookWord('Retry',
                  semanticLabel: 'Retry ${stripComicExtension(item.comicName)}',
                  onTap: () => retryDownload(context, ref, item)),
            ),
        ],
      );

  Widget _here(BuildContext context, List<_Held> held, int locked) =>
      _section(context, 'On this $_device', [
        for (final h in held)
          LookRow(
            h.name,
            subtitle: [
              _n(h.items.length, 'issue'),
              formatDownloadBytes(h.bytes),
              if (h.series != null &&
                  h.series!.issueCount > 0 &&
                  h.series!.readCount >= h.series!.issueCount)
                'all read',
            ].join(', '),
            onTap: () => _open(h),
            leading: SizedBox(
                width: 44,
                height: 67,
                child: InkFrame(
                    child: SizedBox.expand(
                        child: LookSeriesPicture(h.series)))),
            trailing: LookWord('Remove',
                semanticLabel: 'Remove ${h.name}', onTap: () => _remove(h)),
          ),
        if (locked > 0)
          LookRow('Locked series',
              icon: Icons.lock_rounded,
              subtitle: formatDownloadBytes(locked),
              onTap: null),
      ]);

  void _open(_Held h) {
    if (h.series != null) {
      Navigator.of(context).push(MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/series-detail'),
        builder: (_) => SeriesDetailScreen(seriesId: h.id),
      ));
      return;
    }
    // Gone from the library, but still here: read it from the device.
    final items = [...h.items]
      ..sort((a, b) => a.comicName.compareTo(b.comicName));
    void read(DownloadItem i) =>
        Navigator.of(context).push(readerRoute<void>(context,
            comicId: i.comicId,
            builder: (_) => ReaderScreen(
                  comicId: i.comicId,
                  comicPath: i.comicName,
                  seriesId: i.seriesId.isEmpty ? null : i.seriesId,
                  seriesName: i.seriesName,
                )));
    if (items.length == 1) return read(items.single);
    showLookSheet<void>(
      context,
      (sheet) => LookSheet(
        title: h.name,
        child: Column(children: [
          const LookRule(),
          for (final i in items)
            LookRow(stripComicExtension(i.comicName), onTap: () {
              Navigator.pop(sheet);
              read(i);
            }),
        ]),
      ),
    );
  }

  Future<void> _remove(_Held h) async {
    // An imported comic is the only copy.
    final local = ref.read(isLocalSourceProvider);
    final n = h.items.length, issues = n == 1 ? 'issue' : 'issues';
    final manager = ref.read(downloadManagerProvider);
    final ok = await confirmLook(context,
        title: 'Remove ${h.name}?',
        body: local
            ? 'This deletes $n imported $issues from this $_device. '
                '${n == 1 ? "It isn't" : "They aren't"} stored anywhere else.'
            : 'This deletes $n downloaded $issues from this $_device. Your '
                'reading progress stays.',
        action: 'Remove');
    if (!ok) return;
    unawaited(HapticFeedback.mediumImpact());
    for (final i in h.items) {
      await manager?.delete(i.comicId, i.sourceId);
    }
  }
}

/// A comic's cover filling up from the bottom as it comes in.
class _Arriving extends ConsumerWidget {
  final DownloadItem item;

  /// It is on the server in use, so its cover has an address.
  final bool known;
  const _Arriving(this.item, {required this.known});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = known ? ref.watch(issueCoverUrlProvider(item.comicId)) : '';
    final got = item.status == DownloadStatus.downloading ? item.progress : 0.0;
    final blank = ColoredBox(color: context.scheme.s2);
    return SizedBox(
      width: 44,
      height: 67,
      child: InkFrame(
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (url.isEmpty)
              blank
            else
              CachedNetworkImage(
                imageUrl: url,
                httpHeaders: imageHeadersOf(context, url),
                fadeInDuration: lookTime(context, lookMove),
                fit: BoxFit.cover,
                alignment: Alignment.topCenter,
                placeholder: (_, _) => blank,
                errorWidget: (_, _, _) => blank,
              ),
            Align(
              alignment: Alignment.topCenter,
              child: AnimatedFractionallySizedBox(
                duration: lookTime(context, lookMove),
                heightFactor: (1 - got).clamp(0, 1),
                widthFactor: 1,
                child: ColoredBox(
                    color: context.scheme.bg.withValues(alpha: .74)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
