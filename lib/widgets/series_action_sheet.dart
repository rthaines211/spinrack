// lib/widgets/series_action_sheet.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import '../config/app_theme.dart';
import '../config/scheme.dart';
import '../models/series.dart';
import '../providers/cache_providers.dart';
import '../providers/connectivity_provider.dart';
import '../providers/mirror_provider.dart';
import '../providers/providers.dart';
import '../services/api_client.dart';
import 'annual_sheets.dart';
import 'look_controls.dart';
import 'look_theme.dart';
import 'metadata_edit_sheet.dart';
import 'rename_preview_sheet.dart';
import 'series_lock.dart';

/// Shows the long-press action sheet for an issue (mark read/unread, rename).
void showIssueActionSheet({
  required BuildContext context,
  required WidgetRef ref,
  required SeriesIssue issue,
  required String seriesId,
  SeriesDetail? detail,
  required Color accent,
  VoidCallback? onPrivate,
}) {
  HapticFeedback.mediumImpact();
  final own = detail == null ? null : annualSeriesOf(detail, issue);
  showModalBottomSheet(
    context: context,
    backgroundColor: context.scheme.s2,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 36,
            height: 4,
            margin: const EdgeInsets.only(top: 12, bottom: 16),
            decoration: BoxDecoration(
              color: ctx.scheme.hairStrong,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Text(issue.displayName,
              style: TextStyle(
                  color: ctx.scheme.tx,
                  fontSize: 16,
                  fontWeight: FontWeight.w600)),
          const SizedBox(height: 16),
          if (onPrivate != null)
            ListTile(
              leading:
                  Icon(Icons.visibility_off_outlined, color: ctx.scheme.t2),
              title: Text('Read Privately',
                  style: TextStyle(color: ctx.scheme.tx)),
              onTap: () {
                Navigator.pop(ctx);
                onPrivate();
              },
            ),
          if (onPrivate != null)
            Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SeriesLockRow(
                    seriesId: seriesId,
                    fromIssue: true,
                    then: (act) {
                      Navigator.pop(ctx);
                      act();
                    },
                    page: context,
                    pageRef: ref)),
          if (issue.status != 'completed')
            ListTile(
              leading: const Icon(Icons.check_circle, color: AppTheme.green),
              title: Text('Mark as Read',
                  style: TextStyle(color: ctx.scheme.tx)),
              onTap: () {
                Navigator.pop(ctx);
                markIssue(ref: ref, issue: issue, seriesId: seriesId, read: true);
              },
            ),
          if (issue.status != 'unread')
            ListTile(
              leading: Icon(Icons.remove_circle_outline,
                  color: ctx.scheme.t2),
              title: Text('Mark as Unread',
                  style: TextStyle(color: ctx.scheme.tx)),
              onTap: () {
                Navigator.pop(ctx);
                markIssue(ref: ref, issue: issue, seriesId: seriesId, read: false);
              },
            ),
          if (detail != null && issue.movable && ref.read(connectivityProvider)) ...[
            ListTile(
              leading: Icon(Icons.low_priority_rounded, color: ctx.scheme.tx),
              title: Text('Choose When to Read It',
                  style: TextStyle(color: ctx.scheme.tx)),
              subtitle: Text(readAfterLabel(detail, issue),
                  style: TextStyle(color: ctx.scheme.t2)),
              onTap: () {
                Navigator.pop(ctx);
                chooseReadAfter(context, detail, issue);
              },
            ),
            if (own != null)
              ListTile(
                leading: Icon(Icons.move_up_rounded, color: ctx.scheme.tx),
                title: Text('Show as Its Own Series',
                    style: TextStyle(color: ctx.scheme.tx)),
                subtitle:
                    Text(own.name, style: TextStyle(color: ctx.scheme.t2)),
                onTap: () {
                  Navigator.pop(ctx);
                  takeAnnualOut(context, own, detail);
                },
              ),
          ],
          // Files and metadata live on the Gutter server; Komga edits its own.
          if (ref.read(isCustomSourceProvider)) ...[
          ListTile(
            leading: Icon(Icons.edit_outlined, color: ctx.scheme.tx),
            title: Text('Rename File',
                style: TextStyle(color: ctx.scheme.tx)),
            onTap: () {
              Navigator.pop(ctx);
              showRenameDialog(
                context: context,
                ref: ref,
                issue: issue,
                seriesId: seriesId,
                accent: accent,
              );
            },
          ),
          ListTile(
            leading: Icon(Icons.edit_note, color: ctx.scheme.tx),
            title: Text('Edit Metadata',
                style: TextStyle(color: ctx.scheme.tx)),
            onTap: () {
              Navigator.pop(ctx);
              showMetadataEditSheet(
                context: context,
                ref: ref,
                issue: issue,
                seriesId: seriesId,
                accent: accent,
              );
            },
          ),
          ],
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
}

/// Reads a provider; both `ref.read` and `ProviderContainer.read` fit.
typedef ProviderReader = T Function<T>(ProviderListenable<T> provider);

/// One-tap read toggle for issue rows: writes the mirror first so the row
/// flips at once, shows Undo straight away (it restores an in-progress
/// page, not just "unread"), then pushes to the server in the background.
Future<void> toggleIssueRead(
    BuildContext context, WidgetRef ref, SeriesIssue issue) async {
  HapticFeedback.selectionClick();
  // The container outlives this row (lazy lists recycle it; the reader's
  // series panel may close), so Undo reads through it, not through [ref].
  final read = ProviderScope.containerOf(context, listen: false).read;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final wasRead = issue.status == 'completed';
  final label = issue.displayName;
  // Unread drops the progress row, bookmarks with it, and Undo can't bring
  // those back: keep that behind the long-press sheet.
  if (wasRead &&
      (await read(mirrorDbProvider).bookmarksFor(issue.id)).isNotEmpty) {
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
          content: Text('$label has bookmarks. Long-press to mark it unread.')));
    return;
  }
  final prevPage = issue.status == 'in_progress' ? issue.currentPage : null;
  await setIssueReadState(read, issue, read: !wasRead, awaitServer: false);
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text('Marked $label ${wasRead ? 'unread' : 'read'}'),
      duration: const Duration(seconds: 4),
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () => setIssueReadState(read, issue,
            read: wasRead, page: wasRead ? null : prevPage),
      ),
    ));
}

