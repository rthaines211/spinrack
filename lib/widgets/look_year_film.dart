part of 'look_stats.dart';

/// A year of reading as a short upright film: the app plays it, and
/// [YearFilmMaker] turns the same drawing into a video to share.
///
/// [paint] draws any moment of it from the time alone, so the video is what
/// was on screen. Like [YearShareCard] it never shows a cover, and it names
/// series only with [names].
class YearFilm {
  /// A phone's screen; 3x is the 1080x1920 the social apps ask for.
  static const size = Size(360, 640);

  /// How long one scene takes to push the last one out.
  static const _cut = .42;

  final ComicYear year;
  final bool names;
  late final List<_Scene> _scenes = _write();

  YearFilm(this.year, {this.names = false});

  int get scenes => _scenes.length;

  /// In seconds.
  double get length => _scenes.fold(0, (t, s) => t + s.length);

  double startOf(int scene) =>
      _scenes.take(scene).fold(0, (t, s) => t + s.length);

  double lengthOf(int scene) => _scenes[scene].length;

  int sceneAt(double t) {
    var i = 0;
    while (i < scenes - 1 && t >= startOf(i + 1)) {
      i++;
    }
    return i;
  }

  /// The words of [scene], for VoiceOver.
  String wordsOf(int scene) => _scenes[scene].words;

  /// Everything the film says, scene by scene.
  List<String> get words => [for (final s in _scenes) s.words];

  /// The film at [t] seconds, scaled to [to].
  void paint(Canvas canvas, Size to, double t) {
    final i = sceneAt(t);
    final at = t - startOf(i);
    canvas.save();
    canvas.clipRect(Offset.zero & to);
    canvas.scale(to.width / size.width, to.height / size.height);
    final k = i == 0 ? 1.0 : Curves.easeInOutCubic.transform(_part(at, 0, _cut));
    if (k < 1) _scenes[i - 1].draw(canvas, _scenes[i - 1].length + at);
    canvas.save();
    if (k < 1) {
      final edge = _edge(i, k);
      // A white gutter between two ink lines, as between panels.
      canvas.drawPath(edge(0), Paint()..color = lookInk);
      canvas.drawPath(edge(6), Paint()..color = Colors.white);
      canvas.drawPath(edge(18), Paint()..color = lookInk);
      canvas.clipPath(edge(24));
    }
    _scenes[i].draw(canvas, at);
    canvas.restore();
    canvas.restore();
  }

  /// The part of the screen [scene] has taken, less [inset] at its edge. Each
  /// comes from another side.
  Path Function(double inset) _edge(int scene, double k) => (inset) {
        final w = size.width, h = size.height;
        const lean = 110.0;
        final path = Path();
        switch (scene % 3) {
          case 0: // up from the bottom
            final y = (h + lean + 30) * (1 - k) - lean + inset;
            path.addPolygon([
              Offset(0, y + lean), Offset(w, y), Offset(w, h * 2), Offset(0, h * 2) //
            ], true);
          case 1: // from the right
            final x = (w + lean + 30) * (1 - k) - lean + inset;
            path.addPolygon([
              Offset(x + lean, 0), Offset(w * 2, 0), Offset(w * 2, h), Offset(x, h) //
            ], true);
          default: // from the left
            final x = (w + lean + 30) * k - inset;
            path.addPolygon([
              Offset(-w, 0), Offset(x, 0), Offset(x - lean, h), Offset(-w, h) //
            ], true);
        }
        return path;
      };

  // The scenes ---------------------------------------------------------------

  List<_Scene> _write() {
    final y = year;
    final month = _monthOf(y);
    return [
      _Scene(2.6, 'My ${y.year} in comics', _title),
      if (y.writers.isNotEmpty)
        _Scene(2.9, _said('Top writer', y.writers), _writer),
      if (y.publishers.isNotEmpty)
        _Scene(2.7, _said('Top publisher', y.publishers),
            _publisher),
      if (y.genres.isNotEmpty)
        _Scene(
            3,
            _said(y.genres.length == 1 ? 'Top genre' : 'Top genres', y.genres),
            _genres),
      if (y.artists.isNotEmpty)
        _Scene(2.8, _said('Top artist', y.artists), _artist),
      // With nothing to say about the comics, there is still when.
      if (!_hasTaste(y)) ...[
        _Scene(2.9, 'Best month: $month', _months),
        if (y.streak > 1)
          _Scene(2.4, '${y.streak} days in a row',
              (c, t) => _big(c, t, '${y.streak}', 'days in a row')),
      ],
      if (names && y.topSeries.isNotEmpty)
        _Scene(3, 'Most read: ${y.topSeries.take(3).map((s) => s.name).join(', ')}',
            _series),
      _Scene(
          3,
          [
            if (y.finished > 0)
              '${_grouped(y.finished)} ${y.finished == 1 ? 'comic' : 'comics'} finished',
            '${_grouped(y.pages)} ${y.pages == 1 ? 'page' : 'pages'}',
          ].join(', '),
          _numbers),
      _Scene(3.6, 'SpinRack, comic reader for iPhone and iPad', _end),
    ];
  }

