import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'shop_parts.dart';

/// Copies [text], and says so for a moment: a copy shows nothing by itself.
class CopyButton extends StatefulWidget {
  final String text, label;
  const CopyButton(this.text, {super.key, this.label = 'Copy'});

  static const saidFor = Duration(seconds: 2);

  @override
  State<CopyButton> createState() => _CopyButtonState();
}

class _CopyButtonState extends State<CopyButton> {
  Timer? _said;

  void _copy() {
    Clipboard.setData(ClipboardData(text: widget.text));
    _said?.cancel();
    setState(() =>
        _said = Timer(CopyButton.saidFor, () => setState(() => _said = null)));
  }

  @override
  void dispose() {
    _said?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
      liveRegion: _said != null,
      child: ShopButton(_said == null ? widget.label : 'Copied',
          onPressed: _copy));
}
