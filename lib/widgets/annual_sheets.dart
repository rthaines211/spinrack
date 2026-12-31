import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/platform.dart';
import '../config/scheme.dart';
import '../models/series.dart';
import '../providers/connectivity_provider.dart';
import '../providers/mirror_provider.dart';
import '../providers/providers.dart';
import '../services/mirror/mirror_database.dart' show MirrorSeries;
import 'look_controls.dart';
import 'look_parts.dart';
import 'look_theme.dart';
import 'series_action_sheet.dart' show ProviderReader;
import 'shop_dialog.dart';

const _notSaved =
    "That didn't save. Check the connection to your server, then try again.";

/// The annual series [issue] comes from, when it can be taken out of [detail].
SeriesRef? annualSeriesOf(SeriesDetail detail, SeriesIssue issue) =>
    detail.annualSeries.where((a) => a.id == issue.annualSeriesId).firstOrNull;

/// "After #7": where [annual] is read in [detail] as things stand.
String readAfterLabel(SeriesDetail detail, SeriesIssue annual) {
  SeriesIssue? before;
  for (final i in detail.inReadingOrder) {
    if (i.id == annual.id) {
      return before == null
          ? 'Before the first issue'
          : 'After ${before.displayName}';
    }
    if (!i.annual) before = i;
  }
  return '';
}

/// Lets the user put an annual somewhere else in the reading order.
Future<void> chooseReadAfter(
    BuildContext context, SeriesDetail detail, SeriesIssue annual) async {
  final regular = detail.regular;
  final picked = annual.readAfter ?? '';
  final after = await _show<String>(
    context,
    (context) => _PickList<String>(
      title: 'When to read ${annual.displayName}',
      line: 'What Next opens while you read ${detail.name}.',
      options: [
        (
          value: '',
          name: 'When it came out',
          line: picked.isEmpty ? readAfterLabel(detail, annual) : null,
          on: picked.isEmpty,
        ),
        (
          value: SeriesIssue.atEnd,
          name: 'At the end',
          line: null,
          on: picked == SeriesIssue.atEnd,
        ),
        for (final i in regular)
          (
            value: i.id,
            name: 'After ${i.displayName}',
            line: null,
            on: picked == i.id,
          ),
      ],
    ),
  );
  if (after == null || after == picked || !context.mounted) return;
  final read = ProviderScope.containerOf(context, listen: false).read;
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    await read(apiClientProvider).setReadAfter(annual.id, after);
    await read(mirrorDbProvider).updateIssuePayloadLocal(
        annual.id, {'read_after': after.isEmpty ? null : after});
  } catch (_) {
    _say(messenger, _notSaved);
    return;
  }
  await _sync(read);
}

/// Picks the series [annual] belongs in, and puts it there. [onMoved] runs
/// once it has: the page of [annual] has nothing left to show.
Future<void> chooseAnnualParent(BuildContext context, SeriesDetail annual,
    {VoidCallback? onMoved}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  // Held while it loads: a stream nobody listens to is paused.
  final held = container.listen(mirrorLibraryProvider, (_, _) {});
  final List<MirrorSeries> library;
  try {
    library = await container.read(mirrorLibraryProvider.future);
  } catch (_) {
    return;
  } finally {
    held.close();
  }
  if (!context.mounted) return;
  final all = [
    for (final m in library)
      if (m.series.id != annual.id) m.series,
  ];
  final base = _baseName(annual.name);
  bool likely(Series s) {
    final name = _baseName(s.name);
    return base.isNotEmpty && name == base ||
        s.id == annual.annualSuggestion?.id;
  }

  int byName(Series a, Series b) =>
      a.name.toLowerCase().compareTo(b.name.toLowerCase());
  final options = [
    ...all.where(likely).toList()..sort(byName),
    ...all.where((s) => !likely(s)).toList()..sort(byName),
  ];
  final to = await _show<Series>(
    context,
    (context) => _PickList<Series>(
      title: 'Put it in a series',
      line: '${annual.name} then shows as annuals on that series’ page.',
      search: options.length > 12,
      options: [
        for (final s in options)
          (
            value: s,
            name: s.name,
            line: [
              if (s.startYear ?? s.year case final year?) '$year',
              if ((s.publisher ?? '').isNotEmpty) s.publisher!,
            ].join(', '),
            on: false,
          ),
      ],
    ),
  );
  if (to == null || !context.mounted) return;
  await putAnnualIn(context, (id: annual.id, name: annual.name),
      (id: to.id, name: to.name),
      onMoved: onMoved);
}

