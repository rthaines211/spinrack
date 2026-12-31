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
import '../config/scheme.dart';
import '../config/shop_colors.dart';
import '../config/shop_theme.dart';
import '../providers/accent_provider.dart';
import '../providers/connected_devices_provider.dart';
import '../providers/library_provider.dart';
import '../providers/mac_first_run_provider.dart';
import '../providers/mac_library_provider.dart';
import '../providers/mac_server_provider.dart';
import '../providers/mirror_provider.dart';
import '../providers/providers.dart' show sharedPrefsProvider;
import '../providers/scan_status_provider.dart';
import '../providers/source_provider.dart';
import '../services/mac_server.dart';
import '../widgets/comicvine_key_dialog.dart';
import '../widgets/connect_device.dart';
import '../widgets/get_spinrack.dart';
import '../widgets/lcs_mark.dart';
import '../widgets/mac_actions.dart';
import '../widgets/match_key_form.dart' show comicVineKeyUrl;
import '../widgets/no_comics_found.dart';
import '../widgets/series_shelves.dart' show seriesShelfLine;
import '../widgets/server_problem.dart';
import '../widgets/shelf_grid.dart';
import '../widgets/shop_dialog.dart';
import '../widgets/shop_parts.dart';

/// The Mac's first launch: comics folders, the first scan, pairing an iPad,
/// an optional ComicVine key, and where LCS is afterwards. One that was quit goes on where it was.
class MacFirstRunScreen extends ConsumerStatefulWidget {
  const MacFirstRunScreen({super.key});

  @override
  ConsumerState<MacFirstRunScreen> createState() => _MacFirstRunScreenState();
}

class _MacFirstRunScreenState extends ConsumerState<MacFirstRunScreen> {
  late var _step = ref.read(macFirstRunProvider.notifier).step;

  void _next() {
    setState(() => _step = MacFirstRunStep.values[_step.index + 1]);
    final firstRun = ref.read(macFirstRunProvider.notifier);
    _step == MacFirstRunStep.ready
        ? firstRun.markDone()
        : firstRun.saveStep(_step);
  }

  @override
  Widget build(BuildContext context) {
    final accent = ref.watch(accentProvider).value ?? AppTheme.accent;
    final body = switch (_step) {
      MacFirstRunStep.folders => _FoldersStep(accent: accent, onContinue: _next),
      MacFirstRunStep.scan => _ScanStep(accent: accent, onContinue: _next),
      MacFirstRunStep.ipad => _IpadStep(accent: accent, onContinue: _next),
      MacFirstRunStep.metadata => _MetadataStep(accent: accent, onContinue: _next),
      MacFirstRunStep.ready => _ReadyStep(accent: accent),
    };
    return Theme(
      data: shopTheme(Theme.of(context), ShopColors.watch(ref, context)),
      child: Scaffold(
      backgroundColor: context.scheme.bg,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(32, 48, 32, 32),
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
                      ).copyWith(color: context.scheme.tx)),
                ]),
                const SizedBox(height: 28),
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

/// Step title and line, shared by every step.
class FirstRunHeading extends ConsumerWidget {
  final String title, line;
  const FirstRunHeading(this.title, this.line, {super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ShopHeading(title, size: 27),
          const SizedBox(height: 9),
          Text(line,
              style: TextStyle(
                  fontSize: 14,
                  height: 1.4,
                  color: ShopColors.watch(ref, context).t2)),
          const SizedBox(height: 20),
        ],
      );
}

class _FoldersStep extends ConsumerStatefulWidget {
  /// How long the folders are looked through before anyone may go on without
  /// the answer: a big network share can take minutes.
  static const checkFor = Duration(seconds: 10);

