import 'package:flutter/material.dart';
import '../config/scheme.dart';

/// Right-edge A–Z index. Tap a letter to jump to its section, or drag along
/// the rail to scrub through them — the iOS Contacts gesture.
///
/// The rail is a `Stack` sibling painted over the scroll view, so it wins the
/// hit test for anything inside its bounds. A tap-only implementation
/// therefore SWALLOWS vertical drags: the pointer is absorbed but no drag
/// recogniser is registered, so the list underneath never sees it and simply
/// does not scroll. With 27 keys the rail is ~405pt tall, which on a landscape
/// iPad is a dead band down nearly half the right edge — exactly where a thumb
/// rests. Handling the drag here is what makes the rest of the screen
/// scrollable, so `onScrub` is required, not optional.
class LibraryIndexRail extends StatefulWidget {
  final List<String> allKeys;
  final Set<String> presentKeys;

  /// Called when a letter is tapped, or when a scrub crosses onto a new
  /// present letter. Absent letters never fire it.
  final ValueChanged<String> onTap;
  final Color accent;

  const LibraryIndexRail({
    super.key,
    required this.allKeys,
    required this.presentKeys,
    required this.onTap,
    required this.accent,
  });

  @override
  State<LibraryIndexRail> createState() => _LibraryIndexRailState();
}

class _LibraryIndexRailState extends State<LibraryIndexRail> {
  /// The letter last jumped to: what VoiceOver steps on from.
  String? _at;

  /// The last key emitted in the drag under way, so scrubbing does not re-fire
  /// on every pointer move within one letter.
  String? _lastScrubbed;

  void _jump(String key) {
    setState(() => _at = key);
    widget.onTap(key);
  }

  static String _spoken(String key) => key == '#' ? 'Numbers' : key;

  static const _itemHeight = 15.0;

  /// The key under [localY], or null if that position has no present letter.
  String? _keyAt(double localY) {
    final i = (localY / _itemHeight).floor();
    if (i < 0 || i >= widget.allKeys.length) return null;
    final k = widget.allKeys[i];
    return widget.presentKeys.contains(k) ? k : null;
  }

  void _handleAt(Offset local, String? last, void Function(String) emit) {
    final k = _keyAt(local.dy);
    if (k != null && k != last) emit(k);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = context.scheme;
    // 27 tiny letters are no use to VoiceOver. It gets one adjustable
    // control that steps through the letters there are.
    final keys = [
      for (final k in widget.allKeys)
        if (widget.presentKeys.contains(k)) k
    ];
    final at = keys.contains(_at) ? keys.indexOf(_at!) : 0;
    final before = at > 0 ? keys[at - 1] : null;
    final after = at + 1 < keys.length ? keys[at + 1] : null;

    return Semantics(
      container: true,
      excludeSemantics: true,
      label: 'Jump to letter',
      value: keys.isEmpty ? '' : _spoken(keys[at]),
      increasedValue: after == null ? '' : _spoken(after),
      decreasedValue: before == null ? '' : _spoken(before),
      onIncrease: after == null ? null : () => _jump(after),
      onDecrease: before == null ? null : () => _jump(before),
      child: SizedBox(
      width: 22,
      child: GestureDetector(
        // One detector for the whole rail rather than one per letter: a drag
        // must be recognised across letter boundaries, and per-letter
        // detectors would each claim the gesture arena for their own box.
        behavior: HitTestBehavior.opaque,
        onTapDown: (d) => _handleAt(d.localPosition, null, _jump),
        onVerticalDragStart: (d) {
          _lastScrubbed = null;
          _handleAt(d.localPosition, _lastScrubbed, (k) {
            _lastScrubbed = k;
            _jump(k);
          });
        },
        onVerticalDragUpdate: (d) => _handleAt(d.localPosition, _lastScrubbed, (k) {
          _lastScrubbed = k;
          _jump(k);
        }),
        onVerticalDragEnd: (_) => _lastScrubbed = null,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: widget.allKeys.map((k) {
            final present = widget.presentKeys.contains(k);
            return SizedBox(
              height: _itemHeight,
              child: Center(
                child: Text(
                  k,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w600,
                    fontFamily: '.SF Mono',
                    fontFamilyFallback: const ['JetBrains Mono', 'monospace'],
                    color: present ? widget.accent : scheme.t4,
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ),
      ),
    );
  }
}
