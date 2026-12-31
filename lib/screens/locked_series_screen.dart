import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/layout_breakpoint.dart';
import '../config/scheme.dart';
import '../models/collection.dart';
import '../models/series.dart';
import '../models/server_source.dart';
import '../providers/collection_provider.dart';
import '../providers/connectivity_provider.dart';
import '../providers/lock_provider.dart';
import '../providers/source_provider.dart';
import '../services/device_lock.dart' show unlockNameProvider, yourPasscode;
import '../services/series_locks.dart';
import '../widgets/look_controls.dart';
import '../widgets/look_library.dart' show LookField, lookMargin;
import '../widgets/look_parts.dart';
import '../widgets/look_settings.dart' show LookGroup;
import '../widgets/look_stats.dart' show LookPageHead;
import '../widgets/series_lock.dart';

/// Why series can't be locked [by] this with [source]; null when they can.
/// Said on the page, so a rule that can't work is never a riddle.
String? lockRuleProblem(LockBy by, ServerSource source) =>
    switch ((by, source.type)) {
      (LockBy.publisher || LockBy.genre, final t) when t.isCloud =>
        '${t.label} knows files by name, not by publisher or genre. '
            'Lock its series one at a time.',
      (LockBy.collection, SourceType.custom) => null,
      (LockBy.collection, SourceType.komga || SourceType.kavita) =>
        "SpinRack can't see ${source.type.label}'s collections. "
            'Collections work with LCS.',
      (LockBy.collection, _) => 'Collections work with LCS only.',
      (_, SourceType.opds) =>
        'An OPDS catalog lists no publishers or genres. '
            'Lock its series one at a time.',
      (_, _) => null,
    };

/// What a rule can miss with [source]: said under the rules.
String lockRuleNote(ServerSource source) => switch (source.type) {
      SourceType.custom =>
        'A new series is locked once LCS knows its publisher and genres.',
      SourceType.local =>
        'Only a CBZ, CB7 or CBT that names its publisher or genres can match '
            'a rule. Lock CBR and PDF comics one at a time.',
      _ => 'A new series is locked as soon as it matches.',
    };

