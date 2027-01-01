import 'dart:math' as math;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/scheme.dart';
import '../config/string_utils.dart';
import '../config/shop_colors.dart';
import '../models/scan_status.dart';
import '../models/series.dart';
import '../providers/connected_devices_provider.dart';
import '../providers/library_provider.dart';
import '../providers/mac_library_provider.dart';
import '../providers/mac_lookups_provider.dart';
import '../providers/mac_server_provider.dart';
import '../providers/mirror_provider.dart';
import '../providers/review_provider.dart';
import '../providers/scan_status_provider.dart';
import '../services/mac_server.dart';
import '../widgets/connect_device.dart';
import '../widgets/desktop_series_detail.dart' show openSeriesIssue;
import '../widgets/mac_actions.dart';
import '../widgets/page_check.dart';
import '../widgets/folder_drop.dart';
import '../widgets/path_text.dart';
import '../widgets/scan_report.dart';
import '../widgets/series_shelves.dart';
import '../widgets/server_problem.dart';
import '../widgets/shelf_grid.dart';
import '../widgets/shop_dialog.dart';
import '../widgets/shop_parts.dart';

/// The Mac window's first page: the shop's sign says whether the server is
/// open, then what needs fixing, how to connect a device, the comics folders
/// and what came in last.
class MacServerScreen extends ConsumerWidget {
  const MacServerScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(macServerProvider);
    final c = ShopColors.watch(ref, context);
    final scan = ref.watch(macScanProvider).value;
    // Watched also when it's fine: a change of the setting ends that.
    final sleep = ref.watch(macSleepProvider).value;
    final sleepIsFine = ref.watch(sleepIsFineProvider);
    final problems = s == null
        ? const <ServerProblem>[]
        : serverProblems(s, ref.watch(reviewCountProvider),
            scan: scan, keyRefused: ref.watch(macKeyRefusedProvider),
            firewall: ref.watch(macFirewallBlocksProvider).value ?? false,
            sleep: sleepIsFine ? null : sleep);
    // The row about the failed scan names its folder already.
    final skipped = [
      for (final f in scan?.skippedFolders ?? const <SkippedFolder>[])
        if (!scan!.lastScanError.contains(f.path)) f
    ];
    final cloud = scan?.cloudFolders ?? const <SkippedFolder>[];
    return Scaffold(
      backgroundColor: c.bg,
      body: FolderDrop(child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1040),
          child: LayoutBuilder(builder: (context, box) {
            final width = box.maxWidth - 48;
            return ListView(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
              children: [
                if (s == null)
                  Padding(
                    padding: const EdgeInsets.only(top: 34),
                    child: Text('Checking the server…',
                        style: TextStyle(fontSize: 14, color: c.t2)),
                  )
                else ...[
                  _Sign(status: s, width: width),
                  if (s.update case final version?) ...[
                    const SizedBox(height: 20),
                    _UpdateWaits(version),
                  ],
                  if (problems.isNotEmpty ||
                      skipped.isNotEmpty ||
                      cloud.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    _NeedsAttention(problems, skipped: skipped, cloud: cloud),
                  ],
                  const _LookingUp(),
                  const _Continue(),
                  const SizedBox(height: 20),
                  if (ref.watch(connectFoldedProvider)) ...[
                    ShopCard(
                        child: ConnectDevice(
                            status: s, problemsAbove: true, folded: true)),
                    const SizedBox(height: 20),
                    _Folders(folders: s.folders),
                  ] else
                    _pair(width, _Connect(status: s), _Folders(folders: s.folders)),
                  _JustIn(width: width),
                ],
              ],
            );
          }),
        ),
      )),
    );
  }

  /// Side by side at the same height, or stacked when that's too tight.
  Widget _pair(double width, Widget left, Widget right) => width < 600
      ? Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [left, const SizedBox(height: 20), right])
      : IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(flex: 374, child: left),
            const SizedBox(width: 20),
            Expanded(flex: 322, child: right),
          ]),
        );
}

/// A new version of LCS that is waiting.
class _UpdateWaits extends ConsumerWidget {
  final String version;
  const _UpdateWaits(this.version);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    return ShopCard(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      child: Row(children: [
        Expanded(
          child: Text('LCS $version is ready to install.',
              style: TextStyle(
                  fontSize: 14, fontWeight: FontWeight.w600, color: c.tx)),
        ),
        const SizedBox(width: 12),
        ShopButton('Update…',
            onPressed: ref.read(macServerClientProvider).checkForUpdates),
      ]),
    );
  }
}

