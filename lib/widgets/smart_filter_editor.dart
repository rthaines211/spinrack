import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../config/app_theme.dart';
import '../config/scheme.dart';
import '../models/smart_filter.dart';
import '../providers/new_look_provider.dart';
import '../providers/smart_filter_provider.dart';
import '../services/api_client.dart' show ApiException;
import '../services/api_error.dart';
import 'look_controls.dart';
import 'look_motion.dart';
import 'look_parts.dart';
import 'look_setup.dart';

/// SpinRack's; the Mac's is `MacSmartListEditor`.
class SmartFilterEditor extends ConsumerStatefulWidget {
  final SmartFilter? existing;
  final Color accent;

  const SmartFilterEditor(
      {super.key, this.existing, this.accent = AppTheme.accent});

  @override
  ConsumerState<SmartFilterEditor> createState() => _SmartFilterEditorState();
}

class _ConditionRow {
  String field;
  String op;
  final TextEditingController valueController;

  _ConditionRow({
    required this.field,
    required this.op,
    String value = '',
  }) : valueController = TextEditingController(text: value);

  /// Whether this editor can show it. LCS on a Mac makes rules that this one
  /// has no choices for: those stay as they are.
  bool get known => _operatorsForField[field]?.contains(op) ?? false;

  /// "Folder is Marvel", for one that isn't [known].
  String get words => [
        const {
              'name': 'Name',
              'folder': 'Folder',
              'file_type': 'File type',
              'last_read': 'Last read',
            }[field] ??
            _fieldLabels[field] ??
            field,
        const {
              'eq': 'is',
              'neq': 'is not',
              'any_of': 'is any of',
              'contains': 'contains',
              'within_days': 'in the last',
              'not_within_days': 'not in the last',
            }[op] ??
            op,
        valueController.text.split('|').map((v) => v.trim()).join(', '),
        if (op.endsWith('within_days')) 'days',
      ].join(' ');

  void dispose() => valueController.dispose();
}

const _fields = [
  'status',
  'issue_count',
  'publisher',
  'genre',
  'writer',
  'penciller',
  'year',
  'date_added',
];

const _fieldLabels = {
  'status': 'Status',
  'issue_count': 'Issue Count',
  'publisher': 'Publisher',
  'genre': 'Genre',
  'writer': 'Writer',
  'penciller': 'Penciller',
  'year': 'Year',
  'date_added': 'Date Added',
};

const _operatorLabels = {
  'eq': '=',
  'neq': '\u2260',
  'gt': '>',
  'gte': '\u2265',
  'lt': '<',
  'lte': '\u2264',
  'contains': 'contains',
  'within_days': 'within days',
};

Map<String, List<String>> _operatorsForField = {
  'status': ['eq', 'neq'],
  'issue_count': ['eq', 'gt', 'gte', 'lt', 'lte'],
  'publisher': ['eq', 'neq', 'contains'],
  'genre': ['eq', 'neq', 'contains'],
  'writer': ['eq', 'neq', 'contains'],
  'penciller': ['eq', 'neq', 'contains'],
  'year': ['eq', 'gt', 'gte', 'lt', 'lte'],
  'date_added': ['within_days'],
};

class _SmartFilterEditorState extends ConsumerState<SmartFilterEditor> {
  late final TextEditingController _nameController;
  final List<_ConditionRow> _conditions = [];

  bool get _isEdit => widget.existing != null;

  /// Made in LCS to need only one fitting rule: kept.
  bool get _any => widget.existing?.any ?? false;

  /// Why it wasn't saved.
  String? _error;

