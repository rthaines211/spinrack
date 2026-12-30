import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/layout_breakpoint.dart';
import '../config/reading_estimate.dart';
import '../config/scheme.dart';
import '../config/string_utils.dart';
import '../models/reading_progress.dart';
import '../models/series.dart';
import '../providers/accent_provider.dart';
import '../providers/connectivity_provider.dart';
import '../providers/download_provider.dart';
import '../providers/mirror_provider.dart';
import '../providers/providers.dart';
import '../providers/reading_pace_provider.dart';
import '../services/chapter_merge.dart';
import 'end_card.dart';
import 'look_controls.dart';
import 'look_cover_header.dart' show FitHeading;
import 'look_motion.dart';
import 'look_parts.dart';
import 'look_theme.dart';

/// Look D's reader: what lies over the page. The bars, the page counter and
/// the page grid are black in both themes, like the bars around a page
/// ([LookChrome]); what opens from them is a framed panel in the app's theme.

/// [builder] on black with white ink, whatever the app's theme. The old look
/// gets [builder] as it is.
class LookChrome extends StatelessWidget {
  final WidgetBuilder builder;
  const LookChrome({super.key, required this.builder});

  static (ThemeData, Color, ThemeData)? _last;

  @override
  Widget build(BuildContext context) {
    if (!lookOn(context)) return builder(context);
    final base = Theme.of(context);
    final fill = ProviderScope.containerOf(context).read(highlightProvider);
    var last = _last;
    if (last == null || !identical(last.$1, base) || last.$2 != fill) {
      last = _last = (
        base,
        fill,
        lookTheme(
            base.copyWith(
                brightness: Brightness.dark,
                iconTheme: const IconThemeData(color: Colors.white),
                extensions: const [Scheme.oledBlack]),
            fill)
      );
    }
    return Theme(data: last.$3, child: Builder(builder: builder));
  }
}

/// A black box with a white line, for controls that float over the page.
class LookChromeBox extends StatelessWidget {
  final EdgeInsetsGeometry padding;
  final Widget child;
  const LookChromeBox(
      {super.key, this.padding = EdgeInsets.zero, required this.child});

  @override
  Widget build(BuildContext context) => Container(
        padding: padding,
        decoration: BoxDecoration(
            color: Colors.black,
            border: Border.all(color: Colors.white, width: 2)),
        child: child,
      );
}

/// A comic's name on the bar as [LookReaderTitle] draws it: the words, their
/// size, and how wide they are.
typedef LookTitleFit = ({String text, double size, double width});

/// [title] fitted into [maxWidth]: a bit smaller first (down to [minSize]),
/// then on two lines, and only then shortened. [issue], the end of [title]
/// ("#80"), always stays.
LookTitleFit fitReaderTitle(
  String title, {
  String issue = '',
  required double maxWidth,
  required double size,
  required double minSize,
  TextScaler textScaler = TextScaler.noScaling,
  TextDirection textDirection = TextDirection.ltr,
}) {
  final p = TextPainter(
      textDirection: textDirection, textScaler: textScaler, maxLines: 2);
  void lay(String text, double size, double width) => p
    ..text = TextSpan(text: text, style: lookDisplayStyle(text, fontSize: size))
    ..layout(maxWidth: width);
  // Whole words on up to two lines. A word wider than the line would break.
  bool holds(String text, double size, double width) {
    lay(text, size, width);
    return !p.didExceedMaxLines && p.minIntrinsicWidth <= width;
  }

  // The narrowest box with the same two lines, so the number isn't left alone
  // under a full line.
  LookTitleFit even(String text, double size) {
    lay(text, size, double.infinity);
    var lo = math.max(p.width / 2, p.minIntrinsicWidth), hi = maxWidth;
    while (hi - lo > 1) {
      final mid = (lo + hi) / 2;
      holds(text, size, mid) ? hi = mid : lo = mid;
    }
    return (text: text, size: size, width: hi);
  }

  try {
    for (var s = size; s >= minSize; s--) {
      lay(title, s, double.infinity);
      if (p.width <= maxWidth) return (text: title, size: s, width: p.width);
    }
    for (var s = size; s >= minSize; s--) {
      if (holds(title, s, maxWidth)) return even(title, s);
    }
    final tail = issue.isNotEmpty && title.endsWith(issue) ? ' $issue' : '';
    final name = title
        .substring(0, title.length - (tail.isEmpty ? 0 : issue.length))
        .characters;
    String cut(int n) =>
        '${name.take(n).toString().replaceFirst(RegExp(r'[\s,:;.\-–—]+$'), '')}…$tail';
    var lo = 0, hi = name.length;
    while (lo < hi) {
      final mid = (lo + hi + 1) ~/ 2;
      holds(cut(mid), minSize, maxWidth) ? lo = mid : hi = mid - 1;
    }
    return (text: cut(lo), size: minSize, width: maxWidth);
  } finally {
    p.dispose();
  }
}

