import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../config/app_theme.dart';
import '../config/flavor.dart';
import '../config/scheme.dart';
import '../config/shop_colors.dart';
import '../config/string_utils.dart';
import '../models/reader_settings.dart';
import '../providers/annuals_provider.dart';
import '../providers/accent_provider.dart';
import '../providers/mac_first_run_provider.dart';
import '../providers/mac_lookups_provider.dart';
import '../providers/mac_data_file_provider.dart';
import '../providers/connected_devices_provider.dart';
import '../providers/mac_server_provider.dart';
import '../providers/providers.dart';
import '../providers/scheme_provider.dart';
import '../providers/settings_provider.dart';
import '../services/page_transform_calculator.dart' show macFit;
import '../services/api_client.dart';
import '../services/mac_server.dart';
import '../services/reading_server.dart';
import '../widgets/comicvine_key_dialog.dart';
import '../widgets/connect_device.dart';
import '../widgets/mac_actions.dart' show diagnosticsHold;
import '../widgets/shop_dialog.dart';
import '../widgets/shop_parts.dart';

/// When the server scans, as it reports it: the interval ('' = only by hand),
/// and the hours without scans ('23:00-07:00', '' = none, null = an older
/// server, which has none to choose).
final _scheduleProvider =
    FutureProvider.autoDispose<({String interval, String? quiet})>((ref) async {
  final r = await ref
      .watch(apiClientProvider)
      .requestJson('GET', '/admin/scan/schedule') as Map;
  return (
    interval: r['interval'] as String? ?? '',
    quiet: r['quiet_hours'] as String?,
  );
}, retry: (_, _) => null);

/// The disk space the server takes for what it can make again. Null from an
/// older server.
final _storageProvider =
    FutureProvider.autoDispose<Map<String, dynamic>?>((ref) async {
  try {
    return await ref
        .watch(apiClientProvider)
        .requestJson('GET', '/library/storage') as Map<String, dynamic>;
  } on ApiException catch (e) {
    if (e.statusCode == 404) return null;
    rethrow;
  }
}, retry: (_, _) => null);

/// Read again each time the screen opens, and on coming back from another app
/// (Claude, say), for when Claude last used it.
final _readingServerProvider = FutureProvider.autoDispose((ref) {
  final back = AppLifecycleListener(onResume: ref.invalidateSelf);
  ref.onDispose(back.dispose);
  return ref.watch(macServerClientProvider).readingServer();
}, retry: (_, _) => null);

/// Makes the client for one check of a reading server. Tests override it.
final readingHttpProvider =
    Provider<http.Client Function()>((_) => http.Client.new);

/// The only intervals the server takes; '' is sent as 'off'.
const _intervals = {
  '': 'Only when I ask',
  '30m0s': 'Every 30 minutes',
  '1h0m0s': 'Every hour',
  '6h0m0s': 'Every 6 hours',
  '24h0m0s': 'Every day',
};

/// Settings' sections, in order.
enum SettingsSection {
  general('General', Icons.settings_outlined),
  server('Server', Icons.dns_outlined),
  metadata('Metadata', Icons.sell_outlined),
  claude('Claude', Icons.chat_bubble_outline_rounded),
  reader('Reader', Icons.menu_book_outlined),
  advanced('Advanced', Icons.build_outlined);

  final String title;
  final IconData icon;
  const SettingsSection(this.title, this.icon);
}

/// Settings over the window it was opened from, like a Mac settings window: the
/// page behind stays lit, and Esc, ⌘W or a click outside closes it.
Route<void> macSettingsRoute() => RawDialogRoute<void>(
      settings: const RouteSettings(name: macSettingsRouteName),
      barrierDismissible: true,
      barrierLabel: 'Close Settings',
      barrierColor: null,
      transitionDuration: const Duration(milliseconds: 140),
      transitionBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
      pageBuilder: (_, _, _) => const MacSettingsScreen(),
    );

const macSettingsRouteName = '/mac-settings';

/// Settings on the Mac (⌘,): only what LCS has. Folders and the server's state
/// are on the Server page; Privacy and Licenses are in About.
class MacSettingsScreen extends ConsumerStatefulWidget {
  const MacSettingsScreen({super.key});

  /// Runs [action]; if it fails, says [failed], or the Mac side's own message.
  static Future<bool> _run(BuildContext context, Future<void> Function() action,
      {String? failed}) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action();
      return true;
    } catch (e) {
      debugPrint('mac settings: $e');
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
            content: Text(failed ??
                (e is PlatformException ? e.message : null) ??
                "That didn't work. Try again.")));
      return false;
    }
  }

  @override
  ConsumerState<MacSettingsScreen> createState() => _MacSettingsScreenState();
}

class _MacSettingsScreenState extends ConsumerState<MacSettingsScreen> {
  var _section = SettingsSection.general;

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    final panel = Material(
      color: c.bg,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: c.buttonBorder),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _TitleRow(),
          _Tabs(
            section: _section,
            onSelect: (s) => setState(() => _section = s),
          ),
          Flexible(
            child: SingleChildScrollView(
              key: ValueKey(_section),
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 20),
              child: ShopCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ShopHeading(_section.title),
                    const SizedBox(height: 10),
                    _Section(_section),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
    // Its own messenger, so what it says shows here and not on the page behind.
    // Esc is bound here because the Scaffold's own Esc, for a drawer it doesn't
    // have, hides the dialog route's.
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.maybePop(context),
      },
      child: ScaffoldMessenger(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: () => Navigator.maybePop(context),
            // From a fixed top, so the tabs stay put as a section's height
            // changes what's below them.
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 56, 20, 20),
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 580),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: const [
                        BoxShadow(
                            color: Color(0x6B0F0802),
                            offset: Offset(0, 18),
                            blurRadius: 50),
                      ],
                    ),
                    // A click in the panel stays in it.
                    child: GestureDetector(
                        excludeFromSemantics: true, onTap: () {}, child: panel),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TitleRow extends ConsumerWidget {
  const _TitleRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    return SizedBox(
      height: 38,
      child: Stack(alignment: Alignment.center, children: [
        Semantics(
          header: true,
          child: Text('Settings',
              style: TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w600, color: c.tx)),
        ),
        if (Navigator.canPop(context))
          Positioned(
            left: 8,
            child: IconButton(
              tooltip: 'Close',
              visualDensity: VisualDensity.compact,
              onPressed: () => Navigator.maybePop(context),
              icon: Icon(Icons.close_rounded, size: 16, color: c.t2),
            ),
          ),
      ]),
    );
  }
}