/// The sign's word and line for a server state.
(String, String) _signText(MacServerStatus s) => switch (s.state) {
      'running' when s.address == null => (
          'Open',
          "Only this Mac can read: it isn't on a network."
        ),
      'running' => ('Open', 'Your devices can read from this Mac.'),
      'scanning' => (
          'Open',
          s.total > 0
              ? '${thousands(s.scanned)} of ${thousands(s.total)} series scanned. You can read while it works.'
              : 'Looking through your comics folders.'
        ),
      'starting' => (
          'Opening',
          s.detail.isEmpty ? 'Starting the server…' : s.detail
        ),
      'offline' => ('Closed', 'Stopped until a comics folder is back.'),
      _ => (
          'Closed',
          s.folders.isEmpty
              ? 'Add a comics folder to start the server.'
              : "Your devices can't read from this Mac right now."
        ),
    };

/// "Last scan 6:12 PM." today, "Last scan Dec 22." before that.
String lastScanLine(BuildContext context, DateTime at) {
  final l = MaterialLocalizations.of(context);
  return DateUtils.isSameDay(at, clock.now())
      ? 'Last scan ${TimeOfDay.fromDateTime(at).format(context)}.'
      : 'Last scan ${l.formatShortMonthDay(at)}.';
}

/// "Next scan 7:12 PM.", so that people know when a comic they copied appears at
/// the latest. Empty with an LCS that doesn't say.
String nextScanLine(BuildContext context, ScanStatus s) {
  if (!s.saysNext) return '';
  final at = s.nextScanAt;
  if (at == null) return 'Scans start by hand.';
  final now = clock.now();
  if (s.waitsForPower) return 'The next scan starts when this Mac is plugged in.';
  if (!at.isAfter(now)) return 'The next scan starts soon.';
  final time = TimeOfDay.fromDateTime(at).format(context);
  return DateUtils.isSameDay(at, now)
      ? 'Next scan $time.'
      : 'Next scan ${MaterialLocalizations.of(context).formatShortMonthDay(at)}, $time.';
}

/// The hanging shop sign: open in the accent, closed in ink, with the buttons
/// that change it.
class _Sign extends ConsumerWidget {
  final MacServerStatus status;
  final double width;
  const _Sign({required this.status, required this.width});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = status;
    final c = ShopColors.watch(ref, context);
    final mac = ref.read(macServerClientProvider);
    final (word, line) = _signText(s);
    final open = s.isUp || s.state == 'starting';
    final board = open ? c.sign : c.closedSign;
    final series = ref.watch(allSeriesProvider.select((l) => l.length));
    final scanned = ref.watch(lastScanProvider).value;
    final scan = ref.watch(macScanProvider).value;
    final more = [
      if (series > 0) '${thousands(series)} series on the shelves.',
      if (scanned != null && s.state == 'running') lastScanLine(context, scanned),
      if (scan != null && s.state == 'running') nextScanLine(context, scan),
    ].where((l) => l.isNotEmpty).join(' ');
    final narrow = width < 600;

    Widget button(String label, VoidCallback? onPressed, {bool filled = false}) =>
        ShopBareButton(
          label: label,
          onPressed: onPressed,
          height: 30,
          fill: filled ? ShopColors.onSign : Colors.transparent,
          ink: filled ? board : ShopColors.onSign,
          border: ShopColors.onSign,
          borderWidth: 1.5,
          focus: filled ? c.accent : const Color(0xFFFFB800),
        );
    final buttons = Row(mainAxisSize: MainAxisSize.min, children: [
      if (s.state == 'stopped')
        button('Start', s.folders.isEmpty ? null : mac.start, filled: true)
      else ...[
        if (s.isUp) ...[
          button('Restart', mac.restart),
          const SizedBox(width: 8),
        ],
        button('Stop', () => stopServer(context, ref)),
      ],
    ]);
    // VoiceOver hears the plain state, as in the menu bar.
    final title = Semantics(
      container: true,
      label: 'Server ${s.state}',
      header: true,
      excludeSemantics: true,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(word,
            style: const TextStyle(
                fontFamily: 'Sora',
                fontSize: 66,
                fontWeight: FontWeight.w600,
                height: 1,
                letterSpacing: -2,
                color: ShopColors.onSign)),
      ),
    );
    final lines = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(line,
            style: const TextStyle(
                fontSize: 15,
                height: 1.25,
                fontWeight: FontWeight.w600,
                color: ShopColors.onSign)),
        if (more.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(more,
                style: const TextStyle(
                    fontSize: 13, color: ShopColors.onSignDim)),
          ),
        if (s.state == 'scanning')
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: LinearProgressIndicator(
              value: s.total > 0 ? s.scanned / s.total : null,
              minHeight: 4,
              color: ShopColors.onSign,
              backgroundColor: ShopColors.onSign.withValues(alpha: 0.25),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
      ],
    );

    return Column(children: [
      ExcludeSemantics(
        child: CustomPaint(
            size: Size(width, 34),
            painter: _ChainPainter(c.t2.withValues(alpha: 0.8))),
      ),
      Container(
        padding: const EdgeInsets.all(7),
        decoration: BoxDecoration(
            color: board, borderRadius: BorderRadius.circular(16)),
        child: Container(
          constraints: const BoxConstraints(minHeight: 118),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          decoration: BoxDecoration(
            border: Border.all(color: ShopColors.onSign, width: 2),
            borderRadius: BorderRadius.circular(11),
          ),
          child: narrow
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    title,
                    const SizedBox(height: 12),
                    lines,
                    const SizedBox(height: 14),
                    buttons,
                  ],
                )
              : Row(children: [
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: width * 0.38),
                    child: title,
                  ),
                  const SizedBox(width: 24),
                  Expanded(child: lines),
                  const SizedBox(width: 20),
                  buttons,
                ]),
        ),
      ),
    ]);
  }
}

