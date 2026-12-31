import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/shop_colors.dart';
import '../models/facet_value.dart';
import '../models/smart_filter.dart';
import '../providers/facet_provider.dart';
import '../providers/providers.dart';
import '../providers/smart_filter_provider.dart';
import '../services/api_client.dart' show ApiException;
import '../services/api_error.dart';
import 'mac_filter_panel.dart';
import 'shop_dialog.dart';
import 'shop_parts.dart';

/// Opens the smart list editor, on [existing] or a new one, which can start
/// from a [draft]. Gives a new one's id.
Future<int?> editSmartList(BuildContext context,
        [SmartFilter? existing, SmartFilter? draft]) =>
    showShopPanel<int>(context,
        width: 580,
        child: MacSmartListEditor(existing: existing, draft: draft));

/// What a rule can be about.
const _fields = {
  'status': 'Status',
  'name': 'Name',
  ...macKindLabels,
  'year': 'Year',
  'issue_count': 'Issues',
  'date_added': 'Added',
  'last_read': 'Last read',
  'file_type': 'File type',
  'folder': 'Folder',
};

const _fileTypes = {
  'cbz': 'CBZ',
  'cbr': 'CBR',
  'cb7': 'CB7',
  'cbt': 'CBT',
  'pdf': 'PDF',
  'epub': 'ePUB',
};

const _nameOps = {
  'eq': 'is',
  'neq': 'is not',
  'any_of': 'is any of',
  'contains': 'contains',
};

const _numberOps = {
  'eq': 'is',
  'neq': 'is not',
  'gt': 'over',
  'gte': 'at least',
  'lt': 'under',
  'lte': 'at most',
};

Map<String, String> _opsOf(String field) => switch (field) {
      'status' || 'file_type' => const {'eq': 'is', 'neq': 'is not'},
      'date_added' || 'last_read' => const {
          'within_days': 'in the last',
          'not_within_days': 'not in the last',
        },
      'folder' => const {
          'eq': 'is',
          'neq': 'is not',
          'any_of': 'is any of',
          'contains': 'path contains',
        },
      'year' => const {
          'eq': 'is',
          'neq': 'is not',
          'gt': 'after',
          'gte': 'from',
          'lt': 'before',
          'lte': 'up to',
        },
      'issue_count' => _numberOps,
      _ => _nameOps,
    };

/// What a series can be, as the server and the sidebar call it.
const _statuses = {
  'unread': 'Unread',
  'in_progress': 'In Progress',
  'completed': 'Read',
};

/// One line of the editor. A rule of several names keeps them in [names]; what
/// is being typed beside them counts too.
class _Rule {
  String field, op;
  final names = <String>[];
  final text = TextEditingController();
  final focus = FocusNode();

  _Rule(this.field, this.op, [String value = '']) {
    if (!_opsOf(field).containsKey(op)) op = _opsOf(field).keys.first;
    if (field == 'status') {
      // It could once be typed, so it can say "In Progress" or "read".
      final typed =
          value.trim().toLowerCase().replaceAll(RegExp('[ -]'), '_');
      final known = typed == 'read' ? 'completed' : typed;
      text.text = _statuses.containsKey(known) ? known : '';
    } else if (op == 'any_of') {
      names.addAll([
        for (final n in value.split('|'))
          if (n.trim().isNotEmpty) n.trim(),
      ]);
    } else {
      text.text = value;
    }
  }

  bool get ofNames =>
      field == 'name' || field == 'folder' || macKindLabels.containsKey(field);

  String get value => [...names, text.text.trim()]
      .where((n) => n.isNotEmpty)
      .toSet()
      .join(' | ');

  /// What it still needs; null when it's whole.
  String? get missing => switch (field) {
        'status' => value.isEmpty ? 'Choose a status.' : null,
        // Not the list's own name.
        'name' => value.isEmpty ? "Type a series' name." : null,
        'file_type' => value.isEmpty ? 'Choose a file type.' : null,
        'year' => value.isEmpty
            ? 'Type a year.'
            : value.length != 4
                ? 'Type the year with four digits.'
                : null,
        'issue_count' =>
          int.tryParse(value) == null ? 'Type how many issues.' : null,
        'date_added' || 'last_read' =>
          (int.tryParse(value) ?? 0) < 1 ? 'Type how many days.' : null,
        _ => value.isEmpty
            ? switch (_fields[field]!.toLowerCase()) {
                final what && 'artist' => 'Type an $what.',
                final what => 'Type a $what.',
              }
            : null,
      };

