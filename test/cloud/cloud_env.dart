import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:comic_reader_app/config/cloud_keys.dart';
import 'package:comic_reader_app/models/server_source.dart';
import 'package:comic_reader_app/providers/cache_providers.dart';
import 'package:comic_reader_app/providers/connectivity_provider.dart';
import 'package:comic_reader_app/providers/download_provider.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/pro_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/source_provider.dart';
import 'package:comic_reader_app/services/app_logger.dart';
import 'package:comic_reader_app/services/cloud/cloud_drive.dart';
import 'package:comic_reader_app/services/cloud/clouds.dart';
import 'package:comic_reader_app/services/download_manager.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:comic_reader_app/services/pdf_pages.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/pro_provider_test.dart' show FakeProStore;
import 'fake_cloud.dart';
import 'fake_google.dart';

/// A page a widget can really draw: [shade] tells pages apart.
Uint8List pagePng(int shade, {int width = 65, int height = 100}) {
  final i = img.Image(width: width, height: height);
  img.fill(i, color: img.ColorRgb8(shade, 80, 200 - shade ~/ 2));
  return Uint8List.fromList(img.encodePng(i, level: 1));
}

Uint8List comic(int pages, {int shade = 0, String? info}) => cbz({
  for (var i = 0; i < pages; i++) 'p${i + 1}.png': pagePng(shade + i * 9),
}, info: info);

class Online extends ConnectivityNotifier {
  Online([this.online = true]);
  final bool online;
  @override
  bool build() => online;
}

/// The app's own providers over a stand-in cloud and a scratch directory.
class CloudEnv {
  CloudEnv(this.box, this.docs, this.tokens, this.db, this.container);
  final FakeCloud box;
  final Directory docs;
  final MemoryTokens tokens;
  final MirrorDatabase db;
  final ProviderContainer container;

  ServerSource get source => container.read(activeSourceProvider);
}

Future<Directory> cloudDocs() async {
  final docs = await Directory.systemTemp.createTemp('cloud_');
  addTearDown(() async {
    Clouds.reset();
    cloudKeys = const {};
    // A cover may still be on its way to the disk.
    for (var i = 0; i < 5; i++) {
      try {
        if (docs.existsSync()) docs.deleteSync(recursive: true);
        return;
      } catch (_) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
  });
  return docs;
}

/// Signed in to [box] with [folder] as the library, or, with none, a first
/// launch with nothing set up.
Future<CloudEnv> cloudEnv(
  FakeCloud box, {
  String? folder = '/Comics',
  Directory? docs,
  bool online = true,
  bool pro = true,
  PdfPages pdf = const PdfPages(),
  List<ServerSource> others = const [],
  List<dynamic> overrides = const [],
}) async {
  docs ??= await cloudDocs();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  await AppLogger.init(logDirFactory: () async => null);
  cloudKeys = {box.type: box.key};
  final tokens = MemoryTokens();
  Clouds.reset();
  Clouds.client = box;
  Clouds.tokens = tokens;
  final sources = [...others];
  if (folder != null) {
    box.refresh = 'refresh0';
    tokens.kept['cloud1'] = 'refresh0';
    // No folders there: what is in this one was picked.
    if (box is FakeGoogle) box.pickedFolder = folder;
    sources.insert(
      0,
      ServerSource.cloud(
        id: 'cloud1',
        type: box.type,
        account: box.email,
        isDefault: true,
        folder: box.type.picksComics
            ? const CloudFolder(id: '', path: '').encode()
            : CloudFolder(id: box.folderId(folder), path: folder).encode(),
      ),
    );
  }
  SharedPreferences.setMockInitialValues({
    if (sources.isNotEmpty) ...{
      'server_sources': jsonEncode([for (final s in sources) s.toJson()]),
      'active_source_id': sources.first.id,
    },
    'tap_zone_onboarding_v2_shown': true,
    'bedtime_reminder_on': false,
  });
  FlutterSecureStorage.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final db = MirrorDatabase(NativeDatabase.memory());
  final container = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      sourceCredentialsProvider.overrideWithValue({
        for (final s in sources)
          s.id: (password: null, apiKey: null, catalogPath: s.catalogPath),
      }),
      docsDirProvider.overrideWith((_) async => docs!.path),
      mirrorDbProvider.overrideWithValue(db),
      connectivityProvider.overrideWith(() => Online(online)),
      if (!pro) proStoreProvider.overrideWithValue(FakeProStore()),
      downloadManagerProvider.overrideWith((ref) {
        final m = DownloadManager(
          baseDir: docs!.path,
          httpClient: box,
          pdf: pdf,
          cloudFile: cloudFileResolver(ref),
        );
        ref.onDispose(m.dispose);
        return m;
      }),
      ...overrides.cast(),
    ],
  );
  addTearDown(() async {
    container.dispose();
    await db.close();
  });
  await container.read(docsDirProvider.future);
  return CloudEnv(box, docs, tokens, db, container);
}