  @override
  void initState() {
    super.initState();
    _nameController =
        TextEditingController(text: widget.existing?.name ?? '');
    if (widget.existing != null) {
      for (final c in widget.existing!.conditions) {
        _conditions.add(_ConditionRow(
          field: c.field,
          op: c.op,
          value: c.value,
        ));
      }
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    for (final row in _conditions) {
      row.dispose();
    }
    super.dispose();
  }

  List<String> _opsFor(String field) =>
      _operatorsForField[field] ?? ['eq'];

  void _addCondition() {
    setState(() {
      _conditions.add(_ConditionRow(
          field: 'status',
          op: 'eq',
          value: ref.read(newLookProvider) ? 'unread' : ''));
    });
  }

  void _removeCondition(int index) {
    setState(() {
      _conditions[index].dispose();
      _conditions.removeAt(index);
    });
  }

  Future<void> _save() async {
    final name = _nameController.text.trim();
    if (name.isEmpty || _conditions.isEmpty) return;

    HapticFeedback.mediumImpact();

    final conditions = _conditions
        .map((r) => FilterCondition(
              field: r.field,
              op: r.op,
              value: r.valueController.text.trim(),
            ))
        .toList();

    final filter = SmartFilter(
      id: widget.existing?.id ?? 0,
      name: name,
      icon: widget.existing?.icon ?? 'filter_list',
      color: widget.existing?.color ?? '#64B5F6',
      conditions: conditions,
      any: _any,
      position: widget.existing?.position ?? 0,
      createdAt: widget.existing?.createdAt ?? DateTime.now(),
      updatedAt: DateTime.now(),
    );

    final notifier = ref.read(smartFilterNotifierProvider.notifier);
    try {
      if (_isEdit) {
        await notifier.update(widget.existing!.id, filter);
      } else {
        await notifier.create(filter);
      }
    } catch (e) {
      if (!mounted) return;
      return setState(() => _error = e is ApiException && e.statusCode == 400
          ? apiErrorText(e)
          : "Couldn't save it. Try again.");
    }

    if (mounted) Navigator.pop(context);
  }

  Widget _errorLine(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Semantics(
          liveRegion: true,
          child: Text(_error!,
              style: TextStyle(fontSize: 14, color: context.scheme.tx)),
        ),
      );

  /// Look D's: each condition reads as a line of words.
  Widget _look(BuildContext context) {
    const words = {
      'eq': 'is',
      'neq': 'is not',
      'gt': 'over',
      'gte': 'at least',
      'lt': 'under',
      'lte': 'at most',
      'contains': 'has',
      'within_days': 'in the last',
    };
    final names = {
      ..._fieldLabels,
      'issue_count': 'Issues',
      'date_added': 'Added',
    };
    final s = context.scheme;
    final ready =
        _nameController.text.trim().isNotEmpty && _conditions.isNotEmpty;
    return LookSheet(
      title: _isEdit ? 'Edit smart filter' : 'New smart filter',
      footer: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_error != null) _errorLine(context),
            LookButton(
                label: 'Save',
                colors: highlightStripe(ref),
                onTap: ready ? _save : null),
          ]),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LookTextBox(
              controller: _nameController,
              label: 'Name',
              hint: 'Short and unread',
              onChanged: (_) => setState(() {})),
          const SizedBox(height: 20),
          LookHeading(_any ? 'Show series where any fits' : 'Show series where',
              fontSize: 24),
          const SizedBox(height: 3),
          const LookRule(),
          for (final (i, row) in _conditions.indexed)
            LookEnter(
              key: ObjectKey(row),
              from: const Offset(0, -8),
              child: Container(
                padding: const EdgeInsets.only(top: 12, bottom: 12),
                decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: s.hair))),
                child: !row.known
                    ? Row(children: [
                        Expanded(
                            child: Text(row.words,
                                style:
                                    TextStyle(fontSize: 16.5, color: s.tx))),
                        LookIconButton(Icons.close_rounded,
                            label: 'Remove this condition',
                            size: 22,
                            onTap: () => _removeCondition(i)),
                      ])
                    : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [
                      Expanded(
                        flex: 5,
                        child: LookPick<String>(
                          label: 'What',
                          options: [for (final f in _fields) (f, names[f]!)],
                          value: row.field,
                          onChanged: (v) => setState(() {
                            row.field = v;
                            if (!_opsFor(v).contains(row.op)) {
                              row.op = _opsFor(v).first;
                            }
                          }),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 4,
                        child: LookPick<String>(
                          label: 'How',
                          options: [
                            for (final o in _opsFor(row.field)) (o, words[o]!),
                          ],
                          value: _opsFor(row.field).contains(row.op)
                              ? row.op
                              : _opsFor(row.field).first,
                          onChanged: (v) => setState(() => row.op = v),
                        ),
                      ),
                      LookIconButton(Icons.close_rounded,
                          label: 'Remove this condition',
                          size: 22,
                          onTap: () => _removeCondition(i)),
                    ]),
                    const SizedBox(height: 8),
                    if (row.field == 'status')
                      ListenableBuilder(
                        listenable: row.valueController,
                        builder: (context, _) => LookSegments<String>(
                          options: const [
                            ('unread', 'Unread'),
                            ('in_progress', 'In progress'),
                            ('completed', 'Read'),
                          ],
                          value: row.valueController.text,
                          onChanged: (v) => row.valueController.text = v,
                        ),
                      )
                    else
                      Row(children: [
                        Expanded(
                          child: LookPlainField(
                              controller: row.valueController,
                              hint: switch (row.field) {
                                'issue_count' => 'How many',
                                'year' => '2020',
                                'date_added' => '30',
                                _ => names[row.field]!,
                              },
                              number: const {
                                'issue_count',
                                'year',
                                'date_added'
                              }.contains(row.field)),
                        ),
                        if (row.field == 'date_added') ...[
                          const SizedBox(width: 10),
                          Text('days',
                              style: TextStyle(fontSize: 16.5, color: s.tx)),
                        ],
                      ]),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 14),
          LookPlainButton('Add condition',
              icon: Icons.add_rounded, onTap: _addCondition),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(newLookProvider)) return _look(context);
    return Container(
      decoration: BoxDecoration(
        color: context.scheme.s1,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
      ),
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Grabber handle
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: context.scheme.t4,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              // Title
              Text(
                _isEdit ? 'Edit Smart Filter' : 'New Smart Filter',
                style: AppTheme.titleMedium,
              ),
              const SizedBox(height: 20),
              // Name field
              TextField(
                controller: _nameController,
                style: TextStyle(color: context.scheme.tx),
                decoration: InputDecoration(
                  labelText: 'Name',
                  labelStyle: TextStyle(color: context.scheme.t2),
                  filled: true,
                  fillColor: context.scheme.s2,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppTheme.r12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 20),
              // Conditions header
              Text(
                _any ? 'Conditions, any of them' : 'Conditions',
                style: context.sectionHeader,
              ),
              const SizedBox(height: 12),
              // Condition rows
              ..._conditions.asMap().entries.map((entry) {
                final index = entry.key;
                final row = entry.value;
                final ops = _opsFor(row.field);
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Row(
                    children: [
                      if (!row.known)
                        Expanded(
                          child: Text(row.words,
                              style: TextStyle(
                                  color: context.scheme.tx, fontSize: 13)),
                        )
                      else ...[
                      // Field dropdown
                      Expanded(
                        flex: 3,
                        child: _dropdown<String>(
                          context,
                          value: row.field,
                          items: _fields
                              .map((f) => DropdownMenuItem(
                                    value: f,
                                    child: Text(
                                      _fieldLabels[f] ?? f,
                                      style: TextStyle(
                                          color: context.scheme.tx,
                                          fontSize: 13),
                                    ),
                                  ))
                              .toList(),
                          onChanged: (v) {
                            if (v == null) return;
                            setState(() {
                              row.field = v;
                              final newOps = _opsFor(v);
                              if (!newOps.contains(row.op)) {
                                row.op = newOps.first;
                              }
                            });
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      // Operator dropdown
                      Expanded(
                        flex: 2,
                        child: _dropdown<String>(
                          context,
                          value: ops.contains(row.op)
                              ? row.op
                              : ops.first,
                          items: ops
                              .map((o) => DropdownMenuItem(
                                    value: o,
                                    child: Text(
                                      _operatorLabels[o] ?? o,
                                      style: TextStyle(
                                          color: context.scheme.tx,
                                          fontSize: 13),
                                    ),
                                  ))
                              .toList(),
                          onChanged: (v) {
                            if (v == null) return;
                            setState(() => row.op = v);
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      // Value field
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: row.valueController,
                          style: TextStyle(
                              color: context.scheme.tx, fontSize: 13),
                          decoration: InputDecoration(
                            hintText: 'Value',
                            hintStyle:
                                TextStyle(color: context.scheme.t3),
                            filled: true,
                            fillColor: context.scheme.s2,
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 10),
                            border: OutlineInputBorder(
                              borderRadius:
                                  BorderRadius.circular(AppTheme.r8),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                      ],
                      const SizedBox(width: 4),
                      // Remove button
                      GestureDetector(
                        onTap: () => _removeCondition(index),
                        child: Icon(
                          Icons.remove_circle_outline,
                          color: context.scheme.t3,
                          size: 22,
                        ),
                      ),
                    ],
                  ),
                );
              }),
              // Add condition button
              TextButton.icon(
                onPressed: _addCondition,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Add condition'),
                style: TextButton.styleFrom(
                  foregroundColor: widget.accent,
                ),
              ),
              const SizedBox(height: 20),
              if (_error != null) _errorLine(context),
              // Save / Cancel row
              Row(
                children: [
                  Expanded(
                    child: TextButton(
                      onPressed: () => Navigator.pop(context),
                      style: TextButton.styleFrom(
                        foregroundColor: context.scheme.t2,
                        padding:
                            const EdgeInsets.symmetric(vertical: 14),
                      ),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: _save,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: widget.accent,
                        foregroundColor: context.scheme.tx,
                        padding:
                            const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.circular(AppTheme.r12),
                        ),
                      ),
                      child: Text(_isEdit ? 'Update' : 'Save'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  Widget _dropdown<T>(
    BuildContext context, {
    required T value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: context.scheme.s2,
        borderRadius: BorderRadius.circular(AppTheme.r8),
      ),
      child: DropdownButton<T>(
        value: value,
        items: items,
        onChanged: onChanged,
        isExpanded: true,
        underline: const SizedBox.shrink(),
        dropdownColor: context.scheme.s3,
        iconEnabledColor: context.scheme.t3,
      ),
    );
  }
}
