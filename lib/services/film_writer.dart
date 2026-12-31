import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/platform.dart';

/// Turns pictures into a video file: Apple's encoder through `YearFilm.swift`,
/// so nothing leaves the device. Tests give their own.
class FilmWriter {
  const FilmWriter();

  static const _channel = MethodChannel('app.comic_reader/film');

  Future<void> start(String path,
          {required int width, required int height, required int fps}) =>
      _channel.invokeMethod<void>('start',
          {'path': path, 'width': width, 'height': height, 'fps': fps});

  /// The next picture, as raw RGBA. Done when the encoder has taken it.
  Future<void> add(Uint8List rgba) => _channel.invokeMethod<void>('add', rgba);

  Future<void> finish() => _channel.invokeMethod<void>('finish');

  /// Stops, and leaves no file.
  Future<void> cancel() => _channel.invokeMethod<void>('cancel');
}

final filmWriterProvider = Provider<FilmWriter>((_) => const FilmWriter());

/// iPhone and iPad: Android has no writer yet.
bool get canMakeFilm => !isAndroid && !isMac;

/// Draws a film of [length] seconds with [paint] and writes it to [path].
/// [poster] is the moment its first picture shows, because that is the one
/// apps put on it before it plays. False when [stop] said so on the way.
Future<bool> makeFilm(
  FilmWriter writer, {
  required String path,
  required double length,
  required void Function(ui.Canvas canvas, ui.Size size, double t) paint,
  double poster = 0,
  int width = 1080,
  int height = 1920,
  int fps = 30,
  void Function(double done)? onProgress,
  bool Function()? stop,
}) async {
  final frames = (length * fps).round();
  await writer.start(path, width: width, height: height, fps: fps);
  try {
    for (var i = 0; i < frames; i++) {
      if (stop?.call() ?? false) {
        await writer.cancel();
        return false;
      }
      final recorder = ui.PictureRecorder();
      paint(ui.Canvas(recorder), ui.Size(width.toDouble(), height.toDouble()),
          i == 0 ? poster : i / fps);
      final picture = recorder.endRecording();
      final ui.Image image;
      try {
        image = await picture.toImage(width, height);
      } finally {
        picture.dispose();
      }
      final ByteData? bytes;
      try {
        bytes = await image.toByteData();
      } finally {
        image.dispose();
      }
      if (bytes == null) throw const FileSystemException('no picture');
      await writer.add(bytes.buffer.asUint8List());
      onProgress?.call((i + 1) / frames);
    }
    await writer.finish();
    return true;
  } catch (_) {
    await writer.cancel().catchError((_) {});
    rethrow;
  }
}
