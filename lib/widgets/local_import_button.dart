import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/languages.dart';
import '../config/scheme.dart';
import '../providers/accent_provider.dart';
import '../config/app_theme.dart';
import '../providers/local_import_provider.dart';
import '../providers/lock_provider.dart';
import '../providers/mirror_provider.dart';
import '../providers/navigation_provider.dart';
import '../providers/new_look_provider.dart';
import '../services/local_import.dart' show LocalImportError, sampleComicId;
import '../models/server_source.dart';
import '../providers/source_provider.dart';
import 'desktop_series_detail.dart' show openSeriesIssue;
import 'focus_tap.dart';
import 'import_sheet.dart';
import 'look_controls.dart';
import 'look_parts.dart';

/// Opens the comic just imported, when the Library is what shows
/// (someone who went on to something else is left there) and its series isn't
/// locked away. False when it stays in the Library. [onClosed]: once the
/// person has left the comic.
Future<bool> _openImported(
    ProviderContainer container, NavigatorState navigator, String comicId,
    {VoidCallback? onClosed}) async {
  bool atLibrary() =>
      navigator.mounted &&
      !navigator.canPop() &&
      container.read(navigationProvider) == NavDestination.library;
  if (!atLibrary()) return false;
  final db = container.read(mirrorDbProvider);
  final seriesId = await db.seriesIdForComic(comicId);
  if (seriesId == null) return false;
  final detail = await db.watchSeriesDetail(seriesId).first;
  final issue = detail?.issues.where((i) => i.id == comicId).firstOrNull;
  if (detail == null ||
      issue == null ||
      !navigator.mounted ||
      !atLibrary() ||
      container.read(hiddenSeriesProvider).ids.contains(seriesId)) {
    return false;
  }
  openSeriesIssue(navigator.context, detail, issue,
          page: issue.status == 'completed' ? 0 : null)
      .then((_) => onClosed?.call())
      .ignore();
  return true;
}

/// Imports the comics opened with the app from Files, Mail or a share sheet.
/// One comic opens, also when it was here before; otherwise it says what
/// happened, as the import button does. Someone reading from a server gets a
/// way back to it.
Future<void> importOpened(
    ProviderContainer container, NavigatorState navigator) async {
  final messenger = ScaffoldMessenger.of(navigator.context);
  final look = container.read(newLookProvider);
  final before = container.read(activeSourceProvider);
  final fromServer =
      before.type != SourceType.local && before.baseUrl.isNotEmpty;
  final back = fromServer
      ? SnackBarAction(
          label: 'Back to server',
          onPressed: () =>
              container.read(activeSourceIdProvider.notifier).select(before.id))
      : null;
  final ImportReport? report;
  try {
    report = await container
        .read(localImportProvider.notifier)
        .pickAndImport(intoLocal: true, opened: true);
  } catch (_) {
    messenger.showSnackBar(
        const SnackBar(content: Text("Couldn't open that comic.")));
    return;
  }
  if (report == null) return;
  final only = report.outcomes.length == 1 && report.ended == null
      ? report.outcomes.single
      : null;
  final comicId = report.comicId;
  if (only != null &&
      comicId != null &&
      (only.problem == null ||
          only.problem == importProblem(LocalImportError.alreadyImported)) &&
      await _openImported(container, navigator, comicId, onClosed: () {
        if (back == null || !messenger.mounted) return;
        messenger.showSnackBar(SnackBar(
            duration: const Duration(seconds: 8),
            content: const Text('That comic is on this device, apart from '
                'your server.'),
            action: back));
      })) {
    return;
  }
  showImportReport(
      report, messenger, navigator.mounted ? navigator.context : null,
      look: look, action: back);
}

/// "Import comics" for the local source: picks files or a folder in Files,
/// imports the comics, and says what happened, or opens the comic when it was
/// just one. A tap while it runs offers to stop. [compact] is the Library
/// header's icon button.
class LocalImportButton extends ConsumerWidget {
  final bool compact;

  /// Look D, [compact]: with the word beside the icon, where there is room.
  final bool named;