/// The chain a sign hangs by, from a peg in the middle.
class _ChainPainter extends CustomPainter {
  final Color color;
  const _ChainPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final peg = Offset(size.width / 2, 7);
    final spread = size.width * 0.29;
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawPath(
        Path()
          ..moveTo(peg.dx - spread, size.height)
          ..lineTo(peg.dx, peg.dy)
          ..lineTo(peg.dx + spread, size.height),
        line);
    canvas.drawCircle(peg, 5, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_ChainPainter old) => old.color != color;
}

class _NeedsAttention extends StatelessWidget {
  final List<ServerProblem> problems;

  /// Folders the last scan couldn't read.
  final List<SkippedFolder> skipped;

  /// Folders whose comics are in a cloud and not on this Mac.
  final List<SkippedFolder> cloud;
  const _NeedsAttention(this.problems,
      {required this.skipped, required this.cloud});

  @override
  Widget build(BuildContext context) {
    final more = skipped.length - maxSkippedShown;
    final rows = [
      for (final p in problems) ServerProblemRow(problem: p),
      for (final f in skipped.take(maxSkippedShown)) SkippedFolderRow(f),
      if (more > 0)
        Text(
            more == 1
                ? 'It skipped 1 more folder.'
                : 'It skipped $more more folders.',
            style: TextStyle(fontSize: 12, color: context.scheme.t2)),
      for (final f in cloud.take(maxSkippedShown))
        SkippedFolderRow(f, inCloud: true),
      if (cloud.length - maxSkippedShown case final more when more > 0)
        Text(
            more == 1
                ? '1 more folder has comics in a cloud.'
                : '$more more folders have comics in a cloud.',
            style: TextStyle(fontSize: 12, color: context.scheme.t2)),
    ];
    return ShopCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const ShopHeading('Needs attention'),
          const SizedBox(height: 6),
          for (final (i, row) in rows.indexed) ...[
            if (i > 0) const _Rule(),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 9),
              child: row,
            ),
          ],
        ],
      ),
    );
  }
}

/// How far looking the library up on ComicVine has come, while there is more
/// to do: a big library takes hours.
class _LookingUp extends ConsumerWidget {
  const _LookingUp();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = ref.watch(macLookupsProvider);
    // A refused key is under Needs attention.
    if (l == null || l.waiting == 0 || l.keyRefused) {
      return const SizedBox.shrink();
    }
    final c = ShopColors.watch(ref, context);
    final done = l.total - l.waiting;
    final at = l.continuesAt;
    final line = [
      if (l.problem == 'down')
        "ComicVine isn't answering right now."
      else
        'ComicVine allows about 200 lookups an hour, so a big library can take '
            'hours. You can read while it works.',
      if (at != null)
        at.isAfter(clock.now())
            ? 'LCS goes on at about ${TimeOfDay.fromDateTime(at).format(context)}.'
            : 'LCS goes on in a moment.',
    ].join(' ');
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: ShopCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const ShopHeading('Looking up your series'),
            const SizedBox(height: 8),
            Text('${thousands(done)} of ${thousands(l.total)} series looked up on ComicVine.',
                style: TextStyle(
                    fontSize: 13, fontWeight: FontWeight.w600, color: c.tx)),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: l.total == 0 ? 0 : done / l.total,
              minHeight: 4,
              color: c.accent,
              backgroundColor: c.hair,
              borderRadius: BorderRadius.circular(2),
            ),
            const SizedBox(height: 8),
            Text(line, style: TextStyle(fontSize: 12, height: 1.4, color: c.t2)),
          ],
        ),
      ),
    );
  }
}

