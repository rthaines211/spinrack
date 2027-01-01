import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/scheme.dart';
import '../config/shop_colors.dart';
import '../providers/providers.dart';
import '../services/api_client.dart';
import '../services/api_error.dart';
import 'shop_dialog.dart';
import 'shop_parts.dart';

/// Whether LCS writes details into the comic files, and how far it is
/// (`GET /admin/writeback`).
class SavingState {
  final bool on, writable, keepsOriginals;

  /// Comics that will be, or are being, written; of [series] series.
  final int waiting, series;
  final int failed;

  /// Comics kept as they were, what they take, and the folders they are in.
  final int originals, originalBytes;
  final List<String> originalFolders;

  bool get writing => on && waiting > 0;

  const SavingState({
    this.on = false,
    this.writable = true,
    this.keepsOriginals = false,
    this.waiting = 0,
    this.series = 0,
    this.failed = 0,
    this.originals = 0,
    this.originalBytes = 0,
    this.originalFolders = const [],
  });

  factory SavingState.fromJson(Map state, Map originals) {
    final waits = state['waiting'] as Map? ?? const {};
    int n(Object? v) => (v as num?)?.toInt() ?? 0;
    return SavingState(
      on: state['enabled'] == true,
      writable: state['writable'] != false,
      keepsOriginals: state['keep_originals'] == true,
      waiting: n(waits['comics']),
      series: n(waits['series']),
      failed: n((state['counts'] as Map?)?['error']),
      originals: n(originals['comics']),
      originalBytes: n(originals['bytes']),
      originalFolders: [
        for (final f in originals['folders'] as List? ?? const []) '$f'
      ],
    );
  }
}

Future<SavingState> fetchSaving(ApiClient api) async {
  final (now, originals) = await (
    api.requestJson('GET', '/admin/writeback'),
    api.requestJson('GET', '/admin/writeback/originals'),
  ).wait;
  return SavingState.fromJson(now as Map, originals as Map);
}

final savingStateProvider =
    AsyncNotifierProvider.autoDispose<SavingStateNotifier, SavingState>(
        SavingStateNotifier.new,
        retry: (_, _) => null);

/// Asks again by itself while comics are being written, for as long as it's shown.
class SavingStateNotifier extends AsyncNotifier<SavingState> {
  static const every = Duration(seconds: 3);

  @override
  Future<SavingState> build() async {
    final api = ref.watch(apiClientProvider);
    Timer? again;
    var gone = false;
    ref.onDispose(() {
      gone = true;
      again?.cancel();
    });
    void askAgain() {
      if (!gone) again = Timer(every, ref.invalidateSelf);
    }

    final before = state.value;
    try {
      final s = await fetchSaving(api);
      if (s.writing) askAgain();
      return s;
    } catch (_) {
      // A moment without an answer doesn't end it: the last count would stay.
      if (before != null && before.writing) askAgain();
      rethrow;
    }
  }
}

/// Only whether it is on. Null until the server said so.
final savingOnProvider = FutureProvider.autoDispose<bool>((ref) async {
  final r = await ref
      .watch(apiClientProvider)
      .requestJson('GET', '/admin/writeback');
  return (r as Map)['enabled'] == true;
}, retry: (_, _) => null);

/// What a match leaves alone, for where one is picked: the files too, unless
/// details are saved in them.
String matchLeavesAlone(WidgetRef ref, {bool typed = false}) {
  final on = ref.watch(savingOnProvider).value;
  final rest = typed
      ? 'your place in each comic and details you typed in'
      : 'your place in each comic';
  return switch (on) {
    false when typed => "Your files, $rest don't change.",
    false => "Your files and $rest don't change.",
    _ => '${on == true ? 'The details are saved in your comic files too. ' : ''}'
        "Y${rest.substring(1)} ${typed ? "don't" : "doesn't"} change.",
  };
}

/// Turns saving on or off. [onlyNew] leaves the comics that wait as they are.
Future<void> setSaving(ApiClient api, bool on, {bool onlyNew = false}) =>
    api.requestJson('PUT', '/admin/writeback', body: {
      'enabled': on,
      // Always a copy first: this changes people's own files.
      if (on) 'keep_originals': true,
      if (onlyNew) 'only_new': true,
    });

String comicsCount(int n) => '$n ${n == 1 ? 'comic' : 'comics'}';

/// What someone chose in [askSaving].
enum SavingChoice { all, onlyNew }

/// Says what saving does, how many comics it changes at once and what that is
/// in one of them. Null on Cancel.
Future<SavingChoice?> askSaving(BuildContext context, SavingState state) =>
    showShopDialog<SavingChoice>(context,
        overWindow: true, builder: (_) => _SavingDialog(state));

class _SavingDialog extends StatelessWidget {
  final SavingState state;
  const _SavingDialog(this.state);

