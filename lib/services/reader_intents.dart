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

/// The Mac View menu's reader items; an iPad's keyboard has the same keys.
/// The reader binds the same keys in its
/// own Shortcuts; only the reader handles the intents, so they do nothing
/// elsewhere.
const readerMenuItems = [
  (label: 'Single Page', key: SingleActivator(LogicalKeyboardKey.digit1, meta: true), intent: ReaderLayoutIntent('single')),
  (label: 'Two Pages', key: SingleActivator(LogicalKeyboardKey.digit2, meta: true), intent: ReaderLayoutIntent('double')),
  (label: 'Continuous', key: SingleActivator(LogicalKeyboardKey.digit3, meta: true), intent: ReaderLayoutIntent('scroll')),
  (label: 'Go to Page…', key: SingleActivator(LogicalKeyboardKey.keyG, meta: true), intent: GoToPageIntent()),
];

/// Aa's list of what a keyboard does on the iPad ([ReaderScreen] has the keys).
const readerKeysHelp = [
  ('Turn the page', '← → or Space'),
  ('First or last page', 'Home, End'),
  ('Show or hide controls', '↑ ↓'),
  ('Go to a page', '⌘G'),
  ('Single, two pages, scroll', '⌘1 ⌘2 ⌘3'),
  ('Bookmark', '⌘D'),
  ('Next issue, on the end page', 'Return'),
  ('Close', 'Esc or ⌘.'),
];
