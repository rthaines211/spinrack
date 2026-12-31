import 'dart:io';

import 'package:comic_reader_app/config/app_theme.dart';
import 'package:comic_reader_app/config/scheme.dart';
import 'package:comic_reader_app/config/server_url.dart';
import 'package:comic_reader_app/config/shop_colors.dart';
import 'package:flutter/material.dart';
import 'package:comic_reader_app/widgets/mac_actions.dart';
import 'package:flutter_test/flutter_test.dart';

/// The Mac's menu bar panel is Swift and keeps its own copy of the window's
/// colours and of the scan code. These are the values its own tests expect
/// (`macos/RunnerTests/MenuPanelTests.swift`).
void main() {
  String hex(Color c) =>
      '0x${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
  final palette = File('macos/Runner/ShopPalette.swift').readAsStringSync();
  final tests =
      File('macos/RunnerTests/MenuPanelTests.swift').readAsStringSync();

  test('the panel has the colours of the window', () {
    for (final scheme in [Scheme.macPaper, Scheme.macInk]) {
      List<(String, Color)> parts(Scheme s) {
        final c = ShopColors.of(s, AppTheme.accent);
        return [
          ('bg', c.bg),
          ('card', c.card),
          ('tx', c.tx),
          ('t2', c.t2),
          ('hair', c.hair),
          ('well', c.well),
          ('button', c.button),
          ('buttonBorder', c.buttonBorder),
          ('plank', c.plank),
          ('plankEdge', c.plankEdge),
          ('closedSign', c.closedSign),
        ];
      }

      // With Increase Contrast on, some of them are firmer.
      final firm = parts(scheme.firmed);
      for (final (i, (part, color)) in parts(scheme).indexed) {
        final (plain, firmer) = (hex(color), hex(firm[i].$2));
        final value =
            plain == firmer ? plain : 'firm ? $firmer : $plain';
        expect(palette, contains('$part = RGB($value)'),
            reason: '${scheme.dark ? 'dark' : 'light'} $part');
      }
    }
    for (final MapEntry(:key, :value) in AppTheme.accentPresets.entries) {
      final light = ShopColors.of(Scheme.macPaper, value);
      final dark = ShopColors.of(Scheme.macInk, value);
      expect(
          tests,
          contains('("$key", ${hex(light.sign)}, ${hex(dark.sign)}, '
              '${hex(dark.accent)}, ${hex(dark.onAccent)})'));
      expect(light.accent, light.sign);
      if (key == 'electric') continue; // the default
      expect(palette, contains('case "$key": return RGB(${hex(value)})'));
    }
  });

  test('SpinRack reads the code the panel makes', () {
    final code = RegExp(r'"(lcs://connect\?url=[^"]+)"').firstMatch(tests)![1]!;
    expect(scannedServer(code),
        (url: 'http://192.168.1.20:8081', password: 'a b+c&d%é', name: 'Sam’s Mac'));
  });

  test('both ask the same before Stop', () {
    for (final names in [['A'], ['A', 'B'], ['A', 'B', 'C']]) {
      expect(tests, contains('"${stopQuestion(names)}"'));
    }
  });
}
