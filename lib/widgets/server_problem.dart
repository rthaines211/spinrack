import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_theme.dart';
import '../config/scheme.dart';
import '../models/scan_status.dart';
import '../providers/mac_first_run_provider.dart';
import '../providers/mac_library_provider.dart';
import '../providers/mac_server_provider.dart';
import '../providers/navigation_provider.dart';
import '../providers/providers.dart';
import '../providers/scan_status_provider.dart';
import '../screens/mac_settings_screen.dart' show askRestore;
import '../services/mac_server.dart';
import '../services/mac_sleep.dart';
import 'comicvine_key_dialog.dart';
import 'connect_device.dart';
import 'mac_actions.dart' show copyReport;
import 'shop_dialog.dart';
import 'shop_parts.dart';

/// Where LCS is downloaded: the newest one on GitHub.
const lcsDownloadUrl =
    'https://github.com/rthaines211/spinrack/releases/latest';

enum ServerProblemKind {
  offline,
  port,
  crash,
  gaveUp,
  slow,
  privacy,
  permissions,
  password,
  missing,
  firewall,
  sleep,
  settings,
  space,
  other,
  froze,
  repaired,
  damaged,
  scan,
  key,
  keyBlocked,
  review
}

/// One row under "Needs attention"; its [kind] decides the button.
class ServerProblem {
  final ServerProblemKind kind;
  final String title;
  final String? line;
  final int? suggestedPort;
  final String? noticeId;

  /// The folder it is about, for the button.
  final String? path;

  /// The offline folder.
  final MacFolder? folder;

  /// When it happened, said after [line].
  final DateTime? at;

  /// A restart can help too.
  final bool restart;
  const ServerProblem(this.kind, this.title,
      {this.line,
      this.suggestedPort,
      this.noticeId,
      this.path,
      this.folder,
      this.at,
      this.restart = false});
}

/// Why LCS can't read a comics folder that is there, and who can change that.
/// Null when it can.
ServerProblem? folderDenied(MacFolder f) => switch (f.denied) {
      null => null,
      'permissions' => ServerProblem(ServerProblemKind.permissions,
          "Your Mac account isn't allowed to read ${f.path}",
          line: 'In Finder, select the folder, choose File → Get Info, and give '
              'yourself Read & Write under Sharing & Permissions.',
          path: f.path),
      _ => ServerProblem(ServerProblemKind.privacy,
          "macOS isn't letting LCS read ${f.path}",
          line: 'In System Settings, open Privacy & Security → Files & Folders '
              'and turn on every switch under LCS. If macOS then asks to '
              'reopen LCS, choose that.',
          path: f.path),
    };

/// What a read-only comics folder means: nothing is wrong with it.
const readOnlyNote = 'You can read everything in it as usual. LCS just '
    "can't rename its files or save details in them. To allow that, change "
    "the folder's permissions in Finder → Get Info.";

/// Why [f] is offline and what to do about it.
String offlineAdvice(MacFolder f) => switch (f.why) {
      'silent' =>
        "It's still connected, but it isn't answering. LCS keeps asking.",
      'login' => 'macOS has no saved login for it. Connect it once in Finder, '
          'and let your Mac remember the password.',
      'unreachable' => "Your Mac can't reach it. Check that it's on. LCS tries "
          'again every few minutes.',
      'ejected' => f.share
          ? 'It was ejected. Reconnect it when you want it back.'
          : 'It was ejected. Connect it when you want it back.',
      _ => f.share
          ? 'LCS tries to connect it again every few minutes.'
          : 'Connect it, then retry.',
    };

