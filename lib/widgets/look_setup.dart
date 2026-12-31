import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/cloud_keys.dart';
import '../config/languages.dart';
import '../config/platform.dart';
import '../config/scheme.dart';
import '../models/server_source.dart';
import 'cloud_button.dart';
import 'network_drive_button.dart';
import 'connectivity_overlay.dart';
import 'local_import_button.dart';
import 'look_controls.dart';
import 'look_help.dart';
import 'look_library.dart' show lookMargin;
import 'look_motion.dart';
import 'look_parts.dart';
import 'look_pro.dart' show LookWallPage;
import 'look_stats.dart' show LookPageHead;
import 'look_theme.dart';

/// Look D's first launch: a wall of comics and the three ways in.
class LookWelcomePage extends ConsumerWidget {
  final VoidCallback onConnect;

  /// Opens the free classics, where there are some.
  final VoidCallback? onShelf;
  const LookWelcomePage({super.key, required this.onConnect, this.onShelf});

  @override
  Widget build(BuildContext context, WidgetRef ref) => LookWallPage(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.3,
                child: LookHeading(context.words.welcomeTitle,
                    fontSize: 48, maxLines: 3)),
            const SizedBox(height: 6),
            Text(
                isAndroid
                    ? 'Connect the server they live on.'
                    : 'Open comic files you already have (CBZ, CBR, PDF or '
                        'ePUB), or connect the comic server they live on.',
                style: TextStyle(
                    fontSize: 17,
                    height: 1.4,
                    fontWeight: FontWeight.w500,
                    color: context.scheme.t2)),
            const SizedBox(height: 16),
            // No Android file picker yet.
            if (isAndroid || isMac)
              LookButton(
                  label: 'Connect a server',
                  colors: highlightStripe(ref),
                  onTap: onConnect)
            else ...[
              const LocalImportButton(intoLocal: true, main: true),
              const SizedBox(height: 10),
              LookPlainButton('Connect a server',
                  icon: Icons.dns_rounded, onTap: onConnect),
              Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Text('Komga, Kavita, OPDS, or LCS on a Mac',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 14, color: context.scheme.t2)),
              ),
              if (cloudTypes.isNotEmpty) ...[
                const SizedBox(height: 10),
                const CloudButton(),
              ],
              const SizedBox(height: 10),
              const NetworkDriveButton(),
              if (onShelf != null) ...[
                const SizedBox(height: 10),
                LookPlainButton(context.words.pickFreeClassic,
                    icon: Icons.auto_stories_rounded, onTap: onShelf!),
              ],
              const SizedBox(height: 6),
              const SampleComicButton(),
            ],
            LookWord('How to add comics',
                onTap: () => showAddComicsGuide(context)),
          ],
        ),
      );
}

/// OPDS's switch for the books a catalog doesn't call comics.
String get allBooksTitle =>
    isAndroid || isMac ? 'Show all ePUBs' : 'Show all PDFs and ePUBs';
const allBooksNote =
    'When off, only those your catalog tags as comics or manga show. '
    "An ePUB with only text can't be opened.";

/// A field of [LookServerForm].
class LookFormField {
  final TextEditingController controller;
  final String label;
  final String? hint;
  final bool obscure;
  final TextInputType? keyboard;
  final ValueChanged<String>? onChanged;
  const LookFormField(this.controller, this.label,
      {this.hint, this.obscure = false, this.keyboard, this.onChanged});
}

/// Look D's server form. `OnboardingScreen` keeps the fields and does the
/// connecting.
class LookServerForm extends ConsumerWidget {
  final String title;
  final SourceType type;
  final ValueChanged<SourceType> onType;
  final List<LookFormField> fields;
  final String? note, error;

  /// The other way to sign in, when there is one.
  final String? keyLabel;
  final VoidCallback onKey;

  /// OPDS's [allBooksTitle] switch; null for the other servers.
  final bool? allBooks;
  final ValueChanged<bool>? onAllBooks;
  final bool busy;

  /// Scans the code LCS shows; null where there is none to scan.
  final VoidCallback? onScan;

