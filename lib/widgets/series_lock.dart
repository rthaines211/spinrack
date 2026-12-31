import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/layout_breakpoint.dart';
import '../config/scheme.dart';
import '../models/series.dart';
import '../providers/library_provider.dart';
import '../providers/lock_provider.dart';
import '../providers/new_look_provider.dart';
import '../providers/private_reading_provider.dart';
import '../services/device_lock.dart';
import '../services/series_locks.dart';
import 'look_controls.dart';
import 'look_motion.dart';
import 'look_parts.dart';
import 'pro_sheet.dart';

/// [unlock] is "Face ID", "Touch ID" or "your passcode".
String locksArePro(String unlock, {bool one = false}) =>
    'Hide ${one ? 'this series' : 'series'} behind $unlock with Pro.';
const privateReadingIsPro = 'Read without saving history or stats, with Pro.';

String get _device => LayoutBreakpoint.deviceNoun;

void _say(ScaffoldMessengerState? messenger, String text) => messenger
  ?..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));

/// Shows the locked series, once Face ID (or the passcode) says yes. True when
/// they are showing.
Future<bool> openLocks(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final result = await ref
      .read(locksOpenProvider.notifier)
      .open('Show your locked series');
  if (result == UnlockResult.noPasscode) {
    _say(messenger,
        'This $_device has no passcode, so your locked series are open.');
  }
  return result != UnlockResult.no;
}

/// Whether a first lock can be made: Pro, and a device that can ask who is
/// there. Asks once, so nobody locks series away behind a Face ID that
/// doesn't work.
Future<bool> readyToLock(BuildContext context, WidgetRef ref,
    {bool one = false}) async {
  final unlock = ref.read(unlockNameProvider).value ?? 'Face ID';
  if (!requirePro(context, ref,
      reason: locksArePro(unlock, one: one), feature: ProFeature.locks)) {
    return false;
  }
  if (!ref.read(seriesLocksProvider).isEmpty) return true;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final result = await ref
      .read(locksOpenProvider.notifier)
      .ask('Lock series in SpinRack');
  if (result == UnlockResult.noPasscode) {
    _say(messenger,
        'Set a passcode on this $_device first, in its Settings app.');
  }
  return result == UnlockResult.ok;
}

/// Locks [series], or takes its lock off, from its menu.
Future<void> setSeriesLock(BuildContext context, WidgetRef ref, Series series,
    {required bool locked}) async {
  final navigator = Navigator.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  // The menu, and the tile it came from, can be gone once this is done.
  final container = ProviderScope.containerOf(context, listen: false);
  if (locked && !await readyToLock(context, ref, one: true)) return;
  HapticFeedback.mediumImpact();
  container.read(seriesLocksProvider.notifier).setLocked(series, locked);
  if (!locked) {
    _say(messenger, '${series.name} is no longer locked.');
    return;
  }
  // Its own page can't stay up once it is hidden.
  if (container.read(hiddenSeriesProvider).ids.contains(series.id) &&
      container.read(lockedPlacesProvider).showsAny({series.id})) {
    navigator.popUntil((r) => r.isFirst);
  }
  _say(messenger,
      '${series.name} is locked. Find it under Locked, at the top of the Library.');
}

/// "Lock with Face ID" or "Take the lock off", for a series' menu. Nothing
/// where series can't be locked.
class SeriesLockRow extends ConsumerWidget {
  final String seriesId;

  /// Closes the menu, then runs what it is given.
  final void Function(VoidCallback act) then;

  /// The page under the menu.
  final BuildContext page;
  final WidgetRef pageRef;

