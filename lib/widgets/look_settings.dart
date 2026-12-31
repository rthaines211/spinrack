import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_theme.dart';
import '../config/comic_style.dart';
import '../config/flavor.dart';
import '../config/layout_breakpoint.dart';
import '../config/platform.dart';
import '../config/scheme.dart';
import '../models/download_item.dart';
import '../models/server_source.dart';
import '../providers/annuals_provider.dart';
import '../providers/accent_provider.dart';
import '../providers/connectivity_provider.dart';
import '../providers/download_provider.dart';
import '../providers/free_shelf_provider.dart';
import '../providers/grid_density_provider.dart';
import '../providers/lock_provider.dart';
import '../providers/new_look_provider.dart';
import '../providers/private_reading_provider.dart';
import '../providers/pro_provider.dart';
import '../providers/providers.dart';
import '../providers/queue_provider.dart';
import '../providers/read_tab_provider.dart';
import '../providers/scheme_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/source_provider.dart';
import '../screens/arcs_screen.dart';
import '../screens/downloads_screen.dart';
import '../screens/free_shelf_screen.dart';
import '../screens/label_screen.dart';
import '../screens/locked_series_screen.dart';
import '../screens/log_viewer_screen.dart';
import '../screens/queues_screen.dart';
import '../screens/remote_screen.dart';
import '../screens/rename_templates_screen.dart';
import '../screens/servers_screen.dart';
import '../screens/settings_screen.dart';
import '../screens/stats_screen.dart';
import '../services/widgets/widget_links.dart' show widgetsArePro;
import '../services/widgets/widget_store.dart' show hasWidgets;
import '../services/device_lock.dart';
import '../services/review_prompt.dart';
import 'focus_tap.dart';
import 'look_controls.dart';
import 'look_help.dart';
import 'look_library.dart' show lookMargin;
import 'look_motion.dart';
import 'look_parts.dart';
import 'look_stats.dart' show LookPageHead;
import 'look_theme.dart';
import 'privacy_sheet.dart';
import 'pro_sheet.dart';
import 'reader_settings_form.dart' show sleepSettingsRows;
import 'series_lock.dart';
import 'spinrack_mark.dart';
import 'this_week_card.dart';
import '../providers/reading_list_provider.dart';
import 'look_bookmarks.dart';
import 'look_reading_lists.dart';

/// Look D's More and Settings: plain lists under ink lines. `MoreScreen` and
/// `SettingsScreen` hand over to them.

void _push(BuildContext context, Widget screen, String name) =>
    Navigator.push(
        context,
        MaterialPageRoute<void>(
            settings: RouteSettings(name: name), builder: (_) => screen));

/// The arrow at the end of a row that opens a page, after [value].
class _Next extends StatelessWidget {
  final String? value;
  const _Next([this.value]);

  @override
  Widget build(BuildContext context) =>
      Row(mainAxisSize: MainAxisSize.min, children: [
        if (value != null) ...[
          ConstrainedBox(
            constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * .4),
            child: Text(value!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 15, color: context.scheme.t2)),
          ),
          const SizedBox(width: 6),
        ],
        Icon(Icons.chevron_right_rounded, size: 22, color: context.scheme.t2),
      ]);
}