  /// Opens Settings, while [error] is about camera access.
  final VoidCallback? onCameraSettings;

  /// Tries the address over http, while [error] is about that.
  final VoidCallback? onHttp;

  /// Null until there is enough to connect with.
  final VoidCallback? onConnect;

  /// Adding, not editing: a cloud is another thing to add.
  final bool clouds;

  const LookServerForm(
      {super.key,
      required this.title,
      required this.type,
      required this.onType,
      required this.fields,
      this.note,
      this.error,
      this.keyLabel,
      required this.onKey,
      this.allBooks,
      this.onAllBooks,
      this.onScan,
      this.onCameraSettings,
      this.onHttp,
      required this.busy,
      required this.onConnect,
      this.clouds = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.scheme;
    final margin = lookMargin(context);
    final connect = onConnect;
    final form = AutofillGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LookSegments(
            options: const [
              (SourceType.komga, 'Komga'),
              (SourceType.kavita, 'Kavita'),
              (SourceType.opds, 'OPDS'),
              (SourceType.custom, 'LCS'),
            ],
            value: type,
            onChanged: onType,
          ),
          // Fields come and go with the kind of server.
          AnimatedSize(
            duration: lookTime(context, lookMove),
            curve: lookCurve,
            alignment: Alignment.topCenter,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (onScan case final scan?)
                  Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: LookPlainButton(context.words.serverScan,
                        icon: Icons.qr_code_scanner_rounded,
                        onTap: busy ? null : scan),
                  ),
                for (final f in fields)
                  LookTextBox(
                    key: ValueKey(f.label),
                    controller: f.controller,
                    label: f.label,
                    hint: f.hint,
                    obscure: f.obscure,
                    keyboard: f.keyboard,
                    onChanged: f.onChanged,
                    onSubmitted: (_) => connect?.call(),
                  ),
                if (note != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(note!,
                        style: TextStyle(
                            fontSize: 15,
                            height: 1.35,
                            color: s.t2)),
                  ),
                if (allBooks case final on?)
                  LookSwitchRow(allBooksTitle,
                      subtitle: allBooksNote,
                      value: on,
                      onChanged: onAllBooks),
                if (keyLabel != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Transform.translate(
                        offset: const Offset(-8, 0),
                        child: LookWord(keyLabel!, onTap: onKey)),
                  ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: LookEnter(
                      key: ValueKey(error),
                      from: const Offset(0, -6),
                      child: Semantics(
                        liveRegion: true,
                        child: Row(
                          crossAxisAlignment:
                              CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.error_outline_rounded,
                                size: 21, color: lookBad(s)),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(error!,
                                  style: TextStyle(
                                      fontSize: 15.5,
                                      height: 1.35,
                                      fontWeight: FontWeight.w600,
                                      color: lookBad(s))),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                if (onCameraSettings case final open?)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Transform.translate(
                        offset: const Offset(-8, 0),
                        child:
                            LookWord(context.words.openSettings, onTap: open)),
                  ),
                if (onHttp case final http?)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: LookPlainButton(context.words.serverTryHttp, onTap: http),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          LookButton(
            label: busy ? context.words.serverChecking : context.words.serverConnect,
            colors: highlightStripe(ref),
            busy: busy,
            onTap: connect,
          ),
          if (clouds && cloudTypes.isNotEmpty) ...[
            const SizedBox(height: 28),
            Text(context.words.cloudInstead,
                style: TextStyle(fontSize: 15, height: 1.35, color: s.t2)),
            const SizedBox(height: 10),
            const CloudButton(),
          ],
          if (clouds && offersNetworkDrives) ...[
            SizedBox(height: cloudTypes.isEmpty ? 28 : 10),
            const NetworkDriveButton(),
          ],
        ],
      ),
    );
    // On a phone it fills the page. With room around it, it sits in the
    // middle, name and all.
    if (MediaQuery.sizeOf(context).width < 600) {
      return Scaffold(
        backgroundColor: s.bg,
        body: ListView(
          padding: EdgeInsets.only(
              bottom: MediaQuery.paddingOf(context).bottom + 28),
          children: [
            LookPageHead(title),
            Padding(
                padding: EdgeInsets.fromLTRB(margin, 8, margin, 0),
                child: form),
          ],
        ),
      );
    }
    final pad = MediaQuery.paddingOf(context);
    final top = pad.top + offlineStripRoom(context, ref);
    return Scaffold(
      backgroundColor: s.bg,
      body: Stack(
        children: [
          LayoutBuilder(
            builder: (context, box) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                    minHeight: box.maxHeight, minWidth: box.maxWidth),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                      margin, top + 64, margin, pad.bottom + 64),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 520),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          LookHeading(title, fontSize: 50),
                          const SizedBox(height: 14),
                          form,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (Navigator.canPop(context))
            Positioned(
              left: 8,
              top: top + 14,
              child: LookIconButton(Icons.arrow_back_ios_new_rounded,
                  label: context.words.back,
                  size: 21,
                  onTap: () => Navigator.pop(context)),
            ),
        ],
      ),
    );
  }
}