/// Sets an issue to read, unread, or (with [page]) in progress at [page].
/// Writes the mirror, then pushes to the server (awaited unless
/// [awaitServer] is false). A failed push goes to the outbox, so an offline
/// toggle reaches the server on the next sync, as reader progress does.
Future<void> setIssueReadState(ProviderReader reader, SeriesIssue issue,
    {required bool read, int? page, bool awaitServer = true}) async {
  final db = reader(mirrorDbProvider);
  final total = issue.totalPages ?? 1;
  final current = read ? total : page;
  if (current == null) {
    await db.deleteProgressLocal(issue.id);
  } else {
    await db.saveProgressLocal(
        comicId: issue.id, currentPage: current, totalPages: total);
  }
  Future<void> pushToServer() async {
    final client = reader(apiClientProvider);
    try {
      if (current == null) {
        await client.batchDeleteProgress([issue.id]);
      } else {
        await client.batchUpdateProgress([
          {'comic_id': issue.id, 'current_page': current, 'total_pages': total}
        ]);
      }
    } catch (_) {
      await reader(syncQueueProvider)?.enqueue(current == null
          ? {'type': 'progress_delete', 'payload': {'comic_id': issue.id}}
          : {
              'type': 'progress',
              'payload': {
                'comic_id': issue.id,
                'current_page': current,
                'total_pages': total,
              },
            });
    }
    try {
      await reader(syncEngineProvider)?.sync();
    } catch (_) {}
  }
  final push = pushToServer();
  if (awaitServer) await push;
}

/// Marks a single issue as read or unread (long-press sheet).
Future<void> markIssue({
  required WidgetRef ref,
  required SeriesIssue issue,
  required String seriesId,
  required bool read,
}) async {
  HapticFeedback.mediumImpact();
  await setIssueReadState(ref.read, issue, read: read);
}