/// What needs fixing, most urgent first; empty when all is well. [scan] adds
/// what the server itself says: a file it had to repair, a scan that failed.
List<ServerProblem> serverProblems(MacServerStatus s, int reviewCount,
    {ScanStatus? scan,
    bool keyRefused = false,
    bool firewall = false,
    MacSleep? sleep}) {
  final offline = [
    for (final f in s.folders)
      if (!f.online)
        ServerProblem(ServerProblemKind.offline, '${f.path} is offline',
            folder: f,
            line: switch (s.state) {
              'offline' => '${offlineAdvice(f)} No comics are being served.',
              'stopped' => offlineAdvice(f),
              _ => "${offlineAdvice(f)} Its series stay listed, but their issues don't open until "
                  "it's back. Your other folders are still being served.",
            }),
  ];
  final stopped = s.state == 'stopped' && s.folders.isNotEmpty;
  return [
    ...offline,
    for (final f in s.folders)
      if (f.online) ?folderDenied(f),
    if (s.suggestedPort case final port?)
      ServerProblem(ServerProblemKind.port, s.detail,
          suggestedPort: port,
          line: switch (s.portHolder) {
            null when s.portApp != null =>
              'Quit ${s.portApp} and LCS starts by itself, or let LCS use '
                  'another port.',
            null => 'LCS starts by itself once the port is free.',
            '' => 'Quit the other one, or let both run, each on its own port.',
            _ => 'Both can run, each on its own port and with its own library. '
                'To use only that one, connect your devices to it and quit LCS '
                'here.',
          })
    else if (s.gaveUp)
      ServerProblem(
          ServerProblemKind.gaveUp, 'The server fails each time it starts',
          line: '${s.detail} Your comics are safe. A backup from before this '
              'started can help. If not, copy the diagnostics into a problem '
              'report.')
    else if (s.problem == 'crash')
      ServerProblem(ServerProblemKind.crash, 'The server stopped unexpectedly',
          line: s.detail)
    else if (s.problem == 'password')
      const ServerProblem(ServerProblemKind.password,
          "Your Mac's keychain won't give LCS the server's password",
          line: 'Choose Try Again, and Always Allow if macOS asks. If that '
              "doesn't help, make a new password.")
    else if (s.problem == 'missing')
      const ServerProblem(ServerProblemKind.missing, 'A part of LCS is missing',
          line: "The server can't start without it. Quit LCS and open it "
              "again. If that doesn't help, download LCS again: your library, "
              'settings and comics stay.')
    else if (stopped && s.detail.isNotEmpty)
      ServerProblem(ServerProblemKind.other, s.detail)
    else if (s.state == 'starting' && s.slowStart != null)
      s.slowStart == 'preparing'
          ? const ServerProblem(ServerProblemKind.slow,
              'LCS is getting your library ready',
              line: 'After an update that can take a while with many comics. '
                  'Leave LCS open. Your comics are safe.')
          : const ServerProblem(
              ServerProblemKind.slow, 'The server is taking long to start',
              line: "It hasn't answered yet. If this goes on, restart it.",
              restart: true),
    if (firewall && s.isUp)
      const ServerProblem(ServerProblemKind.firewall,
          "This Mac's firewall keeps your iPad and iPhone out",
          line: 'Open Firewall → Options and allow incoming connections for '
              'LCS and LCS Server. If “Block all incoming connections” is '
              'on, turn it off.'),
    if (s.lowSpace case final free?)
      ServerProblem(ServerProblemKind.space, "This Mac's disk is almost full",
          line: "Only $free is free. Once it's full, LCS can't save reading "
              'places or matches. Empty the Trash, or delete what you no longer '
              'need.'),
    if (s.isUp && sleep != null && sleep.sleeps)
      ServerProblem(ServerProblemKind.sleep,
          'This Mac goes to sleep while plugged in',
          line: "Your iPad and iPhone can't reach your comics then. "
              '${stayAwakeAdvice(sleep)}'),
    if (s.settingsAside case final name?)
      ServerProblem(ServerProblemKind.settings,
          "LCS couldn't read its settings file",
          line: 'It started with new settings, so check your matching data and '
              'scan times in Settings. The old file is kept as $name.'),
    if (s.frozeAt case final at?)
      ServerProblem(ServerProblemKind.froze, 'LCS restarted its server',
          line: 'It had stopped answering', at: at),
    for (final n in scan?.notices ?? const <ServerNotice>[])
      ServerProblem(
          n.restartMends
              ? ServerProblemKind.damaged
              : ServerProblemKind.repaired,
          n.title,
          line: n.text, noticeId: n.id),
    if (scan != null && !scan.isBusy && scan.lastScanError.isNotEmpty)
      ServerProblem(ServerProblemKind.scan, 'The last scan failed',
          line: scan.lastScanError),
    if (s.keyBlocked)
      const ServerProblem(ServerProblemKind.keyBlocked,
          "Your Mac's keychain won't give LCS your ComicVine key",
          line: "New series aren't looked up. Choose Try Again, and Always "
              "Allow if macOS asks. If that doesn't help, save the key again.")
    else if (keyRefused)
      const ServerProblem(
          ServerProblemKind.key, "ComicVine didn't accept your key",
          line: "New series aren't looked up until you change it."),
    if (reviewCount > 0)
      ServerProblem(
          ServerProblemKind.review,
          reviewCount == 1
              ? '1 series needs a look'
              : '$reviewCount series need a look'),
  ];
}

