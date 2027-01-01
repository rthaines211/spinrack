import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

/// Made-up comics for LCS's pictures: the covers of the widgets' example
/// (`ios/SpinRackWidgets/Example`) and four pages of "Zephyr Kid", drawn here.
/// Nobody else's work, so the pictures can go anywhere.
typedef Made = ({
  String name, String cover, int year, String publisher, String writer, //
  String artist, int comics, int read,
});

const shelf = <Made>[
  (name: 'Brass Orchard', cover: 'brass-orchard-15', year: 2021, publisher: 'Copperleaf', writer: 'Ada Moreno', artist: 'Emi Tanaka', comics: 15, read: 14),
  (name: 'Captain Thursday', cover: 'captain-thursday-5', year: 2023, publisher: 'Northwind', writer: 'Ben Okafor', artist: 'Greta Holm', comics: 9, read: 4),
  (name: 'Cinder Parade', cover: 'cinder-parade-6', year: 2019, publisher: 'Copperleaf', writer: 'Ada Moreno', artist: 'Hugo Alvarez', comics: 6, read: 6),
  (name: 'Clockhouse Lane', cover: 'clockhouse-lane-7', year: 2020, publisher: 'Lantern House', writer: 'Dan Whitlock', artist: 'Emi Tanaka', comics: 12, read: 0),
  (name: 'Dust & Dahlia', cover: 'dust-dahlia-5', year: 2022, publisher: 'Copperleaf', writer: 'Farid Nasser', artist: 'Greta Holm', comics: 5, read: 0),
  (name: 'Easy Gravity', cover: 'easy-gravity-4', year: 2024, publisher: 'Northwind', writer: 'Ben Okafor', artist: 'Hugo Alvarez', comics: 8, read: 3),
  (name: 'Ghost Tram', cover: 'ghost-tram-8', year: 2018, publisher: 'Red Kite', writer: 'Ada Moreno', artist: 'Greta Holm', comics: 24, read: 24),
  (name: 'Gravel & Honey', cover: 'gravel-honey-12', year: 2021, publisher: 'Lantern House', writer: 'Dan Whitlock', artist: 'Hugo Alvarez', comics: 12, read: 0),
  (name: 'Half-Moon Motel', cover: 'half-moon-motel-1', year: 2025, publisher: 'Red Kite', writer: 'Farid Nasser', artist: 'Emi Tanaka', comics: 4, read: 0),
  (name: 'Hollow Radio', cover: 'hollow-radio-5', year: 2017, publisher: 'Northwind', writer: 'Ben Okafor', artist: 'Greta Holm', comics: 10, read: 10),
  (name: 'Juniper Vale', cover: 'juniper-vale-1', year: 2024, publisher: 'Lantern House', writer: 'Dan Whitlock', artist: 'Emi Tanaka', comics: 7, read: 0),
  (name: 'Long Lantern', cover: 'long-lantern-1', year: 2022, publisher: 'Red Kite', writer: 'Ada Moreno', artist: 'Hugo Alvarez', comics: 6, read: 0),
  (name: 'Low Orbit Laundromat', cover: 'low-orbit-laundromat-1', year: 2025, publisher: 'Northwind', writer: 'Ben Okafor', artist: 'Emi Tanaka', comics: 3, read: 0),
  (name: 'Moth Season', cover: 'moth-season-4', year: 2023, publisher: 'Copperleaf', writer: 'Farid Nasser', artist: 'Greta Holm', comics: 8, read: 3),
  (name: 'Paper Falcon', cover: 'paper-falcon-9', year: 2016, publisher: 'Lantern House', writer: 'Dan Whitlock', artist: 'Hugo Alvarez', comics: 18, read: 8),
  (name: 'Red Kettle Row', cover: 'red-kettle-row-1', year: 2024, publisher: 'Red Kite', writer: 'Ada Moreno', artist: 'Emi Tanaka', comics: 5, read: 0),
  (name: 'Salt Cathedral', cover: 'salt-cathedral-5', year: 2020, publisher: 'Copperleaf', writer: 'Farid Nasser', artist: 'Hugo Alvarez', comics: 5, read: 5),
  (name: 'Tidewall', cover: 'tidewall-1', year: 2025, publisher: 'Northwind', writer: 'Ben Okafor', artist: 'Greta Holm', comics: 2, read: 0),
  (name: 'Velvet Comet', cover: 'velvet-comet-6', year: 2019, publisher: 'Red Kite', writer: 'Dan Whitlock', artist: 'Emi Tanaka', comics: 12, read: 5),
  (name: 'Zephyr Kid', cover: 'zephyr-kid-1', year: 2025, publisher: 'Copperleaf', writer: 'Ada Moreno', artist: 'Greta Holm', comics: 6, read: 0),
];
final zephyr = shelf.length - 1;