/// "batman" for "Batman (2016)", "Batman Annual (2017)" and "Batman Annuals".
String _baseName(String name) => name
    .toLowerCase()
    .replaceAll(RegExp(r'\([^)]*\)|\bannuals?\b|\b(?:19|20)\d\d\b'), ' ')
    .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
    .trim();

/// Shows [annual] in the series [to], and offers Undo.
Future<void> putAnnualIn(BuildContext context, SeriesRef annual, SeriesRef to,
        {VoidCallback? onMoved}) =>
    _move(context, annual, to: to.id, undoTo: null,
        done: '${annual.name} is now in ${to.name}.', onMoved: onMoved);

/// Shows [annual] as a series of its own again, out of [from].
Future<void> takeAnnualOut(
        BuildContext context, SeriesRef annual, SeriesDetail from) =>
    _move(context, annual, to: null, undoTo: from.id,
        done: '${annual.name} is its own series now.');

Future<void> _move(BuildContext context, SeriesRef annual,
    {required String? to,
    required String? undoTo,
    required String done,
    VoidCallback? onMoved}) async {
  // Both outlive the page this started on.
  final read = ProviderScope.containerOf(context, listen: false).read;
  final messenger = ScaffoldMessenger.maybeOf(context);
  Future<bool> put(String? parent) async {
    try {
      await read(apiClientProvider).setAnnualOf(annual.id, parent);
      return true;
    } catch (_) {
      _say(messenger, _notSaved);
      return false;
    }
  }

  if (!await put(to)) return;
  if (context.mounted) onMoved?.call();
  _say(messenger, done, undo: () async {
    if (await put(undoTo)) await _sync(read);
  });
  await _sync(read);
}

void _say(ScaffoldMessengerState? messenger, String text,
        {VoidCallback? undo}) =>
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(text),
        // With a button Flutter keeps it until it's clicked.
        persist: isMac ? false : null,
        duration: Duration(seconds: undo == null ? 4 : 8),
        action: undo == null
            ? null
            : SnackBarAction(label: 'Undo', onPressed: undo),
      ));

Future<void> _sync(ProviderReader read) async {
  try {
    await read(syncEngineProvider)?.sync();
  } catch (_) {}
}

/// On the page of annuals LCS wasn't sure about: the series they likely
/// belong to, one tap away. Nothing on any other page.
class AnnualSuggestion extends ConsumerWidget {
  final SeriesDetail detail;
  final VoidCallback? onMoved;
  final EdgeInsets padding;
  const AnnualSuggestion(this.detail,
      {super.key, this.onMoved, this.padding = EdgeInsets.zero});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final to = detail.annualSuggestion;
    if (to == null ||
        !ref.watch(isCustomSourceProvider) ||
        !ref.watch(connectivityProvider)) {
      return const SizedBox.shrink();
    }
    void put() => putAnnualIn(
        context, (id: detail.id, name: detail.name), to,
        onMoved: onMoved);
    return Padding(
      padding: padding,
      child: lookOn(context)
          ? Align(
              alignment: Alignment.centerLeft,
              child: LookTag(
                  'These look like annuals of ${to.name}. Tap to put them there.',
                  icon: Icons.move_down_rounded, onTap: put))
          : Row(children: [
              Icon(Icons.move_down_rounded, size: 18, color: context.scheme.t2),
              const SizedBox(width: 8),
              Expanded(
                child: Text('These look like annuals of ${to.name}.',
                    style: TextStyle(fontSize: 14, color: context.scheme.tx)),
              ),
              TextButton(onPressed: put, child: Text('Put them in ${to.name}')),
            ]),
    );
  }
}

