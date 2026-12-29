import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:comic_reader_app/config/scheme.dart';
import 'package:comic_reader_app/services/cover_color.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

/// The look D mockup's covers (public domain, and Pepper&Carrot, CC BY),
/// shrunk to 48×74 RGB one after another, and the mockup's own answers for
/// each: light Stripe, its text, dark Stripe, its text.
Map<String, (Uint8List, List<String>)> mockupCovers() {
  final answers = (jsonDecode(
          File('test/fixtures/cover_color.json').readAsStringSync()) as Map)
      .cast<String, dynamic>();
  final rgb = gzip.decode(
      File('test/fixtures/cover_color_pixels.gz').readAsBytesSync());
  const size = coverColorWidth * coverColorHeight;
  final out = <String, (Uint8List, List<String>)>{};
  var at = 0;
  for (final e in answers.entries) {
    final rgba = Uint8List(size * 4);
    for (var i = 0; i < size; i++) {
      rgba.setRange(i * 4, i * 4 + 3, rgb, at + i * 3);
      rgba[i * 4 + 3] = 255;
    }
    at += size * 3;
    out[e.key] = (rgba, (e.value as List).cast<String>());
  }
  return out;
}

String _hex(int argb) =>
    '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

Uint8List _flat(int r, int g, int b) {
  final out = Uint8List(coverColorWidth * coverColorHeight * 4);
  for (var i = 0; i < out.length; i += 4) {
    out.setAll(i, [r, g, b, 255]);
  }
  return out;
}

void main() {
  final covers = mockupCovers();

  test('gives the mockup\'s colors on the mockup\'s covers', () {
    expect(covers.length, 35);
    for (final MapEntry(key: name, value: (px, want)) in covers.entries) {
      final c = pickCoverColor(px);
      expect([_hex(c.light), _hex(c.onLight), _hex(c.dark), _hex(c.onDark)],
          want,
          reason: name);
    }
  });

  test('button text reads on every cover\'s color', () {
    void reads(String name, int fill, int text) => expect(
        Scheme.contrast(Color(fill), Color(text)), greaterThanOrEqualTo(4.5),
        reason: name);
    for (final MapEntry(key: name, value: (px, _)) in covers.entries) {
      final c = pickCoverColor(px);
      reads('$name light', c.light, c.onLight);
      reads('$name dark', c.dark, c.onDark);
    }
    reads('none', CoverColor.none.light, CoverColor.none.onLight);
    reads('none', CoverColor.none.dark, CoverColor.none.onDark);
  });

  test('text reads on flat covers of every hue and lightness', () {
    // 12 hues at 4 lightnesses: the corners real covers may land on.
    for (var h = 0; h < 360; h += 30) {
      for (final v in [.25, .5, .75, 1.0]) {
        final rgb = HSVColor.fromAHSV(1, h.toDouble(), .9, v).toColor();
        final c = pickCoverColor(_flat((rgb.r * 255).round(),
            (rgb.g * 255).round(), (rgb.b * 255).round()));
        expect(Scheme.contrast(Color(c.light), Color(c.onLight)),
            greaterThanOrEqualTo(4.5), reason: 'light $h $v');
        expect(Scheme.contrast(Color(c.dark), Color(c.onDark)),
            greaterThanOrEqualTo(4.5), reason: 'dark $h $v');
      }
    }
  });

  test('gray, white, black and empty covers fall back to shop yellow', () {
    expect(pickCoverColor(_flat(128, 128, 128)), CoverColor.none);
    expect(pickCoverColor(_flat(255, 255, 255)), CoverColor.none);
    expect(pickCoverColor(_flat(0, 0, 0)), CoverColor.none);
    expect(pickCoverColor(Uint8List(0)), CoverColor.none);
  });

  test('survives saving', () {
    final c = pickCoverColor(covers.values.first.$1);
    expect(CoverColor.fromJson(jsonDecode(jsonEncode(c))), c);
    expect(CoverColor.fromJson(['x']), isNull);
  });
}