File coverOf(int s) => File('ios/SpinRackWidgets/Example/${shelf[s].cover}.png');

const _sea = Color(0xFF103C4A), _deep = Color(0xFF0B2A35), _sky = Color(0xFF7DB5E5);
const _gold = Color(0xFFF4B94A), _red = Color(0xFFE9553A), _paper = Color(0xFFF6ECD9);
const _night = Color(0xFF232239), _pink = Color(0xFFF3A6BB), _green = Color(0xFF9CC6A2);

const pageSize = Size(1000, 1540);

Future<Uint8List> _png(Size size, void Function(Canvas c) draw) async {
  final r = PictureRecorder();
  draw(Canvas(r));
  final image = await r.endRecording().toImage(size.width.round(), size.height.round());
  final data = await image.toByteData(format: ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

Future<Image> _read(File f) async =>
    (await (await instantiateImageCodec(await f.readAsBytes())).getNextFrame()).image;

/// Zephyr Kid's cover with the number of each comic.
Future<Uint8List> zephyrCover(int number) async {
  final image = await _read(coverOf(zephyr));
  const k = 3.0;
  return _png(Size(image.width * k, image.height * k), (c) {
    c.drawImageRect(image, Offset.zero & Size(image.width + 0.0, image.height + 0.0),
        Offset.zero & Size(image.width * k, image.height * k), _smooth);
    if (number == 1) return;
    c.drawRect(const Rect.fromLTWH(250, 414, 50, 44).scale(k), _fill(const Color(0xFF0F3D4C)));
    _words(c, '$number', const Offset(273, 437) * k, 27 * k, _paper);
  });
}

extension on Rect {
  Rect scale(double k) => Rect.fromLTRB(left * k, top * k, right * k, bottom * k);
}

final _smooth = Paint()..filterQuality = FilterQuality.high;
Paint _fill(Color c) => Paint()..color = c;
Paint _line(Color c, double w) => Paint()
  ..color = c
  ..style = PaintingStyle.stroke
  ..strokeWidth = w
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round;

Path _shape(List<(double, double)> p) =>
    Path()..addPolygon([for (final (x, y) in p) Offset(x, y)], true);

Paragraph _set(String s, double size, Color color, double width) {
  final b = ParagraphBuilder(ParagraphStyle(
      textAlign: TextAlign.center, fontFamily: 'Bangers', fontSize: size, height: 1.12))
    ..pushStyle(TextStyle(color: color, fontFamily: 'Bangers', fontSize: size, letterSpacing: size * .03))
    ..addText(s);
  return b.build()..layout(ParagraphConstraints(width: width));
}

/// Words round their middle.
void _words(Canvas c, String s, Offset at, double size, Color color, {double width = 900}) {
  final p = _set(s, size, color, width);
  c.drawParagraph(p, at - Offset(width / 2, p.height / 2));
}

/// What someone says: [tail] is where they are.
void _says(Canvas c, String s, Offset at, Offset tail, {double size = 40, double width = 300}) {
  final p = _set(s, size, _night, width);
  final box = Rect.fromCenter(center: at, width: p.longestLine + size * 2.1, height: p.height + size * 1.3);
  final to = (tail - at) / (tail - at).distance;
  final side = Offset(-to.dy, to.dx) * size * .42;
  final path = Path.combine(
      PathOperation.union,
      Path()..addRRect(RRect.fromRectAndRadius(box, Radius.circular(box.height * .48))),
      Path()..addPolygon([at + side, tail, at - side], true));
  c
    ..drawPath(path, _fill(const Color(0xFFFFFFFF)))
    ..drawPath(path, _line(_night, 6))
    ..drawParagraph(p, at - Offset(width / 2, p.height / 2));
}

void _tells(Canvas c, String s, Offset topLeft, {double size = 36}) {
  final p = _set(s, size, _night, 900);
  final box = topLeft & Size(p.longestLine + size * 1.2, p.height + size * .55);
  c
    ..drawRect(box, _fill(_gold))
    ..drawRect(box, _line(_night, 6))
    ..drawParagraph(p, box.center - Offset(450, p.height / 2));
}

void _panel(Canvas c, Rect r, Color sky, void Function(Canvas c) draw) {
  c
    ..save()
    ..clipRect(r)
    ..drawRect(r, _fill(sky));
  c.translate(r.left, r.top);
  draw(c);
  c
    ..restore()
    ..drawRect(r, _line(_night, 9));
}

void _kite(Canvas c, Offset at, double k, double turn, {Offset? held}) {
  if (held != null) {
    final end = at + Offset(math.sin(-turn), math.cos(turn)) * 88 * k;
    final mid = Offset.lerp(end, held, .5)! + Offset(0, (held - end).distance * .12);
    c.drawPath(
        Path()
          ..moveTo(end.dx, end.dy)
          ..quadraticBezierTo(mid.dx, mid.dy, held.dx, held.dy),
        _line(_paper, math.max(4, 5 * k)));
  }
  c
    ..save()
    ..translate(at.dx, at.dy)
    ..rotate(turn)
    ..scale(k)
    ..drawPath(_shape([(0, -72), (0, 0), (-56, 0)]), _fill(_gold))
    ..drawPath(_shape([(0, -72), (56, 0), (0, 0)]), _fill(_red))
    ..drawPath(_shape([(-56, 0), (0, 0), (0, 92)]), _fill(_paper))
    ..drawPath(_shape([(0, 0), (56, 0), (0, 92)]), _fill(_gold))
    ..drawPath(_shape([(0, -72), (56, 0), (0, 92), (-56, 0)]), _line(_night, 5))
    ..drawLine(const Offset(0, -72), const Offset(0, 92), _line(_night, 4))
    ..drawLine(const Offset(-56, 0), const Offset(56, 0), _line(_night, 4))
    ..restore();
}

/// The Kid: [at] is between the feet, [hand] what they hold on to.
void _kid(Canvas c, Offset at, double k, {Offset? hand, double lean = 0}) {
  final h = hand == null ? null : (hand - at) / k;
  c
    ..save()
    ..translate(at.dx, at.dy)
    ..scale(k);
  if (h != null) c.drawLine(const Offset(0, -96), h, _line(_pink, 15));
  c
    ..rotate(lean)
    ..drawLine(const Offset(-13, -44), const Offset(-20, 0), _line(_night, 17))
    ..drawLine(const Offset(13, -44), const Offset(22, -2), _line(_night, 17))
    ..drawPath(_shape([(-30, -38), (-22, -110), (22, -110), (30, -38)]), _fill(_red))
    ..drawLine(const Offset(-20, -98), const Offset(-44, -60), _line(_pink, 14))
    // The scarf flies behind.
    ..drawPath(
        Path()
          ..moveTo(-4, -116)
          ..quadraticBezierTo(-60, -136, -104, -104)
          ..quadraticBezierTo(-96, -92, -104, -78)
          ..quadraticBezierTo(-58, -106, -4, -98)
          ..close(),
        _fill(_gold))
    ..drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-26, -118, 52, 20), const Radius.circular(10)), _fill(_gold))
    ..drawCircle(const Offset(0, -150), 37, _fill(_pink))
    ..drawPath(
        Path()
          ..addArc(const Rect.fromLTWH(-41, -194, 82, 82), math.pi * .94, math.pi * 1.02)
          ..quadraticBezierTo(6, -178, -20, -146)
          ..close(),
        _fill(_night))
    ..drawCircle(const Offset(13, -148), 5.5, _fill(_night))
    ..drawArc(const Rect.fromLTWH(2, -142, 22, 16), .2, 2.4, false, _line(_night, 4))
    ..restore();
}