class LookMorePage extends ConsumerWidget {
  /// The server answered, but refused the login.
  final bool signedOut;
  const LookMorePage({super.key, required this.signedOut});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final margin = lookMargin(context);
    // Remote and Stats need the server.
    final online = ref.watch(connectivityProvider);
    final gutter = ref.watch(gutterFeaturesProvider);
    final week = ref.watch(readTabProvider.select((d) => d.value?.stats));
    final downloads = ref.watch(shownDownloadsProvider).state;
    final waiting = downloads.queue.length;
    final here = downloads.completed
        .where((i) => i.status == DownloadStatus.completed)
        .length;
    final queues = ref.watch(queuesProvider).value?.length ?? 0;
    final lists = ref.watch(readingListsProvider).value?.length ?? 0;
    final marks = ref.watch(bookmarksProvider).value?.length ?? 0;
    final server = ref.watch(activeSourceProvider);
    final s = context.scheme;
    final rows = [
      if (online)
        LookRow('Stats',
            icon: Icons.bar_chart_rounded,
            subtitle: week == null
                ? 'What you read, day by day'
                : ThisWeekCard.weekLine(week),
            trailing: const _Next(),
            onTap: () => _push(context, const StatsScreen(), '/stats')),
      LookRow('Queues',
          icon: Icons.playlist_play_rounded,
          subtitle: queues == 0
              ? 'Line up what to read next'
              : '$queues ${queues == 1 ? 'queue' : 'queues'}',
          trailing: const _Next(),
          onTap: () => _push(context, const QueuesScreen(), '/queues')),
      LookRow('Reading lists',
          icon: Icons.format_list_numbered_rounded,
          subtitle: lists == 0
              ? 'Sort your comics your own way'
              : '$lists ${lists == 1 ? 'list' : 'lists'}',
          trailing: const _Next(),
          onTap: () => _push(
              context, const LookReadingListsPage(), '/reading-lists')),
      LookRow('Bookmarks',
          icon: Icons.bookmarks_rounded,
          subtitle: marks == 0
              ? 'The pages you marked'
              : '$marks ${marks == 1 ? 'page' : 'pages'}',
          trailing: const _Next(),
          onTap: () =>
              _push(context, const LookBookmarksPage(), '/bookmarks')),
      LookRow('Downloads',
          icon: Icons.download_rounded,
          subtitle: waiting > 0
              ? '$waiting to go'
              : '$here ${here == 1 ? 'comic' : 'comics'} on this '
                  '${LayoutBreakpoint.deviceNoun}',
          trailing: const _Next(),
          onTap: () => _push(context, const DownloadsScreen(), '/downloads')),
      if (gutter)
        LookRow('Story arcs',
            icon: Icons.account_tree_rounded,
            subtitle: 'Long stories, in order',
            trailing: const _Next(),
            onTap: () => _push(context, const ArcsScreen(), '/arcs')),
      if (online && gutter)
        LookRow('Remote',
            icon: Icons.settings_remote_rounded,
            subtitle: 'Turn the pages on your iPad',
            trailing: const _Next(),
            onTap: () => _push(context, const RemoteScreen(), '/remote')),
      if (freeShelfAvailable)
        LookRow('Free classics',
            icon: Icons.auto_stories_rounded,
            subtitle: 'Old comics anyone can keep',
            trailing: const _Next(),
            onTap: () =>
                _push(context, const FreeShelfScreen(), '/free-classics')),
      LookRow('Servers',
          icon: signedOut ? Icons.lock_outline_rounded : Icons.dns_rounded,
          // The fix for a refused login is a new one, on the next page.
          subtitle: signedOut
              ? server.type.isCloud
                  ? 'Signed out: sign in again'
                  : 'Signed out: wrong password'
              : [
                  server.type == SourceType.local
                      ? 'On this ${LayoutBreakpoint.deviceNoun}'
                      : server.name,
                  if (!online) 'offline',
                ].join(', '),
          color: signedOut ? lookBad(s) : null,
          trailing: const _Next(),
          onTap: () => _push(context, const ServersScreen(), '/servers')),
      LookRow('Settings',
          icon: Icons.settings_rounded,
          trailing: const _Next(),
          onTap: () => _push(context, const SettingsScreen(), '/settings')),
    ];
    return Scaffold(
      backgroundColor: s.bg,
      body: ListView(
        padding:
            EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 24),
        children: [
          const LookPageHead('More'),
          Padding(
            padding: EdgeInsets.fromLTRB(margin, 2, margin, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const LookRule(),
                ...rows,
                if (!ref.watch(proProvider)) ...[
                  const SizedBox(height: 22),
                  LookButton(
                      label: 'SpinRack Pro',
                      colors: highlightStripe(ref),
                      onTap: () => showProSheet(context)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A few settings under a heading and an ink line.
class LookGroup extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const LookGroup(this.title, {super.key, required this.children});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 26),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.5, child: LookHeading(title, fontSize: 27)),
            const SizedBox(height: 4),
            const LookRule(),
            ...children,
          ],
        ),
      );
}

class LookSettingsPage extends ConsumerWidget {
  final VoidCallback onApiKey, onRefresh;
  const LookSettingsPage(
      {super.key, required this.onApiKey, required this.onRefresh});

