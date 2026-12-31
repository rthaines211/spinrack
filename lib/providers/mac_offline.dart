import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/platform.dart';
import '../models/series.dart';
import '../services/mac_server.dart';
import '../widgets/shop_dialog.dart';
import 'mac_server_provider.dart';

/// The comics folder [path] is in, when that one is offline; null when it can be
/// read. A comics folder can be inside another one: the nearest counts.
String? offlineFolderOf(String path, List<MacFolder> folders) {
  MacFolder? home;
  for (final f in folders) {
    final root = f.path.endsWith('/') ? f.path : '${f.path}/';
    if ('$path/'.startsWith(root) &&
        f.path.length > (home?.path.length ?? 0)) {
      home = f;
    }
  }
  return home == null || home.online ? null : home.path;
}

/// This Mac's comics folders; empty elsewhere. The status comes again every few
/// seconds: this changes only when a folder does.
final macFoldersProvider = Provider<List<MacFolder>>((ref) {
  if (!isMac) return const [];
  final folders = ref.watch(macServerProvider.select((s) => [
        for (final f in s?.folders ?? const <MacFolder>[])
          '${f.online ? '+' : '-'}${f.path}',
      ].join('\u0000')));
  return [
    for (final f in folders.split('\u0000'))
      if (f.isNotEmpty) MacFolder(path: f.substring(1), online: f[0] == '+'),
  ];
});

/// The offline folder [issue] of [detail] is in, or null.
String? offlineFolderOfIssue(
        SeriesDetail detail, SeriesIssue issue, List<MacFolder> folders) =>
    offlineFolderOf(issue.libraryFolder ?? detail.folderPath, folders);

/// "/Volumes/NAS/Comics is offline.", or how many are with all their names.
String offlineLine(List<String> folders) => folders.length == 1
    ? '${folders.single} is offline.'
    : '${folders.length} comics folders are offline: ${folders.join(', ')}.';

/// What to do about it.
String connectLine(int folders) => folders == 1
    ? 'Connect its drive or network share to read these comics.'
    : 'Connect their drives or network shares to read these comics.';

/// Says why a comic in [folder] doesn't open.
Future<void> tellOffline(BuildContext context, String folder) => tellShop(
      context,
      title: "This comic's folder is offline",
      body: '$folder is on a drive or network share that is not connected. '
          'Connect it, then open the comic again.',
    );
