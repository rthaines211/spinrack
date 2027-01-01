import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../config/flavor.dart';
import '../services/app_logger.dart';
import '../config/list_colors.dart';
import '../config/shop_colors.dart';
import '../providers/collection_provider.dart';
import '../providers/mac_library_provider.dart';
import '../providers/connected_devices_provider.dart';
import '../providers/mac_server_provider.dart';
import '../providers/providers.dart';
import '../screens/mac_settings_screen.dart';
import '../services/api_client.dart';
import 'lcs_mark.dart';
import 'mac_licenses.dart';
import 'mark_with_undo.dart';
import 'privacy_sheet.dart';
import 'shop_dialog.dart';
import 'shop_parts.dart';
import 'whats_new.dart';

// What the Mac's menu bar and its sidebar both open.

/// Whether Settings is in front.
bool inMacSettings(NavigatorState? nav) {
  String? front;
  nav?.popUntil((r) {
    front = r.settings.name;
    return true; // only looks: pops nothing
  });
  return front == macSettingsRouteName;
}

/// The question before Stop while [reading], the names of devices, are in use;
/// the menu bar panel has the same words (`PanelWords.stopQuestion`).
String? stopQuestion(List<String> reading) {
  if (reading.isEmpty) return null;
  final who = switch (reading) {
    [final a] => 'Someone is reading on “$a”.',
    [final a, final b] => '“$a” and “$b” are being read on.',
    _ => '${reading.length} devices are being read on.',
  };
  return "$who Pages they haven’t loaded yet won’t open until you start the "
      'server again.';
}

/// Stops the server, and asks first while someone reads.
Future<void> stopServer(BuildContext context, WidgetRef ref) async {
  final mac = ref.read(macServerClientProvider);
  final question = ref.read(macServerProvider)?.isUp ?? false
      ? stopQuestion(await readingNow(ref.read(apiClientProvider),
          ref.read(serverConfigProvider).deviceId))
      : null;
  if (question != null) {
    if (!context.mounted ||
        !await confirmShop(context,
            title: 'Stop the server?', body: question, action: 'Stop')) {
      return;
    }
  }
  await mac.stop();
}

/// Opens Settings, unless it's already in front: at [section], or where it was
/// left.
void openMacSettings(BuildContext context, {SettingsSection? section}) {
  if (section != null) {
    ProviderScope.containerOf(context, listen: false)
        .read(settingsSectionProvider.notifier)
        .show(section);
  }
  final nav = Navigator.of(context, rootNavigator: true);
  if (!inMacSettings(nav)) nav.push(macSettingsRoute());
}

bool _privacyOpen = false;

/// What LCS keeps and where it goes online, as a panel like About's.
Future<void> openMacPrivacy(BuildContext context) async {
  if (_privacyOpen) return; // once
  _privacyOpen = true;
  try {
    await showShopPanel<void>(context, child: const _MacPrivacy());
  } finally {
    _privacyOpen = false;
  }
}

class _MacPrivacy extends ConsumerWidget {
  const _MacPrivacy();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    return Padding(
      padding: const EdgeInsets.all(22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const ShopHeading('Privacy', size: 20),
          const SizedBox(height: 12),
          Flexible(
            child: SingleChildScrollView(
              child: SelectableText(macPrivacyPolicyText,
                  style: TextStyle(fontSize: 13, height: 1.45, color: c.tx)),
            ),
          ),
          const SizedBox(height: 18),
          Row(children: [
            ShopLink('The same text online',
                onTap: () => ref
                    .read(macServerClientProvider)
                    .openUrl(privacyPolicyUrl)),
            const Spacer(),
            ShopButton('Close', onPressed: () => Navigator.pop(context)),
          ]),
        ],
      ),
    );
  }
}

void openMacLicenses(BuildContext context) => showMacLicenses(context);

/// Where a problem with LCS is reported, as the privacy text says: the form in
/// .github/ISSUE_TEMPLATE. Until that is on `main`, GitHub shows an empty issue.
const macProblemUrl =
    'https://github.com/rthaines211/spinrack/issues/new?template=lcs-problem.yml';

/// Where it goes by email; the address on getspinrack.app's support page.
const macProblemEmail = 'ryan@getspinrack.app';