  /// The one-step entry from onboarding, Servers and a server's Library: see
  /// [LocalImportNotifier.pickAndImport].
  final bool intoLocal;

  /// Look D, [intoLocal]: the page's main button.
  final bool main;
  const LocalImportButton(
      {super.key,
      this.main = false,
      this.compact = false,
      this.named = false,
      this.intoLocal = false});

  Future<void> _import(BuildContext context, WidgetRef ref) async {
    HapticFeedback.selectionClick();
    final messenger = ScaffoldMessenger.of(context);
    // From onboarding, switching to the local source swaps the app's home to
    // the shell mid-import, so this button is gone by the end: ask and report
    // on the navigator, which stays.
    final navigator = Navigator.of(context);
    final words = context.words;
    final container = ProviderScope.containerOf(context, listen: false);
    final import = ref.read(localImportProvider.notifier);
    final look = ref.read(newLookProvider);
    // Importing beside a server leaves it: say so, and offer the way back.
    final server = ref.read(activeSourceProvider);
    final fromServer = intoLocal &&
        server.type != SourceType.local &&
        server.baseUrl.isNotEmpty;
    final leaves = look && fromServer;
    final sources = ref.read(activeSourceIdProvider.notifier);
    final from = await showImportSheet(context, look: look, leaves: leaves);
    if (from == null) return;
    final ImportReport? report;
    try {
      report = await import.pickAndImport(
          intoLocal: intoLocal,
          folder: from == ImportFrom.folder,
          confirm: (folder) async =>
              navigator.mounted &&
              await confirmFolderImport(navigator.context, folder, look: look));
      // From Servers (a pushed screen): back to the shell, on the Library.
      if (intoLocal &&
          (report?.outcomes.isNotEmpty ?? false) &&
          navigator.mounted) {
        navigator.popUntil((r) => r.isFirst);
      }
    } catch (_) {
      messenger.showSnackBar(
          SnackBar(content: Text(words.importPickerFailed)));
      return;
    }
    if (report == null) return;
    // One comic, and nothing else to say: read it. From a server's Library the
    // way back is what matters, so that stays there.
    if (!fromServer &&
        report.outcomes.length == 1 &&
        report.outcomes.single.problem == null &&
        report.comicId != null &&
        report.alreadyHere == 0 &&
        report.ended == null &&
        report.unread.isEmpty &&
        await _openImported(
            container, navigator, report.comicId!)) {
      return;
    }
    showImportReport(
        report, messenger, navigator.mounted ? navigator.context : null,
        look: look,
        action: leaves
            ? SnackBarAction(
                label: words.backToServer,
                onPressed: () => sources.select(server.id))
            : null);
  }