  final Color accent;
  final VoidCallback onContinue;
  const _FoldersStep({required this.accent, required this.onContinue});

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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FirstRunHeading(
          'Choose your comics folders',
          'Add each folder or network share that holds comics. $appName finds '
              'comics in folders at any depth. If macOS asks whether $appName '
              'may read a folder, choose Allow.',
        ),
        OutlinedButton.icon(
          onPressed: () => addComicsFolder(context),
          icon: const Icon(Icons.create_new_folder_outlined, size: 16),
          label: const Text('Add Folder…'),
        ),
        const SizedBox(height: 16),
        Expanded(
          child: ListView(children: [
            for (final f in folders)
              _FolderRow(
                  key: ValueKey(f.path),
                  folder: f,
                  onRetry: server.retry,
                  onAllow: () => server.openSettings(MacSettingsPane.folders),
                  onShow: () => server.revealInFinder(f.path),
                  onRemove: () => server.removeFolder(f.path)),
            // Under the folders: above them it would push one out of sight.
            const Padding(
                padding: EdgeInsets.only(top: 6), child: _Moving()),
          ]),
        ),
        if (hint != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(hint,
                style: TextStyle(fontSize: 13, color: context.scheme.t2)),
          ),
        _continue(widget.accent, ready || _slow ? widget.onContinue : null,
            _slow && !ready ? 'Continue Anyway' : 'Continue'),
      ],
    );
  }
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
    // Read now: scrolled out of sight, this row is gone before the answer.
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
  Widget build(BuildContext context) {
    final small =
        TextStyle(fontSize: 13, height: 1.4, color: context.scheme.t2);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(
        spacing: 10,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text('Moving from another Mac? There, use Settings → Advanced → '
              'Back Up Now.', style: small),
          ShopButton(_busy ? 'Opening…' : 'Open Backup…',
              onPressed: _busy ? null : _open),
        ],
      ),
      if (_said case final said?)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Semantics(liveRegion: true, child: Text(said, style: small)),
        ),
    ]);
  }
}

class _FolderRow extends StatefulWidget {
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
  State<_FolderRow> createState() => _FolderRowState();
}

class _FolderRowState extends State<_FolderRow> {
  /// Whether Try Again found it still away.
  bool _tried = false;

  Future<void> _retry() async {
    await widget.onRetry();
    if (mounted) setState(() => _tried = true);
  }

  @override
  Widget build(BuildContext context) {
    final folder = widget.folder;
    final s = context.scheme;
    final name = folder.path.split('/').where((p) => p.isNotEmpty).lastOrNull ?? folder.path;
    Widget pill(String text) => Container(
          margin: const EdgeInsets.only(left: 8),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: s.s2,
            borderRadius: BorderRadius.circular(AppTheme.r4),
          ),
          child: Text(text, style: TextStyle(fontSize: 11, color: s.t2)),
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
        Icon(Icons.folder_outlined, size: 20, color: s.t2),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Flexible(
                  child: Text(name,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 14, fontWeight: FontWeight.w600, color: s.tx)),
                ),
                if (!folder.writable && denied == null)
                  Tooltip(message: readOnlyNote, child: pill('read-only')),
                if (status != null) pill(status),
              ]),
              const SizedBox(height: 2),
              Text(folder.path,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: s.t3)),
              if (!folder.online)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                      '${_tried ? "It still isn't connected. " : ''}Plug in the '
                      'drive, or open the share in Finder, then try again.',
                      style: TextStyle(fontSize: 12, color: s.t2)),
                )
              else if (denied != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('${denied.title}. ${denied.line}',
                      style: TextStyle(fontSize: 12, height: 1.35, color: s.t2)),
                )
              else if (folder.loose)
                _Loose(folder: folder)
              else if (folder.hasComics == false)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(children: [
                    Icon(Icons.warning_amber_rounded, size: 14, color: s.t2),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text('No comics found in this folder or its subfolders',
                          style: TextStyle(fontSize: 12, color: s.t2)),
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
          tooltip: 'Remove',
          icon: Icon(Icons.close, size: 16, color: s.t3),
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
    final small = TextStyle(fontSize: 12, height: 1.35, color: context.scheme.t2);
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

Widget _continue(Color accent, VoidCallback? onPressed, [String label = 'Continue']) =>
    Align(
      alignment: Alignment.centerRight,
      child: FilledButton(
        onPressed: onPressed,
        child: Text(label),
      ),
    );

class _ScanStep extends ConsumerStatefulWidget {
  /// How long a server that is up must have found nothing before
  /// [noComicsLine] shows: a new scan takes a moment to be reported.
  static const emptyAfter = Duration(seconds: 8);


  final Color accent;
  final VoidCallback onContinue;
  const _ScanStep({required this.accent, required this.onContinue});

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
    // Pull what the scan has found so far, at most every 5 s, so covers
    // fill in as they're found.
    ref.listenManual(macServerProvider, (_, s) {
      _watchEmpty(s);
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
    final line = problems.isNotEmpty
        ? '$appName can look for your comics once its server is running.'
        : s == null || !s.isUp
        ? 'Starting the server…'
        : s.state == 'scanning' && s.total > 0
            // The server counts series folders, not issues.
            ? 'Found ${_thousands(s.scanned)} of ~${_thousands(s.total)} series'
            : 'Found ${_thousands(s.scanned > 0 ? s.scanned : s.total)} series';
    final series = [...?ref.watch(libraryProvider).value]
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final covers = ref.watch(coversDirProvider);
    final baseUrl = ref.watch(activeSourceProvider.select((s) => s.baseUrl));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FirstRunHeading(
            problems.isNotEmpty
                ? "The server isn't running"
                : 'Scanning your library',
            line),
        for (final p in problems)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: ServerProblemRow(problem: p, tryAgain: true),
          ),
        if (_empty && series.isEmpty)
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
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: Text(
                problems.isNotEmpty
                    ? ''
                    : 'The scan keeps going in the background.',
                style: TextStyle(fontSize: 13, color: context.scheme.t3)),
          ),
          _continue(widget.accent, widget.onContinue),
        ]),
      ],
    );
  }
}