class _Tabs extends ConsumerWidget {
  final SettingsSection section;
  final ValueChanged<SettingsSection> onSelect;
  const _Tabs({required this.section, required this.onSelect});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (final s in SettingsSection.values)
          Flexible(
            child: Semantics(
              button: true,
              selected: s == section,
              label: s.title,
              excludeSemantics: true,
              onTap: () => onSelect(s),
              child: Material(
                color: s == section ? c.sign : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
                child: InkWell(
                  autofocus: s == SettingsSection.general,
                  borderRadius: BorderRadius.circular(8),
                  focusColor: s == section
                      ? ShopColors.onSign.withValues(alpha: 0.18)
                      : c.accent.withValues(alpha: 0.2),
                  onTap: () => onSelect(s),
                  child: SizedBox(
                    width: 78,
                    height: 50,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(s.icon,
                            size: 19,
                            color: s == section ? ShopColors.onSign : c.t2),
                        const SizedBox(height: 3),
                        Text(s.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: s == section
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color: s == section
                                    ? ShopColors.onSign
                                    : c.t2)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

/// One section's rows.
class _Section extends ConsumerWidget {
  final SettingsSection section;
  const _Section(this.section);

  static Future<bool> _run(BuildContext context, Future<void> Function() action,
          {String? failed}) =>
      MacSettingsScreen._run(context, action, failed: failed);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(macServerProvider);
    final mac = ref.watch(macServerClientProvider);
    final accent = ref.watch(accentProvider).value ?? AppTheme.accent;
    final reader = ref.watch(settingsProvider).value;
    final hasKey = ref.watch(macHasKeyProvider).value ?? false;
    final badFile = section == SettingsSection.metadata
        ? ref.watch(macDataFileProvider).value
        : null;
    final refused = hasKey && ref.watch(macKeyRefusedProvider);
    final readingState = ref.watch(_readingServerProvider);
    final reading = readingState.hasError ? null : readingState.value;

    String? shortPassword(String v) => v.trim().length < 6
        ? 'That is short, so someone on your network could guess it.'
        : null;

    Future<void> changePassword() async {
      final v = (await _ask(context,
          title: 'Change the password?',
          note: 'Every connected device needs the new password before it can '
              'read again. The server restarts.',
          action: 'Change Password',
          check: (v) => v.trim().isEmpty
              ? 'Enter a password.'
              : v.trim() == s?.guestPassword
                  ? "That's the guest password. Use another."
                  : null,
          warn: shortPassword,
          suggest: mac.suggestPassword))?.trim();
      if (v == null || v == s?.password || !context.mounted) return;
      final saved = await _run(context, () => mac.setPassword(v),
          failed: "Your Mac's keychain didn't save the new password. The old "
              'one still works.');
      if (saved && context.mounted) {
        await showScanCode(context, changed: 'password');
      }
    }

    Future<void> changeGuests() async {
      final v = (await _ask(context,
          title: 'Guest password',
          note: 'A guest types it in SpinRack instead of yours. Guests read '
              "everything and can't rename, match or delete, or change your "
              "reading lists. They don't see what you've read. The server "
              'restarts.',
          action: 'Save',
          initial: s?.guestPassword ?? '',
          check: (v) => v.trim().isEmpty
              ? 'Enter a password.'
              : v.trim() == s?.password
                  ? 'Use another than your own, or guests can change everything.'
                  : null,
          warn: shortPassword,
          suggest: mac.suggestPassword))?.trim();
      if (v == null || v == s?.guestPassword || !context.mounted) return;
      await _run(context, () => mac.setGuestPassword(v),
          failed: "Couldn't save the guest password. Try again.");
    }

    Future<void> changePort() async {
      final v = await _ask(context,
          title: 'Change the port?',
          note: 'Every connected device needs the new address before it can '
              'read again. The server restarts.\n\n$oldSpinRackWarning To keep '
              'them, first update SpinRack on each device and open it once '
              'while LCS is running.',
          action: 'Change Port',
          initial: '${s?.port ?? ''}',
          check: (v) => _port(v) == null ? 'Enter a port from 1 to 65535.' : null,
          // Refused while the form is open when another app has the port.
          save: (v) async {
            final port = _port(v)!;
            if (port != s?.port) await mac.setPort(port);
          });
      final port = v == null ? null : _port(v);
      if (port == null || port == s?.port || !context.mounted) return;
      await showScanCode(context, changed: 'address');
    }

    Future<void> removeKey() async {
      if (!await confirmShop(context,
          title: 'Remove the ComicVine key?',
          body: 'LCS stops looking up new series on ComicVine. The details it '
              'has already stay. You can add the key again.',
          action: 'Remove',
          danger: true)) {
        return;
      }
      if (!context.mounted) return;
      await _run(context, () => mac.setComicVineKey(''),
          failed: "Couldn't remove the key. Try again.");
      ref.invalidate(macHasKeyProvider);
    }

    Future<void> removeReading() async {
      await _run(context, mac.removeReadingServer,
          failed: "Couldn't remove the reading server. Try again.");
      if (context.mounted) ref.invalidate(_readingServerProvider);
    }

    Future<void> flip(Future<void> Function() change) async {
      await _run(context, change,
          failed: "Couldn't change that. Try again.");
      if (context.mounted) ref.invalidate(_readingServerProvider);
    }

    Future<void> connectClaude() async {
      final messenger = ScaffoldMessenger.of(context);
      try {
        await mac.connectClaude();
      } catch (e) {
        debugPrint('mac settings: $e');
        final code = e is PlatformException ? e.code : null;
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(code == 'noClaude'
              ? SnackBar(
                  content: const Text("Claude isn't installed on this Mac."),
                  // Not kept until pressed: it would hold back later messages.
                  persist: false,
                  duration: const Duration(seconds: 10),
                  action: SnackBarAction(
                      label: 'Get Claude',
                      onPressed: () =>
                          mac.openUrl('https://claude.ai/download')),
                )
              : SnackBar(
                  content: Text(
                      (code == 'moveLCS' ? (e as PlatformException).message : null) ??
                          "Couldn't connect Claude. Try again.")));
      }
    }

    // From the latest settings, so a change made meanwhile isn't undone.
    void saveReader(ReaderSettings Function(ReaderSettings) change) {
      final now = ref.read(settingsProvider).value;
      if (now != null) ref.read(settingsProvider.notifier).save(change(now));
    }

    final rows = switch (section) {
      SettingsSection.general => [
          _Row(
              label: 'Startup',
              sub: s?.loginNeedsApproval ?? false
                  ? 'macOS is waiting for you to allow this. Turn on LCS in '
                      'Login Items.'
                  : null,
              trailing: [
                _Check(
                  label: 'Start $appName when I log in',
                  value: (s?.launchAtLogin ?? false) ||
                      (s?.loginNeedsApproval ?? false),
                  onChanged: (on) =>
                      _run(context, () => mac.setLaunchAtLogin(on)),
                ),
                if (s?.loginNeedsApproval ?? false)
                  ShopButton('Open Login Items',
                      onPressed: () => mac.openSettings(MacSettingsPane.login)),
              ]),
          _Row(label: 'Dock', trailing: [
            _Check(
              label: 'Keep $appName in the Dock when its window is closed',
              value: s?.keepDockIcon ?? false,
              onChanged: (on) => _run(context, () => mac.setKeepDockIcon(on)),
            ),
          ]),
          _Row(
              label: 'Notifications',
              sub: s?.notificationsDenied ?? false
                  ? "macOS doesn't show them. Allow notifications for $appName "
                      'in System Settings.'
                  : null,
              trailing: [
                _Check(
                  label: 'New comics',
                  value: s?.notifyNewComics ?? true,
                  onChanged: (on) => _run(
                      context, () => mac.setNotify(MacNotice.newComics, on)),
                ),
                _Check(
                  label: "Comics can't be read",
                  value: s?.notifyProblems ?? true,
                  onChanged: (on) => _run(
                      context, () => mac.setNotify(MacNotice.problems, on)),
                ),
                _Check(
                  label: 'A new device connects',
                  value: s?.notifyNewDevices ?? true,
                  onChanged: (on) => _run(
                      context, () => mac.setNotify(MacNotice.newDevices, on)),
                ),
                if (s?.notificationsDenied ?? false)
                  ShopButton('Open Settings',
                      onPressed: () =>
                          mac.openSettings(MacSettingsPane.notifications)),
              ]),
          _Choice(
            label: 'Theme',
            value: ref.watch(schemeProvider),
            options: const {
              SchemeId.automatic: 'Automatic',
              SchemeId.sepiaPaper: 'Sepia Paper',
              SchemeId.oledBlack: 'Ink',
            },
            onChanged: ref.read(schemeProvider.notifier).select,
          ),
          _Row(label: 'Accent color', trailing: [
            for (final e in AppTheme.accentPresets.entries)
              _Swatch(
                name: e.key,
                color: e.value,
                selected: e.value == accent,
                onTap: () =>
                    ref.read(accentProvider.notifier).selectPreset(e.key),
              ),
          ]),
          _Row(
              label: 'Setup',
              sub: 'Goes through the first steps again. Your folders, password '
                  'and library stay as they are.',
              trailing: [
                ShopButton('Run Setup Again', onPressed: () {
                  final setup = ref.read(macFirstRunProvider.notifier);
                  // Setup takes the window's place, under every box.
                  Navigator.of(context, rootNavigator: true)
                      .popUntil((r) => r.isFirst);
                  setup.runAgain();
                }),
              ]),
        ],
      SettingsSection.server => [
          if (s?.isUp ?? false) const _DevicesRow(),
          _Row(label: 'Password', trailing: [
            ShopButton('Change…', onPressed: s == null ? null : changePassword),
          ]),
          _Row(
            label: 'Guest password',
            sub: 'For people you lend your comics to: it reads and changes '
                'nothing.',
            trailing: [
              _Value(s?.guestPassword == null ? 'Off' : 'On'),
              ShopButton(s?.guestPassword == null ? 'Set…' : 'Change…',
                  onPressed: s == null ? null : changeGuests),
              if (s?.guestPassword != null)
                ShopButton('Turn Off',
                    onPressed: () => _run(
                        context, () => mac.setGuestPassword(''),
                        failed: "Couldn't turn it off. Try again.")),
            ],
          ),
          _Row(label: 'Port', trailing: [
            if (s != null) _Value('${s.port}'),
            ShopButton('Change…', onPressed: s == null ? null : changePort),
          ]),
          _Row(
            label: 'On your network',
            sub: 'Shows other devices that $appName is on this Mac, by the '
                "Mac's name. It never shows your password or your comics. "
                'macOS may ask whether $appName can find devices on your '
                'network.',
            trailing: [
              _Check(
                label: 'Let devices find this Mac by name',
                value: s?.announced ?? false,
                onChanged: s == null
                    ? null
                    : (on) => _run(context, () => mac.setAnnounced(on)),
              ),
            ],
          ),
        ],
      SettingsSection.metadata => [
          _Row(
            label: 'ComicVine key',
            sub: refused
                ? "ComicVine didn't accept this key, so new series aren't "
                    'looked up. Change it to go on.'
                : hasKey
                ? 'Series are looked up on ComicVine. The Inbox has the ones '
                    'to check.'
                : 'Free. LCS uses it to look up what your series are.',
            trailing: [
              _Value(refused
                  ? 'Refused'
                  : hasKey
                      ? 'Set'
                      : 'Not set'),
              ShopButton(hasKey ? 'Change…' : 'Add…',
                  onPressed: () => showShopDialog<void>(context,
                      overWindow: true,
                      builder: (_) => const ComicVineKeyDialog())),
              if (hasKey) ShopButton('Remove', onPressed: removeKey),
            ],
          ),
          _Row(
            label: 'Matching data',
            sub: badFile?.text ??
                s?.matchingData ??
                'Optional. A matching data file knows many comics by their '
                    'pages.',
            trailing: [
              ShopButton(badFile == null ? 'Choose…' : 'Choose Again…',
                  onPressed: () => _run(context, mac.chooseMatchingData)),
              if (s?.matchingData != null)
                ShopButton('Remove',
                    onPressed: () => _run(context, mac.clearMatchingData)),
            ],
          ),
          if (s?.isUp ?? false)
            ...const [_ScheduleRow(), _QuietRow()]
          else
            const _Row(
                label: _ScheduleRow.label,
                sub: 'Available while the server is running.'),
        ],
      SettingsSection.claude => [
          _Row(
            label: 'Reading server',
            sub: readingState.hasError
                ? "Couldn't read the reading server."
                : reading?.url == null
                    ? null
                    : '${reading!.url}\n${_connected(reading)}',
            trailing: [
              if (reading?.url == null && !readingState.hasError)
                const _Value('Not set'),
              ShopButton('Change…',
                  onPressed: () => showShopDialog<void>(context,
                      overWindow: true,
                      builder: (_) =>
                          _ReadingServerDialog(initial: reading?.url ?? ''))),
              if (reading?.url != null)
                ShopButton('Remove', onPressed: removeReading),
            ],
          ),
          _Row(
            label: 'Connect Claude',
            // LCS can't tell whether Claude installed it, so it never says so.
            sub: [
              'Claude asks before it installs.',
              if (!readingState.hasError) _lastUsed(context, reading?.lastUsed),
            ].join('\n'),
            trailing: [
              ShopButton('Connect…',
                  onPressed: reading?.url != null && reading!.passwordReadable
                      ? connectClaude
                      : null),
            ],
          ),
          _Row(
            label: 'Queues',
            sub: 'Claude asks you first, one series at a time.',
            trailing: [
              _Check(
                label: 'Let Claude add to your queues',
                value: reading?.queuesAllowed ?? false,
                onChanged: reading?.url == null
                    ? null
                    : (on) => flip(() => mac.setQueuesAllowed(on)),
              ),
            ],
          ),
          _Row(
            label: 'Matches',
            sub: 'Claude asks you first. Saving can also change your comic files.',
            trailing: [
              _Check(
                label: 'Let Claude save matches',
                value: reading?.matchesAllowed ?? false,
                onChanged: reading?.url == null
                    ? null
                    : (on) => flip(() => mac.setMatchesAllowed(on)),
              ),
            ],
          ),
        ],
      SettingsSection.reader => [
          _Row(
              label: 'Annuals',
              sub: 'A series is finished once its annuals are read too.',
              trailing: [
                _Check(
                  label: 'Count annuals',
                  value: ref.watch(countAnnualsProvider),
                  onChanged: ref.read(countAnnualsProvider.notifier).set,
                ),
              ]),
          // Until they load, a save would write defaults over the rest.
          if (reader == null)
            const _Value('Loading…')
          else ...[
            _Choice(
              label: 'Page layout',
              value: reader.readingMode == 'scroll'
                  ? 'scroll'
                  : reader.pageLayout,
              options: const {
                'single': 'Single Page',
                'double': 'Two Pages',
                'scroll': 'Continuous',
              },
              onChanged: (v) => saveReader((r) => v == 'scroll'
                  ? r.copyWith(readingMode: 'scroll')
                  : r.copyWith(
                      readingMode: 'page',
                      pageLayout: v,
                      // As in the reader: Two Pages has no zoom steps.
                      zoomMode: v == 'double' ? 'off' : r.zoomMode)),
            ),
            _Choice(
              label: 'Reading direction',
              sub: 'A series you set in the reader keeps its own.',
              value: reader.readingDirection,
              options: const {
                'ltr': 'Left to right',
                'rtl': 'Right to left',
              },
              onChanged: (v) =>
                  saveReader((r) => r.copyWith(readingDirection: v)),
            ),
            _Choice(
              label: 'Page fit',
              value: macFit(reader.pageFit),
              options: const {
                'fitHeight': 'Height',
                'fitWidth': 'Width',
                'original': 'Original',
              },
              onChanged: (v) => saveReader((r) => r.copyWith(pageFit: v)),
            ),
            _Choice(
              label: 'Background',
              value: reader.theme == 'paper' ? 'white' : reader.theme,
              options: const {
                'black': 'Black',
                'sepia': 'Sepia',
                'white': 'Paper',
              },
              onChanged: (v) => saveReader((r) => r.copyWith(theme: v)),
            ),
            _Row(label: 'Clean up', trailing: [
              _Check(
                label: 'Crop empty borders',
                value: reader.cropBorders,
                onChanged: (on) =>
                    saveReader((r) => r.copyWith(cropBorders: on)),
              ),
              _Check(
                label: 'Sharpen soft scans',
                value: reader.sharpenPages,
                onChanged: (on) =>
                    saveReader((r) => r.copyWith(sharpenPages: on)),
              ),
            ]),
            _Choice(
              label: 'Page turn',
              sub: 'With Reduce Motion on, pages change at once.',
              value: reader.pageAnimation,
              options: const {
                'slide': 'Slide',
                'curl': 'Curl',
                'fade': 'Fade',
                'none': 'None',
              },
              onChanged: (v) =>
                  saveReader((r) => r.copyWith(pageAnimation: v)),
            ),
          ],
        ],
      SettingsSection.advanced => [
          const BackupRow(),
          if (s?.isUp ?? false)
            const _StorageRow()
          else
            const _Row(
                label: _StorageRow.label,
                sub: 'Available while the server is running.'),
          _Row(label: 'Server log', trailing: [
            ShopButton('Show Logs', onPressed: () => _run(context, mac.showLogs)),
          ]),
          _Row(
            label: 'Diagnostics',
            sub: 'For a problem report. $diagnosticsHold',
            trailing: [
              ShopButton(
                'Copy Diagnostics',
                onPressed: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  if (await _run(context, mac.copyDiagnostics)) {
                    messenger.showSnackBar(
                        const SnackBar(content: Text('Diagnostics copied.')));
                  }
                },
              ),
            ],
          ),
        ],
    };
    return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch, children: rows);
  }
}

int? _port(String text) {
  final p = int.tryParse(text.trim());
  return p != null && p >= 1 && p <= 65535 ? p : null;
}

String _connected(MacReadingServer s) => s.passwordReadable
    ? 'Connected. ${s.issuesRead ?? 0} '
        '${s.issuesRead == 1 ? 'issue' : 'issues'} read.'
    : "LCS can't read the saved password. Save it again.";

String _lastUsed(BuildContext context, DateTime? used) {
  if (used == null) return 'Not used yet.';
  final now = clock.now();
  final day = DateUtils.isSameDay(used, now)
      ? 'today'
      : DateUtils.isSameDay(used, DateUtils.addDaysToDate(now, -1))
          ? 'yesterday'
          : 'on ${MaterialLocalizations.of(context).formatShortDate(used)}';
  return 'Claude last used this $day at '
      '${TimeOfDay.fromDateTime(used).format(context)}.';
}

/// Who reads from this Mac, the last one first.
class _DevicesRow extends ConsumerStatefulWidget {
  static const _most = 8;
  const _DevicesRow();

  @override
  ConsumerState<_DevicesRow> createState() => _DevicesRowState();
}

class _DevicesRowState extends ConsumerState<_DevicesRow> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(connectedDevicesProvider.notifier).refresh();
    });
  }

  @override
  Widget build(BuildContext context) {
    final devices = ref.watch(connectedDevicesProvider);
    if (devices == null) return const SizedBox.shrink();
    final more = devices.length - _DevicesRow._most;
    return _Row(
      label: 'Devices',
      sub: [
        for (final d in byLastRead(devices).take(_DevicesRow._most))
          '${d.shownName}: ${lastReadLine(context, d)}',
        if (more > 0) 'and $more more',
        if (devices.isEmpty)
          'No iPad or iPhone has connected in the last month.'
        else
          "One you don't know? Change the password.",
      ].join('\n'),
    );
  }
}

