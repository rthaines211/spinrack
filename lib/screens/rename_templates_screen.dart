import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_theme.dart';
import '../config/scheme.dart';
import '../providers/rename_templates_provider.dart';
import '../providers/new_look_provider.dart';
import '../widgets/look_controls.dart';
import '../widgets/look_library.dart' show lookMargin;
import '../widgets/look_setup.dart' show LookTextBox;
import '../widgets/look_stats.dart' show LookPageHead;
import '../widgets/metadata_edit_sheet.dart'; // kIssueFormats, kFormatLabels

class RenameTemplatesScreen extends ConsumerStatefulWidget {
  const RenameTemplatesScreen({super.key});

  @override
  ConsumerState<RenameTemplatesScreen> createState() =>
      _RenameTemplatesScreenState();
}

class _RenameTemplatesScreenState
    extends ConsumerState<RenameTemplatesScreen> {
  // All format keys (issue-specific first, then the fallback 'default').
  static final _keys = [...kIssueFormats, 'default'];

  // Label for each key; 'default' has a friendly display name.
  static String _labelFor(String key) =>
      key == 'default' ? 'Default' : (kFormatLabels[key] ?? key);

  final Map<String, TextEditingController> _controllers = {};
  // Inline validation errors keyed by format key. Non-null = field is invalid.
  final Map<String, String?> _errors = {};
  bool _seeded = false;
  bool _saving = false;

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    for (final f in _focus.values) {
      f.dispose();
    }
    super.dispose();
  }

  void _seed(Map<String, String> templates) {
    for (final key in _keys) {
      final value = templates[key] ?? '';
      final existing = _controllers[key];
      if (existing == null) {
        _controllers[key] = TextEditingController(text: value);
      } else {
        existing.text = value;
      }
      if (value.isNotEmpty) _seededKeys.add(key);
    }
    _seeded = true;
  }

  // Track which keys were seeded with a non-empty server value.
  // Only those keys require a non-empty value on save.
  final Set<String> _seededKeys = {};

  /// Returns true if all previously-filled fields still have content.
  bool _validate() {
    final newErrors = <String, String?>{};
    for (final key in _keys) {
      final text = _controllers[key]?.text.trim() ?? '';
      // Only flag empty when the field was originally non-empty (seeded by
      // the server). A field that was always empty means "no template for
      // this format" and is valid — it will simply be omitted from the PUT.
      if (_seededKeys.contains(key) && text.isEmpty) {
        newErrors[key] = 'Template cannot be empty';
      } else {
        newErrors[key] = null;
      }
    }
    setState(() => _errors.addAll(newErrors));
    return newErrors.values.every((e) => e == null);
  }

  Future<void> _save() async {
    if (!_validate()) return; // block save — inline errors shown
    setState(() => _saving = true);
    try {
      final templates = {
        for (final key in _keys)
          if (_controllers[key]?.text.isNotEmpty ?? false)
            key: _controllers[key]!.text.trim(),
      };
      await ref.read(renameTemplatesProvider.notifier).save(templates);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Rename templates saved')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to save: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final asyncTemplates = ref.watch(renameTemplatesProvider);
    if (ref.watch(newLookProvider)) return _look(context, asyncTemplates);

    return Scaffold(
      backgroundColor: context.scheme.s1,
      appBar: AppBar(
        backgroundColor: context.scheme.s1,
        surfaceTintColor: Colors.transparent,
        title: const Text(
          'Rename Templates',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
        actions: [
          if (_saving)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            )
          else
            TextButton(
              onPressed: _seeded ? _save : null,
              child: const Text(
                'Save',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.blue,
                ),
              ),
            ),
        ],
      ),
      body: asyncTemplates.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(
          child: Text(
            'Failed to load templates: $err',
            style: TextStyle(color: context.scheme.t2),
          ),
        ),
        data: (templates) {
          if (!_seeded) {
            // Seed controllers once when data first arrives.
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) {
                setState(() => _seed(templates));
              }
            });
            // Also seed synchronously so build proceeds with controllers ready.
            _seed(templates);
          }
          return _buildForm();
        },
      ),
    );
  }

  final Map<String, FocusNode> _focus = {};
  String? _typing;

  static const _parts = [
    '{series}',
    '{number:03}',
    '{year}',
    '{title}',
    '{volume}',
    '{format}',
  ];

  /// Puts [part] where the cursor is, or at the end of the first template.
  void _add(String part) {
    final key = _typing ?? _keys.first;
    final c = _controllers[key];
    if (c == null) return;
    final at = c.selection.isValid ? c.selection.start : c.text.length;
    final to = c.selection.isValid ? c.selection.end : c.text.length;
    setState(() {
      c.value = TextEditingValue(
        text: c.text.replaceRange(at, to, part),
        selection: TextSelection.collapsed(offset: at + part.length),
      );
      _errors[key] = null;
    });
  }

  /// Look D's: each template, what it makes, and the parts to tap in.
  Widget _look(
      BuildContext context, AsyncValue<Map<String, String>> templates) {
    if (!_seeded && templates.hasValue) _seed(templates.value!);
    final s = context.scheme;
    final margin = lookMargin(context);
    return Scaffold(
      backgroundColor: s.bg,
      body: Column(children: [
        LookPageHead('Rename templates', actions: [
          if (_seeded)
            _saving
                ? const Padding(
                    padding: EdgeInsets.all(12),
                    child: SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 3)),
                  )
                : LookWord('Save', onTap: _save),
        ]),
        Expanded(
          child: !_seeded
              ? templates.hasError
                  ? LookMessage(
                      title: 'No answer',
                      line: "Your server didn't send its templates.",
                      actions: [
                          LookPlainButton('Try again',
                              onTap: () =>
                                  ref.invalidate(renameTemplatesProvider)),
                        ])
                  : const Center(
                      child: CircularProgressIndicator(strokeWidth: 3))
              : ListView(
                  padding: EdgeInsets.fromLTRB(margin, 2, margin,
                      MediaQuery.paddingOf(context).bottom + 28),
                  children: [
                    Align(
                      alignment: Alignment.topLeft,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 620),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text('How your server names files when you '
                                'rename them. Tap a part to add it.',
                                style: TextStyle(
                                    fontSize: 16.5,
                                    height: 1.35,
                                    color: s.t2)),
                            const SizedBox(height: 10),
                            Wrap(spacing: 8, runSpacing: 8, children: [
                              for (final part in _parts)
                                ExcludeFocus(
                                  child: LookPlainButton(part,
                                      onTap: () => _add(part)),
                                ),
                            ]),
                            for (final key in _keys) ...[
                              LookTextBox(
                                key: ValueKey('template_field_$key'),
                                controller: _controllers[key]!,
                                focusNode:
                                    _focus[key] ??= FocusNode()
                                      ..addListener(() {
                                        if (_focus[key]!.hasFocus) {
                                          _typing = key;
                                        }
                                      }),
                                keepFocus: true,
                                label: _labelFor(key),
                                hint: 'No template',
                                error: _errors[key],
                                onChanged: (v) => setState(() {
                                  if (v.trim().isNotEmpty) _errors[key] = null;
                                }),
                              ),
                              if (_controllers[key]!.text.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 5),
                                  child: Text(
                                      'Looks like '
                                      '${renderTemplateExample(_controllers[key]!.text)}',
                                      style: TextStyle(
                                          fontSize: 15, color: s.t2)),
                                ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ]),
    );
  }

  Widget _buildForm() {
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      children: [
        // Help text
        Container(
          margin: const EdgeInsets.only(bottom: 20),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: context.scheme.s2,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            'Use {series}, {number:03}, {year}, {title}, {volume}, {format} placeholders. '
            'Unknown placeholders are removed along with adjacent empty brackets.',
            style: TextStyle(
              fontSize: 13,
              color: context.scheme.t2,
              height: 1.5,
            ),
          ),
        ),

        // One card per format key
        for (final key in _keys) _buildFieldCard(key),
      ],
    );
  }

  Widget _buildFieldCard(String key) {
    final ctrl = _controllers[key];
    if (ctrl == null) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: context.scheme.s2,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _labelFor(key),
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: context.scheme.t3,
                letterSpacing: 0.5,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: ValueKey('template_field_$key'),
              controller: ctrl,
              style: TextStyle(fontSize: 15, color: context.scheme.tx),
              decoration: InputDecoration(
                hintText: 'e.g. {series} #{number:03} ({year})',
                hintStyle: TextStyle(
                  fontSize: 14,
                  color: context.scheme.t4,
                ),
                errorText: _errors[key],
                filled: true,
                fillColor: context.scheme.s3,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide.none,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: const BorderSide(
                    color: AppTheme.blue,
                    width: 1.5,
                  ),
                ),
                errorBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: const BorderSide(color: Colors.red, width: 1.5),
                ),
                focusedErrorBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: const BorderSide(color: Colors.red, width: 1.5),
                ),
              ),
              onChanged: (v) => setState(() {
                // Clear error as soon as the user starts typing
                if (v.trim().isNotEmpty) _errors[key] = null;
              }),
            ),
            if (ctrl.text.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Preview: ${renderTemplateExample(ctrl.text)}',
                style: TextStyle(
                  fontSize: 13,
                  color: context.scheme.t3,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
