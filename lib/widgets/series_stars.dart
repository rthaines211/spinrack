import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/shop_colors.dart';
import '../providers/series_reading_provider.dart';

String starsName(int n) => n == 1 ? '1 star' : '$n stars';

/// The stars of a series on its page in LCS: a click gives that many, one on the
/// last takes them away.
class SeriesStars extends ConsumerStatefulWidget {
  final String seriesId;
  const SeriesStars(this.seriesId, {super.key});

  @override
  ConsumerState<SeriesStars> createState() => _SeriesStarsState();
}

class _SeriesStarsState extends ConsumerState<SeriesStars> {
  int _under = 0; // the star under the pointer

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(keepsSeriesReadingProvider)) return const SizedBox.shrink();
    final c = ShopColors.watch(ref, context);
    final id = widget.seriesId;
    final stars = ref.watch(seriesStarsProvider.select((s) => s[id] ?? 0));
    final lit = _under > 0 ? _under : stars;
    void give(int n) => setSeriesReading(
        ProviderScope.containerOf(context, listen: false), [id],
        stars: n == stars ? 0 : n);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (var n = 1; n <= 5; n++)
          Semantics(
            button: true,
            selected: n == stars,
            label: n == stars ? 'Take ${starsName(n)} away' : starsName(n),
            excludeSemantics: true,
            onTap: () => give(n),
            child: InkWell(
              key: ValueKey('star-$n'),
              onTap: () => give(n),
              onHover: (on) => setState(() => _under = on
                  ? n
                  : _under == n
                      ? 0
                      : _under),
              borderRadius: BorderRadius.circular(4),
              hoverColor: Colors.transparent,
              focusColor: c.accent.withValues(alpha: 0.25),
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: Icon(
                  n <= lit ? Icons.star_rounded : Icons.star_outline_rounded,
                  size: 22,
                  color: n <= lit ? c.accent : c.t2,
                ),
              ),
            ),
          ),
      ]),
    );
  }
}