class _ScheduleRow extends ConsumerWidget {
  const _ScheduleRow();
  static const label = 'Scan for new comics';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final schedule = ref.watch(_scheduleProvider);
    final value = schedule.value?.interval;
    if (value == null) {
      return _Row(
        label: label,
        sub: schedule.hasError ? "Couldn't load the schedule." : 'Loading…',
        trailing: [
          if (schedule.hasError)
            ShopButton('Retry',
                onPressed: () => ref.invalidate(_scheduleProvider)),
        ],
      );
    }
    return _Choice(
      label: label,
      sub: value.isEmpty
          ? null
          : 'On battery, LCS waits until the Mac is plugged in.',
      value: value,
      // config.yaml can hold an interval that isn't one of ours.
      options: {if (!_intervals.containsKey(value)) value: value, ..._intervals},
      onChanged: (v) async {
        final saved = await MacSettingsScreen._run(
          context,
          () => ref.read(apiClientProvider).requestJson(
              'PUT', '/admin/scan/schedule',
              body: {'interval': v.isEmpty ? 'off' : v}),
          failed: "Couldn't change the scan schedule.",
        );
        if (saved && context.mounted) ref.invalidate(_scheduleProvider);
      },
    );
  }
}

/// The hours in which no scan starts by itself, so that drives can sleep.
class _QuietRow extends ConsumerWidget {
  const _QuietRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final quiet = ref.watch(_scheduleProvider).value?.quiet;
    if (quiet == null) return const SizedBox.shrink();
    final hours = quiet.split('-');
    final (from, to) = hours.length == 2 ? (hours[0], hours[1]) : ('', '');

