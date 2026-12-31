import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_theme.dart';
import '../config/comic_style.dart';
import '../config/flavor.dart';
import '../config/scheme.dart';
import '../providers/accent_provider.dart';
import '../providers/connected_devices_provider.dart';
import '../providers/library_provider.dart';
import '../providers/mac_first_run_provider.dart';
import '../providers/mac_server_provider.dart';
import '../providers/mirror_provider.dart';
import '../providers/source_provider.dart';
import '../services/mac_server.dart';
import '../widgets/connect_device.dart';
import '../widgets/series_grid_tile.dart';
import '../widgets/lcs_mark.dart';
import '../widgets/match_key_form.dart' show comicVineKeyUrl;
import 'mac_server_screen.dart';

enum MacFirstRunStep { folders, scan, ipad, metadata }

/// The Mac's first launch: comics folders, the first scan, pairing an iPad
/// and an optional ComicVine key.
class MacFirstRunScreen extends ConsumerStatefulWidget {
  const MacFirstRunScreen({super.key});

  @override
  ConsumerState<MacFirstRunScreen> createState() => _MacFirstRunScreenState();
}

class _MacFirstRunScreenState extends ConsumerState<MacFirstRunScreen> {
  var _step = MacFirstRunStep.folders;

  void _next() => setState(
      () => _step = MacFirstRunStep.values[_step.index + 1]);

  @override
  Widget build(BuildContext context) {
    final accent = ref.watch(accentProvider).value ?? AppTheme.accent;
    final body = switch (_step) {
      MacFirstRunStep.folders => _FoldersStep(accent: accent, onContinue: _next),
      MacFirstRunStep.scan => _ScanStep(accent: accent, onContinue: _next),
      MacFirstRunStep.ipad => _IpadStep(accent: accent, onContinue: _next),
      MacFirstRunStep.metadata => _MetadataStep(accent: accent),
    };
    return Scaffold(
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
    );
  }
}

/// Step title and line, shared by every step.
class FirstRunHeading extends StatelessWidget {
  final String title, line;
  const FirstRunHeading(this.title, this.line, {super.key});

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: TextStyle(
                  fontSize: 24, fontWeight: FontWeight.w600, color: context.scheme.tx)),
          const SizedBox(height: 8),
          Text(line, style: TextStyle(fontSize: 14, color: context.scheme.t2)),
          const SizedBox(height: 20),
        ],
      );
}

class _FoldersStep extends ConsumerWidget {
  final Color accent;
  final VoidCallback onContinue;
  const _FoldersStep({required this.accent, required this.onContinue});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final folders = ref.watch(macServerProvider)?.folders ?? const <MacFolder>[];
    final server = ref.read(macServerClientProvider);
    final ready = folders.any((f) => f.hasComics == true);
    final allChecked = folders.every((f) => f.hasComics != null);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FirstRunHeading(
          'Choose your comics folders',
          'Add each folder or network share that holds comics. $appName finds '
              'comics in folders at any depth.',
        ),
        OutlinedButton.icon(
          onPressed: () => server.addFolder(),
          icon: const Icon(Icons.create_new_folder_outlined, size: 16),
          label: const Text('Add Folder…'),
        ),
        const SizedBox(height: 16),
        Expanded(
          child: ListView(children: [
            for (final f in folders)
              _FolderRow(folder: f, onRemove: () => server.removeFolder(f.path)),
          ]),
        ),
        if (folders.isNotEmpty && !ready && allChecked)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              'None of these folders has comics yet. Add another folder to continue.',
              style: TextStyle(fontSize: 13, color: context.scheme.t2),
            ),
          ),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton(
            style: FilledButton.styleFrom(backgroundColor: accent),
            onPressed: ready ? onContinue : null,
            child: const Text('Continue'),
          ),
        ),
      ],
    );
  }
}

class _FolderRow extends StatelessWidget {
  final MacFolder folder;
  final VoidCallback onRemove;
  const _FolderRow({required this.folder, required this.onRemove});

  @override
  Widget build(BuildContext context) {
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
    final status = !folder.online
        ? 'Not connected'
        : folder.hasComics == null
            ? 'Checking…'
            : null;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      decoration: BoxDecoration(
        color: s.s1,
        borderRadius: BorderRadius.circular(AppTheme.r12),
        border: Border.all(color: s.borderFaint, width: 0.5),
      ),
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
                if (!folder.writable) pill('read-only'),
                if (status != null) pill(status),
              ]),
              const SizedBox(height: 2),
              Text(folder.path,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: s.t3)),
              if (folder.hasComics == false)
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
        IconButton(
          tooltip: 'Remove',
          icon: Icon(Icons.close, size: 16, color: s.t3),
          onPressed: onRemove,
        ),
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
        style: FilledButton.styleFrom(backgroundColor: accent),
        onPressed: onPressed,
        child: Text(label),
      ),
    );

