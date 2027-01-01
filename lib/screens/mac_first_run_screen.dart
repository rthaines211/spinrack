import 'dart:async';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../config/app_theme.dart';
import '../config/comic_style.dart';
import '../config/flavor.dart';
import '../config/shop_colors.dart';
import '../config/shop_theme.dart';
import '../providers/accent_provider.dart';
import '../providers/connected_devices_provider.dart';
import '../providers/library_provider.dart';
import '../providers/local_import_provider.dart' show sampleComicCredit;
import '../providers/mac_first_run_provider.dart';
import '../providers/mac_library_provider.dart';
import '../providers/mac_server_provider.dart';
import '../providers/mirror_provider.dart';
import '../providers/providers.dart' show sharedPrefsProvider;
import '../providers/scan_status_provider.dart';
import '../providers/source_provider.dart';
import '../services/mac_sample.dart';
import '../services/mac_server.dart';
import '../services/scan_time.dart';
import '../widgets/comicvine_key_dialog.dart';
import '../widgets/connect_device.dart';
import '../widgets/cut_text.dart';
import '../widgets/drawn_steps.dart';
import '../widgets/first_run_parts.dart';
import '../widgets/folder_drop.dart';
import '../widgets/get_spinrack.dart';
import '../widgets/lcs_mark.dart';
import '../widgets/mac_actions.dart';
import '../widgets/network_help.dart';
import '../widgets/no_comics_found.dart';
import '../widgets/series_shelves.dart' show seriesShelfLine;
import '../widgets/server_problem.dart';
import '../widgets/shelf_grid.dart';
import '../widgets/shop_dialog.dart';
import '../widgets/shop_parts.dart';

/// The Mac's first launch: what LCS is, comics folders, the first scan, pairing
/// an iPad, an optional ComicVine key, and where LCS is afterwards. One that was
/// quit goes on where it was.
class MacFirstRunScreen extends ConsumerStatefulWidget {
  const MacFirstRunScreen({super.key});

  @override
  ConsumerState<MacFirstRunScreen> createState() => _MacFirstRunScreenState();
}

/// What was typed and chosen on the steps, so that Back and Continue lose none
/// of it.
class _Kept {
  String key = '';

  /// Whether LCS starts at login; null until the checkbox is touched.
  bool? launchAtLogin;

  /// macOS didn't let LCS start at login.
  bool loginRefused = false;

  /// Whether they have SpinRack; null until they say.
  bool? hasApp;
}

class _MacFirstRunScreenState extends ConsumerState<MacFirstRunScreen> {
  late var _step = ref.read(macFirstRunProvider.notifier).step;
  final _kept = _Kept();

  /// The numbered steps are the ones between the welcome and the last page.
  static final _steps = MacFirstRunStep.ready.index - 1;

  @override
  void initState() {
    super.initState();
    ReadyCardNotifier.expect(ref.read(sharedPrefsProvider));
  }