class _Rule extends ConsumerWidget {
  const _Rule();

  @override
  Widget build(BuildContext context, WidgetRef ref) => Divider(
      height: 1, thickness: 1, color: ShopColors.watch(ref, context).hair);
}

/// The scan code, address and password a device needs, or where they'll be.
class _Connect extends StatelessWidget {
  final MacServerStatus status;
  const _Connect({required this.status});

  @override
  Widget build(BuildContext context) {
    return ShopCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const ShopHeading('Read on your iPad or iPhone'),
          const SizedBox(height: 8),
          ConnectDevice(status: status, problemsAbove: true),
        ],
      ),
    );
  }
}

/// How many of [series] are in [folder].
int seriesInFolder(Iterable<Series> series, String folder) => series
    .where((s) => s.folderPath == folder || s.folderPath.startsWith('$folder/'))
    .length;

/// Why some ePUBs aren't in the library, naming the first few.
String lockedEpubsLine(List<String> names) {
  final shown = names.take(3).join(', ');
  final more = names.length > 3 ? ' and ${names.length - 3} more' : '';
  return names.length == 1
      ? "$shown isn't listed: the store it came from copy-locked it."
      : "$shown$more aren't listed: the stores they came from copy-locked them.";
}

/// The link that opens the list of comics that don't open, or not with all pages.
String unreadableLine(int count) =>
    count == 1
        ? "1 comic can't be read in full"
        : "${thousands(count)} comics can't be read in full";

/// The comics that can't be read, each with the reason and its file.
class _Unreadable extends ConsumerWidget {
  final List<UnreadableComic> comics;
  final int count;
  const _Unreadable({required this.comics, required this.count});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    final more = count - comics.length;
    return Padding(
      padding: const EdgeInsets.all(22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ShopHeading(unreadableLine(count), size: 20),
          const SizedBox(height: 6),
          Text('Replace a file with a good copy, then scan again.',
              style: TextStyle(fontSize: 13, color: c.t2)),
          const SizedBox(height: 12),
          Flexible(
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: comics.length + (more > 0 ? 1 : 0),
              separatorBuilder: (_, _) => const _Rule(),
              itemBuilder: (_, i) => i == comics.length
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text('And ${thousands(more)} more.',
                          style: TextStyle(fontSize: 12, color: c.t2)),
                    )
                  : _UnreadableRow(comics[i]),
            ),
          ),
          const SizedBox(height: 18),
          Align(
            alignment: Alignment.centerRight,
            child: ShopButton('Close', onPressed: () => Navigator.pop(context)),
          ),
        ],
      ),
    );
  }
}

class _UnreadableRow extends ConsumerWidget {
  final UnreadableComic comic;
  const _UnreadableRow(this.comic);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(comic.name,
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: c.tx)),
              Text(comic.text, style: TextStyle(fontSize: 12, color: c.t2)),
            ],
          ),
        ),
        const SizedBox(width: 12),
        ShopLink('Show in Finder',
            onTap: () =>
                ref.read(macServerClientProvider).revealInFinder(comic.path)),
      ]),
    );
  }
}

/// Why there are fewer series than folders.
String tuckedAnnualsLine(int n) => n == 1
    ? "1 folder of annuals or specials is shown inside another series, so it isn't "
        'counted as a series.'
    : "${thousands(n)} folders of annuals and specials are shown inside other series, so they aren't "
        'counted as series.';