  /// Short enough for four side by side.
  static String _theme(SchemeId id) => switch (id) {
        SchemeId.whitePaper => 'White',
        SchemeId.oledBlack => 'Dark',
        SchemeId.automatic => 'Auto',
        SchemeId.sepiaPaper => 'Sepia',
      };

  void _say(BuildContext context, String text) =>
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final margin = lookMargin(context);
    final s = context.scheme;
    final online = ref.watch(connectivityProvider);
    final reader = ref.watch(settingsProvider).value;
    final gutterServer = ref.watch(isCustomSourceProvider);
    final server = ref.watch(activeSourceProvider);
    final apiKey = ref
            .watch(sourceListProvider)
            .where((s) => s.isDefault)
            .firstOrNull
            ?.apiKey ??
        '';
    final left = [
      LookGroup('Look', children: [
        LookSetting('Theme',
            child: LookSegments(
              options: [
                for (final id in SchemeId.choices(newLook: true))
                  (id, _theme(id)),
              ],
              value: ref.watch(schemeProvider),
              onChanged: ref.read(schemeProvider.notifier).select,
            )),
        const LookSetting('Accent color', child: _Accents()),
        LookSetting('Cover size',
            child: LookSegments(
              options: const [(2, 'Large'), (3, 'Medium'), (4, 'Small')],
              value: ref.watch(gridDensityProvider),
              onChanged: ref.read(gridDensityProvider.notifier).select,
            )),
        if (NewLookNotifier.offersOldLook)
          LookSwitchRow('Old look',
              subtitle: 'SpinRack as it was before',
              value: false,
              onChanged: ref.read(newLookProvider.notifier).useOldLook),
      ]),
      LookGroup('Library', children: [
        LookSwitchRow('Count annuals',
            subtitle: 'A series is finished once its annuals are read too',
            value: ref.watch(countAnnualsProvider),
            onChanged: ref.read(countAnnualsProvider.notifier).set),
      ]),
      // Hidden until the reader's settings load, so that a save can't write
      // defaults over the rest of them.
      if (reader != null)
        LookGroup('Bedtime',
            children: sleepSettingsRows(
                settings: reader,
                onChanged: ref.read(settingsProvider.notifier).save,
                accent: ref.watch(highlightProvider))),
    ];
    final right = [
      LookGroup('Storage', children: [
        LookRow('Downloads',
            trailing: const _Next(),
            onTap: () =>
                _push(context, const DownloadsScreen(), '/downloads')),
        LookSwitchRow('Delete issues when I finish them',
            subtitle: 'Your progress is kept',
            value: ref.watch(autoCleanupDownloadsProvider),
            onChanged: ref.read(autoCleanupDownloadsProvider.notifier).set),
        LookSwitchRow("Pretend I'm offline",
            subtitle: 'See what you can read before a trip',
            value: ref.watch(simulateOfflineProvider),
            onChanged: ref.read(simulateOfflineProvider.notifier).set),
        LookRow('Clear image cache',
            subtitle: 'Pages and covers load again as you read', onTap: () {
          PaintingBinding.instance.imageCache.clear();
          PaintingBinding.instance.imageCache.clearLiveImages();
          _say(context, 'Image cache cleared.');
        }),
      ]),
      LookGroup('Server', children: [
        LookRow('Servers',
            subtitle: online ? 'Online' : 'No answer',
            trailing: _Next(server.type == SourceType.local
                ? 'On this ${LayoutBreakpoint.deviceNoun}'
                : server.name),
            onTap: () => _push(context, const ServersScreen(), '/servers')),
        if (gutterServer)
          LookRow('Look for new comics',
              subtitle: 'Your server goes through its folders', onTap: () {
            onRefresh();
            _say(context, 'Looking for new comics.');
          }),
        if (gutterServer)
          LookRow('Rename templates',
              subtitle: 'How your server names files',
              trailing: const _Next(),
              onTap: () => _push(
                  context, const RenameTemplatesScreen(), '/rename-templates')),
        // The key registers push, which is personal-only.
        if (!isStore)
          LookRow('API key',
              trailing: _Next(apiKey.isEmpty ? 'Not set' : 'Set'),
              onTap: onApiKey),
      ]),
      if (!isStore)
        LookGroup('Testing', children: [
          LookRow('Label pages',
              trailing: const _Next(),
              onTap: () => _push(context, const LabelScreen(), 'label')),
          LookRow('Connection logs',
              trailing: const _Next(),
              onTap: () =>
                  _push(context, const LogViewerScreen(), '/log-viewer')),
        ]),
      if (canReadPrivately)
        const LookGroup('Privacy', children: [PrivacyRows()]),
      if (hasWidgets)
        LookGroup('Widgets', children: [
          LookRow('Home and Lock Screen widgets',
              subtitle: 'Your comic, your week, your streak and what is new',
              trailing:
                  ref.watch(proProvider) ? const _Next() : const ProTag(),
              onTap: () => ref.read(proProvider)
                  ? showLookSheet<void>(context, (_) => const _WidgetsSheet())
                  : showProSheet(context,
                      reason: widgetsArePro, feature: ProFeature.widgets)),
        ]),
      const LookGroup('Help', children: [HelpRows()]),
      LookGroup('About', children: [
        if (isStore)
          LookRow('SpinRack Pro',
              trailing: _Next(ref.watch(proProvider) ? 'Unlocked' : null),
              onTap: () => showProSheet(context)),
        if (isStore && !isMac && !isAndroid)
          LookRow('Rate SpinRack',
              trailing: const _Next(),
              onTap: () => ReviewPrompt.openReviewPage().ignore()),
        LookRow('Privacy policy',
            trailing: const _Next(),
            onTap: () => showLookSheet<void>(
                context, (_) => const LookPrivacySheet())),
        LookRow('Licenses',
            trailing: const _Next(),
            onTap: () => showLicensePage(
                context: context, applicationName: wordmarkText)),
        const _About(),
      ]),
    ];
    return Scaffold(
      backgroundColor: s.bg,
      body: LayoutBuilder(builder: (context, box) {
        final two = box.maxWidth >= 760;
        Widget column(List<Widget> groups) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch, children: groups);
        return ListView(
          padding: EdgeInsets.only(
              bottom: MediaQuery.paddingOf(context).bottom + 28),
          children: [
            const LookPageHead('Settings'),
            Padding(
              padding: EdgeInsets.fromLTRB(margin, 8, margin, 0),
              child: two
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: column(left)),
                        const SizedBox(width: 44),
                        Expanded(child: column(right)),
                      ],
                    )
                  : column([...left, ...right]),
            ),
          ],
        );
      }),
    );
  }
}