  void about(String next) {
    if (next == field) return;
    // A name, a number and a status don't turn into each other.
    names.clear();
    text.text = switch (next) {
      'status' => 'unread',
      'file_type' => 'pdf',
      _ => '',
    };
    field = next;
    if (next == 'name') op = 'contains';
    if (!_opsOf(next).containsKey(op)) op = _opsOf(next).keys.first;
  }

  void how(String next) {
    op = next;
    if (next != 'any_of' && names.isNotEmpty) {
      text.text = names.first;
      names.clear();
    }
  }

  void addTyped() {
    final name = text.text.trim();
    if (name.isNotEmpty && !names.contains(name)) names.add(name);
    text.clear();
  }

  FilterCondition get condition =>
      FilterCondition(field: field, op: op, value: value);

  void dispose() {
    text.dispose();
    focus.dispose();
  }
}

/// The Mac's editor for a smart list: a name, and rules that read as sentences.
/// It says how many series fit while they change, and what is still missing.
class MacSmartListEditor extends ConsumerStatefulWidget {
  final SmartFilter? existing;

  /// What a new one starts with.
  final SmartFilter? draft;
  const MacSmartListEditor({super.key, this.existing, this.draft});

  @override
  ConsumerState<MacSmartListEditor> createState() => _MacSmartListEditorState();
}

class _MacSmartListEditorState extends ConsumerState<MacSmartListEditor> {
  late final TextEditingController _name;
  late final List<_Rule> _rules;

  /// One fitting rule is enough. Says nothing while there is only one.
  late bool _any;
  bool get _anyFits => _any && _rules.length > 1;

  @override
  void initState() {
    super.initState();
    final start = widget.existing ?? widget.draft;
    _name = TextEditingController(text: start?.name);
    _any = start?.any ?? false;
    _rules = [
      // A new one shows what a rule looks like.
      if (start == null) _Rule('status', 'eq', 'unread'),
      for (final c in start?.conditions ?? const <FilterCondition>[])
        _Rule(c.field, c.op, c.value),
    ];
    _count();
  }

  @override
  void dispose() {
    _wait?.cancel();
    _name.dispose();
    for (final r in _rules) {
      r.dispose();
    }
    super.dispose();
  }

  // ---- How many series fit

  Timer? _wait;

  /// The rules last asked about, and how many fit them; null until known.
  String? _asked;
  int? _fits;

  /// Why the server won't take the rules last asked about.
  String? _refused;

  void _count() {
    final whole = _rules.isNotEmpty && _rules.every((r) => r.missing == null);
    final rules = [for (final r in _rules) r.condition];
    final any = _anyFits;
    final ask = whole ? jsonEncode([any, rules]) : null;
    if (ask == _asked) return;
    _asked = ask;
    _refused = null;
    _wait?.cancel();
    if (ask == null) {
      _fits = null;
      return;
    }
    // Not for every letter.
    _wait = Timer(const Duration(milliseconds: 250), () async {
      int? n;
      String? refused;
      try {
        n = await ref.read(apiClientProvider).countSmartFilter(rules, any: any);
      } catch (e) {
        refused = _reason(e);
        debugPrint('smart list count: $e'); // the server is off, or older
      }
      if (mounted && _asked == ask) {
        setState(() {
          _fits = n;
          _refused = refused;
        });
      }
    });
  }

  void _changed([VoidCallback? change]) => setState(() {
        change?.call();
        _error = null;
        _count();
      });

  /// The server's own words when it says a rule can't work; null when [e] is
  /// another kind of trouble.
  static String? _reason(Object e) =>
      e is ApiException && e.statusCode == 400 ? apiErrorText(e) : null;

  // ---- Saving

  String? _error;
  bool _saving = false;

  String? get _missing => _name.text.trim().isEmpty
      ? 'Type a name.'
      : _rules.isEmpty
          ? 'Add a rule.'
          : _rules.map((r) => r.missing).nonNulls.firstOrNull ?? _refused;