    Future<void> save(String value) async {
      final saved = await MacSettingsScreen._run(
        context,
        () => ref.read(apiClientProvider).requestJson(
            'PUT', '/admin/scan/schedule',
            body: {'quiet_hours': value}),
        failed: "Couldn't change the quiet hours.",
      );
      if (saved && context.mounted) ref.invalidate(_scheduleProvider);
    }

    String clock(int hour) => '${'$hour'.padLeft(2, '0')}:00';
    // config.yaml can hold a time that isn't a whole hour.
    List<String> times(String now, {String but = ''}) => {
          for (var h = 0; h < 24; h++) clock(h),
          if (now.isNotEmpty) now,
        }.where((t) => t != but).toList()
          ..sort();
    String name(String time) {
      final parts = time.split(':').map(int.tryParse).toList();
      return parts.length == 2 && parts[0] != null && parts[1] != null
          ? TimeOfDay(hour: parts[0]!, minute: parts[1]!).format(context)
          : time;
    }

    return _Row(
      label: 'Quiet hours',
      sub: 'No scan starts by itself then, so your drives can sleep. One runs '
          'right after.',
      trailing: [
        ShopPopup<String>(
          semanticLabel: from.isEmpty ? 'Quiet hours' : 'Quiet hours from',
          label: from.isEmpty ? 'Off' : name(from),
          checked: {from},
          items: [
            const ShopMenuItem('', 'Off'),
            for (final t in times(from, but: to)) ShopMenuItem(t, name(t)),
          ],
          onSelected: (v) {
            if (v == from) return;
            // The first choice gets a night's end, to change beside it.
            final end = to.isNotEmpty
                ? to
                : clock((int.parse(v.isEmpty ? '0' : v.substring(0, 2)) + 8) %
                    24);
            save(v.isEmpty ? '' : '$v-$end');
          },
        ),
        if (from.isNotEmpty) ...[
          const _Value('to'),
          ShopPopup<String>(
            semanticLabel: 'Quiet hours to',
            label: name(to),
            checked: {to},
            items: [
              for (final t in times(to, but: from)) ShopMenuItem(t, name(t)),
            ],
            onSelected: (v) {
              if (v != to) save('$from-$v');
            },
          ),
        ],
      ],
    );
  }
}