/// A field with no name over it, where the words around it say what it is.
class LookPlainField extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final bool number;
  final FocusNode? focusNode;
  final ValueChanged<String>? onChanged, onSubmitted;
  const LookPlainField(
      {super.key,
      required this.controller,
      required this.hint,
      this.number = false,
      this.focusNode,
      this.onChanged,
      this.onSubmitted});

  @override
  Widget build(BuildContext context) {
    final s = context.scheme;
    return TextField(
      controller: controller,
      focusNode: focusNode,
      autocorrect: false,
      keyboardType: number ? TextInputType.number : null,
      cursorColor: s.tx,
      style: TextStyle(fontSize: 16.5, color: s.tx),
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(fontSize: 16.5, color: s.t2),
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        enabledBorder: lookBox(s),
        focusedBorder: lookBox(s, 3),
      ),
    );
  }
}

/// A field with its name over it, in an ink frame.
class LookTextBox extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String? hint;
  final bool obscure, multiline;

  /// A tap elsewhere leaves the keyboard here.
  final bool keepFocus;
  final TextInputType? keyboard;
  final FocusNode? focusNode;
  final List<TextInputFormatter>? formatters;

  /// What is wrong with it, under it.
  final String? error;
  final ValueChanged<String>? onChanged, onSubmitted;
  const LookTextBox(
      {super.key,
      required this.controller,
      required this.label,
      this.hint,
      this.obscure = false,
      this.multiline = false,
      this.keepFocus = false,
      this.keyboard,
      this.focusNode,
      this.formatters,
      this.error,
      this.onChanged,
      this.onSubmitted});

  @override
  Widget build(BuildContext context) {
    final s = context.scheme;
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ExcludeSemantics(
            child: Text(label,
                style: TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w700, color: s.tx)),
          ),
          const SizedBox(height: 5),
          Semantics(
            label: label,
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              obscureText: obscure,
              inputFormatters: formatters,
              keyboardType: keyboard ?? (multiline ? TextInputType.multiline : null),
              maxLines: multiline ? null : 1,
              minLines: multiline ? 3 : null,
              autocorrect: multiline,
              enableSuggestions: multiline,
              cursorColor: s.tx,
              style: TextStyle(fontSize: 17, color: s.tx),
              onTapOutside: keepFocus
                  ? (_) {}
                  : (_) => FocusScope.of(context).unfocus(),
              onChanged: onChanged,
              onSubmitted: onSubmitted,
              decoration: InputDecoration(
                hintText: hint,
                hintMaxLines: 1,
                hintStyle: TextStyle(fontSize: 17, color: s.t2),
                isDense: true,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
                border: lookBox(s),
                enabledBorder: lookBox(s),
                focusedBorder: lookBox(s, 3),
                errorText: error,
                errorStyle: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: lookBad(s)),
                errorBorder: lookBox(s, 3, lookBad(s)),
                focusedErrorBorder: lookBox(s, 3, lookBad(s)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