  void _go(int by) {
    // The button that was pressed is gone, or does something else now.
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _step = MacFirstRunStep.values[_step.index + by]);
    final firstRun = ref.read(macFirstRunProvider.notifier);
    _step == MacFirstRunStep.ready
        ? firstRun.markDone()
        : firstRun.saveStep(_step);
  }

  void _next() => _go(1);
  void _back() => _go(-1);

  @override
  Widget build(BuildContext context) {
    final accent = ref.watch(accentProvider).value ?? AppTheme.accent;
    final c = ShopColors.watch(ref, context);
    final numbered =
        _step != MacFirstRunStep.welcome && _step != MacFirstRunStep.ready;
    final place = 'Step ${_step.index} of $_steps';
    final body = switch (_step) {
      MacFirstRunStep.welcome => _WelcomeStep(onContinue: _next),
      MacFirstRunStep.folders =>
        _FoldersStep(place: place, onContinue: _next, onBack: _back),
      MacFirstRunStep.scan =>
        _ScanStep(place: place, onContinue: _next, onBack: _back),
      MacFirstRunStep.ipad => _IpadStep(
          place: place, kept: _kept, onContinue: _next, onBack: _back),
      MacFirstRunStep.metadata => _MetadataStep(
          place: place, kept: _kept, onContinue: _next, onBack: _back),
      MacFirstRunStep.ready => _ReadyStep(kept: _kept, onBack: _back),
    };
    return Theme(
      data: shopTheme(Theme.of(context), c),
      child: Scaffold(
        backgroundColor: c.bg,
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 700),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(30, 24, 30, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    const LcsMark(
                        size: 28, background: Color(0xFF1B1720), radius: 7),
                    const SizedBox(width: 10),
                    Text(wordmarkText,
                        style: AppTheme.wordmarkStyle(
                          ComicTokens.watch(ref, context, accent),
                          fontSize: 18,
                        ).copyWith(color: c.tx)),
                    const Spacer(),
                    if (numbered)
                      FirstRunProgress(step: _step.index, steps: _steps),
                  ]),
                  const SizedBox(height: 22),
                  Expanded(child: body),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WelcomeStep extends StatelessWidget {
  final VoidCallback onContinue;
  const _WelcomeStep({required this.onContinue});

  @override
  Widget build(BuildContext context) => FirstRunPage(
        title: "Read your Mac's comics on your iPad or iPhone",
        line: 'LCS is a free app that sends the comics on this Mac to them over '
            'your own Wi-Fi.',
        body: const FirstRunPicture(),
        note: 'It takes about ten minutes.',
        main: (label: 'Get Started', onPressed: onContinue),
      );
}

class _FoldersStep extends ConsumerStatefulWidget {
  /// How long the folders are looked through before anyone may go on without
  /// the answer: a big network share can take minutes.
  static const checkFor = Duration(seconds: 10);

  final String place;
  final VoidCallback onContinue, onBack;
  const _FoldersStep(
      {required this.place, required this.onContinue, required this.onBack});

  @override
  ConsumerState<_FoldersStep> createState() => _FoldersStepState();
}

class _FoldersStepState extends ConsumerState<_FoldersStep> {
  /// Running while a folder is being looked through.
  Timer? _checking;
  bool _slow = false;

  static bool _isChecking(MacFolder f) => f.online && f.denied == null && f.hasComics == null;

  void _watchChecks(MacServerStatus? s) {
    if (s?.folders.any(_isChecking) ?? false) {
      _checking ??= Timer(_FoldersStep.checkFor, () {
        if (mounted) setState(() => _slow = true);
      });
    } else {
      _checking?.cancel();
      _checking = null;
      _slow = false;
    }
  }

  @override
  void initState() {
    super.initState();
    _watchChecks(ref.read(macServerProvider));
    ref.listenManual(
        macServerProvider, (_, s) => setState(() => _watchChecks(s)));
  }

  @override
  void dispose() {
    _checking?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final folders = ref.watch(macServerProvider)?.folders ?? const <MacFolder>[];
    final server = ref.read(macServerClientProvider);
    final ready = folders.any((f) => f.online && f.hasComics == true);
    // Why Continue is dimmed, or what Continue Anyway skips.
    final hint = ready || folders.isEmpty
        ? null
        : _slow
            ? 'Still looking for comics. A large folder on a network can take '
                'a while. You can go on, and $appName keeps looking.'
            : folders.any(_isChecking)
                ? null
                : folders.any((f) => !f.online)
                    ? "Connect the folder that isn't connected, or add another "
                        'one, to continue.'
                    : folders.any((f) => f.denied != null)
                        ? "Let LCS read the folder it can't open, or add "
                            'another one, to continue.'
                        : 'None of these folders has comics yet. Add another folder to continue.';
    return FolderDrop(
      child: FirstRunPage(
        place: widget.place,
        title: 'Choose your comics folders',
        line: 'LCS finds every comic in them, however deep. If macOS asks '
            'whether LCS may read a folder, choose Allow.',
        body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const _AddCard(),
          const SizedBox(height: 10),
          for (final f in folders)
            _FolderRow(
                key: ValueKey(f.path),
                folder: f,
                onRetry: server.retry,
                onAllow: () => server.openSettings(MacSettingsPane.folders),
                onShow: () => server.revealInFinder(f.path),
                onRemove: () => server.removeFolder(f.path)),
          // Under the folders: above them they would push one out of sight.
          FirstRunWay(
            icon: Icons.dns_outlined,
            title: 'Comics on a NAS or another computer?',
            line: 'Three short steps connect it to this Mac.',
            label: 'Show Me How',
            onPressed: () => showNetworkHelp(context),
          ),
          _Sample(onAdded: widget.onContinue),
          const _Moving(),
        ]),
        note: hint,
        main: (
          label: _slow && !ready ? 'Continue Anyway' : 'Continue',
          onPressed: ready || _slow ? widget.onContinue : null
        ),
        onBack: widget.onBack,
      ),
    );
  }
}