/// The switch that keeps this Mac awake, by its name in System Settings.
String stayAwakeAdvice(MacSleep sleep) => sleep.laptop
    ? 'In Battery → Options, turn on “Prevent automatic sleeping on power '
        'adapter when the display is off”. Closing the lid still puts it to '
        'sleep.'
    : 'In Energy, turn on “Prevent automatic sleeping when the display is '
        'off”.';

/// "at 2:10 AM", or "on Dec 28 at 2:10 AM" when that isn't today.
String _when(BuildContext context, DateTime at,
    {String today = '', String day = ''}) {
  final time = TimeOfDay.fromDateTime(at).format(context);
  final words = DateUtils.isSameDay(at, clock.now())
      ? '$today $time'
      : '$day ${MaterialLocalizations.of(context).formatShortMonthDay(at)} at $time';
  return words.trim();
}

/// Since when a folder is away, to link it to a restart or a drive that went to
/// sleep. When it last worked is said only when LCS wasn't there to see it go.
String offlineSince(BuildContext context, MacFolder f) {
  final since = f.offlineSince, seen = f.lastSeen;
  if (since == null) return '';
  final gap = seen == null ? Duration.zero : since.difference(seen);
  return [
    'Offline since ${_when(context, since)}.',
    if (gap > const Duration(minutes: 2))
      'It last worked ${_when(context, seen!, today: 'at', day: 'on')}.',
  ].join(' ');
}

/// What is wrong and the button that helps. First run shows it too, with
/// [tryAgain]: there is no Restart beside it there.
class ServerProblemRow extends ConsumerWidget {
  final ServerProblem problem;
  final bool tryAgain;
  const ServerProblemRow(
      {super.key, required this.problem, this.tryAgain = false});

  /// In setup, with no device connected yet. Not when setup runs again.
  static bool _firstRun(WidgetRef ref) =>
      (ref.read(macFirstRunProvider) ?? false) &&
      !ref.read(macFirstRunProvider.notifier).again;

  /// Says what a new address means before it changes, then shows its scan code.
  /// Not in first run: no device has the old one yet.
  static Future<void> _usePort(
      BuildContext context, WidgetRef ref, int port) async {
    final mac = ref.read(macServerClientProvider);
    final firstRun = _firstRun(ref);
    // This row goes once the server starts.
    final window = Navigator.of(context, rootNavigator: true).context;
    if (!firstRun &&
        !await confirmShop(context,
            title: 'Use port $port?',
            body: 'Every connected device needs the new address before it can '
                'read again. LCS shows the new scan code next.\n\n'
                '$oldSpinRackWarning To keep the address instead, cancel, quit '
                'the other app that uses the port. LCS then starts by itself.',
            action: 'Use Port $port')) {
      return;
    }
    try {
      await mac.setPort(port);
    } on PlatformException catch (e) {
      // Someone took it since; the row then has the next one.
      if (window.mounted) {
        await tellShop(window,
            title: "LCS can't use port $port", body: e.message ?? 'Try again.');
      }
      await mac.start();
      return;
    }
    await mac.start();
    if (!firstRun && window.mounted) {
      await showScanCode(window, changed: 'address');
    }
  }

