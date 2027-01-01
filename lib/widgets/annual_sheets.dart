import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/platform.dart';
import '../config/scheme.dart';
import '../config/shop_colors.dart';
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
import 'shop_parts.dart';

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
  final to = await pickSeries(context,
      title: 'Put it in a series',
      line: '${annual.name} then shows as annuals on that series’ page.',
      but: annual.id,
      like: annual.name,
      likely: {?annual.annualSuggestion?.id});
  if (to == null || !context.mounted) return;
  await putAnnualIn(context, (id: annual.id, name: annual.name),
      (id: to.id, name: to.name),
      onMoved: onMoved);
}

/// Asks for a series of the library [but] one: those named [like] it and the
/// [likely] ones come first.
Future<Series?> pickSeries(BuildContext context,
    {required String title,
    required String line,
    required String but,
    required String like,
    Set<String> likely = const {}}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  // Held while it loads: a stream nobody listens to is paused.
  final held = container.listen(mirrorLibraryProvider, (_, _) {});
  final List<MirrorSeries> library;
  try {
    library = await container.read(mirrorLibraryProvider.future);
  } catch (_) {
    return null;
  } finally {
    held.close();
  }
  if (!context.mounted) return null;
  final all = [
    for (final m in library)
      if (m.series.id != but) m.series,
  ];
  final base = _baseName(like);
  bool first(Series s) =>
      base.isNotEmpty && _baseName(s.name) == base || likely.contains(s.id);
  int byName(Series a, Series b) =>
      a.name.toLowerCase().compareTo(b.name.toLowerCase());
  final options = [
    ...all.where(first).toList()..sort(byName),
    ...all.where((s) => !first(s)).toList()..sort(byName),
  ];
  return _show<Series>(
    context,
    (context) => _PickList<Series>(
      title: title,
      line: line,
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
    if (isMac) {
      final c = ShopColors.watch(ref, context);
      return Padding(
        padding: padding,
        child: ShopCard(
          padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
          child: Row(children: [
            Icon(Icons.move_down_rounded, size: 16, color: c.t2),
            const SizedBox(width: 10),
            Expanded(
              child: Text('These look like annuals of ${to.name}.',
                  style: TextStyle(fontSize: 13, height: 1.35, color: c.tx)),
            ),
            const SizedBox(width: 12),
            ShopButton('Put them in ${to.name}', onPressed: put),
          ]),
        ),
      );
    }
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
  final out = await pickOneOf(context, detail.annualSeries,
      title: 'Annuals in ${detail.name}',
      line: '${isMac ? 'Click' : 'Tap'} one that doesn’t belong here to show '
          'it as its own series.',
      each: 'Show as its own series');
  if (out != null && context.mounted) {
    await takeAnnualOut(context, out, detail);
  }
}

/// Asks for one of [series], each with [each] under its name.
Future<SeriesRef?> pickOneOf(BuildContext context, List<SeriesRef> series,
        {required String title, required String line, required String each}) =>
    _show<SeriesRef>(
      context,
      (context) => _PickList<SeriesRef>(title: title, line: line, options: [
        for (final s in series) (value: s, name: s.name, line: each, on: false),
      ]),
    );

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

  /// In the look of LCS's other panels.
  Widget _mac(WidgetRef ref, List<_Option<T>> shown) {
    final c = ShopColors.watch(ref, context);
    Widget row(_Option<T> o) => Semantics(
          selected: o.on,
          child: Material(
            color: o.on ? c.well : Colors.transparent,
            borderRadius: BorderRadius.circular(7),
            child: InkWell(
              borderRadius: BorderRadius.circular(7),
              focusColor: c.accent.withValues(alpha: 0.25),
              onTap: () => Navigator.pop(context, o.value),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                child: Row(children: [
                  Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(o.name,
                              style: TextStyle(
                                  fontSize: 13,
                                  height: 1.3,
                                  fontWeight: FontWeight.w600,
                                  color: c.tx)),
                          if ((o.line ?? '').isNotEmpty)
                            Text(o.line!,
                                style: TextStyle(
                                    fontSize: 12.5, height: 1.3, color: c.t2)),
                        ]),
                  ),
                  if (o.on) Icon(Icons.check_rounded, size: 16, color: c.tx),
                ]),
              ),
            ),
          ),
        );
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 520),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ShopHeading(widget.title, size: 18),
            const SizedBox(height: 4),
            Text(widget.line,
                style: TextStyle(fontSize: 13, height: 1.4, color: c.t2)),
            const SizedBox(height: 12),
            if (widget.search) ...[
              SizedBox(
                height: grown(context, 30),
                child: ShopField(
                  controller: _query,
                  hint: 'Find a series',
                  icon: Icons.search_rounded,
                  autofocus: true,
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(height: 8),
            ],
            Flexible(
              child: shown.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text('No series has that in its name.',
                          style: TextStyle(fontSize: 13, color: c.t2)),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      itemCount: shown.length,
                      itemBuilder: (_, i) => row(shown[i]),
                    ),
            ),
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerRight,
              child: ShopButton('Cancel',
                  onPressed: () => Navigator.pop(context)),
            ),
          ],
        ),
      ),
    );
  }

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
    if (isMac) return Consumer(builder: (_, ref, _) => _mac(ref, shown));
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