class _Folders extends ConsumerWidget {
  final List<MacFolder> folders;
  const _Folders({required this.folders});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    final state = ref.watch(macServerProvider.select((s) => s?.state));
    final running = state == 'running';
    final scan = ref.watch(scanStatusProvider.select((s) => s.phase));
    // The server can have started one by itself.
    final canStop = state == 'scanning' ||
        scan == ScanPhase.scanning &&
            ref.watch(scanStatusProvider.select((s) => s.status.isScanning));
    final status = ref.watch(macScanProvider).value;
    final unreadable = status?.unreadable;
    final unreadableCount = status?.unreadableCount ?? 0;
    final locked = status?.lockedEpubs ?? const [];
    final tucked = status?.tuckedAnnuals ?? 0;
    return ShopCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            const Expanded(child: ShopHeading('Folders')),
            if (canStop)
              const _StopScan()
            else
              ShopButton(
                scan == ScanPhase.scanning ? 'Scanning…' : 'Scan Now',
                onPressed: running && scan != ScanPhase.scanning
                    ? () => ref.read(scanStatusProvider.notifier).startScan()
                    : null,
              ),
          ]),
          // With the server's reason, it is under Needs attention.
          if (scan == ScanPhase.error && (status?.lastScanError ?? '').isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text("Couldn't scan. Try again.",
                  style: TextStyle(fontSize: 12, color: c.t2)),
            ),
          const SizedBox(height: 8),
          for (final f in folders) ...[
            _FolderRow(folder: f),
            const _Rule(),
          ],
          if (status?.stopped ?? false)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('The last scan was stopped. What it found stays.',
                  style: TextStyle(fontSize: 12, color: c.t2)),
            )
          else if (status?.found case final found?)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(scanFoundLine(found),
                  style: TextStyle(fontSize: 12, color: c.t2)),
            ),
          if (tucked > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(tuckedAnnualsLine(tucked),
                  style: TextStyle(fontSize: 12, color: c.t2)),
            ),
          if (unreadable != null) ...[
            if (unreadable.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: ShopLink(
                    unreadableLine(unreadableCount),
                    tooltip: 'Show which, and why',
                    onTap: () => showShopPanel<void>(context,
                        width: 560,
                        child: _Unreadable(
                            comics: unreadable, count: unreadableCount)),
                  ),
                ),
              ),
          ] else if (locked.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(lockedEpubsLine(locked),
                  style: TextStyle(fontSize: 12, color: c.t2)),
            ),
          const PageCheckLine(),
          const SizedBox(height: 12),
          Wrap(
            spacing: 14,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ShopButton('Add Folder…',
                  onPressed: () => addComicsFolder(context)),
              if (status?.saysWhy ?? false)
                ShopLink("Why isn't a comic here?",
                    tooltip: 'Choose a comic or a folder to find out',
                    onTap: () => askWhyNotListed(context, ref)),
              const StartPageCheck(),
            ],
          ),
        ],
      ),
    );
  }
}

/// Ends the scan, which can take hours over a slow network. The server goes on
/// with the comic it is at, so this can take a moment.
class _StopScan extends ConsumerStatefulWidget {
  const _StopScan();

  @override
  ConsumerState<_StopScan> createState() => _StopScanState();
}

class _StopScanState extends ConsumerState<_StopScan> {
  bool _stopping = false;

  Future<void> _stop() async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _stopping = true);
    try {
      await ref.read(scanStatusProvider.notifier).stopScan();
    } catch (e) {
      debugPrint('stop scan: $e');
      if (mounted) setState(() => _stopping = false);
      messenger?.showSnackBar(const SnackBar(
          content: Text("Couldn't stop the scan. Try again.")));
    }
  }

  @override
  Widget build(BuildContext context) => ShopButton(
      _stopping ? 'Stopping…' : 'Stop Scan',
      onPressed: _stopping ? null : _stop);
}

class _FolderRow extends ConsumerWidget {
  final MacFolder folder;
  const _FolderRow({required this.folder});

  Future<void> _remove(BuildContext context, MacServer mac) async {
    final yes = await confirmShop(
      context,
      title: 'Remove this folder?',
      body: 'Its series leave the library on this Mac and on your '
          "devices. Your files aren't touched.\n\n${folder.path}",
      action: 'Remove',
      danger: true,
    );
    if (yes) await mac.removeFolder(folder.path);
  }