/// Settings > Locked series: the rules, the locked series, and how soon they
/// close. Its names show only after Face ID.
class LockedSeriesScreen extends ConsumerWidget {
  const LockedSeriesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final margin = lookMargin(context);
    final locks = ref.watch(seriesLocksProvider);
    final name = ref.watch(unlockNameProvider).value ?? 'Face ID';
    final shown = locks.isEmpty || ref.watch(locksOpenProvider);
    return Scaffold(
      backgroundColor: context.scheme.bg,
      body: ListView(
        padding:
            EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 28),
        children: [
          const LookPageHead('Locked series'),
          if (!shown)
            LookMessage(
              title: 'Locked',
              line: 'This page names your locked series.',
              actions: [
                LookButton(
                    label: 'Show with $name',
                    icon: Icons.lock_open_rounded,
                    colors: highlightStripe(ref),
                    onTap: () => openLocks(context, ref)),
              ],
            )
          else
            Align(
              alignment: Alignment.topLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(margin, 4, margin, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _Note('A locked series is hidden everywhere in SpinRack '
                          'until you unlock it with $name.'
                          // Already the passcode where there is no Face ID.
                          '${name == yourPasscode ? '' : ' If $name fails or '
                              'is off, this ${LayoutBreakpoint.deviceNoun}\'s '
                              'passcode works too.'}'),
                      const SizedBox(height: 20),
                      const _Rules(),
                      const _Locked(),
                      if (!locks.isEmpty)
                        LookGroup('Lock again', children: [
                          const SizedBox(height: 10),
                          LookSegments(
                            options: const [
                              (0, 'When I leave'),
                              (5, '5 minutes'),
                              (15, '15 minutes'),
                            ],
                            value: ref.watch(lockDelayProvider),
                            onChanged:
                                ref.read(lockDelayProvider.notifier).select,
                          ),
                        ]),
                      _Note('The lock is on this '
                          '${LayoutBreakpoint.deviceNoun} only. Your server '
                          'and your other devices still show these series.'),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  final String text;
  const _Note(this.text);

  @override
  Widget build(BuildContext context) => Text(text,
      style: TextStyle(fontSize: 15.5, height: 1.4, color: context.scheme.t2));
}

class _Rules extends ConsumerWidget {
  const _Rules();

  static String _kind(LockBy by) => switch (by) {
        LockBy.publisher => 'Publisher',
        LockBy.genre => 'Genre',
        LockBy.collection => 'Collection',
      };

  static IconData _icon(LockBy by) => switch (by) {
        LockBy.publisher => Icons.business_rounded,
        LockBy.genre => Icons.sell_outlined,
        LockBy.collection => Icons.bookmark_outline_rounded,
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final source = ref.watch(activeSourceProvider);
    final rules = ref.watch(seriesLocksProvider).rules;
    final locked = ref.watch(lockedSeriesProvider).value ?? const <Series>[];
    final online = ref.watch(connectivityProvider);
    return LookGroup('Rules', children: [
      for (final r in rules)
        LookRow(
          r.name,
          icon: _icon(r.by),
          subtitle: '${_kind(r.by)}, '
              '${locked.where(r.covers).length} series',
          trailing: LookWord('Remove',
              semanticLabel: 'Remove the rule for ${r.name}', onTap: () {
            HapticFeedback.mediumImpact();
            ref.read(seriesLocksProvider.notifier).removeRule(r);
          }),
          onTap: null,
        ),
      for (final by in LockBy.values)
        if (lockRuleProblem(by, source) ??
                (by == LockBy.collection && !online
                    ? 'Collections need your server. It has no answer now.'
                    : null)
            case final problem?)
          Semantics(
            enabled: false,
            child: Opacity(
              opacity: .6,
              child: LookRow('Lock by ${_kind(by).toLowerCase()}',
                  icon: _icon(by), subtitle: problem, onTap: null),
            ),
          )
        else
          LookRow('Lock a ${_kind(by).toLowerCase()}',
              icon: Icons.add_rounded,
              onTap: () => _add(context, ref, by)),
      const SizedBox(height: 10),
      if (LockBy.values.any((by) => lockRuleProblem(by, source) == null))
        _Note(lockRuleNote(source)),
    ]);
  }

  Future<void> _add(BuildContext context, WidgetRef ref, LockBy by) async {
    if (!await readyToLock(context, ref) || !context.mounted) return;
    final rule = await showLookSheet<LockRule>(
        context, (_) => _RuleSheet(by, 'Lock a ${_kind(by).toLowerCase()}'));
    if (rule == null || !context.mounted) return;
    HapticFeedback.mediumImpact();
    ref.read(seriesLocksProvider.notifier).addRule(rule);
  }
}

/// Everything a rule of one kind can name, with a search.
class _RuleSheet extends ConsumerStatefulWidget {
  final LockBy by;
  final String title;
  const _RuleSheet(this.by, this.title);

  @override
  ConsumerState<_RuleSheet> createState() => _RuleSheetState();
}

class _RuleSheetState extends ConsumerState<_RuleSheet> {
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final have = ref.watch(seriesLocksProvider).rules;
    final choices = ref.watch(lockChoicesProvider);
    final collections = widget.by == LockBy.collection
        ? ref.watch(collectionsProvider)
        : const AsyncData<List<Collection>>([]);
    final all = [
      for (final r in switch (widget.by) {
        LockBy.publisher => [
            for (final p in choices.value?.publishers ?? const <String>[])
              LockRule(LockBy.publisher, p),
          ],
        LockBy.genre => [
            for (final g in choices.value?.genres ?? const <String>[])
              LockRule(LockBy.genre, g),
          ],
        LockBy.collection => [
            for (final c in collections.value ?? const <Collection>[])
              LockRule(LockBy.collection, c.name,
                  collectionId: c.id, members: c.seriesIds.toSet()),
          ],
      })
        if (!have.any(r.sameAs)) r,
    ];
    final q = _query.text.trim().toLowerCase();
    final found = [
      for (final r in all)
        if (r.name.toLowerCase().contains(q)) r,
    ];
    final kind = widget.by.name;
    return LookSheet(
      title: widget.title,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (all.length > 8) ...[
            LookField(
                controller: _query,
                hint: 'Search',
                onChanged: (_) => setState(() {})),
            const SizedBox(height: 10),
          ],
          const LookRule(),
          for (final r in found)
            LookRow(r.name, onTap: () => Navigator.pop(context, r)),
          if (found.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: _Note(choices.isLoading || collections.isLoading
                  ? 'Looking.'
                  : collections.hasError
                      ? "Couldn't reach your server. Try again."
                      : q.isNotEmpty
                          ? 'No $kind called “${_query.text.trim()}”.'
                          : have.any((r) => r.by == widget.by)
                              ? 'Every $kind has a rule already.'
                              : 'No series here has a $kind yet.'),
            ),
        ],
      ),
    );
  }
}

class _Locked extends ConsumerWidget {
  const _Locked();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locks = ref.watch(seriesLocksProvider);
    final locked = ref.watch(lockedSeriesProvider).value;
    return LookGroup('Series', children: [
      for (final s in locked ?? const <Series>[])
        LookRow(
          s.name,
          subtitle: switch (locks.ruleFor(s)) {
            final rule? => 'By your rule for ${rule.name}',
            null => 'By hand',
          },
          trailing: LookWord('Unlock', semanticLabel: 'Unlock ${s.name}',
              onTap: () {
            HapticFeedback.mediumImpact();
            ref.read(seriesLocksProvider.notifier).setLocked(s, false);
          }),
          onTap: null,
        ),
      if (locked != null && locked.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: _Note(locks.isEmpty
              ? 'Nothing is locked. Hold a series in the Library to lock it, '
                  'or make a rule here.'
              : 'Nothing matches yet.'),
        )
      else ...[
        const SizedBox(height: 10),
        const _Note('To lock one more, hold it in the Library.'),
      ],
    ]);
  }
}