  /// The same as in Settings → Advanced. This row goes once the server starts,
  /// so what came of it is said in a window of its own.
  static Future<void> _restore(BuildContext context, WidgetRef ref) async {
    final mac = ref.read(macServerClientProvider);
    final window = Navigator.of(context, rootNavigator: true).context;
    final keep = await askRestore(context);
    if (keep == null) return;
    String? title, said;
    try {
      said = await mac.restoreBackup(keepPlaces: keep);
      title = 'Backup restored';
    } catch (e) {
      debugPrint('restore: $e');
      title = "The backup wasn't restored";
      said = (e is PlatformException ? e.message : null) ?? 'Try again.';
    }
    if (said != null && window.mounted) {
      await tellShop(window, title: title, body: said);
    }
  }

  /// Looks for the drive again. A press that finds nothing says so: the row
  /// alone wouldn't change.
  static Future<void> _retry(
      BuildContext context, MacServer mac, MacFolder f) async {
    await mac.retry();
    await Future<void>.delayed(const Duration(seconds: 2));
    // The row goes once the folder is back.
    if (!context.mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
          content: Text('${f.path.split('/').last} is still offline.')));
  }

  static Future<void> _copy(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    var said = 'Diagnostics copied.';
    try {
      await copyReport(ref);
    } catch (e) {
      debugPrint('diagnostics: $e');
      said = "Couldn't copy the diagnostics. Try again.";
    }
    messenger?.showSnackBar(SnackBar(content: Text(said)));
  }

  /// A new password when the old one can't be had. Says what it means first,
  /// and then shows its scan code, as [_usePort] does.
  static Future<void> _newPassword(BuildContext context, WidgetRef ref) async {
    final mac = ref.read(macServerClientProvider);
    final firstRun = _firstRun(ref);
    final window = Navigator.of(context, rootNavigator: true).context;
    if (!firstRun &&
        !await confirmShop(context,
            title: 'Make a new password?',
            body: 'Devices that use the password need the new one before they can '
                'read again. LCS shows the new scan code next.',
            action: 'Make New Password')) {
      return;
    }
    try {
      await mac.replacePassword();
    } catch (e) {
      debugPrint('new password: $e');
      if (window.mounted) {
        await tellShop(window,
            title: "Your Mac's keychain didn't save it",
            body: 'Open Keychain Access, unlock the login keychain, and try '
                'again.');
      }
      return;
    }
    if (!firstRun && window.mounted) {
      await showScanCode(window, changed: 'password');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sc = context.scheme;
    final mac = ref.read(macServerClientProvider);
    final p = problem;
    final (label, onPressed) = switch (p.kind) {
      ServerProblemKind.offline => switch (p.folder!) {
          MacFolder(connecting: true) => ('Connecting…', null),
          MacFolder(share: true, why: 'login', :final path) => (
              'Connect in Finder',
              () => mac.connectInFinder(path)
            ),
          MacFolder(share: true, :final path) => (
              'Reconnect',
              () => mac.reconnect(path)
            ),
          final f => ('Retry', () => _retry(context, mac, f)),
        },
      ServerProblemKind.froze => ('OK', mac.dismissFroze),
      ServerProblemKind.port => (
          'Use port ${p.suggestedPort}',
          () => _usePort(context, ref, p.suggestedPort!)
        ),
      ServerProblemKind.key => (
          'Change…',
          () => showShopDialog<void>(context,
              builder: (_) => const ComicVineKeyDialog())
        ),
      ServerProblemKind.keyBlocked => (
          'Save Key Again…',
          () => showShopDialog<void>(context,
              builder: (_) => const ComicVineKeyDialog())
        ),
      ServerProblemKind.space => (
          'Open Storage',
          () => mac.openSettings(MacSettingsPane.storage)
        ),
      ServerProblemKind.privacy => (
          'Open Settings',
          () => mac.openSettings(MacSettingsPane.folders)
        ),
      ServerProblemKind.permissions => (
          'Show in Finder',
          () => mac.revealInFinder(p.path!)
        ),
      ServerProblemKind.firewall => (
          'Open Settings',
          () => mac.openSettings(MacSettingsPane.firewall)
        ),
      ServerProblemKind.sleep => (
          'Open Settings',
          () => mac.openSettings(MacSettingsPane.energy)
        ),
      ServerProblemKind.password => (
          'New Password…',
          () => _newPassword(context, ref)
        ),
      ServerProblemKind.missing => (
          'Download LCS',
          () => mac.openUrl(lcsDownloadUrl)
        ),
      ServerProblemKind.settings => ('OK', mac.forgetSettingsAside),
      ServerProblemKind.crash ||
      ServerProblemKind.gaveUp ||
      ServerProblemKind.slow ||
      ServerProblemKind.other =>
        ('Show Logs', mac.showLogs),
      ServerProblemKind.damaged => ('Restart Server', mac.restart),
      ServerProblemKind.repaired => (
          'OK',
          () async {
            try {
              await ref.read(apiClientProvider).dismissNotice(p.noticeId!);
            } catch (_) {
              // Still there: the row stays, to press again.
            }
            ref.invalidate(macScanProvider);
          }
        ),
      ServerProblemKind.scan => (
          'Scan Again',
          () => ref.read(scanStatusProvider.notifier).startScan()
        ),
      ServerProblemKind.review => (
          'Review',
          () async =>
              ref.read(navigationProvider.notifier).go(NavDestination.review)
        ),
    };
    final review = p.kind == ServerProblemKind.review;
    final line = [
      switch (p.at) {
        final at? =>
          '${p.line} ${_when(context, at, today: 'at', day: 'on')}.',
        _ => p.line ?? '',
      },
      if (p.folder case final f?) offlineSince(context, f),
    ].where((l) => l.isNotEmpty).join(' ');
    return Row(children: [
      Icon(review ? Icons.inbox_outlined : Icons.warning_amber_rounded,
          size: 18,
          color: review
              ? sc.t2
              : sc.dark
                  ? AppTheme.amber
                  : const Color(0xFF8A5A00)),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(p.title,
                style: TextStyle(
                    fontSize: 13, fontWeight: FontWeight.w600, color: sc.tx)),
            if (line.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(line, style: TextStyle(fontSize: 12, color: sc.t2)),
              ),
            if (p.kind == ServerProblemKind.gaveUp)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(spacing: 8, runSpacing: 8, children: [
                  ShopButton('Restore a Backup…',
                      onPressed: () => _restore(context, ref)),
                  ShopButton('Copy Diagnostics',
                      onPressed: () => _copy(context, ref)),
                  ShopButton('Try Again', onPressed: mac.restart),
                ]),
              ),
          ],
        ),
      ),
      if (p.kind != ServerProblemKind.gaveUp) ...[
        const SizedBox(width: 12),
        ShopButton(label, onPressed: onPressed),
      ],
      if (p.kind == ServerProblemKind.sleep) ...[
        const SizedBox(width: 8),
        ShopButton('Let It Sleep',
            onPressed: () => ref.read(sleepIsFineProvider.notifier).set(true)),
      ],
      if (p.restart) ...[
        const SizedBox(width: 8),
        ShopButton('Restart', onPressed: mac.restart),
      ],
      if (p.kind == ServerProblemKind.password ||
          p.kind == ServerProblemKind.keyBlocked ||
          tryAgain &&
              (p.kind == ServerProblemKind.crash ||
                  p.kind == ServerProblemKind.other)) ...[
        const SizedBox(width: 8),
        ShopButton('Try Again', onPressed: mac.restart),
      ],
    ]);
  }
}