void _cloud(Canvas c, Offset at, double k, [Color color = _paper]) {
  for (final (x, y, r) in [(-70.0, 8.0, 34.0), (-22.0, -18.0, 52.0), (40.0, -6.0, 42.0), (84.0, 14.0, 28.0)]) {
    c.drawCircle(at + Offset(x, y) * k, r * k, _fill(color));
  }
  c.drawRRect(
      RRect.fromRectAndRadius(
          Rect.fromLTRB(at.dx - 104 * k, at.dy + 4 * k, at.dx + 112 * k, at.dy + 42 * k), Radius.circular(19 * k)),
      _fill(color));
}

void _hill(Canvas c, Rect r, Color color) => c.drawOval(r, _fill(color));

void _house(Canvas c, double x, double y, double w, double h, Color wall, Color roof) {
  c
    ..drawRect(Rect.fromLTWH(x, y - h, w, h), _fill(wall))
    ..drawPath(_shape([(x - w * .12, y - h), (x + w / 2, y - h - w * .55), (x + w * 1.12, y - h)]), _fill(roof));
  for (final (dx, dy) in [(.2, .25), (.6, .25), (.2, .6), (.6, .6)]) {
    c.drawRect(Rect.fromLTWH(x + w * dx, y - h + h * dy, w * .2, h * .18), _fill(_gold));
  }
}

