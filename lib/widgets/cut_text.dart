import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// One line of text that shows whole under the pointer when it is cut off, and
/// only then.
class CutText extends StatefulWidget {
  final String text;
  final TextStyle? style;
  const CutText(this.text, {super.key, this.style});

  @override
  State<CutText> createState() => _CutTextState();
}

class _CutTextState extends State<CutText> {
  final _line = GlobalKey();
  bool _cut = false;

  void _look() {
    final box = _line.currentContext?.findRenderObject();
    final cut = box is RenderParagraph && box.didExceedMaxLines;
    if (cut != _cut) setState(() => _cut = cut);
  }

  @override
  Widget build(BuildContext context) {
    final line = Text(widget.text,
        key: _line,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: widget.style);
    return MouseRegion(
      opaque: false,
      onEnter: (_) => _look(),
      // Looked at again next time: the column can be wider by then.
      onExit: (_) => setState(() => _cut = false),
      // Not a tooltip without words: that shows as an empty gray box.
      child: _cut
          ? Tooltip(
              message: widget.text,
              waitDuration: const Duration(milliseconds: 500),
              excludeFromSemantics: true,
              child: line)
          : line,
    );
  }
}
