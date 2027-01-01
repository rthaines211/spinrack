import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/flavor.dart';
import '../config/scheme.dart';
import '../config/shop_colors.dart';
import '../providers/connected_devices_provider.dart';
import '../providers/mac_library_provider.dart';
import '../providers/mac_server_provider.dart';
import '../providers/providers.dart';
import '../screens/mac_settings_screen.dart' show SettingsSection;
import '../services/review_prompt.dart';
import 'connect_device.dart';
import 'get_spinrack.dart';
import 'mac_actions.dart';
import 'scan_report.dart';
import 'shop_dialog.dart';
import 'shop_parts.dart';

// What the Help menu opens. The answers are in LCS itself, so they are there
// without the internet; the two web pages are ones that are online today.

/// What LCS is and does, on its server's page on GitHub.
const macReadmeUrl = 'https://github.com/rthaines211/local-comic-server#readme';

/// SpinRack's support page, which has an email address.
const macSupportUrl = 'https://getspinrack.app/support';

/// The panel on show: choosing the same menu item again leaves it there.
Object? _open;

Future<void> _show(BuildContext context, String name, Widget panel,
    {double width = 480}) async {
  if (_open == name) return;
  final before = _open;
  _open = name;
  try {
    await showShopPanel<void>(context, width: width, child: panel);
  } finally {
    _open = before;
  }
}

Future<void> openMacHelp(BuildContext context) =>
    _show(context, 'help', const _Help(), width: 520);

Future<void> openMacShortcuts(BuildContext context) =>
    _show(context, 'shortcuts', const _Shortcuts(), width: 460);

Future<void> openMacReport(BuildContext context) =>
    _show(context, 'report', const _Report(), width: 420);

Future<void> openGetSpinRack(BuildContext context, {String? intro}) =>
    _show(context, 'spinrack', _GetSpinRackPanel(intro), width: 460);

const _mentionedKey = 'mac_spinrack_mentioned';

/// After the third finished comic on this Mac: tells of SpinRack, once ever, and
/// only when no iPad or iPhone has connected. [window] is where the reader was
/// opened from; it has just closed.
Future<void> mentionSpinRack(NavigatorState window, ProviderContainer c) async {
  final prefs = c.read(sharedPrefsProvider);
  if (prefs.getBool(_mentionedKey) ?? false) return;
  if (ReviewPrompt.finishedCount(prefs) < 3 || !c.read(iPadLineProvider)) return;
  await c.read(connectedDevicesProvider.notifier).refresh();
  // Not known, while the server doesn't answer: another time.
  if (c.read(connectedDevicesProvider)?.isNotEmpty ?? true) return;
  // After the closing cover flight (420ms) lands.
  await Future<void>.delayed(const Duration(milliseconds: 600));
  final host = window.overlay?.context;
  // Something else was opened meanwhile: not over that.
  if (host == null || !host.mounted || window.canPop()) return;
  await prefs.setBool(_mentionedKey, true);
  if (!host.mounted) return;
  await openGetSpinRack(host,
      intro: "You've finished three comics on this Mac. You can read them on "
          'an iPad or iPhone too, each from the page you left. This shows only '
          'once.');
}

/// A panel with a heading, and its Close button at the end of [foot].
class _Panel extends StatelessWidget {
  final String title;
  final List<Widget> children, foot;
  const _Panel(
      {required this.title, required this.children, this.foot = const []});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ShopHeading(title, size: 20),
            const SizedBox(height: 12),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: children),
              ),
            ),
            const SizedBox(height: 18),
            Row(children: [
              Expanded(child: Wrap(spacing: 16, runSpacing: 6, children: foot)),
              const SizedBox(width: 12),
              ShopButton('Close', onPressed: () => Navigator.pop(context)),
            ]),
          ],
        ),
      );
}

