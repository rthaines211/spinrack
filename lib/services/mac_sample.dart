import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../config/platform.dart';
import '../providers/local_import_provider.dart' show sampleComicAsset;
import 'local_import.dart' show sampleComicFile;

/// Puts the bundled sample comic in a comics folder of its own, in LCS's data,
/// and gives that folder's path, for someone whose comics aren't at hand. Show
/// `sampleComicCredit` where it is offered. Tests override it.
final macSampleProvider =
    Provider<Future<String> Function()>((_) => writeMacSample);

/// The folder's name in the list of comics folders.
const macSampleFolder = 'Sample Comic';

Future<String> writeMacSample() async {
  final root = p.join((await appDataDirectory()).path, macSampleFolder);
  // In a folder of its series, as a library has it.
  final file = File(p.join(root, 'Pepper&Carrot', sampleComicFile));
  final data = await rootBundle.load(sampleComicAsset);
  if (await file.exists() && await file.length() == data.lengthInBytes) {
    return root;
  }
  await file.parent.create(recursive: true);
  // Whole or not at all: the server may be looking.
  final part = File('${file.path}.part');
  await part.writeAsBytes(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
  await part.rename(file.path);
  return root;
}