  static String _said(String what, List<NameCount> names) =>
      '$what: ${names.take(3).map((n) => n.name).join(', ')}';

  void _title(Canvas c, double t) {
    _fill(c, _yellow);
    _rays(c, const Offset(180, 250), t, const Color(0xFFF3CB76));
    _dots(c, const Color(0x30111111), rise: true);
    // The rack drops in turning, and comes to rest facing out.
    final drop = Curves.easeOutBack.transform(_part(t, 0, .55));
    final turn = 1 - Curves.easeOutCubic.transform(_part(t, 0, 2));
    c.save();
    c.translate(70, 52 - 330 * (1 - drop));
    c.scale(220 / SpinRackPainter.grid);
    SpinRackPainter(accent: _red, rack: lookInk, spin: turn * 1.5)
        .paint(c, const Size.square(SpinRackPainter.grid));
    c.restore();
    _slam(c, t - .35, 'My', const Offset(104, 326), 80, 64, Colors.white,
        lean: -.09);
    _slam(c, t - .55, '${year.year}', const Offset(180, 402), 290, 150,
        _red, lean: -.07, from: 3);
    _slam(c, t - .9, 'in comics', const Offset(190, 508), 300, 84,
        Colors.white, lean: -.07);
  }

  /// The opening again, wide, for the top of the page.
  void _poster(Canvas canvas, Size to, double t) {
    const h = 190.0;
    final w = to.width * h / to.height;
    canvas.save();
    canvas.clipRect(Offset.zero & to);
    canvas.scale(to.height / h);
    canvas.drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..color = _yellow);
    _rays(canvas, Offset(w * .26, 90), t, const Color(0xFFF3CB76));
    canvas.save();
    canvas.translate(0, -450);
    for (var x = 0.0; x < w; x += 364) {
      canvas.save();
      canvas.translate(x, 0);
      _dots(canvas, const Color(0x30111111), rise: true);
      canvas.restore();
    }
    canvas.restore();
    final drop = Curves.easeOutBack.transform(_part(t, 0, .5));
    final turn = 1 - Curves.easeOutCubic.transform(_part(t, 0, 2));
    canvas.save();
    canvas.translate(w * .26 - 76, 18 - 200 * (1 - drop));
    canvas.scale(152 / SpinRackPainter.grid);
    SpinRackPainter(accent: _red, rack: lookInk, spin: turn * 1.5)
        .paint(canvas, const Size.square(SpinRackPainter.grid));
    canvas.restore();
    final x = w * .7, wide = w * .5;
    _slam(canvas, t - .25, '${year.year}', Offset(x, 62), wide, 92, _red,
        lean: -.06, from: 3);
    _slam(canvas, t - .5, 'in comics', Offset(x, 116), wide * .8, 40,
        Colors.white, lean: -.06);
    final k = Curves.easeOutBack.transform(_part(t, .8, .35));
    if (k > 0) {
      final box = Rect.fromCenter(center: Offset.zero, width: 100, height: 38);
      canvas.save();
      canvas.translate(x, 160);
      canvas.scale(k);
      canvas.drawRect(box.shift(const Offset(4, 5)), Paint()..color = lookInk);
      canvas.drawRect(box, Paint()..color = Colors.white);
      canvas.drawRect(box, _ink(4));
      canvas.drawPath(
          Path()
            ..addPolygon(const [
              Offset(-34, -10), Offset(-16, 0), Offset(-34, 10) //
            ], true),
          Paint()..color = _red);
      _word(canvas, 'Play', const Offset(14, 0), 60, 30, lookInk, plain: true);
      canvas.restore();
    }
    canvas.restore();
  }

  void _writer(Canvas c, double t) {
    final names = year.writers;
    _fill(c, _red);
    _speed(c, const Offset(180, 300), t, const Color(0x38111111));
    _dots(c, const Color(0x28111111), rise: false);
    // A balloon, because the writer does the talking.
    final pop = Curves.elasticOut.transform(_part(t, .25, .8));
    if (pop > 0) {
      c.save();
      c.translate(180, 292);
      c.scale(pop);
      c.rotate(-.035 + .012 * math.sin(t * 2.4));
      final balloon = Path.combine(
          PathOperation.union,
          Path()
            ..addOval(Rect.fromCenter(
                center: Offset.zero, width: 330, height: 270)),
          Path()
            ..addPolygon(const [
              Offset(18, 110), Offset(78, 100), Offset(104, 196) //
            ], true));
      c.drawPath(balloon.shift(const Offset(7, 8)), Paint()..color = lookInk);
      c.drawPath(balloon, Paint()..color = Colors.white);
      c.drawPath(balloon, _ink(6));
      c.restore();
    }
    _slam(c, t - .55, names.first.name, const Offset(180, 288), 262, 190,
        lookInk, plain: true, from: 1.5, lean: -.035);
    _tag(c, t - .1, 'Top writer', const Offset(118, 112));
    _next(c, t - 1.15, names, 528);
  }

  void _publisher(Canvas c, double t) {
    final names = year.publishers;
    _fill(c, _green);
    _rays(c, const Offset(180, 300), t, const Color(0xFF1F5648));
    _dots(c, const Color(0x40E9B44C), rise: true);
    final pop = Curves.elasticOut.transform(_part(t, .2, .9));
    if (pop > 0) {
      c.save();
      c.translate(180, 300);
      c.rotate(.05 * math.sin(t * 1.6) - .06);
      c.scale(pop);
      final star = _burst(17, 176, 138);
      c.drawPath(star.shift(const Offset(8, 9)), Paint()..color = lookInk);
      c.drawPath(star, Paint()..color = _yellow);
      c.drawPath(star, _ink(6));
      c.restore();
    }
    _slam(c, t - .5, names.first.name, const Offset(180, 300), 238, 170,
        Colors.white, from: 3, lean: -.06);
    _tag(c, t - .1, 'Top publisher', const Offset(136, 104), fill: Colors.white);
    _next(c, t - 1.1, names, 536);
  }

  void _genres(Canvas c, double t) {
    final all = year.genres.take(4).toList();
    _fill(c, _blue);
    _dots(c, const Color(0x38FFFFFF), rise: true);
    _tag(c, t - .1, all.length == 1 ? 'Top genre' : 'Top genres',
        const Offset(122, 104));
    const colors = [_red, _yellow, _paper, _green];
    final tall = all.length == 1 ? 190.0 : 98.0;
    for (final (i, g) in all.indexed) {
      final k = Curves.easeOutBack.transform(_part(t, .3 + i * .2, .55));
      if (k <= 0) continue;
      // Long enough for its name, however little of it was read.
      final share = g.count / math.max(1, all.first.count);
      final wide = (170 + 164 * share) * k;
      final y = 160 + i * (tall + 10);
      final bar = Path()
        ..addPolygon([
          Offset(-20, y), Offset(wide + 14, y), Offset(wide - 12, y + tall),
          Offset(-20, y + tall), //
        ], true);
      c.drawPath(bar.shift(const Offset(6, 7)), Paint()..color = lookInk);
      c.drawPath(bar, Paint()..color = colors[i]);
      c.save();
      c.clipPath(bar);
      // A shine runs along each bar once.
      final x = -80 + 520 * _part(t, .8 + i * .2, .8);
      c.drawPath(
          Path()
            ..addPolygon([
              Offset(x + 40, y), Offset(x + 80, y), Offset(x + 40, y + tall),
              Offset(x, y + tall), //
            ], true),
          Paint()..color = const Color(0x40FFFFFF));
      _word(c, g.name, Offset(20 + (170 + 164 * share - 52) / 2, y + tall / 2),
          170 + 164 * share - 52, tall - 26,
          i == 0 || i == 3 ? Colors.white : lookInk,
          plain: i == 1 || i == 2, left: 20);
      c.restore();
      c.drawPath(bar, _ink(5));
    }
  }

  void _artist(Canvas c, double t) {
    final names = year.artists;
    _fill(c, _paper);
    _dots(c, const Color(0x22111111), rise: true);
    // A page being drawn: the frames first, then the colors.
    const panels = [
      ([Offset(24, 150), Offset(196, 150), Offset(168, 290), Offset(24, 290)], _blue),
      ([Offset(210, 150), Offset(336, 150), Offset(336, 290), Offset(182, 290)], _yellow),
      ([Offset(24, 304), Offset(336, 304), Offset(336, 436), Offset(24, 436)], _red),
      ([Offset(24, 450), Offset(120, 450), Offset(146, 560), Offset(24, 560)], _yellow),
      ([Offset(134, 450), Offset(336, 450), Offset(336, 560), Offset(160, 560)], _green),
    ];
    for (final (i, (points, color)) in panels.indexed) {
      final path = Path()..addPolygon(points, true);
      final paint = Curves.easeOut.transform(_part(t, .75 + i * .1, .35));
      if (paint > 0) {
        final box = path.getBounds();
        c.save();
        c.clipPath(path);
        c.drawCircle(box.bottomLeft, box.longestSide * 1.5 * paint,
            Paint()..color = color);
        c.restore();
      }
      final line = Curves.easeInOut.transform(_part(t, .15 + i * .09, .55));
      for (final m in path.computeMetrics()) {
        c.drawPath(m.extractPath(0, m.length * line), _ink(5));
      }
    }
    _slam(c, t - 1.15, names.first.name, const Offset(180, 370), 264, 104,
        Colors.white, from: 2.4, lean: -.04);
    _tag(c, t - .1, 'Top artist', const Offset(118, 104));
  }

  void _months(Canvas c, double t) {
    final months = year.months;
    final most = math.max(1, months.reduce(math.max));
    _fill(c, _blue);
    _dots(c, const Color(0x38FFFFFF), rise: true);
    _tag(c, t - .1, 'Best month', const Offset(120, 104));
    for (final (i, n) in months.indexed) {
      final k = Curves.easeOutBack.transform(_part(t, .25 + i * .06, .5));
      final x = 22 + i * 26.6;
      final h = math.max(8.0, 250 * n / most) * k;
      final bar = Rect.fromLTWH(x, 540 - h, 21, h);
      c.drawRect(bar.shift(const Offset(4, 0)), Paint()..color = lookInk);
      c.drawRect(bar, Paint()..color = n == most ? _yellow : _paper);
      c.drawRect(bar, _ink(3));
      _word(c, 'JFMAMJJASOND'[i], Offset(x + 10.5, 558), 24, 22, Colors.white,
          plain: true);
    }
    _slam(c, t - 1, _monthOf(year), const Offset(180, 204), 300, 110, _yellow,
        from: 2.4, lean: -.06);
  }

  void _big(Canvas c, double t, String number, String what) {
    _fill(c, _red);
    _rays(c, const Offset(180, 290), t, const Color(0xFFD85A3A));
    _dots(c, const Color(0x28111111), rise: true);
    _slam(c, t - .2, number, const Offset(180, 270), 300, 220, Colors.white,
        from: 3, lean: -.06);
    _slam(c, t - .6, what, const Offset(180, 430), 300, 84, _yellow,
        lean: -.06);
  }

  void _series(Canvas c, double t) {
    _fill(c, _yellow);
    _rays(c, const Offset(0, 640), t, const Color(0xFFF3CB76));
    _dots(c, const Color(0x28111111), rise: true);
    _tag(c, t - .1, 'Most read', const Offset(112, 104), fill: Colors.white);
    const colors = [_red, _blue, _green];
    for (final (i, s) in year.topSeries.take(3).indexed) {
      final k = Curves.easeOutBack.transform(_part(t, .3 + i * .25, .5));
      if (k <= 0) continue;
      c.save();
      c.translate((i.isEven ? -1 : 1) * 420 * (1 - k), 0);
      final y = 158.0 + i * 138;
      final box = Path()
        ..addPolygon([
          Offset(24, y + 8), Offset(336, y), Offset(336, y + 118),
          Offset(24, y + 122), //
        ], true);
      c.drawPath(box.shift(const Offset(6, 7)), Paint()..color = lookInk);
      c.drawPath(box, Paint()..color = colors[i]);
      c.drawPath(box, _ink(5));
      _word(c, '${i + 1}', Offset(62, y + 62), 50, 70, _yellow);
      _word(c, s.name, Offset(210, y + 62), 220, 92, Colors.white);
      c.restore();
    }
  }

  void _numbers(Canvas c, double t) {
    final y = year;
    double up(double from) =>
        Curves.easeOutCubic.transform(_part(t, from, 1.1));
    final both = y.finished > 0;
    _fill(c, _blue);
    // Pages come down behind the number.
    for (var i = 0; i < 16; i++) {
      final r = math.Random(i * 7 + 3);
      final fall = (t * (.32 + r.nextDouble() * .3) + r.nextDouble()) % 1;
      c.save();
      c.translate(r.nextDouble() * 360, -60 + 760 * fall);
      c.rotate(r.nextDouble() * 6 + t * (r.nextDouble() - .5) * 3);
      final page = Rect.fromCenter(center: Offset.zero, width: 44, height: 62);
      c.drawRect(page, Paint()..color = i.isEven ? _paper : Colors.white);
      c.drawRect(page, _ink(2.5));
      c.drawLine(const Offset(-22, -4), const Offset(22, -10), _ink(2));
      c.drawLine(const Offset(2, -7), const Offset(-3, 31), _ink(2));
      c.restore();
    }
    if (both) {
      final top = Path()
        ..addPolygon(const [
          Offset(0, 0), Offset(360, 0), Offset(360, 268), Offset(0, 348) //
        ], true);
      c.drawPath(top.shift(const Offset(0, 6)), Paint()..color = Colors.white);
      c.drawPath(top, Paint()..color = _red);
      c.save();
      c.clipPath(top);
      _speed(c, const Offset(180, 200), t, const Color(0x38111111));
      _dots(c, const Color(0x28111111), rise: false);
      c.restore();
      c.drawLine(const Offset(-5, 349), const Offset(365, 267), _ink(6));
      _slam(c, t - .2, _grouped((y.finished * up(.2)).round()),
          const Offset(180, 158), 290, 150, Colors.white,
          from: 2, lean: -.06, as: _grouped(y.finished));
      _slam(c, t - .45, y.finished == 1 ? 'comic finished' : 'comics finished',
          const Offset(180, 262), 280, 48, _yellow, lean: -.12);
    }
    final at = both ? 432.0 : 270.0;
    _slam(c, t - .7, _grouped((y.pages * up(.7)).round()), Offset(180, at), 300,
        both ? 140 : 190, _yellow,
        from: 2, lean: -.06, as: _grouped(y.pages));
    _slam(c, t - .95, y.pages == 1 ? 'page' : 'pages', Offset(180, at + 104),
        260, 60, Colors.white, lean: -.06);
  }

  void _end(Canvas c, double t) {
    _fill(c, _yellow);
    _rays(c, const Offset(180, 262), t, const Color(0xFFF3CB76));
    _dots(c, const Color(0x30111111), rise: true);
    final drop = Curves.easeOutBack.transform(_part(t, .1, .6));
    final turn = 1 - Curves.easeOutCubic.transform(_part(t, .1, 1.8));
    _slam(c, t - .5, 'My ${year.year} in comics', const Offset(180, 116), 300,
        54, Colors.white, lean: -.05);
    c.save();
    c.translate(55, 158 - 420 * (1 - drop));
    c.scale(250 / SpinRackPainter.grid);
    SpinRackPainter(accent: _red, rack: lookInk, spin: turn * 1.5)
        .paint(c, const Size.square(SpinRackPainter.grid));
    c.restore();
    final k = _part(t, .8, .35);
    if (k > 0) {
      _line(c, 'SpinRack', const Offset(180, 446), 44, k);
      _line(c, 'Comic reader for iPhone and iPad', const Offset(180, 490), 17, k);
    }
  }

  // The drawing ---------------------------------------------------------------

  static const _red = Color(0xFFC8401F), _green = Color(0xFF17443A);
  static const _blue = Color(0xFF2B5C8A), _yellow = Color(0xFFE9B44C);

  /// How far through a part of a scene [t] is, 0 to 1.
  static double _part(double t, double from, double time) =>
      ((t - from) / time).clamp(0.0, 1.0);

  static Paint _ink(double width) => Paint()
    ..color = lookInk
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeJoin = StrokeJoin.miter;

  static void _fill(Canvas c, Color color) =>
      c.drawRect(Offset.zero & size, Paint()..color = color);

  /// Halftone, growing toward the bottom ([rise]) or the top.
  static void _dots(Canvas c, Color color, {required bool rise}) {
    const step = 13.0;
    final rows = (size.height / step).ceil() + 1;
    final paint = Paint()
      ..color = color
      ..strokeCap = StrokeCap.round;
    for (var r = 0; r < rows; r++) {
      final k = rise ? r / rows : 1 - r / rows;
      final wide = 11 * (k - .35) / .65;
      if (wide <= .6) continue;
      c.drawPoints(
          ui.PointMode.points,
          [
            for (var x = r.isEven ? 0.0 : step / 2; x < size.width + step; x += step)
              Offset(x, r * step),
          ],
          paint..strokeWidth = wide);
    }
  }

  /// Sunbeams, turning slowly.
  static void _rays(Canvas c, Offset at, double t, Color color) {
    const n = 12;
    final path = Path();
    for (var i = 0; i < n; i++) {
      final a = i * 2 * math.pi / n + t * .16;
      path
        ..moveTo(at.dx, at.dy)
        ..lineTo(at.dx + 1000 * math.cos(a), at.dy + 1000 * math.sin(a))
        ..lineTo(at.dx + 1000 * math.cos(a + math.pi / n),
            at.dy + 1000 * math.sin(a + math.pi / n))
        ..close();
    }
    c.drawPath(path, Paint()..color = color);
  }

  /// Speed lines toward [at], drawn anew twelve times a second as by hand.
  static void _speed(Canvas c, Offset at, double t, Color color) {
    final r = math.Random((t * 12).floor());
    final path = Path();
    for (var i = 0; i < 44; i++) {
      final a = (i + r.nextDouble()) * 2 * math.pi / 44;
      final near = 190 + r.nextDouble() * 90, wide = .008 + r.nextDouble() * .02;
      path
        ..moveTo(at.dx + near * math.cos(a), at.dy + near * math.sin(a))
        ..lineTo(at.dx + 800 * math.cos(a - wide), at.dy + 800 * math.sin(a - wide))
        ..lineTo(at.dx + 800 * math.cos(a + wide), at.dy + 800 * math.sin(a + wide))
        ..close();
    }
    c.drawPath(path, Paint()..color = color);
  }

  static Path _burst(int points, double far, double near) {
    final path = Path();
    for (var i = 0; i < points * 2; i++) {
      final a = i * math.pi / points;
      final r = i.isEven ? far + (i % 4 == 0 ? 0 : -16) : near;
      final p = Offset(r * math.cos(a), r * .92 * math.sin(a));
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    return path..close();
  }

  /// The yellow caption box of a scene, dropping in.
  void _tag(Canvas c, double t, String text, Offset at, {Color fill = _yellow}) {
    if (t <= 0) return;
    final k = Curves.easeOutBack.transform(_part(t, 0, .35));
    final p = _fit(text, 230, 44);
    final box = Rect.fromCenter(
        center: Offset.zero, width: p.width + 32, height: 54);
    c.save();
    c.translate(at.dx - 260 * (1 - k), at.dy);
    c.rotate(-.05);
    c.drawRect(box.shift(const Offset(5, 6)), Paint()..color = lookInk);
    c.drawRect(box, Paint()..color = fill);
    c.drawRect(box, _ink(5));
    c.restore();
    _word(c, text, Offset(at.dx - 260 * (1 - k), at.dy), 230, 44, lookInk,
        plain: true, lean: -.05);
  }

  /// Who came second and third.
  void _next(Canvas c, double t, List<NameCount> names, double y) {
    for (final (i, n) in names.skip(1).take(2).indexed) {
      final k = Curves.easeOutCubic.transform(_part(t, i * .18, .4));
      if (k <= 0) continue;
      final box = Rect.fromLTWH(24, y - 17 + i * 40, 312, 34);
      c.save();
      c.translate(400 * (1 - k), 0);
      c.drawRect(box, Paint()..color = lookInk);
      _word(c, '${i + 2}', Offset(44, box.center.dy), 24, 28, _yellow,
          plain: true);
      _word(c, n.name, Offset(196, box.center.dy), 262, 28, Colors.white,
          plain: true, left: 66);
      c.restore();
    }
  }

  /// A word that lands: big and fast, a shake, then still.
  void _slam(Canvas c, double t, String text, Offset at, double width,
      double height, Color color,
      {double from = 2, double lean = 0, bool plain = false, String? as}) {
    if (t <= 0) return;
    final k = Curves.easeInCubic.transform(_part(t, 0, .16));
    final shake = (1 - _part(t, .16, .3)) * (t > .16 ? 1 : 0);
    // Never quite still while it is read.
    final breathe = 1 + .012 * math.sin(math.max(0, t - .46) * 2.6);
    _word(
        c,
        text,
        at + Offset(math.sin(t * 90), math.cos(t * 70)) * 5 * shake,
        width,
        height,
        color,
        scale: (from + (1 - from) * k) * breathe,
        alpha: _part(t, 0, .08),
        lean: lean,
        plain: plain,
        as: as);
  }

  /// [text] as big as [width] and [height] take, centered on [at], or from
  /// [left]. Unless [plain], with an ink outline and its shadow. [as] gives the
  /// size, for a number that is still counting.
  void _word(Canvas c, String text, Offset at, double width, double height,
      Color color,
      {double scale = 1,
      double alpha = 1,
      double lean = 0,
      bool plain = false,
      double? left,
      String? as}) {
    final p = _fit(text, width, height, as: as);
    c.save();
    c.translate(left == null ? at.dx : left + p.width / 2, at.dy);
    c.rotate(lean);
    c.scale(scale);
    // Bangers sits a little high in its line.
    final o = Offset(-p.width / 2, -p.height / 2 + p.height * .02);
    if (alpha < 1) {
      c.saveLayer(null, Paint()..color = Color.fromRGBO(0, 0, 0, alpha));
    }
    if (!plain) {
      final deep = math.min(7.0, 2 + p.preferredLineHeight * .05);
      final line = Paint()
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = math.min(13, 3 + p.preferredLineHeight * .09)
        ..color = lookInk;
      final edge = _fit(text, width, height, as: as, ink: line);
      for (final k in const [1.0, .5, 0.0]) {
        edge.paint(c, o + Offset(deep, deep) * k);
      }
    }
    _fit(text, width, height, as: as, color: color).paint(c, o);
    if (alpha < 1) c.restore();
    c.restore();
  }

  static void _line(Canvas c, String text, Offset at, double fontSize,
      double k) {
    final p = TextPainter(
        textDirection: TextDirection.ltr,
        text: TextSpan(
            text: text,
            style: TextStyle(
                fontFamily: 'Sora',
                fontSize: fontSize,
                fontWeight: FontWeight.w600,
                color: lookInk.withValues(alpha: k))))
      ..layout();
    p.paint(c, at - Offset(p.width / 2, p.height / 2 - 14 * (1 - k)));
    p.dispose();
  }

  /// Laid out once: a scene asks for the same words every frame.
  final _laid = <Object, TextPainter>{};

  TextPainter _fit(String text, double width, double height,
      {String? as, Paint? ink, Color? color}) {
    final sized = as ?? text;
    final key = (text, width, height, sized, ink != null, color);
    if (_laid[key] case final p?) return p;
    TextPainter lay(String text, double size) => TextPainter(
        textDirection: TextDirection.ltr,
        textAlign: TextAlign.center,
        maxLines: height < 50 ? 1 : 3,
        ellipsis: '…',
        text: TextSpan(
            text: text,
            style: lookDisplayStyle(text, fontSize: size).copyWith(
                height: .98,
                foreground: ink ?? (Paint()..color = color ?? lookInk))));
    var size = height;
    for (; size > 13; size -= 2) {
      final p = lay(sized, size)..layout(maxWidth: width);
      final ok = p.height <= height * 1.06 &&
          p.minIntrinsicWidth <= width &&
          !p.didExceedMaxLines;
      p.dispose();
      if (ok) break;
    }
    // A count passes through as many numbers as frames: don't keep those.
    if (_laid.length > 400) dispose();
    return _laid[key] = lay(text, size)..layout(maxWidth: width);
  }

  void dispose() {
    for (final p in _laid.values) {
      p.dispose();
    }
    _laid.clear();
  }
}

