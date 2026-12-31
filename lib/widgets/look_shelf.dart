import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../config/scheme.dart';
import '../models/series.dart';
import '../providers/cache_providers.dart';
import '../providers/providers.dart';
import '../providers/source_provider.dart';
import 'look_controls.dart';
import 'look_motion.dart';
import 'look_parts.dart';
import 'missing_issue_slot.dart' show DashedFramePainter;

/// Look D's pictures in a row: covers cut at an angle beside each other, the
/// sign that hangs over them, and the empty frames shown before there are any.

/// A panel's outline: its sides lean where another panel is beside it.
class LeanClip extends CustomClipper<Path> {
  final double inset, left, right;
  const LeanClip(this.inset, this.left, this.right);

  @override
  Path getClip(Size size) => Path()
    ..moveTo(left + inset, inset)
    ..lineTo(size.width - inset, inset)
    ..lineTo(size.width - right - inset, size.height - inset)
    ..lineTo(inset, size.height - inset)
    ..close();

  @override
  bool shouldReclip(LeanClip old) =>
      old.inset != inset || old.left != left || old.right != right;
}

/// A cover filling its box from the top, where the title is.
class LookPicture extends StatelessWidget {
  final String url;

  /// The copy on the device, tried first.
  final File? file;

  /// Decodes it no wider than this: for whole pages, many at once.
  final int? width;
  const LookPicture(this.url, {super.key, this.file, this.width});

  @override
  Widget build(BuildContext context) {
    final blank = ColoredBox(
      color: context.scheme.s2,
      child: Center(
          child: Icon(Icons.menu_book_rounded,
              size: 24, color: context.scheme.t4)),
    );
    final network = Uri.tryParse(url)?.path.isEmpty ?? true
        ? blank
        : CachedNetworkImage(
            imageUrl: url,
            memCacheWidth: width,
            httpHeaders: imageHeadersOf(context, url),
            fit: BoxFit.cover,
            alignment: Alignment.topCenter,
            fadeInDuration: lookTime(context, lookMove),
            placeholder: (_, _) => ColoredBox(color: context.scheme.s2),
            errorWidget: (_, _, _) => blank,
          );
    return file == null
        ? network
        : Image.file(file!,
            fit: BoxFit.cover,
            alignment: Alignment.topCenter,
            errorBuilder: (_, _, _) => network);
  }
}

/// [series]' cover: the copy synced to the device, else the server's.
class LookSeriesPicture extends ConsumerWidget {
  final String? id;
  final String coverUrl;
  LookSeriesPicture(Series? series, {super.key})
      : id = series?.id,
        coverUrl = series?.coverUrl ?? '';
  const LookSeriesPicture.of(String this.id, this.coverUrl, {super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (id == null) return const LookPicture('');
    final docs = ref.watch(docsDirProvider).value;
    final (source, base) =
        ref.watch(activeSourceProvider.select((a) => (a.id, a.baseUrl)));
    return LookPicture(
      coverUrl.isEmpty || coverUrl.startsWith('http')
          ? coverUrl
          : '$base$coverUrl',
      file: docs == null
          ? null
          : File(p.join(docs, 'covers', source, '$id.jpg')),
    );
  }
}

/// Covers side by side, cut at an angle where they meet: each as wide as its
/// share of [weights], but never a sliver.
class LookShelf extends StatelessWidget {
  final List<double> weights;
  final List<Widget> pictures;
  final double height, lean;

  /// Softer, for a server that can't be reached.
  final bool faded;

  const LookShelf(
      {super.key,
      required this.weights,
      required this.pictures,
      required this.height,
      this.lean = 24,
      this.faded = false})
      : assert(weights.length == pictures.length);

  @override
  Widget build(BuildContext context) {
    const line = 3.0;
    final n = pictures.length;
    if (n == 0) return SizedBox(height: height);
    final least = .55 / n;
    final sum = weights.fold(0.0, (a, b) => a + b);
    final spare = 1 - least * n;
    var at = 0.0;
    return ExcludeSemantics(
      child: SizedBox(
        height: height,
        child: LayoutBuilder(
          builder: (context, box) => Stack(
            children: [
              Positioned.fill(child: ColoredBox(color: context.scheme.ink)),
              for (final (i, picture) in pictures.indexed)
                () {
                  final first = i == 0, last = i == n - 1;
                  final from = at;
                  at += least + spare * (sum <= 0 ? 1 / n : weights[i] / sum);
                  final left =
                      first ? 0.0 : from * box.maxWidth - lean / 2 + line / 2;
                  final right = last
                      ? box.maxWidth
                      : at * box.maxWidth + lean / 2 - line / 2;
                  return Positioned(
                    left: left,
                    top: 0,
                    bottom: 0,
                    width: right - left,
                    child: ClipPath(
                      clipper:
                          LeanClip(0, first ? 0 : lean, last ? 0 : lean),
                      child: ColoredBox(
                        color: context.scheme.bg,
                        child: AnimatedOpacity(
                            duration: lookTime(context, lookMove),
                            opacity: faded ? .32 : 1,
                            child: picture),
                      ),
                    ),
                  );
                }(),
            ],
          ),
        ),
      ),
    );
  }
}

/// A word hung over a picture at a slight angle: Open, No answer, Example.
class LookSign extends StatelessWidget {
  final String text;
  final Color fill, color;
  final double size;
  const LookSign(this.text,
      {super.key,
      this.fill = Colors.white,
      this.color = lookInk,
      this.size = 23});

  /// White on red.
  static const red = Color(0xFFB3261E);

  @override
  Widget build(BuildContext context) => Transform.rotate(
        angle: -.08,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
          decoration: BoxDecoration(
              color: fill, border: Border.all(color: lookInk, width: 2)),
          child: Text(text,
              textScaler:
                  MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
              style: lookDisplayStyle(text, fontSize: size, color: color)),
        ),
      );
}

/// Empty frames where pictures will be, [height] tall in all: rows of boxes,
/// each as wide (and each row as tall) as its number says.
class LookBlank extends StatelessWidget {
  final double height;
  final List<(int, List<int>)> rows;

  /// A row of [count].
  LookBlank(int count, {super.key, required this.height})
      : rows = [(1, List.filled(count, 1))];

  /// A comic page.
  const LookBlank.page({super.key, required this.height})
      : rows = const [
          (3, [4, 6]),
          (4, [1]),
          (3, [6, 4]),
        ];

  /// A big one over two small ones.
  const LookBlank.stack({super.key, required this.height})
      : rows = const [
          (2, [1]),
          (1, [1]),
          (1, [1]),
        ];

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: SizedBox(
          height: height,
          child: Column(children: [
            for (final (i, (tall, row)) in rows.indexed) ...[
              if (i > 0) const SizedBox(height: 9),
              Expanded(
                flex: tall,
                child: Row(children: [
                  for (final (j, flex) in row.indexed) ...[
                    if (j > 0) const SizedBox(width: 9),
                    Expanded(
                      flex: flex,
                      child: CustomPaint(
                          painter: DashedFramePainter(color: context.scheme.t3),
                          child: const SizedBox.expand()),
                    ),
                  ],
                ]),
              ),
            ],
          ]),
        ),
      );
}