/// A mail draft for a problem report.
String macProblemMail(String version) {
  // Not Uri's query: that writes a space as +, which mail apps show.
  String part(String s) => Uri.encodeComponent(s);
  return 'mailto:$macProblemEmail?subject=${part('LCS $version: a problem')}'
      '&body=${part('What happened, and what did you expect?\r\n\r\n\r\n'
          'Paste the report below this line with ⌘V:\r\n\r\n')}';
}

/// What the diagnostics hold, said before they're copied: a report on GitHub
/// is public.
const diagnosticsHold =
    'LCS leaves out your name, where your folders are, your passwords and your '
    'ComicVine key. It can name your comics. Reports on GitHub are public.';

/// Puts a problem report on the clipboard.
Future<void> copyReport(WidgetRef ref) {
  final all = ref.read(allSeriesProvider);
  return ref.read(macServerClientProvider).copyDiagnostics(
      series: all.length,
      issues: all.fold<int>(0, (n, s) => n + s.issueCount),
      window: AppLogger.instanceOrNull?.trouble() ?? const []);
}

bool _aboutOpen = false;

/// Asks where to save the library as a table and saves it there.
Future<void> saveLibraryTable(BuildContext context) => _saveTable(
    context,
    'LCS Library',
    (api) async => (
          bytes: await api.fetchLibraryTable(),
          said: 'Saved your library as a table.'
        ));

/// The same for everything that was read.
Future<void> saveHistoryTable(BuildContext context) =>
    _saveTable(context, 'LCS Reading History', (api) async {
      final (:bytes, :leftOut) = await api.fetchHistoryTable();
      return (
        bytes: bytes,
        said: switch (leftOut) {
          0 => 'Saved your reading history as a table.',
          1 => 'Saved your reading history, without 1 comic of a hidden series.',
          _ => 'Saved your reading history, without $leftOut comics of hidden '
              'series.',
        },
      );
    });

/// `savePage` of the reader's channel takes any file.
Future<void> _saveTable(BuildContext context, String name,
    Future<({Uint8List bytes, String said})> Function(ApiClient) fetch) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    final (:bytes, :said) = await fetch(container.read(apiClientProvider));
    final day = clock.now().toIso8601String().substring(0, 10);
    final saved = await const MethodChannel('app.spinrack/reader')
        .invokeMethod<bool>(
            'savePage', {'bytes': bytes, 'name': '$name $day.xlsx'});
    if (saved == true) sayDone(messenger, said);
  } catch (e) {
    sayDone(
        messenger,
        switch (e) {
          PlatformException(message: final m?) => m,
          ApiException(statusCode: 404) => 'This LCS server is too old for that.',
          _ => "Couldn't save the table. Try again.",
        });
  }
}

/// The version, updates, reporting a problem, and the texts.
Future<void> openMacAbout(BuildContext context) async {
  if (_aboutOpen) return;
  _aboutOpen = true;
  try {
    await showShopPanel<void>(context, width: 380, child: const _MacAbout());
  } finally {
    _aboutOpen = false;
  }
}

class _MacAbout extends ConsumerStatefulWidget {
  const _MacAbout();

  @override
  ConsumerState<_MacAbout> createState() => _MacAboutState();
}

class _MacAboutState extends ConsumerState<_MacAbout> {
  late final _info = PackageInfo.fromPlatform();
  /// Where the copied report goes; null until it is copied.
  String? _copied;