class _Scene {
  final double length;
  final String words;
  final void Function(Canvas canvas, double t) draw;
  const _Scene(this.length, this.words, this.draw);
}

class _FilmPainter extends CustomPainter {
  final YearFilm film;
  final Animation<double> clock;

  /// Reduce Motion: every scene as it ends up, one after the other.
  final bool still;
  _FilmPainter(this.film, this.clock, {required this.still})
      : super(repaint: clock);

  @override
  void paint(Canvas canvas, Size size) {
    var t = clock.value * film.length;
    if (still) {
      final i = film.sceneAt(t);
      t = film.startOf(i) + film.lengthOf(i) - .01;
    }
    film.paint(canvas, size, t);
  }

  @override
  bool shouldRepaint(_FilmPainter old) =>
      old.film != film || old.clock != clock || old.still != still;
}

/// The film playing round and round, for the share sheet.
class _FilmLoop extends StatefulWidget {
  final YearFilm film;
  const _FilmLoop(this.film);

  @override
  State<_FilmLoop> createState() => _FilmLoopState();
}

class _FilmLoopState extends State<_FilmLoop>
    with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(
      vsync: this,
      animationBehavior: AnimationBehavior.preserve,
      duration: _filmTime(widget.film.length))
    ..repeat();

  @override
  void didUpdateWidget(_FilmLoop old) {
    super.didUpdateWidget(old);
    if (old.film == widget.film) return;
    _clock
      ..duration = _filmTime(widget.film.length)
      ..repeat();
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
      child: CustomPaint(
          painter:
              _FilmPainter(widget.film, _clock, still: lookStill(context))));
}