/// DRAFT, while Ryan picks: how the reader shows a long name. 1: smaller, then
/// two lines. 2: the number in a tag of its own. 3: the name slides, the number
/// stays. 4: the number and the issue's title under the name.
int readerTitleOption = 1;

/// The comic's name on the bar or above the rail, in the highlight color. A
/// long one gets smaller, then takes two lines ([fitReaderTitle]); VoiceOver
/// always reads all of it.
class LookReaderTitle extends ConsumerWidget {
  final String title;

  /// The end of [title] that is never cut: "#80".
  final String issue;

  /// The issue's own title, for option 4.
  final String lead;
  final double fontSize;
  final VoidCallback? onTap;
  const LookReaderTitle(this.title,
      {super.key,
      this.issue = '',
      this.lead = '',
      this.fontSize = 20,
      this.framed = false,
      required this.onTap});

  /// In a frame of its own (iPad): the color fills all of it.
  final bool framed;

  String get _name => issue.isNotEmpty && title.endsWith(issue)
      ? title.substring(0, title.length - issue.length).trimRight()
      : title;

  static const _pad = 10.0;

  static double _min(double fontSize) => (fontSize * .8).roundToDouble();

  /// Whether the tag fits [room] on one line, at worst a bit smaller.
  static bool fitsLine(
      BuildContext context, String title, double fontSize, double room) {
    final size = readerTitleOption == 1 ? _min(fontSize) : fontSize;
    final p = TextPainter(
        text: TextSpan(
            text: title, style: lookDisplayStyle(title, fontSize: size)),
        textDirection: Directionality.of(context),
        textScaler: _scaler(context))
      ..layout();
    final width = p.width + _pad * 2 + 1;
    p.dispose();
    return width <= room;
  }