class _Help extends ConsumerWidget {
  const _Help();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    final canSay =
        ref.watch(macScanProvider.select((s) => s.value?.saysWhy ?? false));
    Widget answer(IconData icon, String title, String line,
            [String? button, VoidCallback? open]) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, size: 19, color: c.accent),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: c.tx)),
                    const SizedBox(height: 2),
                    Text(line,
                        style:
                            TextStyle(fontSize: 13, height: 1.4, color: c.t2)),
                  ]),
            ),
            if (button != null) ...[
              const SizedBox(width: 12),
              ShopButton(button, onPressed: open),
            ],
          ]),
        );
    return _Panel(
      title: '$appName Help',
      foot: [
        ShopLink('Keyboard shortcuts', onTap: () => openMacShortcuts(context)),
        ShopLink('Report a problem', onTap: () => openMacReport(context)),
        ShopLink('More on GitHub',
            onTap: () =>
                ref.read(macServerClientProvider).openUrl(macReadmeUrl)),
      ],
      children: [
        answer(
            Icons.create_new_folder_outlined,
            'Add your comics',
            'Choose the folder they are in. They stay where they are.',
            'Add Folder…',
            () => addComicsFolder(context)),
        answer(
            Icons.tablet_mac_rounded,
            'Read on your iPad or iPhone',
            "Get SpinRack, then scan $appName's code with it. Can't connect? "
                'The same panel checks why.',
            'Show Code…',
            () => showScanCode(context)),
        answer(
            Icons.search_off_rounded,
            "A comic isn't listed",
            canSay
                ? 'Choose its file, and $appName says why.'
                : 'Look at the folders on the Server page.',
            canSay ? 'Choose…' : null,
            canSay ? () => askWhyNotListed(context, ref) : null),
        answer(Icons.edit_outlined, 'A wrong name or cover',
            'Open the series, then choose Edit Details… or find another match.'),
        answer(
            Icons.chat_bubble_outline_rounded,
            'Ask Claude what to read',
            'The Claude app on this Mac can suggest comics from your own '
                'library.',
            'Set Up…',
            () => openMacSettings(context, section: SettingsSection.claude)),
        answer(
            Icons.power_settings_new_rounded,
            'Closing the window',
            '$appName keeps running in the menu bar, so your devices can still '
                'read. Quit $appName stops that.'),
      ],
    );
  }
}

/// The keys of the window. Those in the menu bar are tested against it.
const macShortcutGroups = [
  (
    'Anywhere',
    [
      ('⌘K', 'Go to a series, a collection or a page by its name'),
      ('⌘F', 'Search your series, or inside the one that is open'),
      ('⌘[  ⌘]', 'Back and forward, as a sideways swipe with two fingers and a '
            "mouse's side buttons do"),
      ('⌥⌘1  ⌥⌘3', 'Server and Series'),
      ('⌥⌘4  ⌥⌘5  ⌥⌘6  ⌥⌘7', 'In Progress, Unread, Read and New Issues'),
      ('⌃⌘S', 'Show or hide the sidebar'),
      ('⇧⌘O', 'Add a folder'),
      ('⌘R', 'Scan for new comics'),
      ('⌘,', 'Settings'),
      ('⌘W', 'Close the comic or panel in front, then the window; the '
            'server keeps running'),
    ]
  ),
  (
    'Covers and lists',
    [
      ('Tab', 'Go to the next cover, row or button'),
      ('← → ↑ ↓', 'Move between covers'),
      ('A–Z', 'Type a name to go to that series'),
      ('⌘-click', 'Select several series'),
      ('⇧-click', 'Select all up to that one'),
      ('Return', 'Open'),
      ('Space', "Look at a comic of a series without opening it"),
      ('⌃Return', 'Open the menu, as a right-click does'),
      ('Esc', 'Leave a series, or deselect'),
    ]
  ),
  (
    'Files of a series',
    [
      ('↑ ↓', 'Select a comic'),
      ('⇧↑  ⇧↓', 'Select more'),
      ('⌘A', 'Select all'),
    ]
  ),
  (
    'Inbox',
    [
      ('↑ ↓', 'Go through the series'),
      ('1–9', 'Pick the choice with that number'),
      ('0', 'No Match'),
      ('S', 'Keep Separate, for a folder of separate books'),
    ]
  ),
  (
    'Reading',
    [
      ('← →', 'Turn the page'),
      ('Space  ⇧Space', 'Forward and back, as Page Down and Page Up'),
      ('↑ ↓', 'Move a page that is bigger than the window'),
      ('Home  End', 'The first and the last page'),
      ('⌘→', 'Next issue (⌘← in a comic read right to left)'),
      ('⌘1  ⌘2  ⌘3', 'One page, two pages, continuous'),
      ('⌘4', 'Guided View: from panel to panel'),
      ('⌘G  ⇧⌘G', 'Go to a page, and see all pages'),
      ('⌘D', 'Bookmark the page'),
      ('F', 'Fill the screen, and back'),
      ('⌘+  ⌘-  ⌘0', 'Zoom in, zoom out, actual size'),
      ('⌃Return', 'Open the menu of the page, as a right-click does'),
      ('Esc', 'Close the comic'),
    ]
  ),
];