Duration _filmTime(double seconds) =>
    Duration(milliseconds: (seconds * 1000).round());

/// The film's opening, across the top of the year's page. A tap plays it all.
class _FilmPoster extends StatefulWidget {
  final YearFilm film;
  final VoidCallback onTap;
  const _FilmPoster(this.film, {super.key, required this.onTap});

  @override
  State<_FilmPoster> createState() => _FilmPosterState();
}

class _FilmPosterState extends State<_FilmPoster>
    with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(
      vsync: this,
      animationBehavior: AnimationBehavior.preserve,
      duration: const Duration(milliseconds: 3000))
    ..forward();

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        button: true,
        label: 'Play your ${widget.film.year.year}',
        excludeSemantics: true,
        onTap: widget.onTap,
        child: FocusTap(
          onTap: () {
            HapticFeedback.selectionClick();
            widget.onTap();
          },
          ring: context.scheme.tx,
          radius: 0,
          pressedScale: .985,
          child: InkFrame(
            width: 3,
            child: SizedBox(
              height: 190,
              width: double.infinity,
              child: RepaintBoundary(
                child: CustomPaint(
                    painter: _PosterPainter(widget.film, _clock,
                        still: lookStill(context))),
              ),
            ),
          ),
        ),
      );
}

class _PosterPainter extends CustomPainter {
  final YearFilm film;
  final Animation<double> clock;
  final bool still;
  _PosterPainter(this.film, this.clock, {required this.still})
      : super(repaint: clock);