/// The disk space for covers and unpacked pages: how much, the most it may be,
/// and Clear.
class _StorageRow extends ConsumerWidget {
  const _StorageRow();
  static const label = 'Disk space';
  static const _limits = [1, 2, 5, 10, 20, 50];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final storage = ref.watch(_storageProvider);
    if (storage.isLoading && !storage.hasValue) {
      return const _Row(label: label, sub: 'Loading…');
    }
    if (storage.hasError) {
      return _Row(
        label: label,
        sub: "Couldn't load how much there is.",
        trailing: [
          ShopButton('Retry', onPressed: () => ref.invalidate(_storageProvider)),
        ],
      );
    }
    final s = storage.value;
    if (s == null) return const SizedBox.shrink();
    int bytes(String of) => (s[of] as num?)?.toInt() ?? 0;
    final limit = (s['limit_gb'] as num?) ?? 0;

    Future<bool> ask(String method, String failed, [Object? body]) async {
      final done = await MacSettingsScreen._run(
        context,
        () => ref
            .read(apiClientProvider)
            .requestJson(method, '/library/storage', body: body),
        failed: failed,
      );
      if (context.mounted) ref.invalidate(_storageProvider);
      return done;
    }

    String gb(num n) => 'Pages up to ${n == n.roundToDouble() ? n.round() : n} GB';
    return _Row(
      label: label,
      sub: 'Covers take ${formatBytes(bytes('covers'))}, unpacked pages '
          '${formatBytes(bytes('pages'))}. LCS makes them again when they are '
          'needed, so you lose nothing by clearing them.',
      trailing: [
        ShopPopup<num>(
          semanticLabel: 'The most that unpacked pages may take',
          label: gb(limit),
          checked: {limit},
          items: [
            for (final n in {..._limits, limit}.toList()..sort())
              ShopMenuItem<num>(n, gb(n)),
          ],
          onSelected: (v) {
            if (v != limit) {
              ask('PUT', "Couldn't change the limit.", {'limit_gb': v});
            }
          },
        ),
        ShopButton('Clear', onPressed: () async {
          final messenger = ScaffoldMessenger.of(context);
          if (await ask('DELETE', "Couldn't clear them. Try again.")) {
            messenger.showSnackBar(const SnackBar(
                content: Text('Cleared. Comics that are open keep their '
                    'pages.')));
          }
        }),
      ],
    );
  }
}

