import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/scheme.dart';
import '../providers/accent_provider.dart';
import '../providers/library_provider.dart';
import '../services/remote_session.dart';
import 'look_controls.dart';
import 'look_cover_header.dart';
import 'look_motion.dart';
import 'look_parts.dart';
import 'look_shelf.dart';
import 'look_stats.dart' show LookPageHead;

/// Look D's Remote and Recap: whole pages in the highlight color.

/// The page everything on it is written on in [Scheme.onAccent]: dark clock
/// and battery on a light highlight.
class _Bright extends ConsumerWidget {
  final Widget Function(Color fill, Color on) builder;
  const _Bright(this.builder);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fill = ref.watch(highlightProvider), on = Scheme.onAccent(fill);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: on == Colors.white
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      child: Material(color: fill, child: builder(fill, on)),
    );
  }
}

/// A back arrow and a title in [color], for pages on the highlight color.
class _Head extends StatelessWidget {
  final String title;
  final Color color;
  const _Head(this.title, this.color);

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(
            8, MediaQuery.paddingOf(context).top + 4, 20, 4),
        child: Row(children: [
          Semantics(
            container: true,
            button: true,
            label: 'Back',
            onTap: () => Navigator.pop(context),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => Navigator.pop(context),
              child: SizedBox.square(
                  dimension: 44,
                  child: Icon(Icons.arrow_back_ios_new_rounded,
                      size: 21, color: color)),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.35,
              child: Semantics(
                header: true,
                child: Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: lookDisplayStyle(title, fontSize: 38, color: color)),
              ),
            ),
          ),
        ]),
      );
}

/// Nothing is open on the iPad.
class LookRemoteIdle extends StatelessWidget {
  final bool connected;
  const LookRemoteIdle({super.key, required this.connected});

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: context.scheme.bg,
        body: ListView(children: [
          const LookPageHead('Remote'),
          if (!connected) const _Reconnecting(),
          const LookMessage(
              title: 'No iPad reading',
              line: 'Open a comic on your iPad and you can turn its pages '
                  'from here.'),
        ]),
      );
}

class _Reconnecting extends StatelessWidget {
  const _Reconnecting();

  @override
  Widget build(BuildContext context) => Container(
        color: lookInk,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 9),
        child: const Row(children: [
          SizedBox.square(
              dimension: 15,
              child: CircularProgressIndicator(
                  strokeWidth: 2.5, color: Colors.white)),
          SizedBox(width: 11),
          Expanded(
            child: Text('Reconnecting…',
                style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w600,
                    color: Colors.white)),
          ),
        ]),
      );
}

/// The iPad's page, and big buttons to turn it. `RemoteScreen` keeps the
/// scrubbing and sends the commands.
class LookRemotePage extends StatelessWidget {
  final RemoteSnapshot snapshot;
  final bool connected;

  /// The page on the iPad, or the one being scrubbed to.
  final Widget picture;
  final int counter;

  /// The slider's place; null when the iPad scrolls or has one page.
  final double? at;
  final ValueChanged<double> onScrub, onScrubbed;
  final void Function(String command, {bool firm}) onSend;

  const LookRemotePage(
      {super.key,
      required this.snapshot,
      required this.connected,
      required this.picture,
      required this.counter,
      required this.at,
      required this.onScrub,
      required this.onScrubbed,
      required this.onSend});

