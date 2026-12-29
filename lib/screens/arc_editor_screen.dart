import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/scheme.dart';
import '../models/series.dart';
import '../providers/lock_provider.dart';
import '../providers/mirror_provider.dart';
import '../providers/new_look_provider.dart';
import '../providers/user_arc_provider.dart';
import '../services/arc_list_matcher.dart';
import '../services/arc_shelves.dart';
import '../services/series_locks.dart';
import '../widgets/look_arcs.dart';
import '../widgets/look_controls.dart' show showLookSheet;

String _label(SeriesIssue i) => issueLabel(i);

/// Make or edit a user arc: paste a reading order, add issues by search,
/// drag to reorder. [arcId] null = new arc.
class ArcEditorScreen extends ConsumerStatefulWidget {
  final String? arcId;
  final String initialName;
  final List<SeriesIssue> initialIssues;
  const ArcEditorScreen({
    super.key,
    this.arcId,
    this.initialName = '',
    this.initialIssues = const [],
  });

  @override
  ConsumerState<ArcEditorScreen> createState() => _ArcEditorScreenState();
}

class _ArcEditorScreenState extends ConsumerState<ArcEditorScreen> {
  late final _name = TextEditingController(text: widget.initialName);
  late final List<SeriesIssue> _issues = [...widget.initialIssues];
  final List<String> _unmatched = [];
  List<SeriesIssue>? _library;
  late final String _id = widget.arcId ?? UserArcActions.newId();
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<List<SeriesIssue>> _loadLibrary() async {
    final locked = ref.read(hiddenSeriesProvider).ids;
    return _library ??= [
      for (final i in await ref.read(mirrorDbProvider).allIssuesWithSeries())
        if (!locked.contains(i.seriesId)) i,
    ];
  }

  void _add(SeriesIssue i) {
    if (_issues.any((e) => e.id == i.id)) return;
    setState(() => _issues.add(i));
  }

  Future<void> _paste() async {
    final text = await (ref.read(newLookProvider)
        ? showLookSheet<String>(context, (_) => const LookPasteSheet())
        : showDialog<String>(
            context: context,
            builder: (_) => const _PasteDialog(),
          ));
    if (text == null || text.trim().isEmpty) return;
    final matches = matchArcList(text, await _loadLibrary());
    if (!mounted) return;
    setState(() {
      _unmatched
        ..clear()
        ..addAll(matches.where((m) => m.issue == null).map((m) => m.line));
    });
    for (final m in matches) {
      if (m.issue != null) _add(m.issue!);
    }
  }

  Future<void> _pick() async {
    final library = await _loadLibrary();
    if (!mounted) return;
    final picked = await (ref.read(newLookProvider)
        ? showLookSheet<SeriesIssue>(context, (_) => LookIssuePicker(library))
        : showModalBottomSheet<SeriesIssue>(
            context: context,
            isScrollControlled: true,
            builder: (_) => _IssuePicker(library: library),
          ));
    if (picked != null) _add(picked);
  }