/// Back Up Now and Restore…, with what came of it under them.
class BackupRow extends ConsumerStatefulWidget {
  const BackupRow({super.key});

  @override
  ConsumerState<BackupRow> createState() => _BackupRowState();
}

class _BackupRowState extends ConsumerState<BackupRow> {
  String? _said;
  bool _busy = false;

  Future<void> _do(Future<String?> Function(MacServer) work) async {
    setState(() {
      _busy = true;
      _said = null;
    });
    String? said;
    try {
      said = await work(ref.read(macServerClientProvider));
    } catch (e) {
      debugPrint('mac settings: $e');
      said = (e is PlatformException ? e.message : null) ??
          "That didn't work. Try again.";
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _said = said;
      });
    }
  }

  Future<void> _restore() async {
    final keep = await askRestore(context);
    if (keep == null || !mounted) return;
    await _do((mac) => mac.restoreBackup(keepPlaces: keep));
  }

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: _said != null,
        child: _Row(
          label: 'Library backup',
          sub: _said ??
              'Matches, lists and reading places. Not the comics or your '
                  'password. To move to a new Mac, open the backup there when '
                  '$appName asks for your folders. LCS also keeps a copy of '
                  'the last seven nights on this disk.',
          trailing: [
            ShopButton('Back Up Now…',
                onPressed: _busy ? null : () => _do((mac) => mac.backUp())),
            ShopButton('Restore…', onPressed: _busy ? null : _restore),
          ],
        ),
      );
}

/// Says what restoring does. Null on Cancel, else whether reading places newer
/// than the backup's stay.
Future<bool?> askRestore(BuildContext context) => showShopDialog<bool>(
    context,
    overWindow: true,
    builder: (_) => const _RestoreDialog());

class _RestoreDialog extends StatefulWidget {
  const _RestoreDialog();

  @override
  State<_RestoreDialog> createState() => _RestoreDialogState();
}

class _RestoreDialogState extends State<_RestoreDialog> {
  bool _keep = true;

  @override
  Widget build(BuildContext context) => AlertDialog(
        backgroundColor: context.scheme.s1,
        title: const Text('Restore a backup?'),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                  'Matches and lists go back to how they were in the backup. '
                  'LCS keeps the library you have now, so you can go back to '
                  "it. Your comics aren't touched. The server restarts.",
                  style: TextStyle(fontSize: 13, color: context.scheme.t2)),
              const SizedBox(height: 12),
              _Check(
                label: 'Keep newer reading places',
                value: _keep,
                onChanged: (v) => setState(() => _keep = v),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, _keep),
              child: const Text('Choose Backup…')),
        ],
      );
}