/// Where folders are dropped, or picked, and what happens to them.
class _AddCard extends ConsumerWidget {
  const _AddCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    return ShopCard(
      child: Row(children: [
        Icon(Icons.create_new_folder_outlined, size: 44, color: c.accent),
        const SizedBox(width: 16),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Drag folders here from Finder, or choose them.',
                style: TextStyle(
                    fontSize: 14, fontWeight: FontWeight.w600, color: c.tx)),
            const SizedBox(height: 10),
            ShopButton('Add Folder…',
                height: 32,
                primary: ref.watch(macServerProvider)?.folders.isEmpty ?? true,
                onPressed: () => addComicsFolder(context)),
            const SizedBox(height: 9),
            Text(folderPromise,
                style: TextStyle(fontSize: 12, height: 1.35, color: c.t2)),
          ]),
        ),
      ]),
    );
  }
}

/// What becomes of the comics, under Add Folder…. As the privacy text says it.
const folderPromise =
    'Your comics stay on this Mac and the devices you connect. Nothing is '
    'uploaded.';

/// For someone whose comics aren't at hand: one to try LCS with.
class _Sample extends ConsumerStatefulWidget {
  final VoidCallback onAdded;
  const _Sample({required this.onAdded});

  @override
  ConsumerState<_Sample> createState() => _SampleState();
}

class _SampleState extends ConsumerState<_Sample> {
  bool _busy = false;
  String? _said;

  Future<void> _add() async {
    setState(() {
      _busy = true;
      _said = null;
    });
    try {
      final folder = await ref.read(macSampleProvider)();
      final there = ref
              .read(macServerProvider)
              ?.folders
              .any((f) => f.online && f.path == folder) ??
          false;
      if (!mounted) return;
      if (there || await addComicsFolder(context, paths: [folder])) {
        if (mounted) widget.onAdded();
        return;
      }
    } catch (e) {
      debugPrint('first run sample: $e');
      _said = "The sample couldn't be added. Try again.";
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => FirstRunWay(
        icon: Icons.auto_stories_outlined,
        title: 'No comics at hand?',
        line: 'Start with a free one: $sampleComicCredit.',
        label: _busy ? 'Adding…' : 'Add a Sample Comic',
        said: _said,
        onPressed: _busy ? null : _add,
      );
}

/// For someone who had LCS on another Mac: its backup brings the library along.
class _Moving extends ConsumerStatefulWidget {
  const _Moving();

  @override
  ConsumerState<_Moving> createState() => _MovingState();
}

class _MovingState extends ConsumerState<_Moving> {
  bool _busy = false;
  String? _said;

  Future<void> _open() async {
    setState(() {
      _busy = true;
      _said = null;
    });
    String? said;
    // Read now: the step can be gone before the answer.
    final prefs = ref.read(sharedPrefsProvider);
    try {
      said = await ref
          .read(macServerClientProvider)
          .restoreBackup(keepPlaces: true);
      // The server scans by itself only while its library is empty, and this
      // one isn't any more: with no folders scanned yet, LCS asks for one.
      if (said != null) {
        await prefs.setStringList(macScannedFoldersPref, const []);
      }
    } catch (e) {
      debugPrint('first run backup: $e');
      said = (e is PlatformException ? e.message : null) ??
          "The backup couldn't be opened. Try again.";
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _said = said;
    });
  }

  @override
  Widget build(BuildContext context) => FirstRunWay(
        icon: Icons.move_down_rounded,
        title: 'Moving from another Mac?',
        line: 'There, use Settings → Advanced → Back Up Now.',
        label: _busy ? 'Opening…' : 'Open Backup…',
        said: _said,
        onPressed: _busy ? null : _open,
      );
}

class _FolderRow extends ConsumerStatefulWidget {
  final MacFolder folder;
  final Future<void> Function() onRetry;
  final VoidCallback onAllow, onShow, onRemove;
  const _FolderRow(
      {super.key,
      required this.folder,
      required this.onRetry,
      required this.onAllow,
      required this.onShow,
      required this.onRemove});