void _town(Canvas c, double y, double width) {
  const walls = [_red, _sky, _pink, _paper, _green];
  var x = -20.0;
  for (var i = 0; x < width; i++) {
    final w = 92.0 + (i * 37) % 40;
    _house(c, x, y, w, 110.0 + (i * 53) % 80, walls[i % 5], i.isEven ? _night : _deep);
    x += w * 1.32;
  }
}

void _waves(Canvas c, double y, double width, double height) {
  for (final (i, color) in [_sky, _paper, _sea].indexed) {
    final p = Path()..moveTo(0, y + i * 46);
    for (var x = 0.0; x < width; x += 90) {
      p.quadraticBezierTo(x + 22, y + i * 46 - 26, x + 45, y + i * 46);
      p.quadraticBezierTo(x + 68, y + i * 46 + 26, x + 90, y + i * 46);
    }
    c.drawPath(p..lineTo(width + 90, height)..lineTo(0, height)..close(), _fill(color));
  }
}

void _lighthouse(Canvas c, Offset foot, double k) {
  c
    ..save()
    ..translate(foot.dx, foot.dy)
    ..scale(k)
    ..drawPath(_shape([(-9, -330), (-560, -470), (-560, -250)]), _fill(const Color(0x66F4B94A)))
    ..drawPath(_shape([(-62, 0), (-36, -290), (36, -290), (62, 0)]), _fill(_paper))
    ..drawPath(_shape([(-54, -90), (-47, -170), (47, -170), (54, -90)]), _fill(_red))
    ..drawRect(const Rect.fromLTWH(-34, -350, 68, 60), _fill(_gold))
    ..drawPath(_shape([(-50, -350), (0, -400), (50, -350)]), _fill(_night))
    ..drawRect(const Rect.fromLTWH(-50, -296, 100, 12), _fill(_night))
    ..restore();
}