  /// A tap while an import runs: a folder in a cloud can take a while.
  Future<void> _stop(BuildContext context, WidgetRef ref) async {
    final import = ref.read(localImportProvider.notifier);
    if (import.canStop &&
        await confirmStopImport(context, look: ref.read(newLookProvider))) {
      await import.stop();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(localImportProvider);
    final accent = ref.watch(accentProvider).value ?? AppTheme.accent;
    final busy = progress != null;
    final pdf = ref.watch(pdfImportProvider);
    final fetching = ref.watch(comicFetchingProvider);
    final words = context.words;
    final label = busy && pdf != null
        ? words.importPage(pdf.page, pdf.pages)
        : busy
            ? progress.total == 0
                ? words.importLooking
                : (fetching ? words.importDownloading : words.importRunning)(
                    progress.done + 1 > progress.total
                        ? progress.total
                        : progress.done + 1,
                    progress.total)
            : intoLocal && !compact
                ? words.importFromFiles
                : words.importComics;
    final onPressed = !busy
        ? () => _import(context, ref)
        : ref.read(localImportProvider.notifier).canStop
            ? () => _stop(context, ref)
            : null;
    if (compact && ref.watch(newLookProvider)) {
      if (!busy) {
        if (!named) {
          return LookIconButton(Icons.folder_open_rounded,
              label: label, onTap: onPressed);
        }
        return Semantics(
          container: true,
          button: true,
          label: label,
          onTap: onPressed,
          excludeSemantics: true,
          child: FocusTap(
            onTap: onPressed!,
            ring: context.scheme.tx,
            radius: 0,
            pressedColor: lookPressed(context),
            child: Container(
              constraints: const BoxConstraints(minHeight: 44),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.folder_open_rounded,
                    size: 25, color: context.scheme.tx),
                const SizedBox(width: 7),
                MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.35,
                  child: Text(words.importShort,
                      style: TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w700,
                          color: context.scheme.tx)),
                ),
              ]),
            ),
          ),
        );
      }
      return Semantics(
        container: true,
        button: onPressed != null,
        label: label,
        onTap: onPressed,
        excludeSemantics: true,
        child: Tooltip(
          message: label,
          child: FocusTap(
            onTap: () => onPressed?.call(),
            ring: context.scheme.tx,
            radius: 0,
            child: SizedBox.square(
              dimension: 44,
              child: Center(
                child: SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(
                        strokeWidth: 3,
                        color: context.scheme.tx,
                        value: pdf == null ? null : pdf.page / pdf.pages)),
              ),
            ),
          ),
        ),
      );
    }
    if (compact) {
      return IconButton(
        tooltip: label,
        visualDensity: VisualDensity.compact,
        onPressed: onPressed,
        icon: busy
            ? SizedBox.square(
                dimension: 18,
                // A PDF takes a while: the ring fills as its pages are drawn.
                child: CircularProgressIndicator(
                    strokeWidth: 2,
                    value: pdf == null ? null : pdf.page / pdf.pages))
            : Icon(Icons.add, color: accent),
      );
    }
    if (main && ref.watch(newLookProvider)) {
      return LookButton(
          label: label,
          colors: highlightStripe(ref),
          icon: Icons.folder_open_rounded,
          onTap: onPressed);
    }
    if (intoLocal && ref.watch(newLookProvider)) {
      return LookPlainButton(label,
          icon: Icons.folder_open_rounded, onTap: onPressed ?? () {});
    }
    if (intoLocal) {
      return OutlinedButton.icon(
        onPressed: onPressed,
        icon: Icon(Icons.folder_open, color: accent),
        label: Text(label, style: TextStyle(color: accent)),
      );
    }
    return FilledButton.icon(
      style: FilledButton.styleFrom(backgroundColor: accent),
      onPressed: onPressed,
      icon: const Icon(Icons.add),
      label: Text(label),
    );
  }
}

/// "Try a sample comic": imports the bundled Pepper&Carrot #1 into the local
/// source and opens it, with the Library behind it (see
/// [LocalImportNotifier.importSample]). Secondary to [LocalImportButton],
/// with the CC BY credit under it. Free, no Pro gate.
class SampleComicButton extends ConsumerWidget {
  const SampleComicButton({super.key});

  Future<void> _import(BuildContext context, WidgetRef ref) async {
    HapticFeedback.selectionClick();
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final words = context.words;
    final container = ProviderScope.containerOf(context, listen: false);
    final outcomes =
        await ref.read(localImportProvider.notifier).importSample();
    if (outcomes.isNotEmpty && navigator.mounted) {
      navigator.popUntil((r) => r.isFirst);
    }
    final problem = outcomes.firstOrNull?.problem;
    if (problem != null && problem != importProblem(LocalImportError.alreadyImported)) {
      messenger.showSnackBar(
          SnackBar(content: Text(words.sampleFailed)));
    } else if (outcomes.isNotEmpty) {
      await _openImported(container, navigator, sampleComicId);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final busy = ref.watch(localImportProvider) != null;
    if (ref.watch(newLookProvider)) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          LookWord(context.words.sampleTry,
              onTap: () => busy ? null : _import(context, ref)),
          Text(context.words.sampleCredit,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: context.scheme.t2)),
        ],
      );
    }
    final accent = ref.watch(accentProvider).value ?? AppTheme.accent;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextButton(
          onPressed: busy ? null : () => _import(context, ref),
          child: Text(context.words.sampleTry, style: TextStyle(color: accent)),
        ),
        Text(context.words.sampleCredit,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: context.scheme.t2)),
      ],
    );
  }
}