  @override
  Widget build(BuildContext context) {
    final scrolls = snapshot.readingMode == 'scroll';
    final total = snapshot.totalPages, at = this.at;
    return _Bright((fill, on) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Head('Remote', on),
            if (!connected) const _Reconnecting(),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: LayoutBuilder(builder: (context, box) {
                    // A phone on its side has no room for all of it at once.
                    final low = box.maxHeight < 460;
                    final body = Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          height: low ? 190 : box.maxHeight * .36,
                          child: _now(context, on),
                        ),
                        const SizedBox(height: 18),
                        if (scrolls)
                          Text(
                              'The iPad is scrolling this one, so its pages '
                              'can’t be turned from here. Switch it to pages '
                              'in its Aa menu.',
                              style: TextStyle(
                                  fontSize: 16.5, height: 1.4, color: on))
                        else
                          SizedBox(
                            height: low ? 130 : box.maxHeight * .3,
                            child: CoverStripe(
                              comicId: snapshot.comicId,
                              builder: (context, cover) {
                                // A cover much like the page would hide them.
                                final stripe =
                                    Scheme.contrast(cover.fill, fill) < 1.5
                                        ? const StripeColors(
                                            lookInk, Colors.white)
                                        : cover;
                                return Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Expanded(
                                      child: _Turn('Back',
                                          Icons.chevron_left_rounded, stripe,
                                          onTap: () => onSend('prev'))),
                                  const SizedBox(width: 12),
                                  Expanded(
                                      child: _Turn('Next',
                                          Icons.chevron_right_rounded, stripe,
                                          onTap: () => onSend('next'))),
                                ],
                              );
                              },
                            ),
                          ),
                        if (at != null) ...[
                          const SizedBox(height: 10),
                          SliderTheme(
                            data: SliderThemeData(
                              trackHeight: 5,
                              activeTrackColor: on,
                              inactiveTrackColor: on.withValues(alpha: .28),
                              activeTickMarkColor: Colors.transparent,
                              inactiveTickMarkColor: Colors.transparent,
                              thumbColor: on,
                              thumbShape: const _SquareThumb(),
                              overlayShape: SliderComponentShape.noOverlay,
                              trackShape: const RectangularSliderTrackShape(),
                              valueIndicatorColor: lookInk,
                              valueIndicatorTextStyle: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white),
                            ),
                            child: SizedBox(
                              height: 44,
                              child: Slider(
                                value: at,
                                max: (total - 1).toDouble(),
                                divisions: total - 1,
                                label: '${at.round() + 1}',
                                semanticFormatterCallback: (v) =>
                                    'Page ${v.round() + 1} of $total',
                                onChanged: onScrub,
                                onChangeEnd: onScrubbed,
                              ),
                            ),
                          ),
                          ExcludeSemantics(
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                for (final n in ['1', '$total'])
                                  Text(n,
                                      style:
                                          TextStyle(fontSize: 14, color: on)),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 14),
                        Row(children: [
                          Expanded(
                            child: _Small(
                                snapshot.bookmarked ? 'Bookmarked' : 'Bookmark',
                                snapshot.bookmarked
                                    ? Icons.bookmark_rounded
                                    : Icons.bookmark_border_rounded,
                                on,
                                onTap: () => onSend('bookmark', firm: true)),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _Small(
                                'Next issue', Icons.skip_next_rounded, on,
                                onTap: snapshot.hasNextIssue
                                    ? () => onSend('nextIssue')
                                    : null),
                          ),
                        ]),
                      ],
                    );
                    return SingleChildScrollView(
                      padding: EdgeInsets.fromLTRB(20, 6, 20,
                          MediaQuery.paddingOf(context).bottom + 20),
                      child: body,
                    );
                  }),
                ),
              ),
            ),
          ],
        ));
  }

  Widget _now(BuildContext context, Color on) => Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: .65,
            child: Container(
              decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border.all(color: lookInk, width: 3)),
              // A page turn pops in; a fade would feel like a slow remote.
              child: IconTheme(
                  data: const IconThemeData(color: lookInk),
                  child: DefaultTextStyle.merge(
                      style: const TextStyle(color: lookInk), child: picture)),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.4,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text('On your iPad now',
                      style: TextStyle(fontSize: 15, height: 1.35, color: on)),
                  const SizedBox(height: 3),
                  Flexible(
                    child: Text(snapshot.series,
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        style: lookDisplayStyle(snapshot.series,
                            fontSize: 29, color: on)),
                  ),
                  const SizedBox(height: 5),
                  Text(
                      snapshot.totalPages > 0
                          ? 'Page $counter of ${snapshot.totalPages}'
                          : 'Page $counter',
                      style: TextStyle(
                          fontSize: 16.5,
                          height: 1.35,
                          fontWeight: FontWeight.w700,
                          color: on)),
                ],
              ),
            ),
          ),
        ],
      );
}

/// A big button to turn the page without looking.
class _Turn extends StatelessWidget {
  final String label;
  final IconData icon;
  final StripeColors colors;
  final VoidCallback onTap;
  const _Turn(this.label, this.icon, this.colors, {required this.onTap});

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        button: true,
        label: label == 'Back' ? 'Page back' : 'Next page',
        excludeSemantics: true,
        onTap: onTap,
        child: LookPress(
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(
                color: colors.fill, border: Border.all(color: lookInk, width: 3)),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(icon, size: 64, color: colors.text),
                  Text(label,
                      textScaler: TextScaler.noScaling,
                      style: lookDisplayStyle(label,
                          fontSize: 27, color: colors.text)),
                ]),
              ),
            ),
          ),
        ),
      );
}