  @override
  ConsumerState<_FolderRow> createState() => _FolderRowState();
}

class _FolderRowState extends ConsumerState<_FolderRow> {
  /// Whether Try Again found it still away.
  bool _tried = false;

  Future<void> _retry() async {
    await widget.onRetry();
    if (mounted) setState(() => _tried = true);
  }

  @override
  Widget build(BuildContext context) {
    final folder = widget.folder;
    final c = ShopColors.watch(ref, context);
    final name = folder.path.split('/').where((p) => p.isNotEmpty).lastOrNull ?? folder.path;
    Widget pill(String text) => Container(
          margin: const EdgeInsets.only(left: 8),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: c.well,
            borderRadius: BorderRadius.circular(5),
          ),
          child: Text(text, style: TextStyle(fontSize: 11, color: c.t2)),
        );
    final denied = folder.online ? folderDenied(folder) : null;
    final status = !folder.online
        ? 'Not connected'
        : denied != null
        ? "Can't be read"
        : folder.hasComics == null
            ? 'Checking…'
            : null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: ShopCard(
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      child: Row(children: [
        Icon(Icons.folder_outlined, size: 20, color: c.t2),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Flexible(
                  child: CutText(name,
                      style: TextStyle(
                          fontSize: 14, fontWeight: FontWeight.w600, color: c.tx)),
                ),
                if (!folder.writable && denied == null)
                  Tooltip(message: readOnlyNote, child: pill('read-only')),
                if (status != null) pill(status),
              ]),
              const SizedBox(height: 2),
              CutText(folder.path,
                  style: TextStyle(fontSize: 12, color: c.t2)),
              if (!folder.online)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                      '${_tried ? "It still isn't connected. " : ''}Plug in the '
                      'drive, or open the share in Finder, then try again.',
                      style: TextStyle(fontSize: 12, color: c.t2)),
                )
              else if (denied != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('${denied.title}. ${denied.line}',
                      style: TextStyle(fontSize: 12, height: 1.35, color: c.t2)),
                )
              else if (folder.loose)
                _Loose(folder: folder)
              else if (folder.hasComics == false)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(children: [
                    Icon(Icons.warning_amber_rounded, size: 14, color: c.t2),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                          'No comics found in this folder or its subfolders. '
                          '$noComicsLine',
                          style: TextStyle(
                              fontSize: 12, height: 1.35, color: c.t2)),
                    ),
                  ]),
                ),
            ],
          ),
        ),
        if (!folder.online) ...[
          const SizedBox(width: 12),
          ShopButton('Try Again', onPressed: _retry),
        ] else if (denied != null) ...[
          const SizedBox(width: 12),
          denied.kind == ServerProblemKind.permissions
              ? ShopButton('Show in Finder', onPressed: widget.onShow)
              : ShopButton('Open Settings', onPressed: widget.onAllow),
        ],
        IconButton(
          tooltip: 'Remove $name',
          icon: Icon(Icons.close, size: 16, color: c.t2),
          onPressed: widget.onRemove,
        ),
      ]),
      ),
    );
  }
}

/// A folder with comics and no folders in it: often one series, picked where
/// the library was meant.
class _Loose extends ConsumerWidget {
  final MacFolder folder;
  const _Loose({required this.folder});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final above = folder.above;
    final small = TextStyle(
        fontSize: 12, height: 1.35, color: ShopColors.watch(ref, context).t2);
    final name = above?.split('/').last;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
            name == null
                ? 'Only comics in here, no folders. $appName sorts them into '
                    'series by their names.'
                : 'Only comics in here, no folders. Is this just one of your '
                    'series? Then use the folder around it.',
            style: small),
        if (name != null) ...[
          const SizedBox(height: 8),
          ShopButton('Use “$name” Instead', onPressed: () async {
            try {
              await ref
                  .read(macServerClientProvider)
                  .useFolderAbove(folder.path);
            } on PlatformException catch (e) {
              if (!context.mounted) return;
              await tellShop(context,
                  title: "Couldn't add the folder",
                  body: e.message ?? "The Mac didn't say why. Try again.");
            }
          }),
        ],
      ]),
    );
  }
}

/// 1700 → "1,700".
String _thousands(int n) => n.toString().replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');

class _ScanStep extends ConsumerStatefulWidget {
  /// How long a server that is up must have found nothing before
  /// [noComicsLine] shows: a new scan takes a moment to be reported.
  static const emptyAfter = Duration(seconds: 8);

