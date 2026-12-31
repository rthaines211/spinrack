// lib/widgets/rename_preview_sheet.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../config/app_theme.dart';
import '../config/scheme.dart';
import '../config/string_utils.dart';
import '../models/template_rename_result.dart';
import '../providers/mirror_provider.dart';
import '../providers/providers.dart';
import '../providers/new_look_provider.dart';
import '../services/api_client.dart';
import '../services/api_error.dart';
import 'look_controls.dart';
import 'look_motion.dart';
import 'look_parts.dart';
import 'look_theme.dart';
import 'shimmer_box.dart';

/// Displays a dry-run preview of the naming-template renames for a series,
/// with an Apply button that fires the real rename.
class RenamePreviewSheet extends ConsumerStatefulWidget {
  final String seriesId;
  final Color accent;

  const RenamePreviewSheet({
    super.key,
    required this.seriesId,
    required this.accent,
  });

  @override
  ConsumerState<RenamePreviewSheet> createState() => _RenamePreviewSheetState();
}

class _RenamePreviewSheetState extends ConsumerState<RenamePreviewSheet> {
  late Future<List<TemplateRenameResult>> _previewFuture;
  bool _applying = false;

  @override
  void initState() {
    super.initState();
    _previewFuture = ref
        .read(apiClientProvider)
        .applyTemplate(widget.seriesId, dryRun: true);
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(newLookProvider)) {
      return FutureBuilder<List<TemplateRenameResult>>(
          future: _previewFuture,
          builder: (context, snapshot) => _look(context, snapshot));
    }
    return SafeArea(
      child: FutureBuilder<List<TemplateRenameResult>>(
        future: _previewFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return _buildShimmer();
          }
          if (snapshot.hasError) {
            return _buildError(snapshot.error.toString());
          }
          final results = snapshot.data ?? [];
          return _buildLoaded(context, results);
        },
      ),
    );
  }

  Widget _look(BuildContext context,
      AsyncSnapshot<List<TemplateRenameResult>> snapshot) {
    final s = context.scheme;
    final results = snapshot.data ?? const <TemplateRenameResult>[];
    final loading = snapshot.connectionState == ConnectionState.waiting;
    bool changed(TemplateRenameResult r) =>
        r.newName.isNotEmpty && r.newName != r.oldName;
    final n = results.where((r) => changed(r) && !r.conflict).length;
    return LookSheet(
      title: 'New file names',
      subtitle: loading
          ? 'Working them out…'
          : snapshot.hasError
              ? null
              : n == 0
                  ? 'They already fit your template'
                  : 'From your rename template',
      footer: n == 0
          ? null
          : LookButton(
              label: 'Rename $n ${n == 1 ? 'file' : 'files'}',
              colors: highlightStripe(ref),
              busy: _applying,
              onTap: () => _applyRenames(context)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const LookRule(),
          if (loading)
            LookPulse(
              child: Column(children: [
                for (var i = 0; i < 4; i++)
                  Container(
                      height: 44,
                      margin: const EdgeInsets.only(top: 10),
                      color: s.s2),
              ]),
            )
          else if (snapshot.hasError)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Text(
                  "Your server didn't answer with the new names. "
                  '${snapshot.error}',
                  style: TextStyle(fontSize: 16.5, height: 1.35, color: s.tx)),
            )
          else
            for (final r in results)
              LookRow(
                stripComicExtension(changed(r) ? r.newName : r.oldName),
                bold: changed(r),
                color: r.conflict
                    ? lookBad(s)
                    : changed(r)
                        ? null
                        : s.t2,
                subtitle: r.conflict
                    ? 'That name is taken, so '
                        '${stripComicExtension(r.oldName)} stays'
                    : changed(r)
                        ? 'Was ${stripComicExtension(r.oldName)}'
                        : null,
                onTap: null,
              ),
        ],
      ),
    );
  }

  Widget _buildShimmer() {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const ShimmerBox(width: 180, height: 18),
          const SizedBox(height: 16),
          for (int i = 0; i < 4; i++) ...[
            const ShimmerBox(width: double.infinity, height: 44),
            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }

  Widget _buildError(String message) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.error_outline, color: context.scheme.t2, size: 36),
          const SizedBox(height: 12),
          Text('Failed to load preview: $message',
              style: TextStyle(color: context.scheme.t2),
              textAlign: TextAlign.center),
          const SizedBox(height: 16),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Dismiss',
                style: TextStyle(color: context.scheme.t2)),
          ),
        ],
      ),
    );
  }

  Widget _buildLoaded(BuildContext context, List<TemplateRenameResult> results) {
    // A "changed" row is one where newName differs from oldName and is non-empty.
    // An "applicable" row is changed AND not a conflict.
    final changedCount = results.where((r) =>
        r.newName.isNotEmpty && r.newName != r.oldName && !r.conflict).length;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Drag handle
        Container(
          width: 36,
          height: 4,
          margin: const EdgeInsets.only(top: 12, bottom: 16),
          decoration: BoxDecoration(
            color: context.scheme.hairStrong,
            borderRadius: BorderRadius.circular(2),
          ),
        ),

        // Title
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Template Preview',
              style: TextStyle(
                color: context.scheme.tx,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),

        // List of rows
        ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.45,
          ),
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: results.length,
            itemBuilder: (context, index) =>
                _buildRow(context, results[index]),
          ),
        ),

        const SizedBox(height: 8),

        // Footer actions
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          child: Row(
            children: [
              Expanded(
                child: _applying
                    ? const Center(child: CircularProgressIndicator())
                    : ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: changedCount > 0
                              ? widget.accent
                              : context.scheme.s2,
                          foregroundColor: Scheme.onAccent(widget.accent),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(AppTheme.r14)),
                          minimumSize: const Size(double.infinity, 48),
                        ),
                        onPressed: changedCount > 0
                            ? () => _applyRenames(context)
                            : null,
                        child: Text(
                          'Apply $changedCount ${changedCount == 1 ? 'rename' : 'renames'}',
                          style: const TextStyle(
                              fontWeight: FontWeight.w600, fontSize: 15),
                        ),
                      ),
              ),
              const SizedBox(width: 12),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text('Cancel',
                    style: TextStyle(color: context.scheme.t2)),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildRow(BuildContext context, TemplateRenameResult r) {
    final unchanged =
        r.newName.isEmpty || r.newName == r.oldName;
    final errorColor = Theme.of(context).colorScheme.error;

    Color rowColor;
    if (r.conflict) {
      rowColor = errorColor.withValues(alpha: 0.12);
    } else if (unchanged) {
      rowColor = Colors.transparent;
    } else {
      rowColor = Colors.transparent;
    }

    final textOpacity = unchanged ? 0.4 : 1.0;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: rowColor,
        borderRadius: BorderRadius.circular(10),
        border: r.conflict
            ? Border.all(color: errorColor.withValues(alpha: 0.4), width: 0.5)
            : null,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Opacity(
                  opacity: textOpacity,
                  child: Text(
                    stripComicExtension(r.oldName),
                    style: TextStyle(
                        color: context.scheme.t2, fontSize: 12),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (!unchanged) ...[
                  const SizedBox(height: 2),
                  Text(
                    stripComicExtension(r.newName),
                    style: TextStyle(
                        color: r.conflict ? errorColor : context.scheme.tx,
                        fontSize: 13,
                        fontWeight: FontWeight.w600),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
          if (r.conflict) ...[
            const SizedBox(width: 8),
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: errorColor.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(AppTheme.pill),
              ),
              child: Text(
                'conflict',
                style: TextStyle(
                    color: errorColor,
                    fontSize: 11,
                    fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _applyRenames(BuildContext context) async {
    // Capture messenger and navigator before any async gap.
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    setState(() => _applying = true);
    try {
      final client = ref.read(apiClientProvider);
      final results =
          await client.applyTemplate(widget.seriesId, dryRun: false);

      final appliedCount = results.where((r) => r.applied).length;
      final skipped = results.where((r) => r.conflict).length;

      if (!mounted) return;
      final engine = ref.read(syncEngineProvider);
      Future<void> sync() async => engine?.sync().catchError((_) {});
      final last = appliedCount == 0
          ? null
          : await client.lastRenames().catchError((_) => null);
      await sync();

      if (!context.mounted) return;
      final page = navigator.context;
      navigator.pop();
      messenger.showSnackBar(
        noteBar(
            context,
            skipped > 0
                ? 'Renamed $appliedCount files, skipped $skipped'
                : 'Renamed $appliedCount files',
            // Another count is another rename's, from another device.
            undo: last == null || last.count != appliedCount
                ? null
                : () => _undo(client, last.id, messenger, page, sync)),
      );
    } catch (e) {
      if (mounted) {
        setState(() => _applying = false);
        messenger.showSnackBar(
          noteBar(this.context, renameErrorText(e), bad: true),
        );
      }
    }
  }

  /// Runs after the sheet is gone, so it takes what it needs along.
  static Future<void> _undo(
      ApiClient client,
      int batch,
      ScaffoldMessengerState messenger,
      BuildContext page,
      Future<void> Function() sync) async {
    String text;
    var bad = false;
    try {
      final r = await client.undoRenames(batch);
      await sync();
      text = r.undone == 1
          ? '1 file has its old name back'
          : '${r.undone} files have their old names back';
      if (r.errors.isNotEmpty) {
        bad = true;
        text += ', ${r.errors.length} '
            '${r.errors.length == 1 ? "doesn't" : "don't"}. ${r.errors.first}';
      }
    } catch (e) {
      bad = true;
      text = renameErrorText(e);
    }
    if (page.mounted) {
      messenger.showSnackBar(noteBar(page, text, bad: bad));
    }
  }
}