/// Marks all issues in a series as read.
Future<void> markSeriesRead({
  required WidgetRef ref,
  required SeriesDetail detail,
}) async {
  HapticFeedback.mediumImpact();
  await setSeriesReadState(ref.read, detail, read: true);
}

/// Series-wide [setIssueReadState]: writes the mirror for every issue not
/// already in that state, then one batch push; a failed push queues each
/// issue in the outbox. Local and OPDS sources have no server progress, so
/// the mirror write is the whole change there.
Future<void> setSeriesReadState(ProviderReader reader, SeriesDetail detail,
    {required bool read, bool awaitServer = true}) async {
  final issues = detail.issues
      .where((i) => i.status != (read ? 'completed' : 'unread'))
      .toList();
  await _writeStates(reader,
      save: [
        if (read)
          for (final i in issues) (i, i.totalPages ?? 1),
      ],
      clear: [if (!read) ...issues],
      awaitServer: awaitServer);
}

/// Puts every issue back to what it was in [before], for the Undo after
/// [setSeriesReadState] to [read]. Issues that call left alone stay alone.
Future<void> restoreSeriesReadState(ProviderReader reader, SeriesDetail before,
    {required bool read}) {
  final issues = before.issues
      .where((i) => i.status != (read ? 'completed' : 'unread'));
  final save = <(SeriesIssue, int)>[];
  final clear = <SeriesIssue>[];
  for (final i in issues) {
    final page = i.status == 'completed' ? i.totalPages ?? 1 : i.currentPage;
    i.status == 'unread' || page == null ? clear.add(i) : save.add((i, page));
  }
  return _writeStates(reader, save: save, clear: clear);
}

Future<void> _writeStates(ProviderReader reader,
    {required List<(SeriesIssue, int)> save,
    required List<SeriesIssue> clear,
    bool awaitServer = true}) async {
  if (save.isEmpty && clear.isEmpty) return;
  final db = reader(mirrorDbProvider);
  final updates = [
    for (final (i, page) in save)
      {
        'comic_id': i.id,
        'current_page': page,
        'total_pages': i.totalPages ?? 1,
      }
  ];
  for (final u in updates) {
    await db.saveProgressLocal(
        comicId: u['comic_id'] as String,
        currentPage: u['current_page'] as int,
        totalPages: u['total_pages'] as int);
  }
  for (final i in clear) {
    await db.deleteProgressLocal(i.id);
  }
  Future<void> pushToServer() async {
    final client = reader(apiClientProvider);
    try {
      if (updates.isNotEmpty) await client.batchUpdateProgress(updates);
    } catch (_) {
      final queue = reader(syncQueueProvider);
      for (final u in updates) {
        await queue?.enqueue({'type': 'progress', 'payload': u});
      }
    }
    try {
      if (clear.isNotEmpty) {
        await client.batchDeleteProgress([for (final i in clear) i.id]);
      }
    } catch (_) {
      final queue = reader(syncQueueProvider);
      for (final i in clear) {
        await queue?.enqueue({
          'type': 'progress_delete',
          'payload': {'comic_id': i.id}
        });
      }
    }
    try {
      await reader(syncEngineProvider)?.sync();
    } catch (_) {}
  }

  final push = pushToServer();
  if (awaitServer) await push;
}

/// Shows the rename dialog for a comic file.
void showRenameDialog({
  required BuildContext context,
  required WidgetRef ref,
  required SeriesIssue issue,
  required String seriesId,
  required Color accent,
}) {
  final ext = issue.name.contains('.')
      ? issue.name.substring(issue.name.lastIndexOf('.'))
      : '';
  final nameWithoutExt = ext.isNotEmpty
      ? issue.name.substring(0, issue.name.lastIndexOf('.'))
      : issue.name;

  _askNewName(
    context,
    title: 'Rename File',
    value: nameWithoutExt,
    suffix: ext,
    accent: accent,
    onSave: (ctx, newName, _) async {
              Navigator.pop(ctx);

              try {
                final client = ref.read(apiClientProvider);
                final result = await client.renameComic(issue.id, newName);
                // Sync so the mirror picks up the renamed file. A sync
                // failure must not surface as a rename error.
                final engine = ref.read(syncEngineProvider);
                if (engine != null) {
                  await engine.sync().catchError((_) {});
                }

                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    noteBar(context, 'Renamed to ${result['name']}'),
                  );
                }
              } on ApiException catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    noteBar(context, e.statusCode == 409 ? 'A file with that name already exists' : 'Rename failed: ${e.message}', bad: true),
                  );
                }
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    noteBar(context, 'Rename failed: $e', bad: true),
                  );
                }
              }
    },
  );
}