  /// How often VoiceOver hears how far the scan is.
  static const sayEvery = Duration(seconds: 15);

  final String place;
  final VoidCallback onContinue, onBack;
  const _ScanStep(
      {required this.place, required this.onContinue, required this.onBack});

  @override
  ConsumerState<_ScanStep> createState() => _ScanStepState();
}

class _ScanStepState extends ConsumerState<_ScanStep> {
  DateTime? _lastSync;

  /// Pulls what came within 5 s of the last pull: the scan's last series.
  Timer? _nextSync;

  /// Running while the server is up and has found nothing.
  Timer? _emptyTimer;
  bool _empty = false;

  final _time = ScanTimer();
  String? _left;

  void _watchTime(MacServerStatus? s) {
    if (s?.state != 'scanning') {
      _left = null;
      return _time.reset();
    }
    _left = _time.left(scanned: s!.scanned, total: s.total, now: clock.now());
  }

  /// The line as it was last read out, and when.
  String? _said;
  DateTime? _saidAt;

  /// [line] for VoiceOver: while the scan [counts] on, a new one now and then.
  String _spoken(String line, bool counts) {
    final at = _saidAt;
    if (!counts ||
        _said == null ||
        at == null ||
        clock.now().difference(at).abs() >= _ScanStep.sayEvery) {
      _said = line;
      _saidAt = counts ? clock.now() : null;
    }
    return _said!;
  }

  void _watchEmpty(MacServerStatus? s) {
    if (s?.state != 'running' || s!.scanned > 0 || s.total > 0) {
      _emptyTimer?.cancel();
      _emptyTimer = null;
      if (_empty) setState(() => _empty = false);
    } else {
      _emptyTimer ??= Timer(_ScanStep.emptyAfter, () {
        if (mounted) setState(() => _empty = true);
      });
    }
  }

  /// What keeps the server from starting; empty while it's up or on its way.
  List<ServerProblem> _whyNot(MacServerStatus? s) {
    if (s == null || s.isUp) return const [];
    final problems = serverProblems(s, 0);
    if (problems.isNotEmpty || s.state != 'stopped') return problems;
    // Stopped from the menu bar.
    return [
      ServerProblem(ServerProblemKind.other,
          s.detail.isEmpty ? 'The server is stopped' : s.detail)
    ];
  }

  @override
  void dispose() {
    _emptyTimer?.cancel();
    _nextSync?.cancel();
    super.dispose();
  }

  static const _between = Duration(seconds: 5);

  void _sync() {
    _nextSync = null;
    _lastSync = clock.now();
    // A failed pull just waits for the next status push.
    ref.read(syncEngineProvider)?.sync().catchError((Object _) {});
  }