/// How to put a widget on the Home Screen or the Lock Screen: iOS lets only
/// the person do it.
class _WidgetsSheet extends StatelessWidget {
  const _WidgetsSheet();

  @override
  Widget build(BuildContext context) => LookSheet(
        title: 'Add a widget',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (where, how) in const [
              (
                'Home Screen',
                'Touch and hold an empty spot, tap Edit, then Add Widget '
                    '(on iOS 17, tap the + instead). Search for SpinRack.'
              ),
              (
                'Lock Screen',
                'Touch and hold it, tap Customize, pick the Lock Screen, '
                    'then tap the space for widgets.'
              ),
            ])
              LookRow(where, subtitle: how, onTap: null),
          ],
        ),
      );
}

/// Locked series and private reading, in Settings of either look.
class PrivacyRows extends ConsumerWidget {
  const PrivacyRows({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locked = ref.watch(lockedCountProvider);
    final reading = ref.watch(privateReadingProvider);
    final name = ref.watch(unlockNameProvider).value ?? 'Face ID';
    final kept = reading.kept;
    final opds = ref.watch(activeSourceProvider).type == SourceType.opds;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (canLockSeries)
          LookRow('Locked series',
              subtitle: 'Hidden until you unlock them with $name',
              trailing: locked == 0 && !ref.watch(proProvider)
                  ? const ProTag()
                  : _Next(locked == 0 ? null : '$locked'),
              onTap: () => _push(
                  context, const LockedSeriesScreen(), '/locked-series')),
        LookSwitchRow('Read everything privately',
            subtitle: 'No history, no stats, not on Read, and your server '
                "isn't told. Your place stays on this "
                '${LayoutBreakpoint.deviceNoun}.'
                '${opds ? ' A Kavita catalog still counts the pages it '
                    'sends.' : ''}',
            tag: reading.always ? null : const ProTag(),
            value: reading.always, onChanged: (on) {
          if (on && !requirePro(context, ref,
                reason: privateReadingIsPro, feature: ProFeature.private)) {
            return;
          }
          ref.read(privateReadingProvider.notifier).setAlways(on);
        }),
        if (kept > 0)
          LookRow('Forget private places',
              subtitle: reading.marks.isEmpty
                  ? '$kept ${kept == 1 ? 'comic' : 'comics'} left part way'
                  : '$kept ${kept == 1 ? 'comic' : 'comics'}, with '
                      'bookmarks', onTap: () async {
            final ok = await confirmLook(context,
                title: 'Forget them?',
                body: 'The comics you left part way in private reading open '
                    'at the start again.'
                    '${reading.marks.isEmpty ? '' : ' Bookmarks you made in '
                        'private reading go too.'}',
                action: 'Forget private places');
            if (ok) ref.read(privateReadingProvider.notifier).forgetAll();
          }),
      ],
    );
  }
}