/// A form row: a label on the left, its controls and a line about them on the
/// right.
class _Row extends ConsumerWidget {
  final String label;
  final String? sub;
  final List<Widget> trailing;
  const _Row({required this.label, this.sub, this.trailing = const []});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: 150,
          child: Padding(
            padding: EdgeInsets.only(top: trailing.isEmpty ? 0 : 5),
            child: Text('$label:',
                textAlign: TextAlign.end,
                style: TextStyle(fontSize: 13, height: 1.35, color: c.tx)),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (trailing.isNotEmpty)
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 28),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: trailing,
                  ),
                ),
              if (sub case final sub?)
                Padding(
                  padding: EdgeInsets.only(top: trailing.isEmpty ? 0 : 4),
                  child: Text(sub,
                      style: TextStyle(fontSize: 12, height: 1.45, color: c.t2)),
                ),
            ],
          ),
        ),
      ]),
    );
  }
}

class _Value extends ConsumerWidget {
  final String text;
  const _Value(this.text);

  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
        padding: const EdgeInsets.only(right: 4),
        child: Text(text,
            style: TextStyle(
                fontSize: 13, color: ShopColors.watch(ref, context).tx)),
      );
}

/// A Mac check box with its words; null [onChanged] dims it.
class _Check extends ConsumerWidget {
  final String label;
  final bool value;
  final ValueChanged<bool>? onChanged;
  const _Check(
      {required this.label, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    final change = onChanged;
    return MergeSemantics(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: change == null ? null : () => change(!value),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
            width: 18,
            height: 28,
            child: Checkbox(
              value: value,
              onChanged: change == null ? null : (v) => change(v!),
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.compact,
              activeColor: c.accent,
              checkColor: c.onAccent,
              side: BorderSide(color: c.t2, width: 1.5),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(4)),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(label,
                style: TextStyle(
                    fontSize: 13, color: change == null ? c.t2 : c.tx)),
          ),
        ]),
      ),
    );
  }
}

/// A row with a pop-up menu of [options] (value → name).
class _Choice<T> extends StatelessWidget {
  final String label;
  final String? sub;
  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;
  const _Choice({
    required this.label,
    this.sub,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => _Row(label: label, sub: sub, trailing: [
        ShopPopup<T>(
          semanticLabel: label,
          label: options[value] ?? '$value',
          checked: {value},
          items: [
            for (final e in options.entries) ShopMenuItem(e.key, e.value),
          ],
          onSelected: (v) {
            if (v != value) onChanged(v);
          },
        ),
      ]);
}

class _Swatch extends ConsumerWidget {
  final String name;
  final Color color;
  final bool selected;
  final VoidCallback onTap;
  const _Swatch({
    required this.name,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    return Semantics(
      button: true,
      selected: selected,
      label: '${name.replaceAll('-', ' ')} accent',
      child: InkResponse(
        onTap: onTap,
        radius: 16,
        // A ring apart from the colour, so it shows on every one.
        child: Container(
          width: 26,
          height: 26,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
                color: selected ? c.tx : Colors.transparent, width: 2),
          ),
          child: DecoratedBox(
              decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        ),
      ),
    );
  }
}

/// Asks for one value, saying first what changing it means ([note]); null when
/// cancelled. [check] returns what's wrong with the text, or null.
Future<String?> _ask(
  BuildContext context, {
  required String title,
  required String note,
  required String action,
  required String? Function(String) check,
  Future<void> Function(String)? save,
  String? Function(String)? warn,
  Future<String> Function()? suggest,
  String initial = '',
}) =>
    showShopDialog<String>(
      context,
      overWindow: true,
      builder: (_) => _AskDialog(
          title: title,
          note: note,
          action: action,
          check: check,
          save: save,
          warn: warn,
          suggest: suggest,
          initial: initial),
    );

class _AskDialog extends StatefulWidget {
  final String title, note, action, initial;
  final String? Function(String) check;

  /// Done before the dialog closes; what it throws is shown in the form.
  final Future<void> Function(String)? save;

  /// What speaks against the text, though it can be used: a second press does.
  final String? Function(String)? warn;

  /// Makes a text for people who don't want to think of one.
  final Future<String> Function()? suggest;
  const _AskDialog({
    required this.title,
    required this.note,
    required this.action,
    required this.check,
    required this.initial,
    this.save,
    this.warn,
    this.suggest,
  });

  @override
  State<_AskDialog> createState() => _AskDialogState();
}

class _AskDialogState extends State<_AskDialog> {
  late final _text = TextEditingController(text: widget.initial);
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  bool _saving = false;

  /// The text that was warned about.
  String? _warned;

  Future<void> _suggest() async {
    try {
      final text = await widget.suggest!();
      if (!mounted) return;
      setState(() {
        _error = _warned = null;
        _text.text = text;
      });
    } catch (e) {
      debugPrint('mac settings: $e');
    }
  }

  Future<void> _submit() async {
    if (_saving) return;
    final value = _text.text;
    var error = widget.check(value);
    if (error == null && value != _warned) {
      error = widget.warn?.call(value);
      _warned = error == null ? null : value;
    }
    if (error == null && widget.save != null) {
      _saving = true;
      try {
        await widget.save!(value);
      } catch (e) {
        debugPrint('mac settings: $e');
        error = (e is PlatformException ? e.message : null) ??
            "That didn't work. Try again.";
      }
      _saving = false;
      if (!mounted) return;
    }
    if (error == null) return Navigator.pop(context, value);
    setState(() => _error = error);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        backgroundColor: context.scheme.s1,
        title: Text(widget.title),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.note,
                  style: TextStyle(fontSize: 13, color: context.scheme.t2)),
              const SizedBox(height: 12),
              TextField(
                controller: _text,
                autofocus: true,
                autocorrect: false,
                enableSuggestions: false,
                style: TextStyle(color: context.scheme.tx),
                decoration: InputDecoration(errorText: _error, errorMaxLines: 3),
                onChanged: (v) {
                  if (_warned != null && v != _warned) {
                    setState(() => _error = _warned = null);
                  }
                },
                onSubmitted: (_) => _submit(),
              ),
              if (widget.suggest != null) ...[
                const SizedBox(height: 10),
                ShopButton('Suggest One', onPressed: _suggest),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: _submit,
              child: Text(_warned == null ? widget.action : 'Use It Anyway')),
        ],
      );
}