/// [keys] as VoiceOver should say them: it leaves the signs out.
String spokenKeys(String keys) {
  const names = {
    '⌘': 'Command ',
    '⌥': 'Option ',
    '⌃': 'Control ',
    '⇧': 'Shift ',
    '←': 'Left Arrow ',
    '→': 'Right Arrow ',
    '↑': 'Up Arrow ',
    '↓': 'Down Arrow ',
    '[': 'Left Bracket',
    ']': 'Right Bracket',
    ',': 'Comma',
    '+': 'Plus',
    '-': 'Minus',
  };
  return keys
      .split(RegExp(' +'))
      .map((k) => k.split('').map((s) => names[s] ?? s).join().trim())
      .join(', ');
}

class _Shortcuts extends ConsumerWidget {
  const _Shortcuts();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    return _Panel(title: 'Keyboard Shortcuts', children: [
      for (final (i, (group, keys)) in macShortcutGroups.indexed) ...[
        if (i > 0) const SizedBox(height: 14),
        Semantics(
          header: true,
          child: Text(group,
              style: TextStyle(
                  fontSize: 12, fontWeight: FontWeight.w600, color: c.t2)),
        ),
        const SizedBox(height: 4),
        for (final (key, does) in keys)
          Semantics(
            container: true,
            label: '${spokenKeys(key)}: $does',
            excludeSemantics: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [
                SizedBox(
                  width: 124,
                  child: Text(key,
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: c.tx)),
                ),
                Expanded(
                  child: Text(does,
                      style: TextStyle(fontSize: 13, color: c.tx)),
                ),
              ]),
            ),
          ),
      ],
    ]);
  }
}

class _Report extends ConsumerStatefulWidget {
  const _Report();

  @override
  ConsumerState<_Report> createState() => _ReportState();
}

class _ReportState extends ConsumerState<_Report> {
  bool _copied = false;

  Future<void> _send() async {
    final mac = ref.read(macServerClientProvider);
    await mac.copyDiagnostics();
    if (mounted) setState(() => _copied = true);
    await mac.openUrl(macProblemUrl);
  }

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    return _Panel(
      title: 'Report a Problem',
      foot: [
        ShopLink('No GitHub account?',
            tooltip: "Opens SpinRack's support page, which has an email address",
            onTap: () =>
                ref.read(macServerClientProvider).openUrl(macSupportUrl)),
      ],
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
              _copied
                  ? 'Your diagnostics are on the clipboard. Paste them into '
                      'the report on GitHub.'
                  : 'This copies your diagnostics and opens a new report on '
                      'GitHub, where you paste them. $diagnosticsHold',
              style: TextStyle(fontSize: 13, height: 1.4, color: c.t2)),
        ),
        const SizedBox(height: 14),
        Align(
          alignment: Alignment.centerLeft,
          child: ShopButton('Copy and Open GitHub',
              primary: true, height: 30, onPressed: _send),
        ),
      ],
    );
  }
}

class _GetSpinRackPanel extends StatelessWidget {
  final String? intro;
  const _GetSpinRackPanel(this.intro);

  @override
  Widget build(BuildContext context) => _Panel(
        title: 'Get SpinRack',
        children: [
          if (intro case final intro?) ...[
            Text(intro,
                style: TextStyle(
                    fontSize: 13, height: 1.4, color: context.scheme.t2)),
            const SizedBox(height: 14),
          ],
          GetSpinRack(
            back: 'I Have It',
            onBack: () {
              final nav = Navigator.of(context);
              nav.pop();
              showScanCode(nav.context);
            },
          ),
        ],
      );
}
