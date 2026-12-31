import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/layout_breakpoint.dart';
import '../config/platform.dart';
import '../config/scheme.dart';
import '../providers/source_provider.dart';
import '../services/feedback.dart';
import '../services/whats_new.dart';
import 'look_controls.dart';
import 'look_parts.dart';

/// Look D's help: how to add comics, feedback and what is new.

Future<void> showAddComicsGuide(BuildContext context) =>
    showLookSheet<void>(context, (_) => const AddComicsGuide());

/// The rows under Help in Settings.
class HelpRows extends ConsumerWidget {
  const HelpRows({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Widget row(String title, String line, WidgetBuilder sheet) => LookRow(title,
        subtitle: line,
        trailing: Icon(Icons.chevron_right_rounded,
            size: 22, color: context.scheme.t2),
        onTap: () => showLookSheet<void>(context, sheet));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row('How to add comics', 'Files, Mail, cloud drives and servers',
            (_) => const AddComicsGuide()),
        row('Send feedback', 'A problem, a question or an idea',
            (_) => const FeedbackSheet()),
        if (isNewsFor(ref.watch(appVersionProvider).value ?? ''))
          row("What's new", 'In SpinRack ${whatsNew.version}',
              (_) => const WhatsNewSheet()),
      ],
    );
  }
}

/// Every way to get a comic into the app.
class AddComicsGuide extends StatelessWidget {
  const AddComicsGuide({super.key});

  @override
  Widget build(BuildContext context) {
    final here = LayoutBreakpoint.deviceNoun;
    return LookSheet(
      title: 'How to add comics',
      subtitle: 'SpinRack reads comics you already have.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // No file picker on Android yet.
          if (!isAndroid) ...[
            _Way(Icons.folder_open_rounded, 'From Files or a cloud drive', [
              'Open the Library and tap Import, the folder at the top.',
              'Choose comics, or a whole folder.',
              'Pick them on this $here, or in iCloud Drive, Dropbox, Google '
                  'Drive or OneDrive.',
            ]),
            const _Way(Icons.file_open_rounded, 'From Mail or another app', [
              'Touch and hold the comic, then tap Share.',
              'Tap Open in SpinRack. It may be under More.',
              'Not there? Tap Save to Files, then import it as above.',
            ]),
            const _Way(Icons.computer_rounded, 'From a computer', [
              'Put your comics in a cloud drive there.',
              'Import them here from Files, as above.',
            ]),
          ],
          const _Way(Icons.dns_rounded, 'From a comic server', [
            'Open Settings, then Servers, then Add server.',
            'Pick Komga, Kavita, OPDS or LCS (Local Comic Server, a free '
                'app for the Mac).',
            'Type its address and your login.',
          ]),
          const SizedBox(height: 16),
          const LookHeading('What opens', fontSize: 24),
          const SizedBox(height: 4),
          Text(
              'CBZ, CBR and PDF files, and ePUBs whose pages are pictures.\n\n'
              "Novels don't open, and neither do books locked by the store "
              'they came from.',
              style: TextStyle(
                  fontSize: 16, height: 1.35, color: context.scheme.tx)),
        ],
      ),
    );
  }
}

class _Way extends StatelessWidget {
  final IconData icon;
  final String title;
  final List<String> steps;
  const _Way(this.icon, this.title, this.steps);

  @override
  Widget build(BuildContext context) {
    final s = context.scheme;
    final style = TextStyle(fontSize: 16, height: 1.35, color: s.tx);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration:
          BoxDecoration(border: Border(bottom: BorderSide(color: s.hair))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 24, color: s.tx),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(title,
                      style: style.copyWith(
                          fontSize: 17, fontWeight: FontWeight.w700)),
                ),
                for (final (i, step) in steps.indexed)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('${i + 1}. $step', style: style),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Feedback, written by the person outside the app. SpinRack sends nothing:
/// it opens a form with a few facts filled in, and shows them here first.
class FeedbackSheet extends ConsumerWidget {
  const FeedbackSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.scheme;
    final text = TextStyle(fontSize: 16, height: 1.35, color: s.tx);
    final details = feedbackDetails(
        version: ref.watch(appVersionProvider).value ?? '',
        source: ref.watch(activeSourceProvider).type);
    Future<void> copy(String said) async {
      final messenger = ScaffoldMessenger.of(context);
      final navigator = Navigator.of(context);
      await Clipboard.setData(ClipboardData(text: details.join('\n')));
      navigator.pop();
      messenger.showSnackBar(SnackBar(content: Text(said)));
    }

    Future<void> open(Uri address, String otherwise) async {
      if (await ref.read(openOutsideProvider)(address)) return;
      if (context.mounted) await copy(otherwise);
    }

    return LookSheet(
      title: 'Send feedback',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Something broken, missing or confusing? Tell us. These facts '
              'go with it, so we know where to look:', style: text),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
                color: s.s1, border: Border.all(color: s.ink, width: 2)),
            child: Text(details.join('\n'), style: text),
          ),
          const SizedBox(height: 12),
          Text("Not your comics, your server's address or your login. Nothing "
              'is sent until you send it yourself.', style: text),
          const SizedBox(height: 16),
          if (feedbackEmail.isNotEmpty) ...[
            LookChoice('Write an email',
                line: 'Opens your mail app.',
                main: true,
                icon: Icons.mail_outline_rounded,
                onTap: () => open(feedbackMail(details),
                    'No mail app opened. Write to $feedbackEmail; the facts '
                    'are copied.')),
            const SizedBox(height: 10),
          ],
          LookChoice('Write it on GitHub',
              line: 'Needs a free GitHub account. Anyone can read it there.',
              main: feedbackEmail.isEmpty,
              icon: Icons.open_in_new_rounded,
              onTap: () => open(feedbackPage(details),
                  "GitHub didn't open. The facts are copied.")),
          const SizedBox(height: 10),
          LookPlainButton('Copy these facts', onTap: () => copy('Copied.')),
        ],
      ),
    );
  }
}

/// What the update brought.
class WhatsNewSheet extends ConsumerWidget {
  const WhatsNewSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => LookSheet(
        title: "What's new",
        subtitle: 'In SpinRack ${whatsNew.version}',
        footer: LookButton(
            label: 'Continue',
            colors: highlightStripe(ref),
            onTap: () => Navigator.pop(context)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final n in whatsNew.items)
              LookRow(n.title, subtitle: n.line, icon: n.icon, onTap: null),
          ],
        ),
      );
}