  @override
  void initState() {
    super.initState();
    _watchEmpty(ref.read(macServerProvider));
    _watchTime(ref.read(macServerProvider));
    // Pull what the scan has found so far, at most every 5 s, so covers
    // fill in as they're found.
    ref.listenManual(macServerProvider, (_, s) {
      _watchEmpty(s);
      setState(() => _watchTime(s));
      if (_nextSync != null) return;
      final last = _lastSync;
      // abs: the clock may be set back meanwhile.
      final since =
          last == null ? _between : clock.now().difference(last).abs();
      if (since >= _between) {
        _sync();
      } else {
        _nextSync = Timer(_between - since, _sync);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(macServerProvider);
    final problems = _whyNot(s);
    // Scan Again's: nothing else on this page takes what it found, and left
    // done it would keep the Library waiting for it.
    ref.listen(scanStatusProvider.select((s) => s.phase), (_, phase) {
      if (phase != ScanPhase.done) return;
      _sync();
      ref.read(scanStatusProvider.notifier).dismiss();
    });
    final series = [...?ref.watch(libraryProvider).value]
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final covers = ref.watch(coversDirProvider);
    final baseUrl = ref.watch(activeSourceProvider.select((s) => s.baseUrl));
    final c = ShopColors.watch(ref, context);
    // The scan that ran is over; why, if it stopped early.
    final scanning = s?.state == 'scanning' ||
        ref.watch(scanStatusProvider.select((s) => s.phase)) ==
            ScanPhase.scanning;
    final failed = problems.isEmpty && !scanning
        ? ref.watch(macScanProvider).value?.lastScanError ?? ''
        : '';
    // The server counts series folders, not issues.
    final counted = s == null
        ? 0
        : s.scanned > 0 || scanning
            ? s.scanned
            : s.total;
    final n = counted > 0 ? counted : (scanning ? 0 : series.length);
    final found = '${_thousands(n)} series';
    final (String title, String line) = problems.isNotEmpty
        ? (
            "The server isn't running",
            n > 0
                ? 'LCS found $found so far. It goes on once its server runs '
                    'again.'
                : 'LCS can look for your comics once its server is running.'
          )
        : s == null || !s.isUp
            ? ('Looking for your comics', 'Starting the server…')
            : failed.isNotEmpty
                ? ('The scan stopped early', 'LCS found $found before it stopped.')
                : scanning
                    ? (
                        'Looking for your comics',
                        s.total > 0
                            ? [
                                'Found ${_thousands(n)} of about '
                                    '${_thousands(s.total)} series.',
                                if (_left case final left?) '$left.',
                              ].join(' ')
                            : n > 0
                                ? 'Found $found so far.'
                                : 'Reading your folders…'
                      )
                    : n > 0
                        ? ('Your comics are in', 'LCS found $found.')
                        : _empty
                            ? (
                                'Nothing to read yet',
                                'Go back to add another folder, or look at this '
                                    'one.'
                              )
                            : ('Looking for your comics', 'Reading your folders…');
    final counts = scanning && problems.isEmpty && failed.isEmpty;
    return FirstRunPage(
      place: widget.place,
      title: title,
      line: line,
      spoken: _spoken(line, counts),
      scrolls: true,
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (counts && s!.total > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            // The line says it.
            child: ExcludeSemantics(
              child: LinearProgressIndicator(
                value: (s.scanned / s.total).clamp(0, 1),
                minHeight: 8,
                borderRadius: BorderRadius.circular(4),
                color: c.accent,
                backgroundColor: c.well,
              ),
            ),
          ),
        for (final p in problems)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: ServerProblemRow(problem: p, tryAgain: true),
          ),
        if (failed.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: ServerProblemRow(
                problem: ServerProblem(
                    ServerProblemKind.scan, "The scan didn't finish",
                    line: failed)),
          ),
        if (_empty && series.isEmpty && failed.isEmpty)
          const Expanded(child: NoComicsFound(addFolder: false))
        else
          Expanded(
            child: CustomScrollView(slivers: [
              ShelfGrid(
                target: 98,
                gap: 18,
                rowGap: 18,
                itemCount: series.length.clamp(0, 60),
                // To look at only: nothing opens before the last step.
                itemBuilder: (_, i) => ExcludeFocus(
                  key: ValueKey(series[i].id),
                  child: IgnorePointer(
                    child: ShelfItem(
                      title: series[i].name,
                      line: seriesShelfLine(series[i]),
                      semanticLabel: series[i].name,
                      onOpen: () {},
                      cover: ShelfCover(
                        file: covers == null
                            ? null
                            : FileImage(
                                File(p.join(covers, '${series[i].id}.jpg'))),
                        url: series[i].coverUrl.isEmpty
                            ? ''
                            : '$baseUrl${series[i].coverUrl}',
                      ),
                    ),
                  ),
                ),
              ),
            ]),
          ),
      ]),
      note: counts ? 'You can go on. LCS keeps looking.' : null,
      main: (label: 'Continue', onPressed: widget.onContinue),
      onBack: widget.onBack,
    );
  }
}

class _IpadStep extends ConsumerStatefulWidget {
  final String place;
  final _Kept kept;
  final VoidCallback onContinue, onBack;
  const _IpadStep(
      {required this.place,
      required this.kept,
      required this.onContinue,
      required this.onBack});

  @override
  ConsumerState<_IpadStep> createState() => _IpadStepState();
}

class _IpadStepState extends ConsumerState<_IpadStep> {
  /// A device seen since just before this step opened is connected now; one
  /// from an earlier setup may not get in any more.
  final _since = clock.now().subtract(const Duration(minutes: 5));

