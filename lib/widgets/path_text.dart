import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../config/string_utils.dart';

/// A folder's path on one line, shortened in the middle when it doesn't fit
/// ([shortPath]). The whole of it is under the pointer and for VoiceOver.
class PathText extends StatelessWidget {
  final String path;
  final TextStyle style;
  const PathText(this.path, {super.key, required this.style});

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final full = DefaultTextStyle.of(context).style.merge(style);
    final painter =
        TextPainter(textDirection: TextDirection.ltr, textScaler: scaler, maxLines: 1);
    double measure(String s, {bool height = false}) {
      painter
        ..text = TextSpan(text: s, style: full)
        ..layout();
      return height ? painter.height : painter.width;
    }

    final height = measure('/', height: true).ceilToDouble();
    return _OneLine(
      height: height,
      child: LayoutBuilder(builder: (context, box) {
        final shown = shortPath(path, (s) => measure(s) <= box.maxWidth);
        return Tooltip(
          message: path,
          waitDuration: const Duration(milliseconds: 700),
          excludeFromSemantics: true,
          child: Text(shown,
              semanticsLabel: path,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style),
        );
      }),
    );
  }
}

/// Says how high it is without asking its child: a card in an IntrinsicHeight
/// may then hold a LayoutBuilder.
class _OneLine extends SingleChildRenderObjectWidget {
  final double height;
  const _OneLine({required this.height, required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderOneLine(height);

  @override
  void updateRenderObject(BuildContext context, _RenderOneLine renderObject) =>
      renderObject.height = height;
}

class _RenderOneLine extends RenderProxyBox {
  _RenderOneLine(this._height);
  double _height;
  set height(double h) {
    if (h == _height) return;
    _height = h;
    markNeedsLayout();
  }

  @override
  double computeMinIntrinsicHeight(double width) => _height;
  @override
  double computeMaxIntrinsicHeight(double width) => _height;
  @override
  double computeMinIntrinsicWidth(double height) => 0;
  @override
  double computeMaxIntrinsicWidth(double height) => 0;
  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      constraints.constrain(Size(constraints.maxWidth, _height));

  @override
  void performLayout() {
    size = computeDryLayout(constraints);
    child?.layout(BoxConstraints.tightFor(width: size.width, height: size.height));
  }
}
