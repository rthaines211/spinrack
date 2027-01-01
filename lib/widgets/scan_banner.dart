import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../config/platform.dart';
import '../config/scheme.dart';
import '../config/shop_colors.dart';
import '../providers/mirror_provider.dart';
import '../providers/navigation_provider.dart';
import '../providers/new_look_provider.dart';
import '../providers/review_provider.dart';
import '../providers/scan_status_provider.dart';
import 'shop_parts.dart';
import 'sync_progress_view.dart';

class ScanBanner extends ConsumerStatefulWidget {
  const ScanBanner({super.key});

  @override
  ConsumerState<ScanBanner> createState() => _ScanBannerState();
}

class _ScanBannerState extends ConsumerState<ScanBanner> {
  Timer? _autoDismiss;
  int _reviewCount = 0;

  @override
  void dispose() {
    _autoDismiss?.cancel();
    super.dispose();
  }

  /// The scan/pipeline may have queued matches for review: reload, and keep
  /// the banner up with a link when there are any; else auto-dismiss.
  Future<void> _onDone() async {
    _autoDismiss?.cancel();
    _reviewCount = 0; // never carry a stale count over from a previous scan
    // Pull the rescan results into the local mirror before the dismiss timer
    // starts: an empty Library shows "Loading your library…" until then, and
    // must not fall to its empty state while the first sync is still running.
    await _syncQuietly();
    if (!mounted) return;
    var n = 0;
    // Only a Gutter server has a Review queue; LCS only while matching is on.
    if (!ref.read(hiddenDestinationsProvider).contains(NavDestination.review)) {
      try {
        ref.invalidate(reviewQueueProvider);
        n = (await ref.read(reviewQueueProvider.future)).items.length;
      } catch (e) {
        debugPrint('ScanBanner: review load failed: $e'); // plain auto-dismiss
      }
    }
    if (!mounted) return;
    if (n > 0) {
      setState(() => _reviewCount = n);
      return;
    }
    setState(() {});
    _autoDismiss = Timer(const Duration(seconds: 3), () {
      ref.read(scanStatusProvider.notifier).dismiss();
    });
  }

  Future<void> _syncQuietly() async {
    try {
      await ref.read(syncEngineProvider)?.sync();
    } catch (e) {
      debugPrint('ScanBanner: sync after scan failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final scanState = ref.watch(scanStatusProvider);

    ref.listen(scanStatusProvider, (prev, next) {
      if (prev?.phase != ScanPhase.done && next.phase == ScanPhase.done) {
        HapticFeedback.mediumImpact();
        unawaited(_onDone());
      } else if (prev?.phase != ScanPhase.error &&
          next.phase == ScanPhase.error &&
          next.status.lastScanError.isNotEmpty) {
        // What it found before it stopped is in the library.
        unawaited(_syncQuietly());
      }
    });

    if (scanState.phase == ScanPhase.idle) {
      return const SizedBox.shrink();
    }

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      child: isMac
          ? _MacScan(
              key: ValueKey(scanState.phase),
              scan: scanState,
              inbox: _reviewCount,
              onClose: () {
                _autoDismiss?.cancel();
                ref.read(scanStatusProvider.notifier).dismiss();
              })
          : _buildBanner(context, scanState),
    );
  }

  Widget _buildBanner(BuildContext context, ScanStatusState scanState) {
    final Color bg;
    final Widget content;

    switch (scanState.phase) {
      case ScanPhase.scanning:
        bg = context.scheme.s2;
        final status = scanState.status;
        final label = !status.isScanning && status.pipelineRunning
            ? 'Matching new comics...'
            : status.total > 0
                ? 'Scanning library... ${status.scanned} of ${status.total} series'
                : 'Scanning library...';
        content = Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: context.scheme.t2,
                  ),
                ),
                const SizedBox(width: 12),
                Text(label, style: TextStyle(color: context.scheme.tx, fontSize: 13)),
              ],
            ),
            if (status.total > 0) ...[
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(
                  value: status.progress,
                  backgroundColor: context.scheme.hair,
                  color: context.scheme.t3,
                  minHeight: 3,
                ),
              ),
            ],
          ],
        );

      case ScanPhase.done:
        bg = context.scheme.s2;
        final status = scanState.status;
        final parts = <String>[];
        if (status.newCount > 0) parts.add('${status.newCount} new series');
        if (status.removedCount > 0) parts.add('${status.removedCount} removed');
        final detail = parts.isEmpty ? 'no changes found' : parts.join(', ');
        content = Row(
          children: [
            Icon(Icons.check_circle_outline, color: context.scheme.t2, size: 16),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Scan complete — $detail',
                style: TextStyle(color: context.scheme.tx, fontSize: 13),
              ),
            ),
            if (_reviewCount > 0) ...[
              Text('$_reviewCount need review',
                  style: TextStyle(color: context.scheme.t2, fontSize: 13)),
              TextButton(
                onPressed: () {
                  HapticFeedback.selectionClick();
                  ref
                      .read(navigationProvider.notifier)
                      .go(NavDestination.review);
                  ref.read(scanStatusProvider.notifier).dismiss();
                },
                child: const Text('Review'),
              ),
            ],
          ],
        );

      case ScanPhase.error:
        bg = Colors.red.shade800;
        content = GestureDetector(
          onTap: () => ref.read(scanStatusProvider.notifier).dismiss(),
          child: Row(
            children: [
              const Icon(Icons.error_outline, color: Colors.white70, size: 16),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  scanState.errorMessage ?? 'Scan failed',
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  // Room for the server's reason, a folder's path in it.
                  maxLines: 5,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        );

      case ScanPhase.idle:
        return const SizedBox.shrink();
    }

    if (ref.watch(newLookProvider)) {
      return Container(
        key: ValueKey(scanState.phase),
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: scanState.phase == ScanPhase.error ? bg : context.scheme.bg,
          border: Border.all(color: context.scheme.ink, width: 2),
        ),
        child: content,
      );
    }

    return Container(
      key: ValueKey(scanState.phase),
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: content,
    );
  }
}