class _IpadStep extends ConsumerStatefulWidget {
  final Color accent;
  final VoidCallback onContinue;
  const _IpadStep({required this.accent, required this.onContinue});

  @override
  ConsumerState<_IpadStep> createState() => _IpadStepState();
}

class _IpadStepState extends ConsumerState<_IpadStep> {
  /// A device seen since just before this step opened is connected now; one
  /// from an earlier setup may not get in any more.
  final _since = clock.now().subtract(const Duration(minutes: 5));

  /// Whether they have SpinRack; null until they say.
  bool? _hasApp;

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(macServerProvider);
    final device = ref
        .watch(connectedDevicesProvider)
        ?.where((d) => d.lastSeen.isAfter(_since))
        .firstOrNull;
    final hasApp = device != null ? true : _hasApp;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (hasApp == null)
          const FirstRunHeading('Read on your iPad',
              'SpinRack is the app that reads these comics on an iPad or iPhone.')
        else if (!hasApp)
          const FirstRunHeading('Get SpinRack',
              "It's free. Once it's on your device, you connect it here.")
        else if (device == null)
          const FirstRunHeading('Read on your iPad', scanCodeSteps)
        else
          FirstRunHeading(
              'Connected',
              '${device.named ? 'Your ${device.shownName}' : 'SpinRack'} can '
                  'read the comics on this Mac. Continue, or connect another '
                  'device.'),
        Expanded(
          child: SingleChildScrollView(
            child: switch (hasApp) {
              null => _HaveSpinRack(
                  onAnswer: (has) => setState(() => _hasApp = has)),
              false => GetSpinRack(
                  back: 'I Have It Now',
                  onBack: () => setState(() => _hasApp = true)),
              true when s != null =>
                ConnectDevice(status: s, steps: device != null),
              _ => const SizedBox.shrink(),
            },
          ),
        ),
        const SizedBox(height: 12),
        _continue(widget.accent, widget.onContinue),
      ],
    );
  }
}

/// "Do you have SpinRack?", as two cards. Both ways end at the scan code.
class _HaveSpinRack extends ConsumerWidget {
  final ValueChanged<bool> onAnswer;
  const _HaveSpinRack({required this.onAnswer});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.scheme;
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
                      fontSize: 16, fontWeight: FontWeight.w600, color: s.tx)),
              const SizedBox(height: 4),
              Text(line,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: s.t2)),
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
  final Color accent;
  final VoidCallback onContinue;
  const _MetadataStep({required this.accent, required this.onContinue});

  @override
  ConsumerState<_MetadataStep> createState() => _MetadataStepState();
}