// ---------------------------------------------------------------------------
// Series-level action sheet
// ---------------------------------------------------------------------------

/// Shows the overflow action sheet for a series (three tiles).
/// [onFolderRenamed] is called after a successful folder rename so the caller
/// can close any stale panel (e.g. iPad split-view SeriesDetailPanel).
void showSeriesActionSheet({
  required BuildContext context,
  required WidgetRef ref,
  required SeriesDetail detail,
  required String seriesId,
  required Color accent,
  VoidCallback? onFolderRenamed,
  VoidCallback? onMoved,
}) {
  HapticFeedback.mediumImpact();
  showModalBottomSheet(
    context: context,
    backgroundColor: context.scheme.s2,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 36,
            height: 4,
            margin: const EdgeInsets.only(top: 12, bottom: 16),
            decoration: BoxDecoration(
              color: ctx.scheme.hairStrong,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Text(detail.name,
              style: TextStyle(
                  color: ctx.scheme.tx,
                  fontSize: 16,
                  fontWeight: FontWeight.w600)),
          const SizedBox(height: 16),
          if (detail.isAnnual && ref.read(connectivityProvider))
            ListTile(
              leading: Icon(Icons.move_down_rounded, color: ctx.scheme.tx),
              title: Text('Put in Another Series…',
                  style: TextStyle(color: ctx.scheme.tx)),
              onTap: () {
                Navigator.pop(ctx);
                chooseAnnualParent(context, detail, onMoved: onMoved);
              },
            ),
          ListTile(
            leading: Icon(Icons.edit_note, color: ctx.scheme.tx),
            title: Text('Edit Metadata',
                style: TextStyle(color: ctx.scheme.tx)),
            onTap: () {
              Navigator.pop(ctx);
              showMetadataEditSheet(
                context: context,
                ref: ref,
                series: detail,
                seriesId: seriesId,
                accent: accent,
              );
            },
          ),
          ListTile(
            leading: Icon(Icons.drive_file_rename_outline,
                color: ctx.scheme.tx),
            title: Text('Apply Naming Template…',
                style: TextStyle(color: ctx.scheme.tx)),
            onTap: () {
              Navigator.pop(ctx);
              showModalBottomSheet(
                context: context,
                backgroundColor: context.scheme.s2,
                shape: const RoundedRectangleBorder(
                  borderRadius:
                      BorderRadius.vertical(top: Radius.circular(16)),
                ),
                isScrollControlled: true,
                builder: (_) => RenamePreviewSheet(
                  seriesId: seriesId,
                  accent: accent,
                ),
              );
            },
          ),
          ListTile(
            leading:
                Icon(Icons.folder_outlined, color: ctx.scheme.tx),
            title: Text('Rename Folder…',
                style: TextStyle(color: ctx.scheme.tx)),
            onTap: () {
              Navigator.pop(ctx);
              showRenameFolderDialog(
                context: context,
                ref: ref,
                seriesId: seriesId,
                seriesName: detail.name,
                accent: accent,
                onRenamed: onFolderRenamed,
              );
            },
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// Folder rename dialog
// ---------------------------------------------------------------------------

/// Shows the rename-folder dialog for a series.
/// [onRenamed] is called after a successful rename so callers can close stale
/// panels (e.g. the iPad split-view SeriesDetailPanel). Guard with mounted
/// checks so that the full-screen route path doesn't break.
void showRenameFolderDialog({
  required BuildContext context,
  required WidgetRef ref,
  required String seriesId,
  required String seriesName,
  required Color accent,
  VoidCallback? onRenamed,
}) {
  _askNewName(
    context,
    title: 'Rename Folder',
    value: seriesName,
    accent: accent,
    onSave: (ctx, newName, setError) async {
              try {
                final client = ref.read(apiClientProvider);
                await client.renameSeriesFolder(seriesId, newName);

                // Sync so the mirror picks up the new folder. A sync failure
                // must not surface as a rename error.
                final engine = ref.read(syncEngineProvider);
                if (engine != null) {
                  await engine.sync().catchError((_) {});
                }

                // The series ID changed along with the folder name, so the
                // old detail panel/stream is now stale. Pop back to root.
                if (context.mounted) {
                  Navigator.pop(ctx);
                  Navigator.of(context).popUntil((r) => r.isFirst);
                  // Clear stale iPad split-view panel if one is open.
                  try { onRenamed?.call(); } catch (_) {}
                  ScaffoldMessenger.of(context).showSnackBar(
                    noteBar(context, 'Folder renamed'),
                  );
                }
              } on ApiException catch (e) {
                if (e.statusCode == 409) {
                  // Keep dialog open, show inline error
                  setError('A folder with that name already exists');
                } else if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    noteBar(context, 'Rename failed: ${e.message}', bad: true),
                  );
                }
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    noteBar(context, 'Rename failed: $e', bad: true),
                  );
                }
              }
    },
  );
}