  Future<void> _save() async {
    if (_saving || _missing != null) return;
    HapticFeedback.mediumImpact();
    final was = widget.existing;
    final now = DateTime.now();
    final list = SmartFilter(
      id: was?.id ?? 0,
      name: _name.text.trim(),
      icon: was?.icon ?? 'filter_list',
      color: was?.color ?? '#64B5F6',
      conditions: [for (final r in _rules) r.condition],
      any: _anyFits,
      position: was?.position ?? 0,
      createdAt: was?.createdAt ?? now,
      updatedAt: now,
    );
    final lists = ref.read(smartFilterNotifierProvider.notifier);
    setState(() => _saving = true);
    int? made;
    try {
      was == null
          ? made = await lists.create(list)
          : await lists.update(was.id, list);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = _reason(e) ?? "Couldn't save it. Try again.";
        });
      }
      return;
    }
    if (mounted) Navigator.pop(context, made);
  }

  // ---- The card

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    final quiet = TextStyle(fontSize: 13, height: 1.35, color: c.t2);
    final missing = _missing;
    final fits = _fits;
    return Material(
      color: c.card,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
            child: ShopHeading(
                widget.existing == null ? 'New Smart List' : 'Edit Smart List',
                size: 18),
          ),
          Divider(height: 1, color: c.hair),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ExcludeSemantics(child: Text('Name', style: quiet)),
                  const SizedBox(height: 5),
                  ShopField(
                    controller: _name,
                    hint: 'Short and unread',
                    semanticLabel: 'Name',
                    autofocus: true,
                    onChanged: (_) => _changed(),
                    onSubmitted: (_) => _save(),
                  ),
                  const SizedBox(height: 18),
                  if (_rules.length < 2)
                    Text('Show series where', style: quiet)
                  else
                    Row(children: [
                      Text('Show series where', style: quiet),
                      const SizedBox(width: 8),
                      ShopPopup<bool>(
                        semanticLabel: 'How many of the rules have to fit',
                        label: _any ? 'any' : 'all',
                        checked: {_any},
                        items: const [
                          ShopMenuItem(false, 'all'),
                          ShopMenuItem(true, 'any'),
                        ],
                        onSelected: (v) => _changed(() => _any = v),
                      ),
                      const SizedBox(width: 8),
                      Text(_any ? 'of these fits' : 'of these fit',
                          style: quiet),
                    ]),
                  const SizedBox(height: 8),
                  for (final (i, rule) in _rules.indexed)
                    Padding(
                      key: ObjectKey(rule),
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _row(c, rule, i),
                    ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: ShopButton('Add Rule',
                        onPressed: () => _changed(
                            () => _rules.add(_Rule('status', 'eq', 'unread')))),
                  ),
                ],
              ),
            ),
          ),
          Divider(height: 1, color: c.hair),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
            child: Row(children: [
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (fits != null)
                        Text(fits == 1 ? '1 series fits' : '$fits series fit',
                            style: TextStyle(
                                fontSize: 13,
                                height: 1.35,
                                fontWeight: FontWeight.w600,
                                color: c.tx)),
                      if (_error ?? missing case final line?)
                        Text(line,
                            style: _error == null
                                ? quiet
                                : quiet.copyWith(
                                    color:
                                        Theme.of(context).colorScheme.error)),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              ShopButton('Cancel', onPressed: () => Navigator.pop(context)),
              const SizedBox(width: 10),
              ShopButton('Save',
                  primary: true,
                  onPressed: missing != null || _saving ? null : _save),
            ]),
          ),
        ],
      ),
    );
  }

  Widget _row(ShopColors c, _Rule rule, int i) {
    final ops = _opsOf(rule.field);
    final after = switch (rule.field) {
      'date_added' || 'last_read' => 'days',
      'issue_count' => 'issues',
      _ => null,
    };
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 118,
          child: ShopPopup<String>(
            wide: true,
            semanticLabel: 'Rule ${i + 1} is about',
            label: _fields[rule.field] ?? rule.field,
            checked: {rule.field},
            items: [
              for (final MapEntry(:key, :value) in _fields.entries)
                ShopMenuItem(key, value),
            ],
            onSelected: (v) => _changed(() => rule.about(v)),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 138,
          child: ShopPopup<String>(
            wide: true,
            semanticLabel: 'How',
            label: ops[rule.op]!,
            checked: {rule.op},
            items: [
              for (final MapEntry(:key, :value) in ops.entries)
                ShopMenuItem(key, value),
            ],
            onSelected: (v) => _changed(() => rule.how(v)),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(child: _value(c, rule)),
        if (after != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 0, 0),
            child: Text(after, style: TextStyle(fontSize: 13, color: c.t2)),
          ),
        const SizedBox(width: 2),
        SizedBox(
          width: 28,
          height: 28,
          child: IconButton(
            tooltip: 'Remove This Rule',
            padding: EdgeInsets.zero,
            icon: Icon(Icons.close_rounded, size: 16, color: c.t2),
            onPressed: () {
              _changed(() => _rules.remove(rule));
              // Its field is still on screen until the next frame.
              WidgetsBinding.instance
                  .addPostFrameCallback((_) => rule.dispose());
            },
          ),
        ),
      ],
    );
  }

  Widget _value(ShopColors c, _Rule rule) {
    final choices = switch (rule.field) {
      'status' => _statuses,
      'file_type' => _fileTypes,
      _ => null,
    };
    if (choices != null) {
      return Align(
        alignment: Alignment.centerLeft,
        child: SizedBox(
          width: 140,
          child: ShopPopup<String>(
            wide: true,
            semanticLabel: _fields[rule.field]!,
            label: choices[rule.value] ?? 'Choose…',
            checked: {rule.value},
            items: [
              for (final MapEntry(:key, :value) in choices.entries)
                ShopMenuItem(key, value),
            ],
            onSelected: (v) => _changed(() => rule.text.text = v),
          ),
        ),
      );
    }
    if (!rule.ofNames) {
      return ShopField(
        controller: rule.text,
        focusNode: rule.focus,
        hint: rule.field == 'year' ? '1990' : '30',
        semanticLabel: _fields[rule.field],
        formatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(rule.field == 'year' ? 4 : 6),
        ],
        onChanged: (_) => _changed(),
      );
    }
    final several = rule.op == 'any_of';
    final field = _NameField(
      rule: rule,
      several: several,
      onChanged: _changed,
    );
    if (!several || rule.names.isEmpty) return field;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(0, 1, 0, 6),
        child: Wrap(spacing: 6, runSpacing: 6, children: [
          for (final n in rule.names)
            ShopChip(
              label: n,
              semanticLabel: 'Remove $n',
              onRemove: () => _changed(() => rule.names.remove(n)),
            ),
        ]),
      ),
      field,
    ]);
  }
}