  Future<void> _menu(BuildContext context, WidgetRef ref) async {
    final mac = ref.read(macServerClientProvider);
    final box = context.findRenderObject()! as RenderBox;
    final at = box.localToGlobal(box.size.bottomRight(Offset.zero));
    final choice = await showShopMenu(context, at, [
      if (folder.online) const ShopMenuItem('finder', 'Show in Finder'),
      if (folder.online &&
          folder.denied == null &&
          ref.read(macServerProvider)?.state == 'running')
        const ShopMenuItem('scan', 'Scan This Folder'),
      const ShopMenuItem('remove', 'Remove…'),
    ]);
    if (choice == 'finder') await mac.revealInFinder(folder.path);
    if (choice == 'scan' && context.mounted) {
      await scanFolder(
          context, ProviderScope.containerOf(context), folder.path);
    }
    if (choice == 'remove' && context.mounted) await _remove(context, mac);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    final f = folder;
    // 0 says nothing: a folder reached by another path counts none.
    final n = ref.watch(
        allSeriesProvider.select((all) => seriesInFolder(all, f.path)));
    final canSay =
        ref.watch(macScanProvider.select((s) => s.value?.saysWhy ?? false));
    final empty = canSay && f.online && f.denied == null && (f.hasComics == false || n == 0);
    final state = [
      if (n > 0) '${thousands(n)} series',
      if (f.denied != null)
        "can't be read"
      else if (f.hasComics == false)
        'no comics found',
      if (f.denied == null) f.online ? 'online' : 'offline',
    ].join(', ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(children: [
        Icon(f.online ? Icons.folder_outlined : Icons.folder_off_outlined,
            size: 17, color: c.t2),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PathText(f.path,
                  style: TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600, color: c.tx)),
              Wrap(spacing: 8, children: [
                Text(state[0].toUpperCase() + state.substring(1),
                    style: TextStyle(fontSize: 12, color: c.t2)),
                if (!f.writable && f.denied == null)
                  ShopLink('Read-only',
                      tooltip: 'What this means',
                      onTap: () => tellShop(context,
                          title: 'This folder is read-only',
                          body: readOnlyNote)),
                if (empty)
                  ShopLink('Why?',
                      tooltip: 'Why no series from this folder are listed',
                      onTap: () => showWhyNotListed(context, f.path)),
              ]),
            ],
          ),
        ),
        Builder(
          builder: (context) => IconButton(
            tooltip: 'Options for ${f.path}',
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.more_horiz_rounded, size: 17, color: c.t2),
            onPressed: () => _menu(context, ref),
          ),
        ),
      ]),
    );
  }
}

/// The comic someone was last reading, here or on an iPad.
class _Continue extends ConsumerWidget {
  const _Continue();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final last = ref.watch(continueProvider).value;
    if (last == null) return const SizedBox.shrink();
    final c = ShopColors.watch(ref, context);
    final (:series, :issue) = last;
    final page = (issue.currentPage ?? 0) + 1, pages = issue.totalPages ?? 0;
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: ShopCard(
        child: Row(children: [
          SizedBox(
            height: 96,
            width: 64,
            child: ExcludeSemantics(
                child: ShelfCover(url: ref.watch(issueCoverUrlProvider(issue.id)))),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Keep reading', style: TextStyle(fontSize: 13, color: c.t2)),
                const SizedBox(height: 3),
                ShopHeading(issue.nameIn(series.name)),
                const SizedBox(height: 3),
                Text(pages < page ? 'Page $page' : 'Page $page of $pages',
                    style: TextStyle(fontSize: 13, color: c.t2)),
              ],
            ),
          ),
          const SizedBox(width: 16),
          ShopButton('Continue',
              primary: true,
              height: 30,
              onPressed: () => openSeriesIssue(context, series, issue)),
        ]),
      ),
    );
  }
}

/// The newest series, on a shelf at the bottom of the page.
class _JustIn extends ConsumerWidget {
  final double width;
  const _JustIn({required this.width});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final justIn = ref.watch(justInProvider);
    if (justIn.isEmpty) return const SizedBox.shrink();
    final fit = shelfFit(width - 2 * shelfInset, target: 72, gap: 14);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 18),
        Row(children: [
          const Expanded(child: ShopHeading('Just in')),
          ShopLink('See All', tooltip: 'Every series, newest first', onTap: () {
            showSeries(ref);
            ref.read(libraryFilterProvider.notifier)
              ..setSort('recent')
              ..setOrder('desc');
          }),
        ]),
        const SizedBox(height: 10),
        // One shelf of them: it doesn't scroll by itself.
        CustomScrollView(
          shrinkWrap: true,
          primary: false,
          physics: const NeverScrollableScrollPhysics(),
          clipBehavior: Clip.none,
          slivers: [
            ShelfGrid(
              target: 72,
              gap: 14,
              rowGap: 0,
              labelled: false,
              itemCount: math.min(fit.count, justIn.length),
              itemBuilder: (_, i) => SeriesOnShelf(
                  key: ValueKey('just-in-${justIn[i].series.id}'),
                  series: justIn[i].series,
                  news: justIn[i].news,
                  labelled: false),
            ),
          ],
        ),
      ],
    );
  }
}