  static TextScaler _scaler(BuildContext context) =>
      MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.4);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fill = ref.watch(highlightProvider);
    final on = Scheme.onAccent(fill);
    Text words(String text, {double? size, Color? color}) => Text(text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textScaler: _scaler(context),
        style: lookDisplayStyle(text,
            fontSize: size ?? fontSize, color: color ?? on));
    const pad = EdgeInsets.fromLTRB(_pad, 6, _pad, 4);
    final option = issue.isEmpty && readerTitleOption < 4
        ? 1
        : readerTitleOption;
    final Widget? other = switch (option) {
      2 => IntrinsicHeight(
          child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
              Flexible(
                  child: Container(
                      constraints: BoxConstraints(minHeight: framed ? 44 : 0),
                      color: fill,
                      padding: pad,
                      child: Align(widthFactor: 1, child: words(_name)))),
              Container(
                  color: Colors.black,
                  padding: pad,
                  child: Align(widthFactor: 1, child: words(issue, color: fill))),
            ]),
        ),
      3 => Container(
          color: fill,
          padding: pad,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Flexible(
                child: LookSlidingName(
                    still: words(_name),
                    text: Text(_name,
                        maxLines: 1,
                        softWrap: false,
                        textScaler: _scaler(context),
                        style: lookDisplayStyle(_name,
                            fontSize: fontSize, color: on)))),
            SizedBox(width: fontSize * .3),
            words(issue),
          ])),
      4 => Container(
          color: fill,
          padding: pad,
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                words(_name),
                if (issue.isNotEmpty || lead.isNotEmpty)
                  Text(
                      [issue, lead].where((s) => s.isNotEmpty).join('  '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textScaler: _scaler(context),
                      style: TextStyle(
                          fontSize: fontSize * .66,
                          height: 1.25,
                          fontWeight: FontWeight.w700,
                          color: on)),
              ])),
      _ => null,
    };
    if (other != null) {
      return Semantics(
        container: true,
        button: onTap != null,
        label: title,
        hint: onTap == null ? null : 'Issue details',
        excludeSemantics: true,
        onTap: onTap,
        child: LookPress(
            onTap: onTap,
            child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    widthFactor: 1,
                    heightFactor: 1,
                    child: other))),
      );
    }
    return Semantics(
      container: true,
      button: onTap != null,
      label: title,
      hint: onTap == null ? null : 'Issue details',
      excludeSemantics: true,
      onTap: onTap,
      child: LookPress(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: LayoutBuilder(builder: (context, box) {
            final fit = fitReaderTitle(title,
                issue: issue,
                // A pixel over, for the rounding.
                maxWidth: box.maxWidth - _pad * 2 - 1,
                size: fontSize,
                minSize: _min(fontSize),
                textScaler: _scaler(context),
                textDirection: Directionality.of(context));
            return Align(
              alignment: AlignmentDirectional.centerStart,
              widthFactor: 1,
              heightFactor: 1,
              child: Container(
                color: fill,
                padding: const EdgeInsets.fromLTRB(_pad, 6, _pad, 4),
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: fit.width + 1),
                  child: Text(fit.text,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textWidthBasis: TextWidthBasis.longestLine,
                      textScaler: _scaler(context),
                      style: lookDisplayStyle(fit.text,
                          fontSize: fit.size, color: Scheme.onAccent(fill))),
                ),
              ),
            );
          }),
        ),
      ),
    );
  }
}

/// Option 3: [text] on one line that slides to its end and back when it is
/// wider than its room. With Reduce Motion it's [still], with an ellipsis.
class LookSlidingName extends StatefulWidget {
  final Widget text, still;
  const LookSlidingName({super.key, required this.text, required this.still});

  @override
  State<LookSlidingName> createState() => _LookSlidingNameState();
}

class _LookSlidingNameState extends State<LookSlidingName> {
  final _scroll = ScrollController();
  bool _gone = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _slide());
  }

  Future<void> _slide() async {
    while (!_gone && mounted && _scroll.hasClients) {
      final far = _scroll.position.maxScrollExtent;
      if (far <= 0 || lookStill(context)) return;
      final time = Duration(milliseconds: (far / 45 * 1000).round());
      for (final to in [far, 0.0]) {
        await Future<void>.delayed(const Duration(milliseconds: 1500));
        if (_gone || !_scroll.hasClients) return;
        await _scroll.animateTo(to, duration: time, curve: Curves.linear);
      }
    }
  }

  @override
  void dispose() {
    _gone = true;
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => lookStill(context)
      ? widget.still
      : AnimatedBuilder(
          animation: _scroll,
          child: SingleChildScrollView(
              controller: _scroll,
              scrollDirection: Axis.horizontal,
              physics: const NeverScrollableScrollPhysics(),
              child: widget.text),
          builder: (context, child) {
            // Fades out on the side that has more.
            final at = _scroll.hasClients && _scroll.position.hasContentDimensions
                ? (_scroll.offset, _scroll.position.maxScrollExtent)
                : (0.0, 0.0);
            return ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (r) {
                  final f = (22 / math.max(1, r.width)).clamp(0.0, .4);
                  return LinearGradient(colors: [
                    at.$1 > 0 ? Colors.transparent : Colors.black,
                    Colors.black,
                    Colors.black,
                    at.$1 < at.$2 ? Colors.transparent : Colors.black,
                  ], stops: [0, f, 1 - f, 1]).createShader(r);
                },
                child: child);
          });
}

