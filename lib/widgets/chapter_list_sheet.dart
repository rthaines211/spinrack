import 'package:flutter/material.dart';
import '../config/platform.dart';
import '../config/scheme.dart';
import '../services/chapter_merge.dart';
import 'look_controls.dart';
import 'look_reader.dart' show LookChapterList;
import 'look_theme.dart';
import 'mac_side_panel.dart';
import 'shop_dialog.dart';

/// Modal sheet listing merged chapters. Callbacks delegate mutations and
/// navigation to the reader. Returns when dismissed.
Future<void> showChapterListSheet(
  BuildContext context, {
  required List<ReaderChapter> chapters,
  required int currentPage,
  required void Function(int page) onJump,
  required void Function(int pageNum, String title) onAdd,
  required void Function(String id, String title) onRename,
  required void Function(String id) onDelete,
  VoidCallback? onDetect,
}) {
  if (lookOn(context)) {
    return showLookSheet<void>(
      context,
      (_) => LookChapterList(
        chapters: chapters,
        currentPage: currentPage,
        onJump: onJump,
        onAdd: onAdd,
        onRename: onRename,
        onDelete: onDelete,
        onDetect: onDetect,
      ),
    );
  }
  Widget sheet(BuildContext context) => _ChapterListSheet(
        chapters: chapters,
        currentPage: currentPage,
        onJump: onJump,
        onAdd: onAdd,
        onRename: onRename,
        onDelete: onDelete,
        onDetect: onDetect,
      );
  if (isMac) {
    return showMacSidePanel(context, title: 'Chapters', builder: sheet);
  }
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: context.scheme.s1,
    isScrollControlled: true,
    builder: sheet,
  );
}

class _ChapterListSheet extends StatelessWidget {
  final List<ReaderChapter> chapters;
  final int currentPage;
  final void Function(int page) onJump;
  final void Function(int pageNum, String title) onAdd;
  final void Function(String id, String title) onRename;
  final void Function(String id) onDelete;
  final VoidCallback? onDetect;

  const _ChapterListSheet({
    required this.chapters,
    required this.currentPage,
    required this.onJump,
    required this.onAdd,
    required this.onRename,
    required this.onDelete,
    this.onDetect,
  });

  Future<String?> _promptName(BuildContext context, {String initial = ''}) {
    final controller = TextEditingController(text: initial);
    return showBox<String>(
      context,
      builder: (ctx) => AlertDialog(
        backgroundColor: ctx.scheme.s2,
        title: const Text('Chapter name'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Chapter name'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          boxAction('Save', () => Navigator.pop(ctx, controller.text)),
        ],
      ),
    );
  }

  /// The Mac's panel is narrow: two buttons that don't fit go under each other.
  Widget _head(List<Widget> parts) => isMac
      ? Align(
          alignment: Alignment.centerLeft, child: Wrap(children: parts))
      : Row(children: parts);

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
              child: _head([
                  // The Mac's panel has it.
                  if (!isMac) ...const [
                    Text('Chapters', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                    Spacer(),
                  ],
                  if (onDetect != null)
                    TextButton.icon(
                      icon: const Icon(Icons.auto_awesome),
                      label: const Text('Detect chapters'),
                      onPressed: () { Navigator.pop(context); onDetect!(); },
                    ),
                  TextButton.icon(
                    icon: const Icon(Icons.add),
                    label: const Text('Add here'),
                    onPressed: () async {
                      final name = await _promptName(context);
                      if (name == null) return;
                      onAdd(currentPage, name);
                      if (context.mounted) Navigator.pop(context);
                    },
                  ),
                ]),
            ),
            if (chapters.isEmpty)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text('No chapters yet', style: TextStyle(color: context.scheme.t3)),
              )
            else
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: chapters.length,
                  itemBuilder: (ctx, i) {
                    final c = chapters[i];
                    return ListTile(
                      title: Text(c.title),
                      subtitle: Text('p. ${c.pageNum + 1}'),
                      onTap: () {
                        onJump(c.pageNum);
                        Navigator.pop(context);
                      },
                      trailing: c.editable
                          ? Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: 'Rename chapter',
                                  icon: const Icon(Icons.edit, size: 18),
                                  onPressed: () async {
                                    final name = await _promptName(context, initial: c.title);
                                    if (name == null || name.trim().isEmpty) return;
                                    onRename(c.id!, name);
                                    if (context.mounted) Navigator.pop(context);
                                  },
                                ),
                                IconButton(
                                  tooltip: 'Delete chapter',
                                  icon: const Icon(Icons.delete_outline, size: 18),
                                  onPressed: () {
                                    onDelete(c.id!);
                                    Navigator.pop(context);
                                  },
                                ),
                              ],
                            )
                          : null,
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