/// The same on the Mac, in the look of its cards: how far the scan is, then what
/// it found, with a way to the Inbox and to close it.
class _MacScan extends ConsumerWidget {
  final ScanStatusState scan;

  /// How many series wait in the Inbox.
  final int inbox;
  final VoidCallback onClose;
  const _MacScan(
      {super.key,
      required this.scan,
      required this.inbox,
      required this.onClose});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    final s = scan.status;
    final scanning = scan.phase == ScanPhase.scanning;
    final failed = scan.phase == ScanPhase.error;
    final found = [
      if (s.newCount > 0) '${s.newCount} new series',
      if (s.removedCount > 0) '${s.removedCount} removed',
    ].join(', ');
    final line = scanning
        ? !s.isScanning && s.pipelineRunning
            ? 'Matching new comics…'
            : s.total > 0
                ? 'Scanning, ${s.scanned} of ${s.total} series…'
                : 'Scanning your comics folders…'
        : failed
            ? scan.errorMessage ?? "Couldn't scan. Try again."
            : found.isEmpty
                ? 'Scan done. No series came or went.'
                : 'Scan done: $found.';
    return Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Material(
            color: c.card,
            elevation: 4,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: c.hair),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Row(children: [
                  Icon(
                      scanning
                          ? Icons.sync_rounded
                          : failed
                              ? Icons.warning_amber_rounded
                              : Icons.check_circle_outline_rounded,
                      size: 16,
                      color: c.t2),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Semantics(
                      liveRegion: !scanning,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 28),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          heightFactor: 1,
                          child: Text(line,
                              // Room for the server's reason, a folder's path in it.
                              maxLines: 5,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 13, height: 1.35, color: c.tx)),
                        ),
                      ),
                    ),
                  ),
                  if (!scanning && !failed && inbox > 0) ...[
                    const SizedBox(width: 12),
                    Text(inbox == 1 ? '1 needs a match' : '$inbox need a match',
                        style: TextStyle(fontSize: 13, color: c.t2)),
                    const SizedBox(width: 10),
                    ShopButton('Open Inbox', onPressed: () {
                      ref
                          .read(navigationProvider.notifier)
                          .go(NavDestination.review);
                      onClose();
                    }),
                  ],
                  if (!scanning)
                    IconButton(
                      tooltip: 'Close this message',
                      padding: EdgeInsets.zero,
                      constraints:
                          const BoxConstraints.tightFor(width: 28, height: 28),
                      style: IconButton.styleFrom(
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                      icon: Icon(Icons.close_rounded, size: 15, color: c.t2),
                      onPressed: onClose,
                    ),
                ]),
                if (scanning)
                  Padding(
                    padding: const EdgeInsets.only(right: 6, bottom: 4),
                    child: LinearProgressIndicator(
                      value: s.total > 0 ? s.progress : null,
                      minHeight: 4,
                      color: c.accent,
                      backgroundColor: c.well,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// The empty Library's (and Read tab's) stand-in while the server's first scan
/// runs: progress while [ScanPhase.scanning], then a neutral "Loading your
/// library…" while [ScanPhase.done] (ScanBanner is syncing the mirror). Only
/// once the banner dismisses (idle) does the caller show its empty state.
class FirstScanProgress extends StatelessWidget {
  final ScanStatusState scan;
  const FirstScanProgress({super.key, required this.scan});

  /// Whether [FirstScanProgress] should stand in for an empty state.
  static bool shows(ScanStatusState scan) =>
      scan.phase == ScanPhase.scanning || scan.phase == ScanPhase.done;

  @override
  Widget build(BuildContext context) {
    final status = scan.status;
    final scanning = scan.phase == ScanPhase.scanning;
    // Indeterminate while the server is still enumerating folders
    // (total == 0), and while loading.
    final counted = scanning && status.total > 0;
    return SyncCard(
      title: scanning ? 'Scanning your library…' : 'Loading your library…',
      line: counted
          ? '${status.scanned} of ${status.total} series'
          : scanning
              ? 'Reading folders…'
              : 'Almost there…',
      footer: 'Your comics appear when the scan is done.',
      value: counted ? status.progress : null,
    );
  }
}