/// The words on [colors]' fill: a theme for a panel that is all one color.
class LookOnFill extends StatelessWidget {
  final StripeColors colors;
  final Widget child;
  const LookOnFill({super.key, required this.colors, required this.child});

  @override
  Widget build(BuildContext context) {
    final on = colors.text;
    final faint = on.withValues(alpha: .3);
    return Theme(
      data: Theme.of(context).copyWith(extensions: [
        Scheme(
          bg: colors.fill,
          bgRaised: colors.fill,
          s1: colors.fill,
          s2: faint,
          s3: faint,
          tx: on,
          // A softer shade would not read on every cover's color.
          t2: on,
          t3: on,
          t4: faint,
          hair: faint,
          hairStrong: faint,
          borderFaint: faint,
          glass: colors.fill,
          ink: on,
          scrim: context.scheme.scrim,
          dark: context.scheme.dark,
          dots: false,
        ),
      ]),
      child: DefaultTextStyle.merge(style: TextStyle(color: on), child: child),
    );
  }
}

/// What else is being read, newest first, for the end of a series: only what
/// can open now.
final endPicksProvider = StreamProvider.autoDispose
    .family<List<ReadingProgress>, String>((ref, comicId) {
  final online = ref.watch(connectivityProvider);
  final here = online ? null : ref.watch(onDeviceProvider).comicIds;
  return ref.watch(mirrorDbProvider).watchReadingList().map((all) => [
        for (final p in all)
          if (p.comicId != comicId && (here?.contains(p.comicId) ?? true)) p,
      ].take(4).toList());
});

/// The page after the last one: the next issue's cover with the angled cut and
/// a panel in that cover's color; or, with nothing after it, that you're
/// caught up and what else is open.
class LookEndPage extends ConsumerWidget {
  final EndCard card;
  const LookEndPage(this.card, {super.key});

  /// "Moth Season #5", or the issue's own name when it has no number.
  static String nameOf(SeriesIssue issue, String series) {
    final n = issue.number;
    return n == null || n.isEmpty || series.isEmpty
        ? stripComicExtension(issue.name)
        : '$series #$n';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final next = card.nextIssue;
    return Semantics(
      explicitChildNodes: true,
      child: next == null
          ? _LastPage(card)
          : CoverStripe(
              comicId: next.id,
              loading: true,
              builder: (context, stripe) => _NextPage(card, next, stripe)),
    );
  }
}

class _NextPage extends ConsumerWidget {
  final EndCard card;
  final SeriesIssue next;
  final StripeColors stripe;
  const _NextPage(this.card, this.next, this.stripe);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pages = next.totalPages ?? 0;
    final pace = ref.watch(readingPaceProvider);
    final name = LookEndPage.nameOf(next, card.currentSeriesName);
    final n = card.currentNumber;
    final done = '${n == null || n.isEmpty ? 'Issue' : 'Issue #$n'} complete.';
    final note = card.offlineNote;
    final left = card.totalCount - card.readCount;