  void _move(int from, int to) => setState(() {
        if (to > from) to--;
        _issues.insert(to, _issues.removeAt(from));
      });

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty || _issues.isEmpty || _saving) return;
    _saving = true;
    final actions = ref.read(userArcActionsProvider);
    var ids = _issues.map((i) => i.id).toList();
    // The locked series' issues weren't listed, and stay in the order.
    final locked = ref.read(hiddenSeriesProvider).ids;
    if (widget.arcId case final arc? when locked.isNotEmpty) {
      final all = await ref.read(mirrorDbProvider).watchArcIssues(arc).first;
      final kept = {
        for (final i in all)
          if (locked.contains(i.seriesId)) i.id,
      };
      ids = withHidden(ids, [for (final i in all) i.id], kept.contains);
    }
    await actions.save(_id, name, ids);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final canSave = _name.text.trim().isNotEmpty && _issues.isNotEmpty;
    final title =
        widget.arcId == null ? 'New reading order' : 'Edit reading order';
    if (ref.watch(newLookProvider)) {
      return LookArcEditor(
        title: title,
        name: _name,
        onName: (_) => setState(() {}),
        issues: _issues,
        missing: _unmatched,
        onDropMissing: (line) => setState(() => _unmatched.remove(line)),
        onMove: _move,
        onRemove: (i) => setState(() => _issues.removeAt(i)),
        onAdd: _pick,
        onPaste: _paste,
        onSave: canSave ? _save : null,
      );
    }
    return Scaffold(
      backgroundColor: context.scheme.bg,
      appBar: AppBar(
        backgroundColor: context.scheme.bg,
        title: Text(title),
        actions: [
          TextButton(
              onPressed: canSave ? _save : null, child: const Text('Save')),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'Name'),
              onChanged: (_) => setState(() {}),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                OutlinedButton.icon(
                  onPressed: _paste,
                  icon: const Icon(Icons.content_paste_rounded),
                  label: const Text('Paste list'),
                ),
                const SizedBox(width: 12),
                OutlinedButton.icon(
                  onPressed: _pick,
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Add issue'),
                ),
              ],
            ),
          ),
          if (_unmatched.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Text(
                'Not in your library: ${_unmatched.join(' · ')}',
                style: TextStyle(color: context.scheme.t2),
              ),
            ),
          const SizedBox(height: 8),
          Expanded(
            child: ReorderableListView.builder(
              padding: const EdgeInsets.only(bottom: 120),
              itemCount: _issues.length,
              onReorder: _move,
              itemBuilder: (context, i) {
                final issue = _issues[i];
                // Remove sits on the left, as in iOS list editing, so it is
                // never next to the drag handle on the right.
                return ListTile(
                  key: ValueKey(issue.id),
                  leading: IconButton(
                    tooltip: 'Remove',
                    icon: const Icon(Icons.remove_circle_rounded,
                        color: Colors.redAccent),
                    onPressed: () => setState(() => _issues.removeAt(i)),
                  ),
                  title: Text('${i + 1}. ${_label(issue)}'),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Search the library by "series number" and tap an issue to add it.
class _IssuePicker extends StatefulWidget {
  final List<SeriesIssue> library;
  const _IssuePicker({required this.library});

  @override
  State<_IssuePicker> createState() => _IssuePickerState();
}

class _IssuePickerState extends State<_IssuePicker> {
  String _q = '';
  late final _labels =
      [for (final i in widget.library) _label(i).toLowerCase()];

  @override
  Widget build(BuildContext context) {
    final words =
        _q.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    final hits = words.isEmpty
        ? const <SeriesIssue>[]
        : [
            for (var k = 0; k < _labels.length; k++)
              if (words.every(_labels[k].contains)) widget.library[k],
          ].take(100).toList();
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: TextField(
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: 'Search, like "ultimates 19"',
                  prefixIcon: Icon(Icons.search_rounded),
                ),
                onChanged: (v) => setState(() => _q = v),
              ),
            ),
            Expanded(
              child: ListView(
                children: [
                  for (final i in hits)
                    ListTile(
                      title: Text(_label(i)),
                      onTap: () => Navigator.pop(context, i),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Owns its controller so it is disposed after the close animation, not
/// while the dialog is still on screen.
class _PasteDialog extends StatefulWidget {
  const _PasteDialog();

  @override
  State<_PasteDialog> createState() => _PasteDialogState();
}

class _PasteDialogState extends State<_PasteDialog> {
  final _ctl = TextEditingController();

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Paste a reading order'),
      content: SizedBox(
        width: 480,
        child: TextField(
          controller: _ctl,
          autofocus: true,
          maxLines: 12,
          decoration: const InputDecoration(
            hintText: 'One issue per line, like\nUltimates #19',
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        FilledButton(
            onPressed: () => Navigator.pop(context, _ctl.text),
            child: const Text('Add')),
      ],
    );
  }
}