/// The colors a highlight can be: yellow, which nobody picked, then the rest.
class _Accents extends ConsumerWidget {
  const _Accents();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chosen = ref.watch(accentChosenProvider);
    final now = ref.watch(accentProvider).value ?? AppTheme.accent;
    final accent = ref.read(accentProvider.notifier);
    Widget swatch(
        double size, String name, Color color, bool on, VoidCallback pick) {
      void tap() {
        HapticFeedback.selectionClick();
        pick();
      }

      return Semantics(
        container: true,
        button: true,
        selected: on,
        label: '${name.replaceAll('-', ' ')} accent',
        excludeSemantics: true,
        onTap: tap,
        child: FocusTap(
          onTap: tap,
          ring: context.scheme.tx,
          radius: 0,
          child: SizedBox.square(
            dimension: size,
            child: Center(
              child: AnimatedContainer(
                duration: lookTime(context, lookQuick),
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                    color: color,
                    border: Border.all(
                        color: context.scheme.ink, width: on ? 3 : 1.5)),
                child: on
                    ? Icon(Icons.check_rounded,
                        size: 22, color: Scheme.onAccent(color))
                    : null,
              ),
            ),
          ),
        ),
      );
    }

    return Transform.translate(
      offset: const Offset(-4, 0),
      child: LayoutBuilder(builder: (context, box) {
        // One row wherever a finger still fits.
        final each = box.maxWidth / (AppTheme.accentPresets.length + 1);
        final size = each >= 40 && each < 44 ? each : 44.0;
        return Wrap(children: [
          swatch(size, 'yellow', AppTheme.shopYellow, !chosen, accent.clear),
          for (final e in AppTheme.accentPresets.entries)
            swatch(size, e.key, e.value, chosen && e.value == now,
                () => accent.selectPreset(e.key)),
        ]);
      }),
    );
  }
}

class _About extends ConsumerWidget {
  const _About();

  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
        padding: const EdgeInsets.only(top: 18),
        child: MergeSemantics(
          child: Row(children: [
            const SpinRackMark.icon(size: 46),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(wordmarkText,
                      style: AppTheme.wordmarkStyle(
                        ComicTokens.watch(
                            ref, context, ref.watch(highlightProvider)),
                        fontSize: 22,
                      ).copyWith(color: context.scheme.tx)),
                  Text(
                      isStore
                          ? 'Your comics, your server.'
                          : 'Your longbox, online.',
                      style:
                          TextStyle(fontSize: 15, color: context.scheme.t2)),
                ],
              ),
            ),
          ]),
        ),
      );
}

/// The privacy policy, a heading to a paragraph.
class LookPrivacySheet extends StatelessWidget {
  const LookPrivacySheet({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.scheme;
    final style = TextStyle(fontSize: 16.5, height: 1.4, color: s.tx);
    return LookSheet(
      title: 'Privacy',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SelectableText(isMac ? macPrivacyPolicyText : privacyPolicyText,
              style: style),
          const SizedBox(height: 14),
          SelectableText(privacyPolicyUrl,
              style: TextStyle(fontSize: 14, color: s.t2)),
        ],
      ),
    );
  }
}