    return LayoutBuilder(builder: (context, box) {
      final size = box.biggest;
      final beside = size.width > size.height;
      final safe = MediaQuery.paddingOf(context);
      final big = LayoutBreakpoint.isTablet(context);
      final coverHeight = size.height * (big ? .56 : .42);
      final panelWidth =
          beside ? size.width * (big ? .52 : .56) : size.width;
      final side = big ? 34.0 : 20.0;
      final inner = panelWidth -
          side * 2 -
          (beside ? (big ? 90 : 50) + safe.right : 0);

      final panel = LookOnFill(
        colors: stripe,
        child: Builder(
          builder: (context) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                  note == null
                      ? '$done Up next:'
                      : '$done $note. Next on this ${LayoutBreakpoint.deviceNoun}:',
                  style: const TextStyle(
                      fontSize: 16, height: 1.35, fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.3,
                child: FitHeading(name,
                    width: math.max(80, inner),
                    height: big ? 150 : 96,
                    sizes: big
                        ? const [58, 50, 42, 34]
                        : const [40, 34, 29, 24]),
              ),
              if (pages > 0) ...[
                const SizedBox(height: 3),
                Text(
                    '$pages pages, ${formatReadingTime(pages, secondsPerPage: pace)}',
                    style: const TextStyle(fontSize: 15.5, height: 1.35)),
              ],
              const SizedBox(height: 14),
              LookButton(
                key: const Key('endcard.next'),
                label: 'Next issue',
                colors: StripeColors(stripe.text, stripe.fill),
                onTap: card.onNext,
              ),
              if (card.totalCount > 0) ...[
                const SizedBox(height: 18),
                // Side by side, or under each other in large text.
                Wrap(alignment: WrapAlignment.spaceBetween, spacing: 12, children: [
                  Text('${card.readCount} of ${card.totalCount} read',
                      style: const TextStyle(
                          fontSize: 15.5, fontWeight: FontWeight.w700)),
                  if (left > 0)
                    Text('$left to go', style: const TextStyle(fontSize: 15.5)),
                ]),
                const SizedBox(height: 7),
                _FillBar(card.readCount / card.totalCount),
              ],
              const SizedBox(height: 20),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: LookPlainButton('Back to series',
                    key: const Key('endcard.backToSeries'),
                    icon: Icons.chevron_left_rounded,
                    onTap: card.onBackToSeries),
              ),
            ],
          ),
        ),
      );

      final cover = _EndCover(next.coverUrl);
      final Widget page;
      if (beside) {
        final cut = CutPanel.beside(
            cut: big ? 90 : 50,
            band: 0,
            line: 3,
            color: stripe.fill,
            page: stripe.fill,
            child: SizedBox.expand(
              child: Center(
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(side + (big ? 90 : 50),
                      safe.top + 20, side + safe.right, safe.bottom + 20),
                  child: panel,
                ),
              ),
            ));
        page = Stack(children: [
          Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: size.width - panelWidth + (big ? 92 : 52),
              child: cover),
          Positioned(
              right: 0,
              top: 0,
              bottom: 0,
              width: panelWidth,
              child: LookEnter(from: const Offset(46, 0), child: cut)),
        ]);
      } else {
        page = Stack(children: [
          Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: coverHeight + 4,
              child: cover),
          Positioned.fill(
            child: SingleChildScrollView(
              child: LookEnter(
                from: const Offset(0, 40),
                child: Padding(
                  // The panel starts over the cover's foot.
                  padding: EdgeInsets.only(top: coverHeight - 64),
                  child: CutPanel.below(
                    cut: big ? 90 : 64,
                    band: 0,
                    line: 3,
                    color: stripe.fill,
                    page: stripe.fill,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                          minHeight: size.height - coverHeight + 64),
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                            side, big ? 96 : 66, side, safe.bottom + 20),
                        child: Center(
                          heightFactor: 1,
                          child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 620),
                              child: panel),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ]);
      }
      return ColoredBox(
        color: stripe.fill,
        child: Stack(fit: StackFit.expand, children: [
          page,
          Positioned(
              left: 12 + safe.left,
              top: 10 + safe.top,
              child: LookIconButton(Icons.close_rounded,
                  key: const Key('endcard.close'),
                  label: 'Close',
                  disc: true,
                  onTap: card.onClose)),
        ]),
      );
    });
  }
}