typedef _SaveName = Future<void> Function(
    BuildContext dialog, String name, ValueChanged<String> setError);

/// Asks for a new file or folder name. [onSave] gets one that differs from
/// [value] and holds no slash; it closes the dialog, or says what is wrong.
void _askNewName(
  BuildContext context, {
  required String title,
  required String value,
  String suffix = '',
  required Color accent,
  required _SaveName onSave,
}) {
  Widget box(BuildContext _) => _NewName(
      title: title,
      value: value,
      suffix: suffix,
      accent: accent,
      onSave: onSave);
  lookOn(context)
      ? showLookSheet<void>(context, box)
      : showDialog<void>(context: context, builder: box);
}

class _NewName extends StatefulWidget {
  final String title, value, suffix;
  final Color accent;
  final _SaveName onSave;
  const _NewName(
      {required this.title,
      required this.value,
      required this.suffix,
      required this.accent,
      required this.onSave});

  @override
  State<_NewName> createState() => _NewNameState();
}

class _NewNameState extends State<_NewName> {
  late final _name = TextEditingController(text: widget.value);
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  bool _slash(String name) => name.contains('/') || name.contains('\\');

  void _typed(String name) {
    final error = _slash(name) ? 'Name cannot contain / or \\' : null;
    if (error != _error) setState(() => _error = error);
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty || name == widget.value || _slash(name)) return;
    await widget.onSave(context, name, (error) {
      if (mounted) setState(() => _error = error);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = context.scheme;
    if (lookOn(context)) {
      return LookSheet(
        title: widget.title,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LookNameBox(
                controller: _name,
                hint: 'Name',
                suffix: widget.suffix,
                error: _error,
                onChanged: _typed,
                onSubmitted: _save),
            const SizedBox(height: 12),
            LookPlainButton('Save', onTap: _save),
          ],
        ),
      );
    }
    return AlertDialog(
      backgroundColor: s.s2,
      title: Text(widget.title,
          style: TextStyle(
              color: s.tx, fontSize: 17, fontWeight: FontWeight.w600)),
      content: TextField(
        controller: _name,
        autofocus: true,
        style: TextStyle(color: s.tx),
        decoration: InputDecoration(
          suffixText: widget.suffix.isEmpty ? null : widget.suffix,
          suffixStyle: TextStyle(color: s.t2),
          errorText: _error,
          enabledBorder: UnderlineInputBorder(
              borderSide: BorderSide(color: s.hairStrong)),
          focusedBorder: UnderlineInputBorder(
              borderSide: BorderSide(color: widget.accent)),
        ),
        onChanged: _typed,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('Cancel', style: TextStyle(color: s.t2)),
        ),
        TextButton(
          onPressed: _save,
          child: Text('Save', style: TextStyle(color: widget.accent)),
        ),
      ],
    );
  }
}