  /// In the menu of one issue, under Read privately: it says that it locks the
  /// whole series, and isn't there once that is locked.
  final bool fromIssue;
  const SeriesLockRow(
      {super.key,
      this.fromIssue = false,
      required this.seriesId,
      required this.then,
      required this.page,
      required this.pageRef});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!canLockSeries) return const SizedBox.shrink();
    final series = ref
        .watch(wholeLibraryProvider)
        .value
        ?.where((m) => m.series.id == seriesId)
        .firstOrNull
        ?.series;
    if (series == null) return const SizedBox.shrink();
    final locks = ref.watch(seriesLocksProvider);
    final locked = locks.covers(series);
    if (fromIssue && locked) return const SizedBox.shrink();
    final name = ref.watch(unlockNameProvider).value ?? 'Face ID';
    return LookRow(
      locked
          ? 'Take the lock off'
          : fromIssue
              ? 'Lock the whole series'
              : 'Lock with $name',
      icon: locked ? Icons.lock_open_rounded : Icons.lock_outline_rounded,
      subtitle: switch (locks.ruleFor(series)) {
        final rule? => 'Locked by your rule for ${rule.name}',
        null => fromIssue ? 'Hidden until you unlock it with $name' : null,
      },
      trailing: locked ? null : const ProTag(),
      onTap: () =>
          then(() => setSeriesLock(page, pageRef, series, locked: !locked)),
    );
  }
}

/// The Library's own way to the locked series, up with its other controls:
/// Face ID shows them in a section at the top, and a second tap hides them.
/// Not there until something is locked, so it is in nobody else's way.
class LockedButton extends ConsumerWidget {
  const LockedButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(lockedCountProvider) == 0) return const SizedBox.shrink();
    final open = ref.watch(locksOpenProvider);
    void tap() => open
        ? ref.read(locksOpenProvider.notifier).close()
        : openLocks(context, ref);
    final icon = open ? Icons.lock_open_rounded : Icons.lock_rounded;
    final says = open ? 'Hide locked series' : 'Show locked series';
    if (ref.watch(newLookProvider)) {
      return LookChip('Locked',
          icon: icon, semanticLabel: says, on: open, onTap: tap);
    }
    final s = context.scheme;
    return Semantics(
      container: true,
      button: true,
      label: says,
      excludeSemantics: true,
      onTap: tap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.selectionClick();
          tap();
        },
        child: Container(
          width: 32,
          height: 32,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: open ? s.tx : s.s1,
            shape: BoxShape.circle,
            border: Border.all(color: s.borderFaint, width: 0.5),
          ),
          child: Icon(icon, size: 15, color: open ? s.bg : s.t2),
        ),
      ),
    );
  }
}

/// Under the Library's Locked heading: when they hide again, or that none of
/// them is in this view.
class LockedLine extends ConsumerWidget {
  final bool none;
  const LockedLine({super.key, required this.none});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final minutes = ref.watch(lockDelayProvider);
    return LookEnter(
      from: const Offset(0, 8),
      child: Text(
        none
            ? 'None of your locked series are in this view.'
            : minutes == 0
                ? 'These hide when you leave SpinRack.'
                : 'These hide after $minutes minutes away.',
        textScaler:
            MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.6),
        style: TextStyle(fontSize: 14, height: 1.3, color: context.scheme.t2),
      ),
    );
  }
}

/// Around the whole app: closes the locks when the app is left, and covers a
/// locked comic or series that is open when that happens.
class LockKeeper extends ConsumerStatefulWidget {
  final GlobalKey<NavigatorState> navigator;
  final Widget child;
  const LockKeeper({super.key, required this.navigator, required this.child});

  @override
  ConsumerState<LockKeeper> createState() => _LockKeeperState();
}

class _LockKeeperState extends ConsumerState<LockKeeper> {
  AppLifecycleListener? _life;
  bool _covered = false;

  /// The app went to the background since it last came back.
  bool _left = false;
  late final ValueNotifier<int> _private;

  late final LockedPlaces _places;

  /// For [_tellCover], which a reader calls as it closes, with the app too.
  late final ProviderContainer _container;

  @override
  void initState() {
    super.initState();
    _container = ProviderScope.containerOf(context, listen: false);
    _private = ref.read(privateComicsProvider).onScreen
      ..addListener(_tellCover);
    _places = ref.read(lockedPlacesProvider)..addListener(_onLeave);
    if (!canLockSeries) return;
    _life = AppLifecycleListener(
      // Not onInactive: Face ID's own prompt, Control Center and Split View
      // make the app inactive while it stays on screen.
      onHide: () {
        _left = true;
        ref.read(locksOpenProvider.notifier).left();
      },
      onResume: _back,
    );
  }