/// Page [n] of Zephyr Kid, from 1; its cover is page 0.
Future<Uint8List> zephyrPage(int n) => _png(pageSize, (c) {
      c.drawRect(Offset.zero & pageSize, _fill(const Color(0xFFFFFCF4)));
      switch ((n - 1) % 4) {
        case 0:
          _panel(c, const Rect.fromLTWH(40, 40, 920, 560), _sky, (c) {
            c.drawCircle(const Offset(730, 150), 84, _fill(_gold));
            _cloud(c, const Offset(430, 190), .9);
            _hill(c, const Rect.fromLTWH(430, 350, 760, 520), _green);
            _town(c, 560, 420);
            _hill(c, const Rect.fromLTWH(-160, 430, 900, 460), _sea);
            _kid(c, const Offset(330, 450), 1.05);
            _tells(c, 'The wind came back on a Tuesday.', const Offset(24, 24));
          });
          _panel(c, const Rect.fromLTWH(40, 630, 445, 430), _gold, (c) {
            _kid(c, const Offset(215, 560), 2.0, hand: const Offset(345, 190));
            _says(c, 'At last!', const Offset(140, 82), const Offset(195, 165), size: 50);
          });
          _panel(c, const Rect.fromLTWH(515, 630, 445, 430), _night, (c) {
            _kite(c, const Offset(240, 190), 1.7, .32, held: const Offset(60, 440));
            _words(c, 'FWOOSH', const Offset(222, 388), 84, _red);
          });
          _panel(c, const Rect.fromLTWH(40, 1090, 920, 410), _red, (c) {
            for (var i = 0; i < 6; i++) {
              c.drawLine(Offset(60 + i * 130, 90 + (i * 71) % 220), Offset(230 + i * 130, 60 + (i * 71) % 220), _line(_gold, 7));
            }
            _hill(c, const Rect.fromLTWH(-100, 330, 1200, 300), _night);
            _kite(c, const Offset(800, 100), 1.05, .6, held: const Offset(500, 155));
            _kid(c, const Offset(420, 330), 1.15, hand: const Offset(500, 155), lean: .25);
            _says(c, 'Whoa, not so fast!', const Offset(190, 90), const Offset(365, 165), size: 42, width: 260);
          });
        case 1:
          _panel(c, const Rect.fromLTWH(40, 40, 560, 900), _sky, (c) {
            _cloud(c, const Offset(140, 330), 1.1);
            _cloud(c, const Offset(450, 560), .8);
            _kite(c, const Offset(330, 150), 1.5, -.15, held: const Offset(270, 420));
            _kid(c, const Offset(215, 610), 1.25, hand: const Offset(270, 420), lean: -.12);
            _town(c, 900, 560);
            _says(c, 'I can see my house!', const Offset(400, 690), const Offset(262, 470), size: 42, width: 230);
          });
          _panel(c, const Rect.fromLTWH(630, 40, 330, 435), _pink, (c) {
            _house(c, 60, 440, 210, 260, _paper, _red);
            _says(c, 'Be home by six!', const Offset(165, 82), const Offset(165, 240), size: 40, width: 220);
          });
          _panel(c, const Rect.fromLTWH(630, 505, 330, 435), _night, (c) {
            c.drawCircle(const Offset(165, 180), 96, _fill(_paper));
            _kite(c, const Offset(185, 150), .75, .3, held: const Offset(120, 290));
            _kid(c, const Offset(90, 380), .62, hand: const Offset(120, 290));
          });
          _panel(c, const Rect.fromLTWH(40, 970, 920, 530), _sea, (c) {
            c.drawCircle(const Offset(180, 170), 70, _fill(_gold));
            _lighthouse(c, const Offset(760, 450), 1.05);
            _waves(c, 400, 920, 530);
            _kite(c, const Offset(430, 130), .8, .4, held: const Offset(330, 240));
            _kid(c, const Offset(285, 345), .72, hand: const Offset(330, 240), lean: .15);
            _tells(c, 'But the wind had other plans.', const Offset(24, 24));
          });
        case 2:
          _panel(c, const Rect.fromLTWH(40, 40, 920, 480), _night, (c) {
            _lighthouse(c, const Offset(690, 560), 1.3);
            _kite(c, const Offset(250, 120), .95, .5, held: const Offset(160, 260));
            _kid(c, const Offset(100, 385), .85, hand: const Offset(160, 260));
            _says(c, 'Hello up there?', const Offset(430, 380), const Offset(650, 190), size: 44);
          });
          _panel(c, const Rect.fromLTWH(40, 550, 445, 500), _gold, (c) {
            _kid(c, const Offset(230, 640), 2.1);
            _says(c, 'I was just passing!', const Offset(225, 90), const Offset(240, 220), size: 46, width: 300);
          });
          _panel(c, const Rect.fromLTWH(515, 550, 445, 500), _sea, (c) {
            _lighthouse(c, const Offset(330, 700), 1.7);
            _says(c, 'Mind the lamp.', const Offset(170, 400), const Offset(300, 190), size: 44, width: 220);
          });
          _panel(c, const Rect.fromLTWH(40, 1080, 920, 420), _sky, (c) {
            _cloud(c, const Offset(200, 130), 1);
            _cloud(c, const Offset(720, 90), .7);
            _waves(c, 300, 920, 420);
            _kite(c, const Offset(560, 110), .95, .5, held: const Offset(440, 190));
            _kid(c, const Offset(385, 305), .8, hand: const Offset(440, 190), lean: .2);
          });
        default:
          _panel(c, const Rect.fromLTWH(40, 40, 920, 1060), _red, (c) {
            c.drawCircle(const Offset(460, 560), 330, _fill(_gold));
            _cloud(c, const Offset(170, 800), 1.3);
            _cloud(c, const Offset(770, 880), 1.5);
            _kite(c, const Offset(610, 240), 2.4, .3, held: const Offset(500, 590));
            _kid(c, const Offset(410, 900), 1.9, hand: const Offset(500, 590), lean: .1);
            _tells(c, 'There is always more sky.', const Offset(28, 28), size: 44);
          });
          _panel(c, const Rect.fromLTWH(40, 1130, 920, 370), _night, (c) {
            _town(c, 372, 920);
            _kite(c, const Offset(760, 90), .6, .4);
            _says(c, 'Six already?', const Offset(480, 84), const Offset(700, 120), size: 46);
          });
      }
    });
