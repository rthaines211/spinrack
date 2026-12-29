import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../config/app_theme.dart';
import '../config/comic_style.dart';
import '../config/scheme.dart';
import '../providers/new_look_provider.dart';
import 'look_library.dart';
import 'look_parts.dart';

/// Pinned A–Z letter header for the library grid.
class LibrarySectionHeaderDelegate extends SliverPersistentHeaderDelegate {
  final String label;
  final int count;
  // Lets the index rail (Task 5) locate this header with Scrollable.ensureVisible.
  final Key? headerKey;
  final Color accent;

  const LibrarySectionHeaderDelegate({
    required this.label,
    required this.count,
    this.headerKey,
    this.accent = AppTheme.accent,
  });

  static const _height = 36.0;

  @override
  double get minExtent => _height;

  @override
  double get maxExtent => _height;

  // The look lives in its own widget: theme reads here, in the delegate's
  // build, went stale on a theme switch (sepia headers left in OLED black),
  // while widgets below it picked the new theme up.
  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) =>
      _SectionHeader(label: label, count: count, headerKey: headerKey, accent: accent);

  @override
  bool shouldRebuild(LibrarySectionHeaderDelegate old) =>
      old.label != label || old.count != count || old.headerKey != headerKey;
}

class _SectionHeader extends ConsumerWidget {
  final String label;
  final int count;
  final Key? headerKey;
  final Color accent;

  const _SectionHeader({required this.label, required this.count, this.headerKey, required this.accent});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = context.scheme;
    final look = ref.watch(newLookProvider);
    return Container(
      key: headerKey,
      height: LibrarySectionHeaderDelegate._height,
      padding: EdgeInsets.symmetric(horizontal: look ? lookMargin(context) : 16),
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        color: scheme.bg,
        border: look
            ? null
            : Border(bottom: BorderSide(color: scheme.hair, width: 0.5)),
      ),
      child: Consumer(
        builder: (context, ref, _) {
          if (look) return _look(context);
          final comic = ComicTokens.watch(ref, context, accent);
          return Row(
            children: [
              Text(
                label,
                style: AppTheme.displayTextStyle(comic, fontSize: 17)
                    .copyWith(color: scheme.tx),
              ),
              const SizedBox(width: 8),
              Text('$count', style: context.monoCaption),
            ],
          );
        },
      ),
    );
  }

  /// Look D: the letter or publisher, then an ink line to the edge.
  Widget _look(BuildContext context) => MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.25,
        child: LayoutBuilder(
          builder: (context, box) => Row(
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: box.maxWidth * .8),
              child: Semantics(
                header: true,
                label: '$label, $count series',
                excludeSemantics: true,
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: lookDisplayStyle(label,
                        fontSize: 23, color: context.scheme.tx)),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(child: Container(height: 2, color: context.scheme.ink)),
          ],
        ),
        ),
      );
}