  void _answer(bool has) => setState(() => widget.kept.hasApp = has);

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(macServerProvider);
    final device = ref
        .watch(connectedDevicesProvider)
        ?.where((d) => d.lastSeen.isAfter(_since))
        .firstOrNull;
    final hasApp = device != null ? true : widget.kept.hasApp;
    final (String title, String line) = device != null
        ? (
            'Connected',
            '${device.named ? 'Your ${device.shownName}' : 'SpinRack'} can '
                'read the comics on this Mac.'
          )
        : switch (hasApp) {
            null => (
                'Read on your iPad or iPhone',
                'SpinRack is the app that shows these comics there.'
              ),
            false => (
                'Get SpinRack',
                "It's free. Once it's on your device, you connect it here."
              ),
            true => (
                'Connect your iPad or iPhone',
                'Both connect the same way.'
              ),
          };
    return FirstRunPage(
      place: widget.place,
      title: title,
      line: line,
      body: switch (hasApp) {
        null => _HaveSpinRack(onAnswer: _answer),
        false =>
          GetSpinRack(back: 'I Have It Now', onBack: () => _answer(true)),
        true when s != null => ConnectDevice(status: s),
        _ => const SizedBox.shrink(),
      },
      note: device == null
          ? 'You can also do this later, on the Server page.'
          : 'Another device connects the same way.',
      main: (label: 'Continue', onPressed: widget.onContinue),
      // The answer first: it's a page of its own to whoever gave it.
      onBack: device == null && hasApp != null
          ? () => setState(() => widget.kept.hasApp = null)
          : widget.onBack,
    );
  }
}

/// "Do you have SpinRack?", as two cards. Both ways end at the scan code.
class _HaveSpinRack extends ConsumerWidget {
  final ValueChanged<bool> onAnswer;
  const _HaveSpinRack({required this.onAnswer});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    Widget card(IconData icon, String title, String line, bool answer) =>
        Expanded(
          child: OutlinedButton(
            onPressed: () => onAnswer(answer),
            style: OutlinedButton.styleFrom(
              backgroundColor: c.card,
              foregroundColor: c.tx,
              side: BorderSide(color: c.buttonBorder),
              padding: const EdgeInsets.all(20),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppTheme.r12)),
            ),
            child: Column(children: [
              Icon(icon, size: 40, color: c.accent),
              const SizedBox(height: 12),
              Text(title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w600, color: c.tx)),
              const SizedBox(height: 4),
              Text(line,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: c.t2)),
            ]),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const ShopHeading('Do you have it yet?'),
      const SizedBox(height: 12),
      IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          card(Icons.qr_code_2_rounded, 'Yes, connect it',
              'Shows your scan code', true),
          const SizedBox(width: 14),
          card(Icons.tablet_mac_rounded, 'Not yet', 'Shows where to get it',
              false),
        ]),
      ),
    ]);
  }
}

class _MetadataStep extends ConsumerStatefulWidget {
  final String place;
  final _Kept kept;
  final VoidCallback onContinue, onBack;
  const _MetadataStep(
      {required this.place,
      required this.kept,
      required this.onContinue,
      required this.onBack});

  @override
  ConsumerState<_MetadataStep> createState() => _MetadataStepState();
}

