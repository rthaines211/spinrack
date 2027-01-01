import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Pick the reader's layout: 'single' | 'double' | 'scroll'.
class ReaderLayoutIntent extends Intent {
  const ReaderLayoutIntent(this.layout);
  final String layout;
}

/// Open the reader's page-jump field.
class GoToPageIntent extends Intent {
  const GoToPageIntent();
}

/// Make the page bigger (1), smaller (-1) or its actual size (0).
class ReaderZoomIntent extends Intent {
  const ReaderZoomIntent(this.way);
  final int way;
}

/// Open the menu a right-click on the page opens.
class PageMenuIntent extends Intent {
  const PageMenuIntent();
}

/// On (true) or back in reading order: what the arrow keys do.
class ReaderStepIntent extends Intent {
  const ReaderStepIntent(this.forward);
  final bool forward;
}

/// Open the next issue of the series.
class NextIssueIntent extends Intent {
  const NextIssueIntent();
}

/// Bookmark the page, or take its bookmark off.
class BookmarkIntent extends Intent {
  const BookmarkIntent();
}

/// Turn the page a quarter to the right, for one scanned on its side.
class RotatePageIntent extends Intent {
  const RotatePageIntent();
}

/// Show small pictures of all pages.
class AllPagesIntent extends Intent {
  const AllPagesIntent();
}

/// Go from panel to panel, or stop that.
class GuidedViewIntent extends Intent {
  const GuidedViewIntent();
}

class CloseComicIntent extends Intent {
  const CloseComicIntent();
}

const guidedViewKey = SingleActivator(LogicalKeyboardKey.digit4, meta: true);
const allPagesKey =
    SingleActivator(LogicalKeyboardKey.keyG, meta: true, shift: true);
const bookmarkKey = SingleActivator(LogicalKeyboardKey.keyD, meta: true);

/// ⌘ and the arrow that reads on.
SingleActivator nextIssueKey({required bool rtl}) => SingleActivator(
    rtl ? LogicalKeyboardKey.arrowLeft : LogicalKeyboardKey.arrowRight,
    meta: true);

/// The Mac View menu's reader items. The reader binds the same keys in its
/// own Shortcuts; only the reader handles the intents, so they do nothing
/// elsewhere.
const readerMenuItems = [
  (label: 'Single Page', key: SingleActivator(LogicalKeyboardKey.digit1, meta: true), intent: ReaderLayoutIntent('single')),
  (label: 'Two Pages', key: SingleActivator(LogicalKeyboardKey.digit2, meta: true), intent: ReaderLayoutIntent('double')),
  (label: 'Continuous', key: SingleActivator(LogicalKeyboardKey.digit3, meta: true), intent: ReaderLayoutIntent('scroll')),
  (label: 'Go to Page…', key: SingleActivator(LogicalKeyboardKey.keyG, meta: true), intent: GoToPageIntent()),
  (label: 'Zoom In', key: SingleActivator(LogicalKeyboardKey.add, meta: true), intent: ReaderZoomIntent(1)),
  (label: 'Zoom Out', key: SingleActivator(LogicalKeyboardKey.minus, meta: true), intent: ReaderZoomIntent(-1)),
  (label: 'Actual Size', key: SingleActivator(LogicalKeyboardKey.digit0, meta: true), intent: ReaderZoomIntent(0)),
];

/// Keys for the same that the menu doesn't show: ⌘+ is typed as ⌘= or ⇧⌘=.
const readerZoomKeys = <ShortcutActivator, Intent>{
  SingleActivator(LogicalKeyboardKey.equal, meta: true): ReaderZoomIntent(1),
  SingleActivator(LogicalKeyboardKey.equal, meta: true, shift: true): ReaderZoomIntent(1),
  SingleActivator(LogicalKeyboardKey.add, meta: true, shift: true): ReaderZoomIntent(1),
  SingleActivator(LogicalKeyboardKey.numpadAdd, meta: true): ReaderZoomIntent(1),
  SingleActivator(LogicalKeyboardKey.numpadSubtract, meta: true): ReaderZoomIntent(-1),
  SingleActivator(LogicalKeyboardKey.numpad0, meta: true): ReaderZoomIntent(0),
};