/// Asks for the reading server's address and password, and saves them only once
/// that server took them. Closing it, or Cancel, ends a running check.
class _ReadingServerDialog extends ConsumerStatefulWidget {
  final String initial;
  const _ReadingServerDialog({required this.initial});

  @override
  ConsumerState<_ReadingServerDialog> createState() =>
      _ReadingServerDialogState();
}

class _ReadingServerDialogState extends ConsumerState<_ReadingServerDialog> {
  late final _url = TextEditingController(text: widget.initial);
  final _password = TextEditingController();
  final _urlFocus = FocusNode(), _passwordFocus = FocusNode();
  String? _error;

  /// The running check's; null when none is. An answer for another is ignored.
  http.Client? _client;
  bool _saving = false;
  bool get _busy => _client != null || _saving;

  @override
  void dispose() {
    _endCheck();
    _url.dispose();
    _password.dispose();
    _urlFocus.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  /// Back to the form, saying [error], with the cursor in [field].
  void _edit(FocusNode field, [String? error]) {
    setState(() {
      _client = null;
      _saving = false;
      _error = error;
    });
    // The fields can take focus again only once they're rebuilt.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Not from under a screen the menu bar opened.
      if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
        field.requestFocus();
      }
    });
  }

  void _endCheck() {
    _client?.close();
    _client = null;
  }

  void _cancelCheck() {
    if (_saving) return;
    _endCheck();
    _edit(_urlFocus);
  }

  Future<void> _check() async {
    if (_busy) return;
    final url = normalizeReadingUrl(_url.text);
    final password = _password.text;
    if (url == null) {
      return _edit(_urlFocus, 'Enter an address like http://homelab:8080.');
    }
    if (password.isEmpty) return _edit(_passwordFocus, 'Enter a password.');
    final client = ref.read(readingHttpProvider)();
    setState(() {
      _client = client;
      _error = null;
    });
    final result = await checkReadingServer(client, url, password);
    if (_client != client) return; // cancelled, which closed it
    client.close();
    switch (result.problem) {
      case ReadingProblem.password:
        return _edit(_passwordFocus, 'The reading server refused the password.');
      case ReadingProblem.tooManyTries:
        return _edit(
            _passwordFocus,
            'Too many wrong passwords from this Mac. Wait a few minutes, then '
            'try again.');
      case ReadingProblem.unreachable:
        return _edit(
            _urlFocus,
            "Can't reach your reading server at $url. Is the Mac on your home "
            'network or Tailscale?');
      case ReadingProblem.notComics:
        return _edit(_urlFocus, "$url answered, but it isn't a comic server.");
      case null:
    }
    setState(() {
      _client = null;
      _saving = true;
    });
    var saved = false;
    try {
      await ref
          .read(macServerClientProvider)
          .setReadingServer(url, password, result.issuesRead!);
      saved = true;
    } catch (e) {
      debugPrint('mac settings: $e');
    }
    if (!mounted) return;
    // After a failure too: the old server may have lost its password.
    ref.invalidate(_readingServerProvider);
    // The menu bar stays live: it can have opened a screen over this form, or
    // closed the form.
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    if (!saved) {
      return _edit(_urlFocus, "Couldn't save the reading server. Try again.");
    }
    route.isCurrent
        ? Navigator.pop(context)
        : Navigator.of(context).removeRoute(route);
  }

  @override
  Widget build(BuildContext context) {
    final note = TextStyle(fontSize: 13, color: context.scheme.t2);
    void typed(String _) => setState(() => _error = null);
    return PopScope(
      // Esc cancels a running check first, then closes.
      canPop: !_busy,
      onPopInvokedWithResult: (popped, _) {
        // Closed by a menu command: before the fade out ends.
        popped ? _endCheck() : _cancelCheck();
      },
      child: AlertDialog(
        backgroundColor: context.scheme.s1,
        scrollable: true,
        title: const Text('Reading server'),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                  'The comic server your iPad reads from. Claude will see your '
                  "series, issues and reading history. They're sent to "
                  'Anthropic when you ask Claude about them.',
                  style: note),
              const SizedBox(height: 12),
              TextField(
                controller: _url,
                focusNode: _urlFocus,
                enabled: !_busy,
                autofocus: true,
                autocorrect: false,
                enableSuggestions: false,
                keyboardType: TextInputType.url,
                textInputAction: TextInputAction.next,
                style: TextStyle(color: context.scheme.tx),
                decoration: const InputDecoration(labelText: 'Address'),
                onChanged: typed,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _password,
                focusNode: _passwordFocus,
                enabled: !_busy,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                style: TextStyle(color: context.scheme.tx),
                decoration: const InputDecoration(labelText: 'Password'),
                onChanged: typed,
                onSubmitted: (_) => _check(),
              ),
              if (normalizeReadingUrl(_url.text)?.startsWith('http:') ??
                  false) ...[
                const SizedBox(height: 12),
                Text("The password isn't encrypted on the network.",
                    style: note),
              ],
              if (_error case final error?) ...[
                const SizedBox(height: 12),
                Semantics(
                  liveRegion: true,
                  child: Text(error,
                      style: TextStyle(
                          fontSize: 13,
                          color: Theme.of(context).colorScheme.error)),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: _saving
                  ? null
                  : _client != null
                      ? _cancelCheck
                      : () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: _busy ? null : _check,
              child: Text(_busy ? 'Checking…' : 'Check and Save')),
        ],
      ),
    );
  }
}