/// A series' last page, or the next issue isn't here.
class _LastPage extends ConsumerWidget {
  final EndCard card;
  const _LastPage(this.card);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final note = card.offlineNote;
    final series = card.currentSeriesName;
    final of = series.isEmpty ? '' : ' of $series';
    // An issue skipped earlier in the series is still unread.
    final all = card.readCount >= card.totalCount;
    final picks = card.onPick == null
        ? const <ReadingProgress>[]
        : ref.watch(endPicksProvider(card.comicId)).value ?? const [];
    final body = Builder(builder: (context) {
      final big = LayoutBreakpoint.isTablet(context);
      return SafeArea(
        child: Stack(fit: StackFit.expand, children: [
          Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 60, 20, 24),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: big ? 560 : 480),
                child: LookEnter(
                  from: const Offset(0, 26),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      MediaQuery.withClampedTextScaling(
                        maxScaleFactor: 1.4,
                        child: LookHeading(
                            note ??
                                (all
                                    ? 'All caught up'
                                    : "That's the last issue"),
                            fontSize: note == null && all
                                ? (big ? 72 : 54)
                                : (big ? 52 : 38)),
                      ),
                      const SizedBox(height: 8),
                      Text(
                          note != null
                              ? "You're offline, so the next issue can't open. "
                                  "Download it when you're back online."
                              : all
                                  ? card.totalCount == 1
                                      ? "You've read the only issue$of."
                                      : "You've read all ${card.totalCount} issues$of."
                                  : "You've read ${card.readCount} of "
                                      '${card.totalCount} issues$of.',
                          style: TextStyle(
                              fontSize: 18,
                              height: 1.4,
                              color: context.scheme.tx)),
                      if (picks.isNotEmpty) ...[
                        const SizedBox(height: 22),
                        Text(
                            note == null
                                ? 'Pick up one of these'
                                : 'Pick up one that is here',
                            style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: context.scheme.tx)),
                        const SizedBox(height: 9),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final (i, p) in picks.indexed) ...[
                              if (i > 0) const SizedBox(width: 10),
                              Expanded(child: _Pick(p, card.onPick!)),
                            ],
                            // One alone keeps a cover's size.
                            for (var i = picks.length; i < 4; i++) ...[
                              const SizedBox(width: 10),
                              const Spacer(),
                            ],
                          ],
                        ),
                      ],
                      const SizedBox(height: 24),
                      LookButton(
                        key: const Key('endcard.backToSeries'),
                        label: 'Back to series',
                        colors: note == null
                            ? const StripeColors(lookInk, Colors.white)
                            : highlightStripe(ref),
                        onTap: card.onBackToSeries,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
              left: 8,
              top: 6,
              child: LookIconButton(Icons.close_rounded,
                  key: const Key('endcard.close'),
                  label: 'Close',
                  onTap: card.onClose)),
        ]),
      );
    });
    if (note != null) return ColoredBox(color: context.scheme.bg, child: body);
    final fill = highlightStripe(ref);
    return ColoredBox(
        color: fill.fill, child: LookOnFill(colors: fill, child: body));
  }
}

class _Pick extends ConsumerWidget {
  final ReadingProgress progress;
  final ValueChanged<ReadingProgress> onPick;
  const _Pick(this.progress, this.onPick);

  @override
  Widget build(BuildContext context, WidgetRef ref) => Semantics(
        container: true,
        button: true,
        label: stripComicExtension((progress.issueName ?? 'Comic').split('/').last),
        excludeSemantics: true,
        onTap: () => onPick(progress),
        child: LookPress(
          onTap: () => onPick(progress),
          child: AspectRatio(
            aspectRatio: 2 / 3,
            child: InkFrame(
                child: _EndCover(
                    ref.watch(issueCoverUrlProvider(progress.comicId)))),
          ),
        ),
      );
}

class _EndCover extends StatelessWidget {
  final String url;
  const _EndCover(this.url);

  @override
  Widget build(BuildContext context) => SizedBox.expand(
        child: url.isEmpty
            ? ColoredBox(color: context.scheme.s3)
            : CachedNetworkImage(
                imageUrl: url,
                httpHeaders: imageHeadersOf(context, url),
                fit: BoxFit.cover,
                alignment: Alignment.topCenter,
                placeholder: (_, _) => ColoredBox(color: context.scheme.s2),
                errorWidget: (_, _, _) => ColoredBox(color: context.scheme.s3),
              ),
      );
}

/// How far through the series, filling up as the page opens.
class _FillBar extends StatelessWidget {
  final double value;
  const _FillBar(this.value);

  @override
  Widget build(BuildContext context) => Container(
        height: 14,
        decoration: BoxDecoration(
            border: Border.all(color: context.scheme.ink, width: 2)),
        padding: const EdgeInsets.all(2),
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: value.clamp(0.0, 1.0)),
          duration: lookTime(context, const Duration(milliseconds: 520)),
          curve: lookCurve,
          builder: (context, v, _) => FractionallySizedBox(
              alignment: AlignmentDirectional.centerStart,
              widthFactor: v,
              child: ColoredBox(
                  color: context.scheme.tx, child: const SizedBox.expand())),
        ),
      );
}