class _Small extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;
  const _Small(this.label, this.icon, this.color, {required this.onTap});

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        button: true,
        enabled: onTap != null,
        label: label,
        excludeSemantics: true,
        onTap: onTap,
        child: LookPress(
          onTap: onTap,
          child: Opacity(
            opacity: onTap == null ? .45 : 1,
            child: Container(
              constraints: const BoxConstraints(minHeight: 50),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration:
                  BoxDecoration(border: Border.all(color: color, width: 2)),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 21, color: color),
                  const SizedBox(width: 7),
                  Flexible(
                    child: Text(label,
                        textScaler: MediaQuery.textScalerOf(context)
                            .clamp(maxScaleFactor: 1.4),
                        style: TextStyle(
                            fontSize: 16,
                            height: 1.2,
                            fontWeight: FontWeight.w700,
                            color: color)),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

class _SquareThumb extends SliderComponentShape {
  const _SquareThumb();

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => const Size(24, 28);

  @override
  void paint(PaintingContext context, Offset center,
          {required Animation<double> activationAnimation,
          required Animation<double> enableAnimation,
          required bool isDiscrete,
          required TextPainter labelPainter,
          required RenderBox parentBox,
          required SliderThemeData sliderTheme,
          required TextDirection textDirection,
          required double value,
          required double textScaleFactor,
          required Size sizeWithOverflow}) =>
      context.canvas.drawRect(
          Rect.fromCenter(center: center, width: 20, height: 28),
          Paint()..color = sliderTheme.thumbColor ?? lookInk);
}

/// "Previously on…", for before the next issue. There is no recap to show
/// yet, so it says so.
class LookRecapPage extends ConsumerWidget {
  final String seriesId;
  const LookRecapPage(this.seriesId, {super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final series = ref.watch(seriesDetailProvider(seriesId)).value;
    const cut = 46.0;
    return _Bright((fill, on) => LayoutBuilder(builder: (context, box) {
          final cover = box.maxHeight * .46;
          return Stack(children: [
            Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: cover,
                child: LookSeriesPicture.of(seriesId, series?.coverUrl ?? '')),
            Positioned.fill(
              top: cover - cut,
              child: ClipPath(
                clipper: const _Below(cut),
                child: CustomPaint(
                  foregroundPainter: const _Edge(cut),
                  child: ColoredBox(
                    color: fill,
                    child: SingleChildScrollView(
                      padding: EdgeInsets.fromLTRB(20, cut + 14, 20,
                          MediaQuery.paddingOf(context).bottom + 20),
                      child: Align(
                        alignment: Alignment.topLeft,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 560),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (series != null)
                                Text(series.name,
                                    style: TextStyle(
                                        fontSize: 16,
                                        height: 1.35,
                                        color: on)),
                              Text('Previously on…',
                                  style: lookDisplayStyle('Previously on…',
                                      fontSize: 46, color: on)),
                              const SizedBox(height: 6),
                              Text('Recap coming soon.',
                                  style: TextStyle(
                                      fontSize: 16.5, height: 1.4, color: on)),
                              const SizedBox(height: 20),
                              LookButton(
                                  label: 'Back to the comic',
                                  colors:
                                      const StripeColors(lookInk, Colors.white),
                                  onTap: () => Navigator.pop(context)),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const LookClockRoom(),
          ]);
        }));
  }
}

/// Everything under a cut that is higher on the right.
class _Below extends CustomClipper<Path> {
  final double cut;
  const _Below(this.cut);

  @override
  Path getClip(Size size) => Path()
    ..moveTo(0, cut)
    ..lineTo(size.width, 0)
    ..lineTo(size.width, size.height)
    ..lineTo(0, size.height)
    ..close();

  @override
  bool shouldReclip(_Below old) => old.cut != cut;
}

class _Edge extends CustomPainter {
  final double cut;
  const _Edge(this.cut);

  @override
  void paint(Canvas canvas, Size size) => canvas.drawLine(
      Offset(0, cut),
      Offset(size.width, 0),
      Paint()
        ..color = lookInk
        ..strokeWidth = 8);

  @override
  bool shouldRepaint(_Edge old) => old.cut != cut;
}