  @override
  Widget build(BuildContext context) {
    final n = state.waiting;
    final text = TextStyle(fontSize: 13, height: 1.45, color: context.scheme.t2);
    return AlertDialog(
      backgroundColor: context.scheme.s1,
      title: const Text('Save details in your comics?'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                  'This changes your comic files. LCS writes the title, writers, '
                  'date and other details into them, so other apps see them '
                  'too. A CBR, CB7 or CBT becomes a CBZ.',
                  style: text),
              const SizedBox(height: 8),
              Text(
                  'Each comic is first kept as it was, in a hidden folder beside '
                  'your comics. Those copies take as much room again.',
                  style: text),
              const SizedBox(height: 14),
              Text(
                n == 0
                    ? 'No comics have details waiting. LCS starts with your next '
                        'match or edit.'
                    : '${comicsCount(n)} in ${state.series} series '
                        '${n == 1 ? 'has' : 'have'} details waiting.',
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: context.scheme.tx),
              ),
              if (n > 0) const SavingPreview(),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        if (n > 0)
          TextButton(
              onPressed: () => Navigator.pop(context, SavingChoice.onlyNew),
              child: const Text('New Edits Only')),
        FilledButton(
            onPressed: () => Navigator.pop(context, SavingChoice.all),
            child: Text(n == 0 ? 'Turn On' : 'Save $n ${n == 1 ? 'Comic' : 'Comics'}')),
      ],
    );
  }
}

/// What would change inside one of the waiting comics, old and new. Next Comic
/// shows another.
class SavingPreview extends ConsumerStatefulWidget {
  const SavingPreview({super.key});

  @override
  ConsumerState<SavingPreview> createState() => _SavingPreviewState();
}

class _SavingPreviewState extends ConsumerState<SavingPreview> {
  List<Map>? _comics;
  int _at = 0;
  Map? _plan;
  String? _problem;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final api = ref.read(apiClientProvider);
    Map? plan;
    String? problem;
    try {
      _comics ??= [
        for (final c in (await api.requestJson(
                'GET', '/admin/writeback/waiting?limit=50') as Map)['items']
            as List)
          c as Map
      ];
      if (_comics!.isEmpty) return;
      final id = Uri.encodeComponent('${_comics![_at]['comic_id']}');
      plan = await api.requestJson('GET', '/admin/writeback/preview/$id') as Map;
    } catch (e) {
      debugPrint('saving preview: $e');
      problem = e is ApiException && e.statusCode == 409 ? apiErrorText(e) : null;
      problem ??= "Couldn't look inside this comic.";
    }
    if (mounted) {
      setState(() {
        _plan = plan;
        _problem = problem;
      });
    }
  }

  void _next() {
    setState(() {
      _at = (_at + 1) % _comics!.length;
      _plan = null;
      _problem = null;
    });
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    final small = TextStyle(fontSize: 12, height: 1.4, color: c.t2);
    final comics = _comics;
    final changes = _plan?['changes'] as List? ?? const [];
    final newName = _plan?['new_filename'] as String?;
    final kept = _plan?['kept'] as String?;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: DecoratedBox(
        decoration: BoxDecoration(
            border: Border.all(color: c.buttonBorder),
            borderRadius: BorderRadius.circular(8)),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Expanded(
                  child: Text(
                      comics == null || comics.isEmpty
                          ? 'Looking inside a comic…'
                          : '${comics[_at]['filename']}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: c.tx)),
                ),
                if ((comics?.length ?? 0) > 1) ...[
                  const SizedBox(width: 8),
                  ShopButton('Next Comic',
                      onPressed:
                          _plan == null && _problem == null ? null : _next),
                ],
              ]),
              const SizedBox(height: 6),
              if (_problem ?? kept case final said? when said.isNotEmpty)
                Text(said, style: small)
              else if (_plan == null)
                Text('Loading…', style: small)
              else if (changes.isEmpty)
                Text('It has these details already. Nothing changes.',
                    style: small)
              else
                for (final f in changes)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: MergeSemantics(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                              width: 96,
                              child: Text(savingFieldName('${f['field']}'),
                                  style: small)),
                          Expanded(
                            child: Text.rich(
                              TextSpan(children: [
                                if ('${f['old']}'.isEmpty)
                                  const TextSpan(text: 'empty')
                                else
                                  TextSpan(
                                      text: '${f['old']}',
                                      style: const TextStyle(
                                          decoration:
                                              TextDecoration.lineThrough)),
                                const TextSpan(text: '  →  '),
                                TextSpan(
                                    text: '${f['new']}',
                                    style: TextStyle(color: c.tx)),
                              ]),
                              semanticsLabel:
                                  '${'${f['old']}'.isEmpty ? 'empty' : 'was ${f['old']}'}, '
                                  'becomes ${f['new']}',
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: small,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              if (newName != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('The file becomes $newName.', style: small),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// ComicInfo.xml's own names, in the words LCS uses.
String savingFieldName(String field) => switch (field) {
      'Penciller' => 'Pencils',
      'Inker' => 'Inks',
      'Colorist' => 'Colors',
      'Letterer' => 'Letters',
      'CoverArtist' => 'Cover',
      'Editor' => 'Editor',
      'PageCount' => 'Pages',
      'LanguageISO' => 'Language',
      'StoryArc' => 'Story arc',
      _ => field,
    };
