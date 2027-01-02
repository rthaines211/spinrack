import 'dart:async';
import 'dart:convert';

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
import '../providers/mac_sizes.dart';
import '../providers/series_reading_provider.dart';
import '../providers/providers.dart';
import '../providers/scheme_provider.dart';
import '../providers/settings_provider.dart';
import '../services/page_transform_calculator.dart' show macFit;
import '../services/api_client.dart';
import '../services/api_error.dart';
import '../services/mac_server.dart';
import '../services/reading_server.dart';
import '../widgets/comicvine_key_dialog.dart';
import '../widgets/connect_device.dart';
import '../widgets/mac_devices.dart';
import '../widgets/mac_actions.dart' show copyReport, diagnosticsHold;
import '../widgets/save_details.dart';
import '../widgets/shop_dialog.dart';
import '../widgets/shop_parts.dart';

part 'mac_settings_claude.dart';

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

/// The language whose editions the server looks for first ('' = the originals), and
/// the ones to choose from by code. Null from an older server.
final _languageProvider = FutureProvider.autoDispose<
    ({String language, Map<String, String> names})?>((ref) async {
  try {
    final r = await ref
        .watch(apiClientProvider)
        .requestJson('GET', '/admin/language') as Map;
    return (
      language: r['language'] as String? ?? '',
      names: {
        for (final l in (r['languages'] as List).cast<Map>())
          l['code'] as String: l['name'] as String,
      },
    );
  } on ApiException catch (e) {
    if (e.statusCode == 404) return null;
    rethrow;
  }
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

/// The nightly copies' second place. Null from an older server.
final _copiesProvider =
    FutureProvider.autoDispose<Map<String, dynamic>?>((ref) async {
  try {
    final copies = await ref
        .watch(apiClientProvider)
        .requestJson('GET', '/library/copies') as Map<String, dynamic>;
    if (copies['copying'] == true) {
      final again = Timer(const Duration(seconds: 3), ref.invalidateSelf);
      ref.onDispose(again.cancel);
    }
    return copies;
  } on ApiException catch (e) {
    if (e.statusCode == 404) return null;
    rethrow;
  }
}, retry: (_, _) => null);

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

/// The section on show: the one looked at last, also after a restart, or the
/// one a link asked for.
class SettingsSectionNotifier extends Notifier<SettingsSection> {
  static const _key = 'mac_settings_tab';

  @override
  SettingsSection build() {
    final saved = ref.watch(sharedPrefsProvider).getString(_key);
    return SettingsSection.values.asNameMap()[saved] ?? SettingsSection.general;
  }

  void show(SettingsSection section) {
    state = section;
    ref.read(sharedPrefsProvider).setString(_key, section.name);
  }
}

final settingsSectionProvider =
    NotifierProvider<SettingsSectionNotifier, SettingsSection>(
        SettingsSectionNotifier.new);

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
  @override
  Widget build(BuildContext context) {
    final section = ref.watch(settingsSectionProvider);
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
            section: section,
            onSelect: ref.read(settingsSectionProvider.notifier).show,
          ),
          Flexible(
            child: SingleChildScrollView(
              key: ValueKey(section),
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 20),
              child: ShopCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ShopHeading(section.title),
                    const SizedBox(height: 10),
                    _Section(section),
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
                  autofocus: s == section,
                  borderRadius: BorderRadius.circular(8),
                  focusColor: s == section
                      ? ShopColors.onSign.withValues(alpha: 0.18)
                      : c.accent.withValues(alpha: 0.2),
                  onTap: () => onSelect(s),
                  child: SizedBox(
                    width: grown(context, 78),
                    height: grown(context, 50),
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
    final badFile = section == SettingsSection.advanced
        ? ref.watch(macDataFileProvider).value
        : null;
    final blocked = s?.keyBlocked ?? false;
    final refused = hasKey && ref.watch(macKeyRefusedProvider);

    String? shortPassword(String v) => v.trim().length < 6
        ? 'That is short, so someone on your network could guess it.'
        : null;

    Future<void> changePassword() async {
      final v = (await _ask(context,
          title: 'Change the password?',
          note: 'Devices that use the password need the new one before they '
              'can read again. Those with a key of their own stay connected. '
              'The server restarts.',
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

    Future<void> startOver() async {
      if (!await confirmShop(context,
          overWindow: true,
          title: 'Start over with an empty LCS?',
          body: 'LCS forgets your series and matches, your collections and '
              'other lists, its folders and settings, and where you are in '
              'each comic, on your iPad and iPhone too.\n\n'
              'Your comics stay as they are, and so do your password and '
              'ComicVine key. LCS keeps a copy of the rest, and Restore '
              'brings it back. LCS then opens again, empty.',
          action: 'Start Over',
          danger: true,
          onReturn: false)) {
        return;
      }
      if (context.mounted) {
        await _run(context, mac.startOver,
            failed: "Couldn't start over. Nothing was changed.");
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
          _Row(
              label: 'While plugged in',
              sub: 'The screen still turns off.',
              trailing: [
                _Check(
                  label: 'Keep this Mac awake while LCS is open',
                  value: s?.keepAwake ?? false,
                  onChanged: (on) => _run(context, () => mac.setKeepAwake(on)),
                ),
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
          _Choice(
            label: 'Text size',
            sub: 'For the words in LCS. SpinRack has its own.',
            value: ref.watch(textSizeProvider),
            options: {for (final t in TextSize.values) t: t.label},
            onChanged: ref.read(textSizeProvider.notifier).set,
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
          const _UpdatesRow(),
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
            sub: blocked
                ? "Your Mac's keychain has the key and won't give it to LCS, "
                    "so new series aren't looked up. Save it again to go on."
                : refused
                ? "ComicVine didn't accept this key, so new series aren't "
                    'looked up. Change it to go on.'
                : hasKey
                ? 'Series are looked up on ComicVine. The Inbox has the ones '
                    'to check.'
                : 'Free. LCS uses it to look up what your series are.',
            trailing: [
              _Value(blocked
                  ? 'Blocked'
                  : refused
                  ? 'Refused'
                  : hasKey
                      ? 'Set'
                      : 'Not set'),
              ShopButton(
                  blocked
                      ? 'Save Again…'
                      : hasKey
                          ? 'Change…'
                          : 'Add…',
                  onPressed: () => showShopDialog<void>(context,
                      overWindow: true,
                      builder: (_) => const ComicVineKeyDialog())),
              if (hasKey || blocked) ShopButton('Remove', onPressed: removeKey),
            ],
          ),
          if (s?.isUp ?? false)
            ...const [_LanguageRow(), _ScheduleRow(), _QuietRow()]
          else
            const _Row(
                label: _ScheduleRow.label,
                sub: 'Available while the server is running.'),
          if (s?.isUp ?? false)
            const _SavingRow()
          else
            const _Row(
                label: _SavingRow.label,
                sub: 'Available while the server is running.'),
        ],
      SettingsSection.claude => const [_ClaudeRows()],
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
              sub: 'A series you set in the reader keeps its own, on your '
                  'other devices too.',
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
          const _StartingRow(),
        ],
      SettingsSection.advanced => [
          const BackupRow(),
          if (s?.isUp ?? false) const CopiesRow(),
          _Row(
            label: 'Matching data',
            sub: badFile?.text ??
                [
                  'Most people don\'t need this. It is a copy of a comics '
                      'database in one file, such as the Grand Comics '
                      'Database\'s, free from comics.org. With one, LCS finds '
                      'out what your series are without the internet or a key.',
                  ?s?.matchingData,
                ].join('\n'),
            trailing: [
              ShopButton(badFile == null ? 'Choose…' : 'Choose Again…',
                  onPressed: () => _run(context, mac.chooseMatchingData)),
              if (s?.matchingData != null)
                ShopButton('Remove',
                    onPressed: () => _run(context, mac.clearMatchingData)),
            ],
          ),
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
                  if (await _run(context, () => copyReport(ref))) {
                    messenger.showSnackBar(
                        const SnackBar(content: Text('Diagnostics copied.')));
                  }
                },
              ),
            ],
          ),
          _Row(
            label: 'Start over',
            sub: 'Empties LCS and shows the first setup again. Your comics stay '
                'as they are.',
            trailing: [
              if (s?.startedOver ?? false)
                ShopButton('Show Copies',
                    onPressed: () => _run(context, mac.showStartOverCopies)),
              ShopButton('Start Over…', onPressed: startOver),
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

/// "today at 3:14 PM", "yesterday at …", "on Jan 5, 2027 at …".
String _when(BuildContext context, DateTime at) {
  final now = clock.now();
  final day = DateUtils.isSameDay(at, now)
      ? 'today'
      : DateUtils.isSameDay(at, DateUtils.addDaysToDate(now, -1))
          ? 'yesterday'
          : 'on ${MaterialLocalizations.of(context).formatShortDate(at)}';
  return '$day at ${TimeOfDay.fromDateTime(at).format(context)}';
}

/// Whether LCS looks for a newer LCS by itself. Null in a copy that doesn't
/// update itself.
final _updatesProvider = FutureProvider.autoDispose((ref) {
  final back = AppLifecycleListener(onResume: ref.invalidateSelf);
  ref.onDispose(back.dispose);
  return ref.watch(macServerClientProvider).updates();
}, retry: (_, _) => null);

class _UpdatesRow extends ConsumerWidget {
  const _UpdatesRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(_updatesProvider);
    if (!state.hasValue) return const SizedBox.shrink();
    final mac = ref.read(macServerClientProvider);
    final updates = state.value;
    if (updates == null) {
      return const _Row(
          label: 'Updates', sub: "This copy of LCS doesn't update itself.");
    }
    return _Row(
      label: 'Updates',
      sub: switch (updates.lastCheck) {
        final at? => 'Last checked ${_when(context, at)}.',
        null => 'Not checked yet.',
      },
      trailing: [
        _Check(
          label: 'Check for updates by itself',
          value: updates.automatic,
          onChanged: (on) async {
            await MacSettingsScreen._run(
                context, () => mac.setUpdatesAutomatic(on));
            if (context.mounted) ref.invalidate(_updatesProvider);
          },
        ),
        ShopButton('Check Now…', onPressed: () async {
          await MacSettingsScreen._run(context, mac.checkForUpdates);
          // The answer comes from GitHub, in a window of its own.
          await Future<void>.delayed(const Duration(seconds: 5));
          if (context.mounted) ref.invalidate(_updatesProvider);
        }),
      ],
    );
  }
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
      trailing: [
        if (devices.isNotEmpty)
          ShopButton('Manage Devices…', onPressed: () => showDevices(context)),
      ],
      sub: [
        for (final d in byLastRead(devices).take(_DevicesRow._most))
          '${d.shownName}: ${lastReadLine(context, d)}',
        if (more > 0) 'and $more more',
        if (devices.isEmpty)
          'No iPad or iPhone has connected in the last month.'
        else
          "One you don't know? Remove it there, or change the password.",
      ].join('\n'),
    );
  }
}

/// Which editions come first when a series is looked up. Absent with a server that
/// can't say.
class _LanguageRow extends ConsumerWidget {
  const _LanguageRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(_languageProvider).value;
    if (now == null) return const SizedBox.shrink();
    return _Choice(
      label: 'Editions in',
      sub: now.language.isEmpty
          ? 'Read in another language? LCS can look for those editions first.'
          : 'LCS looks for these first. Series that are matched already stay '
              'as they are.',
      value: now.language,
      options: {'': 'Original language', ...now.names},
      onChanged: (v) async {
        final saved = await MacSettingsScreen._run(
          context,
          () => ref
              .read(apiClientProvider)
              .requestJson('PUT', '/admin/language', body: {'language': v}),
          failed: "Couldn't change the language.",
        );
        if (saved && context.mounted) ref.invalidate(_languageProvider);
      },
    );
  }
}

/// How an iPad or iPhone begins the first time it connects.
class _StartingRow extends ConsumerWidget {
  const _StartingRow();

  static const _choices = {
    'reading_direction': (
      'Reading direction',
      {'ltr': 'Left to right', 'rtl': 'Right to left'}
    ),
    'page_fit': (
      'Page fit',
      {
        'fitScreen': 'Whole page',
        'fitWidth': 'Fit width',
        'fitHeight': 'Fit height',
      }
    ),
    'reading_mode': (
      'Page layout',
      {'page': 'Page by page', 'scroll': 'Continuous'}
    ),
    'page_animation': (
      'Page turn',
      {'slide': 'Slide', 'fade': 'Fade', 'none': 'No animation'}
    ),
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Nothing to choose in an LCS that is off, or has no such thing.
    if (!ref.watch(keepsSeriesReadingProvider) ||
        !ref.watch(macServerUpProvider)) {
      return const SizedBox.shrink();
    }
    final now = ref.watch(startingSettingsProvider).value;
    if (now == null) return const SizedBox.shrink();
    return _Row(
      label: 'New iPads and iPhones',
      sub: 'How one you connect from now on starts. The ones you have stay as '
          'they are, and each can be changed on the device.',
      trailing: [
        for (final MapEntry(key: name, value: (label, options))
            in _choices.entries)
          ShopPopup<String>(
            semanticLabel: '$label on a new device',
            label: options[now[name]] ?? options.values.first,
            checked: {
              options.containsKey(now[name]) ? now[name]! : options.keys.first
            },
            items: [
              for (final e in options.entries) ShopMenuItem(e.key, e.value),
            ],
            onSelected: (v) => MacSettingsScreen._run(
                context,
                () =>
                    ref.read(startingSettingsProvider.notifier).choose(name, v),
                failed: "Couldn't save that. Try again."),
          ),
      ],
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

/// Whether details are written into the comic files. Off until someone read what
/// it does.
class _SavingRow extends ConsumerWidget {
  const _SavingRow();
  static const label = 'Comic files';

  static String _says(SavingState s) => [
        if (!s.on && !s.writable)
          "LCS can't write in one of your comics folders, so it can't be "
              'turned on.'
        else if (!s.on)
          "Off: LCS keeps matches and edits in its own library and doesn't "
              'change your comics.'
        else if (s.waiting > 0)
          '${comicsCount(s.waiting)} still to be written.'
        else
          'Every match and edit is written into the comic.',
        if (s.on && s.failed > 0)
          "${comicsCount(s.failed)} couldn't be written. The Files view of the "
              'series says why.',
        if (s.originals > 0)
          '${comicsCount(s.originals)} kept as '
              '${s.originals == 1 ? 'it was' : 'they were'}, '
              '${formatBytes(s.originalBytes)}.',
      ].join('\n');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(savingStateProvider);
    final s = state.value;
    if (s == null) {
      return _Row(
        label: label,
        sub: state.hasError ? "Couldn't ask the server about this." : 'Loading…',
        trailing: [
          if (state.hasError)
            ShopButton('Retry',
                onPressed: () => ref.invalidate(savingStateProvider)),
        ],
      );
    }
    Future<void> set(bool on) async {
      SavingChoice? choice;
      if (on) {
        // As it is now: comics may have joined since this page opened.
        final now = await ref.refresh(savingStateProvider.future).then<SavingState?>(
            (v) => v, onError: (_) => null);
        if (!context.mounted) return;
        choice = await askSaving(context, now ?? s);
        if (choice == null || !context.mounted) return;
      }
      await MacSettingsScreen._run(
          context,
          () => setSaving(ref.read(apiClientProvider), on,
              onlyNew: choice == SavingChoice.onlyNew),
          failed: "Couldn't change that. Try again.");
      if (!context.mounted) return;
      ref
        ..invalidate(savingStateProvider)
        ..invalidate(savingOnProvider);
    }

    return _Row(label: label, sub: _says(s), trailing: [
      _Check(
        label: 'Save details in the comics',
        value: s.on,
        onChanged: s.on || s.writable ? set : null,
      ),
      if (s.originals > 0)
        ShopButton('Show Copies',
            onPressed: () => MacSettingsScreen._run(context, () async {
                  for (final f in s.originalFolders) {
                    await ref.read(macServerClientProvider).revealInFinder(f);
                  }
                })),
    ]);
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

/// The folder on another disk that gets the nightly copies too.
class CopiesRow extends ConsumerStatefulWidget {
  const CopiesRow({super.key});
  static const label = 'Copies on another disk';

  @override
  ConsumerState<CopiesRow> createState() => _CopiesRowState();
}

class _CopiesRowState extends ConsumerState<CopiesRow> {
  bool _busy = false;
  String? _failed;

  Future<void> _set(String dir) async {
    setState(() {
      _busy = true;
      _failed = null;
    });
    String? failed;
    try {
      // The server makes the first copy before it answers.
      await ref.read(apiClientProvider).requestJson('PUT', '/library/copies',
          body: {'dir': dir}, timeout: const Duration(seconds: 40));
    } catch (e) {
      debugPrint('copies: $e');
      failed = apiErrorText(e);
    }
    if (!mounted) return;
    ref.invalidate(_copiesProvider);
    setState(() {
      _busy = false;
      _failed = failed;
    });
  }

  Future<void> _choose() async {
    final dir = await ref.read(macServerClientProvider).chooseCopiesFolder();
    if (dir != null && mounted) await _set(dir);
  }

  @override
  Widget build(BuildContext context) {
    final copies = ref.watch(_copiesProvider);
    if (copies.hasError) {
      return _Row(
        label: CopiesRow.label,
        sub: "Couldn't load where they go.",
        trailing: [
          ShopButton('Retry', onPressed: () => ref.invalidate(_copiesProvider)),
        ],
      );
    }
    final c = copies.value;
    if (c == null) return const SizedBox.shrink();
    final dir = c['dir'] as String? ?? '';
    final problem = c['problem'] as String? ?? '';
    final last = DateTime.tryParse(c['last'] as String? ?? '')?.toLocal();
    final words = MaterialLocalizations.of(context);
    return _Row(
      label: CopiesRow.label,
      live: true,
      sub: _busy
          ? 'Making the first copy…'
          : _failed ??
              (dir.isEmpty
                  ? 'If this disk breaks, its copies go with it. Choose a '
                      'folder on another disk or in iCloud Drive, and each '
                      "night's copy goes there too. It holds what you read, not "
                      'your comics.'
                  : [
                      if (problem.isNotEmpty)
                        problem
                      else if (c['copying'] == true)
                        'Copying now…',
                      if (last != null)
                        'Last copy ${words.formatShortMonthDay(last)}, '
                            '${TimeOfDay.fromDateTime(last).format(context)}.',
                      'LCS keeps seven, in “${c['folder']}” there.',
                    ].join(' ')),
      trailing: [
        if (dir.isNotEmpty) _Value(dir),
        ShopButton(dir.isEmpty ? 'Choose Folder…' : 'Change…',
            onPressed: _busy ? null : _choose),
        if (dir.isNotEmpty)
          ShopButton('Turn Off', onPressed: _busy ? null : () => _set('')),
      ],
    );
  }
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

  /// [sub] is the answer to a press: VoiceOver says it when it changes.
  final bool live;
  const _Row(
      {required this.label,
      this.sub,
      this.trailing = const [],
      this.live = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: grown(context, 150),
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
                  constraints:
                      BoxConstraints(minHeight: grown(context, 28)),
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
                  child: Semantics(
                    liveRegion: live,
                    child: Text(sub,
                        style:
                            TextStyle(fontSize: 12, height: 1.45, color: c.t2)),
                  ),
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
            height: grown(context, 28),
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