  @override
  void paint(Canvas canvas, Size size) => film._poster(canvas, size, still ? 3 : clock.value * 3);

  @override
  bool shouldRepaint(_PosterPainter old) =>
      old.film != film || old.clock != clock || old.still != still;
}

/// The film on the whole screen. A tap goes on, one at the left edge goes
/// back, a finger held down stops it. With VoiceOver on it waits for a tap.
class LookYearFilmPage extends StatefulWidget {
  final YearFilm film;

  /// Opens the ways to share it. The film waits meanwhile.
  final Future<void> Function(BuildContext context) onShare;
  const LookYearFilmPage(this.film, {super.key, required this.onShare});

  @override
  State<LookYearFilmPage> createState() => _LookYearFilmPageState();
}

class _LookYearFilmPageState extends State<LookYearFilmPage>
    with SingleTickerProviderStateMixin {
  late final _film = widget.film;
  late final _clock = AnimationController(
      vsync: this,
      animationBehavior: AnimationBehavior.preserve,
      duration: _filmTime(_film.length))
    ..addListener(_onTick);
  int _scene = 0;
  bool _begun = false, _waits = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _waits = MediaQuery.accessibleNavigationOf(context);
    if (_begun) return;
    _begun = true;
    _play();
  }

  @override
  void dispose() {
    _clock.dispose();
    _film.dispose();
    super.dispose();
  }

  double get _t => _clock.value * _film.length;

  void _onTick() {
    final scene = _film.sceneAt(_t);
    if (scene != _scene) setState(() => _scene = scene);
  }

  void _play() {
    if (!_waits) {
      _clock.forward();
      return;
    }
    final end = _film.startOf(_scene) + _film.lengthOf(_scene) - .02;
    _clock.animateTo(end / _film.length,
        duration: _filmTime(math.max(0, end - _t)));
  }

  void _go(int scene) {
    HapticFeedback.selectionClick();
    // Past the end is the start again.
    final to = scene < 0 || scene >= _film.scenes ? 0 : scene;
    _clock.value = (_film.startOf(to) + .001) / _film.length;
    setState(() => _scene = to);
    _play();
  }

  void _step(TapUpDetails d, double width) {
    if (d.localPosition.dx > width / 3) return _go(_scene + 1);
    // Back to the start of this one first, as everywhere else.
    _go(_t - _film.startOf(_scene) > 1 ? _scene : math.max(0, _scene - 1));
  }

  Future<void> _share(BuildContext button) async {
    _clock.stop();
    await widget.onShare(button);
    if (mounted && _clock.value < 1) _play();
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Theme(
          data: Theme.of(context).copyWith(extensions: [Scheme.nightPage]),
          child: Scaffold(
            backgroundColor: Colors.black,
            body: SafeArea(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
                    child: Row(children: [
                      Expanded(
                        child: ExcludeSemantics(
                          child: AnimatedBuilder(
                            animation: _clock,
                            builder: (context, _) => Row(children: [
                              for (var i = 0; i < _film.scenes; i++)
                                Expanded(
                                  child: Container(
                                    height: 4,
                                    margin: const EdgeInsets.only(right: 4),
                                    color: const Color(0x4DFFFFFF),
                                    alignment: Alignment.centerLeft,
                                    child: FractionallySizedBox(
                                      heightFactor: 1,
                                      widthFactor:
                                          ((_t - _film.startOf(i)) /
                                                  _film.lengthOf(i))
                                              .clamp(0.0, 1.0),
                                      child: const ColoredBox(
                                          color: Colors.white),
                                    ),
                                  ),
                                ),
                            ]),
                          ),
                        ),
                      ),
                      LookIconButton(Icons.close_rounded,
                          label: 'Close',
                          onTap: () => Navigator.of(context).maybePop()),
                    ]),
                  ),
                  Expanded(
                    child: Center(
                      child: AspectRatio(
                        aspectRatio: YearFilm.size.aspectRatio,
                        child: LayoutBuilder(
                          builder: (context, box) => Semantics(
                            container: true,
                            liveRegion: true,
                            label: _film.wordsOf(_scene),
                            hint: 'Shows the next one',
                            onTap: () => _go(_scene + 1),
                            child: GestureDetector(
                              excludeFromSemantics: true,
                              behavior: HitTestBehavior.opaque,
                              onTapUp: (d) => _step(d, box.maxWidth),
                              onLongPressStart: (_) => _clock.stop(),
                              onLongPressEnd: (_) => _play(),
                              child: RepaintBoundary(
                                child: CustomPaint(
                                  size: Size.infinite,
                                  painter: _FilmPainter(_film, _clock,
                                      still: lookStill(context)),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 10, 18, 10),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: Builder(
                        builder: (button) => LookButton(
                          label: 'Share',
                          icon: Icons.ios_share_rounded,
                          colors:
                              const StripeColors(YearFilm._yellow, lookInk),
                          onTap: () => _share(button),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}