  @override
  void dispose() {
    _life?.dispose();
    _private.removeListener(_tellCover);
    _places.removeListener(_onLeave);
    super.dispose();
  }

  /// The picture in the app switcher shows neither a locked series nor a comic
  /// being read privately.
  void _tellCover() {
    if (!canLockSeries) return;
    _container.read(deviceLockProvider).coverWhenLeft(
        _container.read(locksOpenProvider) || _covered || _private.value > 0);
  }

  Future<void> _back() async {
    // Face ID's prompt going away comes here too, and must not ask again.
    if (!_left) return;
    _left = false;
    ref.read(locksOpenProvider.notifier).returned();
    // Let what was hidden leave the screen before the cover comes off.
    await WidgetsBinding.instance.endOfFrame;
    await Future<void>.delayed(const Duration(milliseconds: 150));
    if (!mounted) return;
    await ref.read(deviceLockProvider).uncover();
    if (_covered && mounted) await _open();
  }

  void _onOpen(bool? was, bool open) {
    _tellCover();
    if (open) {
      if (_covered) setState(() => _covered = false);
      return;
    }
    if (was != true) return;
    // Not hiddenSeriesProvider: it also follows the locks, and can still give
    // its answer from while they were open, which is nothing.
    final hidden = HiddenSeries(
        ref.read(lockedSeriesIdsProvider), ref.read(seriesLocksProvider));
    if (hidden.isEmpty) return;
    if (ref.read(lockedPlacesProvider).showsAny(hidden.ids)) {
      setState(() => _covered = true);
    } else {
      // A menu or a sheet can be about a locked series.
      widget.navigator.currentState?.popUntil((r) => r is! PopupRoute);
    }
    final filter = ref.read(libraryFilterProvider);
    final names = ref.read(libraryFilterProvider.notifier);
    if (hidden.locksName(LockBy.publisher, filter.publisher)) {
      names.setPublisher(null);
    }
    if (hidden.locksName(LockBy.genre, filter.genre)) names.setGenre(null);
  }

  /// What was locked can close under the cover: a widget's tap opens another
  /// comic. Then there is nothing left to cover.
  void _onLeave() {
    if (!_covered) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_covered) return;
      if (_places.showsAny(ref.read(hiddenSeriesProvider).ids)) return;
      setState(() => _covered = false);
      _tellCover();
    });
  }

  Future<void> _open() =>
      ref.read(locksOpenProvider.notifier).open('Go on with this comic');

  void _leave() {
    widget.navigator.currentState?.popUntil((r) => r.isFirst);
    setState(() => _covered = false);
    _tellCover();
  }

  @override
  Widget build(BuildContext context) {
    if (!canLockSeries) return widget.child;
    ref.listen(locksOpenProvider, _onOpen);
    // Kept up to date while the locks are open too, when nothing else asks:
    // what a rule covers must be known the moment they close.
    ref.listen(lockedSeriesIdsProvider, (_, _) {});
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeFocus(
          excluding: _covered,
          child: ExcludeSemantics(excluding: _covered, child: widget.child),
        ),
        if (_covered)
          Positioned.fill(
              child: LockCover(onOpen: _open, onLeave: _leave)),
      ],
    );
  }
}

/// Over a locked comic or series, until Face ID says yes.
class LockCover extends ConsumerWidget {
  final VoidCallback onOpen, onLeave;
  const LockCover({super.key, required this.onOpen, required this.onLeave});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = ref.watch(unlockNameProvider).value ?? 'Face ID';
    return Material(
      color: context.scheme.bg,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.lock_rounded, size: 64, color: context.scheme.tx),
                  LookMessage(
                    title: 'Locked',
                    line: 'You left SpinRack with a locked series open.',
                    actions: [
                      LookButton(
                          label: 'Open with $name',
                          icon: Icons.lock_open_rounded,
                          colors: highlightStripe(ref),
                          onTap: onOpen),
                      LookPlainButton('Go to the Library', onTap: onLeave),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