class _MetadataStepState extends ConsumerState<_MetadataStep>
    with VineKeySaver {
  bool _saving = false;
  bool _launchAtLogin = true;

  /// Applies the login checkbox and goes on. macOS can refuse the login
  /// item; that mustn't keep anyone here, since Settings can turn it on later.
  Future<void> _finish() async {
    setState(() => _saving = true);
    try {
      await ref.read(macServerClientProvider).setLaunchAtLogin(_launchAtLogin);
    } catch (e) {
      debugPrint('MacFirstRun: setting launch at login failed: $e');
    }
    if (mounted) widget.onContinue();
  }

  Future<void> _save() async {
    if (await saveVineKey()) await _finish();
  }

  @override
  Widget build(BuildContext context) {
    final busy = _saving || vineBusy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const FirstRunHeading(
          'Metadata (optional)',
          'With a free ComicVine API key, LCS looks up what your series are '
              'and fills in publisher, years and creators.',
        ),
        Row(children: [
          Expanded(
            child: ShopField(
              controller: vineKey,
              enabled: !busy,
              hint: 'ComicVine API key',
              semanticLabel: 'ComicVine API key',
              onChanged: (_) => setState(() {}),
            ),
          ),
          const SizedBox(width: 12),
          TextButton(
            onPressed: () => ref
                .read(macServerClientProvider)
                .openUrl(comicVineKeyUrl),
            child: const Text('Get a key'),
          ),
        ]),
        if (vineError case final error?)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(error,
                style: TextStyle(
                    fontSize: 13,
                    color: shopError(ShopColors.watch(ref, context)))),
          ),
        const Spacer(),
        CheckboxListTile(
          value: _launchAtLogin,
          onChanged: busy ? null : (v) => setState(() => _launchAtLogin = v!),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
          title: const Text('Start LCS when I log in'),
        ),
        const SizedBox(height: 8),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          TextButton(
            onPressed: busy ? null : _finish,
            child: const Text('Skip'),
          ),
          const SizedBox(width: 8),
          _continue(widget.accent, !busy && canSaveVineKey ? _save : null,
              vineSaveLabel),
        ]),
      ],
    );
  }
}

/// The last page: where LCS is once this window is gone.
class _ReadyStep extends ConsumerWidget {
  final Color accent;
  const _ReadyStep({required this.accent});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.scheme;
    Widget point(Widget mark, String title, String line) => Padding(
          padding: const EdgeInsets.only(bottom: 20),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 32, child: Center(child: mark)),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: s.tx)),
                    const SizedBox(height: 3),
                    Text(line,
                        style:
                            TextStyle(fontSize: 13, height: 1.4, color: s.t2)),
                  ]),
            ),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const FirstRunHeading("You're ready",
          'You can close this window. Your devices can still read.'),
      point(
          LcsMark(size: 26, color: s.tx, door: s.bg),
          'LCS lives in the menu bar',
          'Look for the little house at the top right of your screen. Click it '
              'to open LCS, add a folder or stop the server.'),
      point(
          Icon(Icons.wifi_rounded, size: 24, color: s.t2),
          'It keeps serving your comics',
          'Closing the window changes nothing. Your devices can read while '
              'this Mac is awake, until you choose Quit LCS.'),
      if (ref.watch(macServerProvider)?.loginNeedsApproval ?? false) ...[
        point(
            Icon(Icons.lock_outline_rounded, size: 24, color: s.t2),
            'Allow LCS to start when you log in',
            'macOS is waiting for you. Turn on LCS under Open at Login or '
                'Allow in the Background.'),
        Padding(
          padding: const EdgeInsets.only(left: 46),
          child: ShopButton('Open Login Items',
              onPressed: () => ref
                  .read(macServerClientProvider)
                  .openSettings(MacSettingsPane.login)),
        ),
      ],
      const Spacer(),
      Row(mainAxisAlignment: MainAxisAlignment.end, children: [
        TextButton(
          onPressed: () {
            final mac = ref.read(macServerClientProvider);
            ref.read(macFirstRunProvider.notifier).finish();
            mac.closeWindow();
          },
          child: const Text('Close Window'),
        ),
        const SizedBox(width: 8),
        _continue(accent, () {
          showSeries(ref);
          ref.read(macFirstRunProvider.notifier).finish();
        }, 'Start Reading'),
      ]),
    ]);
  }
}