/// The annual series shown in [detail], each of which can be taken out.
Future<void> showAnnualSeries(BuildContext context, SeriesDetail detail) async {
  final out = await _show<SeriesRef>(
    context,
    (context) => _PickList<SeriesRef>(
      title: 'Annuals in ${detail.name}',
      line: 'Tap one that doesn’t belong here to show it as its own series.',
      options: [
        for (final a in detail.annualSeries)
          (value: a, name: a.name, line: 'Show as its own series', on: false),
      ],
    ),
  );
  if (out != null && context.mounted) {
    await takeAnnualOut(context, out, detail);
  }
}

Future<T?> _show<T>(BuildContext context, WidgetBuilder builder) => isMac
    ? showShopPanel<T>(context, child: Builder(builder: builder))
    : showAppSheet<T>(context, builder,
        color: context.scheme.s2,
        shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(16))));

typedef _Option<T> = ({T value, String name, String? line, bool on});

/// A list to pick one thing from, in whichever look is on.
class _PickList<T> extends StatefulWidget {
  final String title, line;
  final List<_Option<T>> options;
  final bool search;
  const _PickList(
      {required this.title,
      required this.line,
      required this.options,
      this.search = false});

  @override
  State<_PickList<T>> createState() => _PickListState<T>();
}

class _PickListState<T> extends State<_PickList<T>> {
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final look = lookOn(context), s = context.scheme;
    final q = _query.text.trim().toLowerCase();
    final shown = [
      for (final o in widget.options)
        if (o.name.toLowerCase().contains(q)) o,
    ];
    Widget row(_Option<T> o) {
      void pick() => Navigator.pop(context, o.value);
      final line = (o.line ?? '').isEmpty ? null : o.line;
      return look
          ? LookRow(o.name,
              subtitle: line,
              selected: o.on,
              trailing: o.on ? const Icon(Icons.check_rounded) : null,
              onTap: pick)
          : ListTile(
              title: Text(o.name, style: TextStyle(color: s.tx)),
              subtitle: line == null
                  ? null
                  : Text(line, style: TextStyle(color: s.t2)),
              selected: o.on,
              trailing:
                  o.on ? Icon(Icons.check_rounded, color: s.tx) : null,
              onTap: pick);
    }

    final list = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.search)
          Padding(
            padding: EdgeInsets.fromLTRB(look ? 20 : 16, 6, look ? 20 : 16, 8),
            child: TextField(
              controller: _query,
              autocorrect: false,
              style: TextStyle(fontSize: 17, color: s.tx),
              decoration: InputDecoration(
                  hintText: 'Find a series',
                  prefixIcon: Icon(Icons.search_rounded, color: s.t2)),
              onChanged: (_) => setState(() {}),
            ),
          ),
        Flexible(
          child: ListView.builder(
            shrinkWrap: true,
            padding: EdgeInsets.fromLTRB(
                look ? 20 : 0,
                0,
                look ? 20 : 0,
                MediaQuery.paddingOf(context).bottom + 14),
            itemCount: shown.length,
            itemBuilder: (_, i) => row(shown[i]),
          ),
        ),
      ],
    );
    if (look) {
      return LookSheet(
          title: widget.title,
          subtitle: widget.line,
          scrolls: true,
          child: list);
    }
    return ConstrainedBox(
      constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .8),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(widget.title,
                      style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: s.tx)),
                  const SizedBox(height: 3),
                  Text(widget.line,
                      style: TextStyle(fontSize: 14, color: s.t2)),
                ],
              ),
            ),
            Flexible(child: list),
          ],
        ),
      ),
    );
  }
}