/// Why a folder that holds comics can give no series.
const noComicsLine = 'LCS lists CBZ, CBR, CB7, CBT and PDF files, and ePUBs '
    'whose pages are pictures. It found none it can read in the folder you picked.';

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
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _watchEmpty(ref.read(macServerProvider));
    // Pull what the scan has found so far, at most every 5 s, so covers
    // fill in as they're found.
    ref.listenManual(macServerProvider, (_, s) {
      _watchEmpty(s);
      final now = DateTime.now();
      if (_lastSync != null && now.difference(_lastSync!) < const Duration(seconds: 5)) {
        return;
      }
      _lastSync = now;
      // A failed pull just waits for the next status push.
      ref.read(syncEngineProvider)?.sync().catchError((Object _) {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(macServerProvider);
    final problems = _whyNot(s);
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
          Text(noComicsLine,
              style: TextStyle(
                  fontSize: 14, height: 1.4, color: context.scheme.tx)),
        Expanded(
          child: GridView.builder(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 110,
              childAspectRatio: 0.55,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
            ),
            itemCount: series.length.clamp(0, 60),
            itemBuilder: (_, i) => SeriesGridTile(
              series: series[i],
              serverUrl: baseUrl,
              onTap: () {},
              density: 4,
              accent: widget.accent,
              // Everything is new during the first scan.
              showNewBadge: false,
            ),
          ),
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

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(macServerProvider);
    final device = ref
        .watch(connectedDevicesProvider)
        ?.where((d) => d.lastSeen.isAfter(_since))
        .firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (device == null)
          const FirstRunHeading('Read on your iPad', scanCodeSteps)
        else
          FirstRunHeading(
              'Connected',
              '${device.named ? 'Your ${device.shownName}' : 'SpinRack'} can '
                  'read the comics on this Mac. Continue, or connect another '
                  'device.'),
        Expanded(
          child: SingleChildScrollView(
            child: s == null
                ? const SizedBox.shrink()
                : ConnectDevice(status: s, steps: device != null),
          ),
        ),
        const SizedBox(height: 12),
        _continue(widget.accent, widget.onContinue),
      ],
    );
  }
}

class _MetadataStep extends ConsumerStatefulWidget {
  final Color accent;
  const _MetadataStep({required this.accent});

  @override
  ConsumerState<_MetadataStep> createState() => _MetadataStepState();
}

class _MetadataStepState extends ConsumerState<_MetadataStep> {
  final _key = TextEditingController();
  bool _saving = false;
  bool _failed = false;
  bool _launchAtLogin = true;

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  /// Applies the login checkbox and ends first run. macOS can refuse the login
  /// item; that mustn't keep anyone here, since Settings can turn it on later.
  Future<void> _finish() async {
    final firstRun = ref.read(macFirstRunProvider.notifier);
    if (!_saving) setState(() => _saving = true);
    try {
      await ref.read(macServerClientProvider).setLaunchAtLogin(_launchAtLogin);
    } catch (e) {
      debugPrint('MacFirstRun: setting launch at login failed: $e');
    }
    firstRun.finish();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await ref.read(macServerClientProvider).setComicVineKey(_key.text.trim());
    } catch (e) {
      // Keep the key for a retry; Skip stays available.
      debugPrint('MacFirstRun: saving the ComicVine key failed: $e');
      if (mounted) {
        setState(() {
          _saving = false;
          _failed = true;
        });
      }
      return;
    }
    if (!mounted) return;
    ref.invalidate(macHasKeyProvider);
    await _finish();
  }

  @override
  Widget build(BuildContext context) {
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
            child: TextField(
              controller: _key,
              decoration: const InputDecoration(labelText: 'ComicVine API key'),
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
        if (_failed)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text("Couldn't save the key. Try again or skip.",
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
        const Spacer(),
        CheckboxListTile(
          value: _launchAtLogin,
          onChanged: _saving ? null : (v) => setState(() => _launchAtLogin = v!),
          activeColor: widget.accent,
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
          title: const Text('Start LCS when I log in'),
        ),
        const SizedBox(height: 8),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          TextButton(
            onPressed: _saving ? null : _finish,
            child: const Text('Skip'),
          ),
          const SizedBox(width: 8),
          _continue(widget.accent,
              _saving || _key.text.trim().isEmpty ? null : _save, 'Save'),
        ]),
      ],
    );
  }
}
