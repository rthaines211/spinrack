import 'package:flutter/material.dart';
import '../config/scheme.dart';
import 'liquid_glass.dart';
import 'look_controls.dart';
import 'look_theme.dart';
import 'pro_sheet.dart' show ProTag;

/// One More-menu entry: icon, label, action.
typedef MoreItem = (IconData, String, VoidCallback);

/// The reader's "…" menu. Shown as a route (the reader anchors it under the
/// button); each item pops the menu, then runs its action. With [inlineMax]
/// items or fewer the iPad reader skips the menu and puts [items] on its rail.
class ReaderMoreMenu extends StatelessWidget {
  final VoidCallback? onChapters;
  final VoidCallback onAllPages;

  /// Null hides the item (no series to recap).
  final VoidCallback? onRecap;
  /// Null hides the item (scroll mode: no page to clip from).
  final VoidCallback? onClipPanel;

  /// Null hides the item (no series page to open).
  final VoidCallback? onIssueDetails;

  /// Null hides the item (not on a page, e.g. the end card).
  final VoidCallback? onFlagPage;

  /// Null hides the item (not on a page, e.g. the end card).
  final VoidCallback? onFixPanels;
  /// Null hides the item (not on a page, e.g. the end card).
  final VoidCallback? onFixBalloons;

  /// Null hides the item.
  final VoidCallback? onCredits;

  /// Mac: shows how to go on in SpinRack. Null hides the item.
  final VoidCallback? onReadOnIPad;

  /// Starts or ends private reading. Null hides the item.
  final VoidCallback? onPrivate;
  final bool private;

  /// Look D on a phone: the menu is a [LookSheet] under this name instead of
  /// a list by its button.
  final String? sheetTitle;

  /// The end of [sheetTitle] that is never cut: "#80".
  final String sheetIssue;

  /// Look D on a phone, while the timer is off. Null hides the item.
  final VoidCallback? onSleepTimer;

  const ReaderMoreMenu({
    super.key,
    this.onChapters,
    required this.onAllPages,
    this.onRecap,
    this.onClipPanel,
    this.onIssueDetails,
    this.onFlagPage,
    this.onFixPanels,
    this.onFixBalloons,
    this.onCredits,
    this.onReadOnIPad,
    this.onPrivate,
    this.private = false,
    this.sheetTitle,
    this.sheetIssue = '',
    this.onSleepTimer,
  });

  /// The most items worth a rail button each instead of a menu.
  static const inlineMax = 4;

  List<MoreItem> get items => [
      if (onChapters case final chapters?) (Icons.toc, 'Chapters', chapters),
      (Icons.grid_view, 'All pages', onAllPages),
      if (onRecap case final recap?) (Icons.history, 'Recap so far', recap),
      if (onClipPanel case final clip?) (Icons.crop, 'Clip a panel', clip),
      if (onFlagPage case final flag?) (Icons.flag_outlined, 'Flag page', flag),
      if (onFixPanels case final fix?) (Icons.crop_square, 'Fix panels', fix),
      if (onFixBalloons case final fix?)
        (Icons.chat_bubble_outline, 'Fix balloons', fix),
      if (onIssueDetails case final details?)
        (Icons.info_outline, 'Issue details', details),
      if (onCredits case final credits?)
        (Icons.people_alt_outlined, 'Credits', credits),
      if (onReadOnIPad case final onIPad?)
        (Icons.tablet_mac_rounded, 'Read on iPad…', onIPad),
      if (onPrivate case final turn?)
        private
            ? (Icons.visibility_rounded, 'Stop reading privately', turn)
            : (Icons.visibility_off_outlined, 'Read privately', turn),
      if (onSleepTimer case final sleep?)
        (Icons.bedtime_outlined, 'Sleep timer', sleep),
      ];

  @override
  Widget build(BuildContext context) {
    final items = this.items;
    final scheme = context.scheme;
    if (lookOn(context)) {
      final rows = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (icon, label, onTap) in items)
            LookRow(label,
                icon: icon,
                trailing: !private && onTap == onPrivate
                    ? const ProTag()
                    : null, onTap: () {
              Navigator.of(context).pop();
              onTap();
            }),
        ],
      );
      if (sheetTitle case final title?) {
        return LookSheet(title: title, issue: sheetIssue, child: rows);
      }
      return Container(
        width: 260,
        constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .8),
        decoration: BoxDecoration(
            color: scheme.bg, border: Border.all(color: scheme.ink, width: 3)),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Material(
            type: MaterialType.transparency,
            child: SingleChildScrollView(child: rows)),
      );
    }
    return Material(
      type: MaterialType.transparency,
      child: SizedBox(
        width: 230,
        child: LiquidGlass(
          radius: 16,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (i, (icon, label, onTap)) in items.indexed)
                InkWell(
                  onTap: () {
                    Navigator.of(context).pop();
                    onTap();
                  },
                  child: Container(
                    height: 46,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: i == 0
                        ? null
                        : BoxDecoration(
                            border: Border(
                              top: BorderSide(color: scheme.hair, width: 0.5),
                            ),
                          ),
                    child: Row(
                      children: [
                        Icon(icon, size: 18, color: scheme.tx),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            label,
                            style: TextStyle(fontSize: 15, color: scheme.tx),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