  /// The report goes on the clipboard: it is too long for a link, and what is
  /// sent stays up to the person.
  Future<void> _report({required bool email}) async {
    final mac = ref.read(macServerClientProvider);
    await copyReport(ref);
    if (mounted) {
      setState(() => _copied = email
          ? 'Your diagnostics are on the clipboard. Paste them into the email. '
              'If no email opened, write to $macProblemEmail.'
          : 'Your diagnostics are on the clipboard. Paste them into the report '
              'on GitHub.');
    }
    await mac.openUrl(
        email ? macProblemMail((await _info).version) : macProblemUrl);
  }

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    final quiet = TextStyle(fontSize: 13, height: 1.4, color: c.t2);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 18),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const LcsMark(size: 60, background: Color(0xFF1B1720), radius: 14),
        const SizedBox(height: 12),
        ShopHeading(macAppFullName, size: 18),
        const SizedBox(height: 4),
        FutureBuilder(
          future: _info,
          builder: (_, info) => SelectableText(
              info.hasData
                  ? 'Version ${info.data!.version} (${info.data!.buildNumber})'
                  : ' ',
              style: quiet),
        ),
        const SizedBox(height: 16),
        ShopButton('Check for Updates…',
            primary: true,
            height: 30,
            onPressed: () =>
                ref.read(macServerClientProvider).checkForUpdates()),
        const SizedBox(height: 8),
        ShopButton('Report a Problem by Email…',
            height: 30, onPressed: () => _report(email: true)),
        const SizedBox(height: 8),
        ShopButton('Report on GitHub…',
            height: 30, onPressed: () => _report(email: false)),
        const SizedBox(height: 10),
        Semantics(
          liveRegion: true,
          child: Text(
              _copied ??
                  'Both copy your diagnostics for you to paste. $diagnosticsHold',
              textAlign: TextAlign.center,
              style: quiet),
        ),
        const SizedBox(height: 16),
        Divider(height: 1, color: c.hair),
        const SizedBox(height: 12),
        Row(children: [
          if (ref.watch(whatsNewProvider).value case final news?
              when news.isNotEmpty) ...[
            ShopLink("What's New", onTap: () async {
              final version = (await _info).version;
              if (context.mounted) await showWhatsNew(context, news, version);
            }),
            const SizedBox(width: 16),
          ],
          ShopLink('Privacy', onTap: () => openMacPrivacy(context)),
          const SizedBox(width: 16),
          ShopLink('Licenses', onTap: () => openMacLicenses(context)),
          const Spacer(),
          ShopButton('Close', onPressed: () => Navigator.pop(context)),
        ]),
      ]),
    );
  }
}

/// Opens the folder picker, or takes the folders at [paths], and says why when
/// one can't be added, or that it was here already. True when all of them are
/// comics folders now.
Future<bool> addComicsFolder(BuildContext context, {List<String>? paths}) async {
  final mac = ProviderScope.containerOf(context, listen: false)
      .read(macServerClientProvider);
  try {
    final now =
        await (paths == null ? mac.addFolder() : mac.addFolders(paths));
    if (now == null) return false; // called off
    if (now.refused case final refused?) {
      if (context.mounted) {
        await tellShop(context, title: refused.title, body: refused.text);
      }
      return false;
    }
    final listed = now.listed;
    if (listed.isEmpty || !context.mounted) return true;
    final offline = [for (final f in listed) if (!f.online) f.path];
    final title = listed.length == 1
        ? 'This folder is already in LCS'
        : 'These folders are already in LCS';
    if (offline.isEmpty) {
      await tellShop(context,
          title: title, body: [for (final f in listed) f.path].join('\n'));
      return true;
    }
    if (await confirmShop(context,
        title: title,
        body: '${offline.join('\n')}\n\n'
            '${offline.length == 1 ? 'Its drive is' : 'Their drives are'} offline.',
        action: 'Reconnect')) {
      for (final path in offline) {
        await mac.reconnect(path);
      }
    }
    return true;
  } on PlatformException catch (e) {
    if (!context.mounted) return false;
    final why = e.message ?? '';
    await tellShop(context,
        title: "Couldn't add the folder",
        body: why.isEmpty ? "The Mac didn't say why. Try again." : why);
    return false;
  }
}

/// Asks for a new collection's name and color and makes it, with [seriesIds] in it. Null
/// when it was called off.
Future<({int id, String name})?> newCollection(BuildContext context,
    {List<String> seriesIds = const []}) async {
  // Neither `ref` nor the page may still be there after the question.
  final container = ProviderScope.containerOf(context, listen: false);
  final collections = container.read(collectionsProvider.notifier);
  final there = container.read(collectionsProvider).value ?? const [];
  ({int id, String name})? made;
  await askCollection(context,
      title: 'New Collection',
      color: freeListColor([for (final c in there) c.color]),
      action: 'Create',
      failed: "Couldn't make the collection. Try again.",
      save: (name, color) async => made = (
            id: await collections.create(
                name: name, color: color, seriesIds: seriesIds),
            name: name
          ));
  return made;
}
