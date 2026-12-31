import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/cloud_keys.dart';
import '../config/platform.dart';
import '../config/scheme.dart';
import '../models/server_source.dart';
import 'cloud_button.dart';
import 'connectivity_overlay.dart';
import 'local_import_button.dart';
import 'look_controls.dart';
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
                child: const LookHeading('Your comics, off\u00A0the\u00A0shelf',
                    fontSize: 48, maxLines: 3)),
            const SizedBox(height: 6),
            Text(
                isAndroid
                    ? 'Connect the server they live on.'
                    : 'Connect the server they live on, or open files you '
                        'already have.',
                style: TextStyle(
                    fontSize: 17,
                    height: 1.4,
                    fontWeight: FontWeight.w500,
                    color: context.scheme.t2)),
            const SizedBox(height: 16),
            LookButton(
                label: 'Connect a server',
                colors: highlightStripe(ref),
                onTap: onConnect),
            // No Android file picker yet.
            if (!isAndroid && !isMac) ...[
              const SizedBox(height: 10),
              const LocalImportButton(intoLocal: true),
              if (cloudTypes.isNotEmpty) ...[
                const SizedBox(height: 10),
                const CloudButton(),
              ],
              if (onShelf != null) ...[
                const SizedBox(height: 10),
                LookPlainButton('Pick a free classic',
                    icon: Icons.auto_stories_rounded, onTap: onShelf!),
              ],
              const SizedBox(height: 6),
              const SampleComicButton(),
            ],
          ],
        ),
      );
}

/// A field of [LookServerForm].
class LookFormField {
  final TextEditingController controller;
  final String label;
  final String? hint;
  final bool obscure;
  final TextInputType? keyboard;
  final ValueChanged<String>? onChanged;

  /// What a password app may put here ([AutofillHints]).
  final List<String> autofill;
  const LookFormField(this.controller, this.label,
      {this.hint,
      this.obscure = false,
      this.keyboard,
      this.onChanged,
      this.autofill = const []});
}

/// Look D's server form. `OnboardingScreen` keeps the fields and does the
/// connecting.
class LookServerForm extends ConsumerWidget {
  final String title;
  final SourceType type;
  final ValueChanged<SourceType> onType;
  final List<LookFormField> fields;

  /// Brings the tabs with the kinds of server, while they aren't out: the
  /// address alone says which it is.
  final VoidCallback? onPickType;
  final String? note, error;

  /// What the address turned out to be, said right under it.
  final String? found;

  /// The other way to sign in, when there is one.
  final String? keyLabel;
  final VoidCallback onKey;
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
      this.onPickType,
      this.found,
      this.note,
      this.error,
      this.keyLabel,
      required this.onKey,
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
    final tabs = onPickType == null;
    final scanButton = onScan == null
        ? null
        : Padding(
            padding: const EdgeInsets.only(top: 14),
            child: LookPlainButton('Scan the code in LCS',
                icon: Icons.qr_code_scanner_rounded,
                onTap: busy ? null : onScan),
          );
    final form = AutofillGroup(
      // Only a login that worked is worth saving: `OnboardingScreen` says so.
      onDisposeAction: AutofillContextAction.cancel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (tabs)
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
                if (tabs) ?scanButton,
                for (final (i, f) in fields.indexed) ...[
                  LookTextBox(
                    key: ValueKey(f.label),
                    controller: f.controller,
                    label: f.label,
                    hint: f.hint,
                    obscure: f.obscure,
                    keyboard: f.keyboard,
                    autofill: f.autofill,
                    onChanged: f.onChanged,
                    onSubmitted: (_) => connect?.call(),
                  ),
                  if (i == 0 && found != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(found!,
                            style: TextStyle(
                                fontSize: 15.5,
                                height: 1.35,
                                fontWeight: FontWeight.w600,
                                color: s.tx)),
                      ),
                    ),
                ],
                if (note != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(note!,
                        style: TextStyle(
                            fontSize: 15,
                            height: 1.35,
                            color: s.t2)),
                  ),
                if (!tabs) ?scanButton,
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
                            LookWord('Open Settings', onTap: open)),
                  ),
                if (onHttp case final http?)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: LookPlainButton('Try http', onTap: http),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          LookButton(
            label: busy ? 'Checking…' : 'Connect',
            colors: highlightStripe(ref),
            busy: busy,
            onTap: connect,
          ),
          if (onPickType case final pick?) ...[
            const SizedBox(height: 6),
            Center(
                child: LookWord('Pick the kind yourself', onTap: pick)),
          ],
          if (clouds && cloudTypes.isNotEmpty) ...[
            const SizedBox(height: 28),
            Text('No server? Read from your own cloud drive.',
                style: TextStyle(fontSize: 15, height: 1.35, color: s.t2)),
            const SizedBox(height: 10),
            const CloudButton(),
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
                  label: 'Back',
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

  /// What a password app may put here ([AutofillHints]).
  final List<String> autofill;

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
      this.autofill = const [],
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
              autofillHints: autofill,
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