class _MetadataStepState extends ConsumerState<_MetadataStep>
    with VineKeySaver {
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    vineKey.text = widget.kept.key;
    vineKey.addListener(() => widget.kept.key = vineKey.text);
  }

  /// Ticked the first time; setup run again starts from how it is.
  bool get _launchAtLogin {
    if (widget.kept.launchAtLogin case final chosen?) return chosen;
    if (!ref.read(macFirstRunProvider.notifier).again) return true;
    final s = ref.read(macServerProvider);
    return s != null && (s.launchAtLogin || s.loginNeedsApproval);
  }

  /// Applies the login checkbox and goes on. macOS can refuse the login
  /// item; that mustn't keep anyone here: the last page says how to do it.
  Future<void> _finish() async {
    setState(() => _saving = true);
    final on = _launchAtLogin;
    widget.kept.loginRefused = false;
    try {
      await ref.read(macServerClientProvider).setLaunchAtLogin(on);
    } catch (e) {
      widget.kept.loginRefused = on;
      debugPrint('MacFirstRun: setting launch at login failed: $e');
    }
    if (mounted) widget.onContinue();
  }

  Future<void> _save() async {
    if (!await saveVineKey()) return;
    widget.kept.key = '';
    await _finish();
  }

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    final busy = _saving || vineBusy;
    final typed = vineKey.text.trim().isNotEmpty;
    final hasKey = ref.watch(macHasKeyProvider).value ?? false;
    final skip = hasKey ? 'Continue' : 'Skip';
    return FirstRunPage(
      place: widget.place,
      title: 'Who made your comics?',
      line: hasKey
          ? 'LCS has your code and looks this up for you. Paste another one to '
              'change it.'
          : 'LCS can fill in the publisher, the years, the writers and the '
              'artists of your series. It takes a free code from ComicVine, a '
              'website about comics.',
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        VineKeySteps(
          field: ShopField(
            controller: vineKey,
            enabled: !busy,
            autofocus: true,
            hint: 'Paste your code here',
            semanticLabel: 'ComicVine code',
            onChanged: (_) => setState(() => vineError = null),
            onSubmitted: (_) => busy
                ? null
                : typed
                    ? _save()
                    : _finish(),
          ),
        ),
        if (vineError case final error?)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Semantics(
              liveRegion: true,
              child: Text(error,
                  style: TextStyle(
                      fontSize: 13, height: 1.4, color: shopError(c))),
            ),
          ),
      ]),
      foot: CheckboxListTile(
        value: _launchAtLogin,
        onChanged: busy
            ? null
            : (v) => setState(() => widget.kept.launchAtLogin = v!),
        controlAffinity: ListTileControlAffinity.leading,
        contentPadding: EdgeInsets.zero,
        dense: true,
        horizontalTitleGap: 6,
        title: Text('Start LCS when I log in',
            style: TextStyle(fontSize: 14, color: c.tx)),
      ),
      note: hasKey || typed ? null : 'You can do this later in Settings.',
      other: typed ? (label: skip, onPressed: busy ? null : _finish) : null,
      main: typed || vineBusy
          ? (label: vineSaveLabel, onPressed: busy ? null : _save)
          : (label: skip, onPressed: busy ? null : _finish),
      onBack: busy ? null : widget.onBack,
    );
  }
}

/// The last page: where LCS is once this window is gone.
class _ReadyStep extends ConsumerWidget {
  final _Kept kept;
  final VoidCallback onBack;
  const _ReadyStep({required this.kept, required this.onBack});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    final s = ref.watch(macServerProvider);
    final waits = s?.loginNeedsApproval ?? false;
    final refused = kept.loginRefused && !(s?.launchAtLogin ?? false);
    Widget point(Widget mark, String title, String line, [Widget? button]) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: ShopCard(
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 36, child: Center(child: mark)),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: c.tx)),
                      const SizedBox(height: 3),
                      Text(line,
                          style: TextStyle(
                              fontSize: 13, height: 1.4, color: c.t2)),
                      if (button != null) ...[
                        const SizedBox(height: 10),
                        button,
                      ],
                    ]),
              ),
            ]),
          ),
        );
    return FirstRunPage(
      title: "You're ready",
      line: 'You can close this window. Your devices can still read.',
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        point(
            LcsMark(size: 28, color: c.tx, door: c.card),
            'LCS lives in the menu bar',
            'Look for the little house at the top right of your screen. Click it '
                'to open LCS, add a folder or stop the server.'),
        point(
            Icon(Icons.wifi_rounded, size: 26, color: c.accent),
            'It keeps serving your comics',
            'Your devices can read while this Mac is awake, until you choose '
                'Quit LCS.'),
        if (waits || refused)
          point(
              Icon(Icons.lock_outline_rounded, size: 26, color: c.accent),
              waits
                  ? 'Allow LCS to start when you log in'
                  : "macOS didn't let LCS start when you log in",
              waits
                  ? 'macOS is waiting for you. Turn on LCS under Open at Login '
                      'or Allow in the Background.'
                  : 'In Login Items, press + under Open at Login and choose '
                      'LCS.',
              ShopButton('Open Login Items',
                  onPressed: () => ref
                      .read(macServerClientProvider)
                      .openSettings(MacSettingsPane.login))),
      ]),
      other: (
        label: 'Close Window',
        onPressed: () {
          final mac = ref.read(macServerClientProvider);
          ref.read(macFirstRunProvider.notifier).finish();
          mac.closeWindow();
        }
      ),
      main: (
        label: 'Start Reading',
        onPressed: () {
          showSeries(ref);
          ref.read(macFirstRunProvider.notifier).finish();
        }
      ),
      onBack: onBack,
    );
  }
}