/// The reader can't show this comic: why, and what to do, on black.
class LookDeadEnd extends ConsumerWidget {
  final String title, line;
  final VoidCallback? onRetry;
  final VoidCallback onBack;
  const LookDeadEnd(
      {super.key,
      required this.title,
      required this.line,
      this.onRetry,
      required this.onBack});

  @override
  Widget build(BuildContext context, WidgetRef ref) => LookChrome(
        builder: (context) => SafeArea(
          child: Center(
            child: SingleChildScrollView(
              child: LookMessage(title: title, line: line, actions: [
                if (onRetry != null)
                  LookButton(
                      label: 'Try again',
                      icon: Icons.refresh_rounded,
                      colors: highlightStripe(ref),
                      onTap: onRetry),
                LookPlainButton('Back',
                    icon: Icons.chevron_left_rounded, onTap: onBack),
              ]),
            ),
          ),
        ),
      );
}

/// The comic's chapters: the one being read is on the highlight color.
class LookChapterList extends ConsumerWidget {
  final List<ReaderChapter> chapters;
  final int currentPage;
  final void Function(int page) onJump;
  final void Function(int pageNum, String title) onAdd;
  final void Function(String id, String title) onRename;
  final void Function(String id) onDelete;
  final VoidCallback? onDetect;
  const LookChapterList(
      {super.key,
      required this.chapters,
      required this.currentPage,
      required this.onJump,
      required this.onAdd,
      required this.onRename,
      required this.onDelete,
      this.onDetect});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fill = ref.watch(highlightProvider), s = context.scheme;
    final now = chapters.lastIndexWhere((c) => c.pageNum <= currentPage);
    void close() => Navigator.pop(context);

    return LookSheet(
      title: 'Chapters',
      footer: Wrap(spacing: 10, runSpacing: 10, children: [
        LookPlainButton('Add here', icon: Icons.add_rounded, onTap: () async {
          final name = await askLookName(context,
              title: 'Chapter name', action: 'Add', hint: 'Chapter name');
          if (name == null) return;
          onAdd(currentPage, name);
          if (context.mounted) close();
        }),
        if (onDetect != null)
          LookPlainButton('Detect chapters', icon: Icons.auto_awesome,
              onTap: () {
            close();
            onDetect!();
          }),
      ]),
      child: chapters.isEmpty
          ? Text('No chapters yet.',
              style: TextStyle(fontSize: 16.5, color: s.t2))
          : Column(children: [
              for (final (i, c) in chapters.indexed)
                LookRow(
                  c.title,
                  subtitle: 'Page ${c.pageNum + 1}',
                  selected: i == now,
                  leading: Container(
                    constraints: const BoxConstraints(minWidth: 32),
                    height: 32,
                    padding: const EdgeInsets.fromLTRB(4, 2, 4, 0),
                    alignment: Alignment.center,
                    color: i == now ? fill : null,
                    child: Text('${i + 1}',
                        textScaler: TextScaler.noScaling,
                        style: lookDisplayStyle('${i + 1}',
                            fontSize: 24,
                            color: i == now ? Scheme.onAccent(fill) : s.tx)),
                  ),
                  trailing: c.editable
                      ? Row(mainAxisSize: MainAxisSize.min, children: [
                          LookIconButton(Icons.edit_rounded,
                              label: 'Rename chapter',
                              size: 21, onTap: () async {
                            final name = await askLookName(context,
                                title: 'Chapter name',
                                action: 'Save',
                                value: c.title);
                            if (name == null) return;
                            onRename(c.id!, name);
                            if (context.mounted) close();
                          }),
                          LookIconButton(Icons.delete_outline_rounded,
                              label: 'Delete chapter', size: 22, onTap: () {
                            onDelete(c.id!);
                            close();
                          }),
                        ])
                      : null,
                  onTap: () {
                    onJump(c.pageNum);
                    close();
                  },
                ),
            ]),
    );
  }
}