/// A name being typed, with the library's own names under it.
class _NameField extends ConsumerWidget {
  final _Rule rule;

  /// Return and a pick add to the rule's names, and leave room for one more.
  final bool several;
  final void Function([VoidCallback? change]) onChanged;
  const _NameField(
      {required this.rule, required this.several, required this.onChanged});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    final known = macKindLabels.containsKey(rule.field)
        ? ref.watch(knownNamesProvider(rule.field))
        : const <FacetValue>[];
    final what = _fields[rule.field]!;
    return LayoutBuilder(
      builder: (context, box) => RawAutocomplete<FacetValue>(
        // The names are another kind's now.
        key: ValueKey(rule.field),
        textEditingController: rule.text,
        focusNode: rule.focus,
        displayStringForOption: (v) => v.value,
        optionsBuilder: (typed) {
          final found =
              suggestNames(known, typed.text, without: rule.names);
          // Typed out already.
          return found.length == 1 && found.single.value == typed.text.trim()
              ? const []
              : found;
        },
        onSelected: (_) =>
            onChanged(several ? rule.addTyped : null),
        fieldViewBuilder: (context, text, focus, pick) => ShopField(
          controller: text,
          focusNode: focus,
          hint: several
              ? rule.names.isEmpty
                  ? '${what}s'
                  : 'Add another'
              : switch (rule.field) {
                  'folder' => rule.op == 'contains'
                      ? 'Part of the path'
                      : 'Marvel or Marvel/Star Wars',
                  _ when rule.op == 'contains' => 'Part of the name',
                  'name' => 'The whole name',
                  _ => 'Start typing…',
                },
          semanticLabel: what,
          onChanged: (_) => onChanged(),
          onSubmitted: (_) {
            // "Contains" is a piece of a name: it stays as it was typed.
            if (rule.op == 'contains') return;
            pick();
            // Nothing to pick: a name this library doesn't have.
            if (several && text.text.trim().isNotEmpty) {
              onChanged(rule.addTyped);
            }
            if (several) focus.requestFocus();
          },
        ),
        optionsViewBuilder: (context, onSelected, options) => Align(
          alignment: Alignment.topLeft,
          child: Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Material(
              color: c.button,
              elevation: 6,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: BorderSide(color: c.buttonBorder),
              ),
              child: SizedBox(
                width: box.maxWidth,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 4),
                    for (final (i, v) in options.indexed)
                      _Suggestion(v, index: i, onTap: () => onSelected(v)),
                    const SizedBox(height: 4),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Suggestion extends ConsumerWidget {
  final FacetValue name;
  final int index;
  final VoidCallback onTap;
  const _Suggestion(this.name, {required this.index, required this.onTap});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    final lit = AutocompleteHighlightedOption.of(context) == index;
    return Semantics(
      button: true,
      label: '${name.value}, '
          '${name.count == 1 ? '1 series' : '${name.count} series'}',
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        child: Container(
          color: lit ? c.accent.withValues(alpha: 0.18) : null,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          child: Row(children: [
            Expanded(
              child: Text(name.value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, height: 1.35, color: c.tx)),
            ),
            const SizedBox(width: 8),
            Text('${name.count}',
                style: TextStyle(fontSize: 12, color: c.t2)),
          ]),
        ),
      ),
    );
  }
}
