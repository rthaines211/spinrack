import 'package:flutter/material.dart';
import '../providers/pro_provider.dart';
import '../providers/providers.dart';
import 'look_controls.dart' show lookTagged;
import 'pro_sheet.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:screen_brightness/screen_brightness.dart';
import '../config/app_theme.dart';
import '../config/flavor.dart' show offersBubbles;
import '../config/scheme.dart';
import '../models/reader_settings.dart';
import '../providers/accent_provider.dart';
import '../providers/rail_side_provider.dart';
import '../providers/zone_peek_provider.dart';
import '../config/layout_breakpoint.dart';
import '../config/platform.dart';
import '../services/page_transform_calculator.dart' show macFit;
import '../services/reader_intents.dart' show readerKeysHelp;
import 'focus_tap.dart';
import 'look_parts.dart' show LookHeading;
import 'look_theme.dart';
import 'menu_pop.dart';
import 'reader_settings_form.dart';

/// The "Aa" reader settings: a column of cards that the reader's [MenuPop]
/// pops out of the Aa button. The host supplies placement and scrolling.
class ReaderAaPanel extends ConsumerStatefulWidget {
  const ReaderAaPanel({
    super.key,
    required this.settings,
    required this.onChanged,
    this.comicId,
    this.wholePage,
    this.onWholePage,
    this.setBrightness,
    this.readBrightness,
    this.seriesOnly,
    this.onSeriesOnly,
  });

  final ReaderSettings settings;
  final ValueChanged<ReaderSettings> onChanged;

  /// The issue being read: without Pro, guided zoom works in one issue.
  final String? comicId;

  /// Whether the page on screen is shown whole although Panels is on. Null
  /// hides the switch: this page has no panel steps.
  final bool? wholePage;
  final ValueChanged<bool>? onWholePage;

  /// Injectable for tests; default to the `screen_brightness` plugin.
  final Future<void> Function(double)? setBrightness;
  final Future<double> Function()? readBrightness;

  /// Whether this series keeps its own reading direction; null shows no
  /// switch for it (the Mac, where it always does, and a book that says).
  final bool? seriesOnly;
  final ValueChanged<bool>? onSeriesOnly;

  @override
  ConsumerState<ReaderAaPanel> createState() => _ReaderAaPanelState();
}

class _ReaderAaPanelState extends ConsumerState<ReaderAaPanel> {
  // Local copy, so an edit shows before the save comes back.
  late ReaderSettings _s = widget.settings;

  /// Pro, or this is the free issue; otherwise opens the paywall.
  bool _zoomAllowed() {
    if (ref.read(proProvider)) return true;
    final id = widget.comicId;
    if (id != null && zoomTrialCovers(ref.read(sharedPrefsProvider), id)) {
      return true;
    }
    showProSheet(context,
        feature: ProFeature.zoom,
        reason: id == null ? 'Guided zoom is part of Pro.' : zoomTrialOver);
    return false;
  }

  /// Page curl: Pro, or this is the free curl issue; otherwise the paywall.
  bool _curlAllowed() {
    if (ref.read(proProvider)) return true;
    final id = widget.comicId;
    final prefs = ref.read(sharedPrefsProvider);
    // No curl runs in scroll mode: allow it while a free issue is left and
    // claim nothing; the reader claims one when page mode is used.
    if (id != null && _s.readingMode != 'page') {
      if (inCurlTrial(prefs, id) ||
          curlTrialIssues - (prefs.getStringList(curlTrialKey)?.length ?? 0) > 0) {
        return true;
      }
    } else if (id != null && curlTrialCovers(prefs, id)) {
      return true;
    }
    showProSheet(context,
        reason: curlTrialOver, feature: ProFeature.curl);
    return false;
  }

  double _brightness = 0.5;
  bool _more = false;

  @override
  void initState() {
    super.initState();
    _loadBrightness();
  }

  @override
  void didUpdateWidget(ReaderAaPanel old) {
    super.didUpdateWidget(old);
    // Only a new object is news: a rebuild before the save lands must not
    // wipe edits made since. ReaderSettings has no ==, hence identical.
    if (!identical(widget.settings, old.settings)) _s = widget.settings;
  }

  Future<void> _loadBrightness() async {
    try {
      final read =
          widget.readBrightness ?? () => ScreenBrightness.instance.current;
      final b = await read();
      if (mounted) setState(() => _brightness = b);
    } catch (_) {}
  }

  Future<void> _setBrightness(double v) async {
    setState(() => _brightness = v);
    try {
      await (widget.setBrightness ??
          ScreenBrightness.instance.setScreenBrightness)(v);
    } catch (_) {}
  }

  void _update(ReaderSettings next) {
    setState(() => _s = next);
    widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final look = lookOn(context);
    final accent = look
        ? ref.watch(highlightProvider)
        : ref.watch(accentProvider).value ?? AppTheme.accent;
    final gutter = ref.watch(isCustomSourceProvider);
    // Two pages on screen now (not the Mac, where the reader keeps zoom and
    // Two Pages from being on together).
    final twoUp = !isMac &&
        _s.pageLayout == 'double' &&
        _s.readingMode == 'page' &&
        LayoutBreakpoint.fitsTwoPages(context);

    Widget section(String title, Widget child, {Widget? tag}) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        lookTagged(
            look ? tag : null,
            Text(
            look ? title[0] + title.substring(1).toLowerCase() : title,
            style: look
                ? TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: context.scheme.tx)
                : context.sectionHeader)),
        SizedBox(height: look ? 6 : 8),
        child,
      ],
    );

    Widget seg(
      String title,
      List<String> labels,
      List<String> values,
      String selected,
      ReaderSettings? Function(String) apply, {
      Widget? tag,
    }) => section(
      title,
      tag: tag,
      SettingsSegControl(
        options: labels,
        values: values,
        selected: selected,
        accent: accent,
        onChanged: (v) {
          final next = apply(v);
          if (next != null) _update(next);
        },
      ),
    );

    const gap = SizedBox(height: 18);

    Widget card(List<Widget> children) => MenuPopCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: children,
      ),
    );
    const between = SizedBox(height: 8);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        card([
          if (look)
            MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.4,
                child: const LookHeading('Page view', fontSize: 29))
          else
          Text(
            'Reading',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              color: context.scheme.tx,
            ),
          ),
          const SizedBox(height: 12),
          seg(
            'FIT',
            isMac ? const ['Height', 'Width', 'Original'] : const ['Screen', 'Width', 'Height'],
            isMac
                ? const ['fitHeight', 'fitWidth', 'original']
                : const ['fitScreen', 'fitWidth', 'fitHeight'],
            // The fit in force: the Mac reads fitScreen as Height; elsewhere
            // a synced 'original' reads as Screen.
            macFit(_s.pageFit),
            (v) => _s.copyWith(pageFit: v),
          ),
          // Balloon data comes only from a Gutter server ([offersBubbles]);
          // panels are found on the device for other sources (not on Android
          // yet or macOS 13: no row there).
          if (offersZoom(gutter: gutter)) ...[
            gap,
            seg(
              'ZOOM',
              ['Off', 'Panels', if (offersBubbles(gutter: gutter)) 'Bubbles'],
              ['off', 'panels', if (offersBubbles(gutter: gutter)) 'bubbles'],
              // Two pages have no zoom steps, so what shows now is Off, and
              // turning zoom on goes to single pages.
              twoUp ? 'off' : _s.zoomMode,
              (v) => v == 'off' || _zoomAllowed()
                  ? _s.copyWith(zoomMode: v, pageLayout: twoUp && v != 'off' ? 'single' : null)
                  : null,
              tag: const ProTag(),
            ),
            if (widget.wholePage case final whole? when _s.zoomMode == 'panels' && !twoUp)
              SettingsToggleRow(
                label: 'Show this page whole',
                sub: 'For a page whose panels are wrong',
                value: whole,
                onChanged: (v) => widget.onWholePage?.call(v),
              ),
          ],
        ]),
        between,
        card([
          section(
            'BACKGROUND',
            SettingsSwatchRow(
              swatches: kThemeSwatches,
              selected: _s.theme == 'paper' ? 'white' : _s.theme, // legacy
              accent: accent,
              onChanged: (v) => _update(_s.copyWith(theme: v)),
            ),
          ),
          gap,
          section(
            'BRIGHTNESS',
            SettingsSliderRow(
              icon: Icons.wb_sunny_outlined,
              label: 'Brightness',
              value: _brightness,
              accent: accent,
              onChanged: _setBrightness,
            ),
          ),
        ]),
        between,
        card([
          Row(
            children: [
              Expanded(
                child: seg(
                  'MODE',
                  const ['Pages', 'Scroll'],
                  const ['page', 'scroll'],
                  _s.readingMode,
                  (v) => _s.copyWith(readingMode: v),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: seg(
                  'DIRECTION',
                  const ['LTR', 'RTL'],
                  const ['ltr', 'rtl'],
                  _s.readingDirection,
                  (v) => _s.copyWith(readingDirection: v),
                ),
              ),
            ],
          ),
          // Two pages side by side: not on a phone.
          if (LayoutBreakpoint.offersTwoPages(context) && _s.readingMode == 'page') ...[
            gap,
            seg(
              'PAGES',
              const ['Single', 'Two Pages'],
              const ['single', 'double'],
              _s.pageLayout,
              (v) => _s.copyWith(pageLayout: v),
            ),
            if (!isMac) ...[
              const SizedBox(height: 6),
              Text(
                'Two pages show when the ${LayoutBreakpoint.deviceNoun} is sideways.',
                style: TextStyle(fontSize: 13, color: context.scheme.t3),
              ),
            ],
          ],
          // Only once it matters: reading left to right, the menu stays short.
          if (widget.seriesOnly case final only?
              when _s.readingMode == 'page' &&
                  (only || _s.readingDirection == 'rtl')) ...[
            const SizedBox(height: 8),
            SettingsToggleRow(
              label: 'Direction just for this series',
              sub: 'Other series keep their own',
              value: only,
              onChanged: widget.onSeriesOnly,
            ),
          ],
        ]),
        between,
        card([
          _MoreRow(open: _more, onTap: () => setState(() => _more = !_more)),
          if (_more) ...[
            if (!isMac)
              SettingsGroup(
                title: 'Page tint',
                accent: accent,
                children: [
                  SettingsSegRow(
                    label: 'Easier on the eyes in the dark',
                    options: const ['Off', 'Warm', 'Night'],
                    values: const ['off', 'warm', 'night'],
                    selected: _s.pageTint,
                    accent: accent,
                    onChanged: (v) => _update(_s.copyWith(pageTint: v)),
                  ),
                ],
              ),
            SettingsGroup(
              title: 'Clean up',
              accent: accent,
              children: [
                SettingsToggleRow(
                  label: 'Crop borders',
                  sub: 'Cuts empty edges off scanned pages',
                  value: _s.cropBorders,
                  onChanged: (v) => _update(_s.copyWith(cropBorders: v)),
                ),
                SettingsToggleRow(
                  label: 'Sharpen soft scans',
                  sub: 'Leaves sharp pages as they are',
                  value: _s.sharpenPages,
                  onChanged: (v) => _update(_s.copyWith(sharpenPages: v)),
                ),
              ],
            ),
            ControlsGroup(settings: _s, onChanged: _update, accent: accent),
            if (_s.tapZoneLayout != 'disabled')
              SettingsGroup(
                title: 'Tap zones',
                accent: accent,
                children: [
                  SettingsToggleRow(
                    label: 'Show on open',
                    sub: 'Flash the zones when a comic opens',
                    value: ref.watch(zonePeekProvider),
                    onChanged: ref.read(zonePeekProvider.notifier).set,
                  ),
                ],
              ),
            // Device-local, not a ReaderSettings field: it's about this
            // iPad's grip, not the comic.
            if (LayoutBreakpoint.isTablet(context))
              SettingsGroup(
                title: 'Rail',
                accent: accent,
                children: [
                  SettingsSegRow(
                    label: 'Side',
                    options: const ['Left', 'Right'],
                    values: const ['left', 'right'],
                    selected: ref.watch(railSideProvider).name,
                    accent: accent,
                    onChanged: (v) => ref
                        .read(railSideProvider.notifier)
                        .select(RailSide.values.byName(v)),
                  ),
                ],
              ),
            SettingsGroup(
              title: 'Pages',
              accent: accent,
              children: [
                SettingsSegRow(
                  label: 'Page turn',
                  tag: const ProTag(text: 'Curl is Pro'),
                  options: const ['Slide', 'Curl', 'Fade', 'None'],
                  values: const ['slide', 'curl', 'fade', 'none'],
                  selected: _s.pageAnimation,
                  accent: accent,
                  onChanged: (v) {
                    if (v == 'curl' && !_curlAllowed()) return;
                    _update(_s.copyWith(pageAnimation: v));
                  },
                ),
                if (_s.pageAnimation == 'curl')
                  SettingsToggleRow(
                    label: 'Page sound',
                    value: _s.pageSound,
                    onChanged: (v) => _update(_s.copyWith(pageSound: v)),
                  ),
              ],
            ),
            if (!isMac && LayoutBreakpoint.isTablet(context))
              SettingsGroup(
                title: 'Keyboard',
                accent: accent,
                children: [for (final (what, keys) in readerKeysHelp) _KeysRow(what, keys)],
              ),
          ],
        ]),
      ],
    );
  }
}

/// What a keyboard does in the reader, and its keys.
class _KeysRow extends StatelessWidget {
  const _KeysRow(this.what, this.keys);

  final String what, keys;

  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: Padding(
          padding: EdgeInsets.symmetric(
              horizontal: lookOn(context) ? 0 : 16, vertical: 10),
          child: Row(children: [
            Expanded(
              child: Text(what,
                  style: TextStyle(fontSize: 15, color: context.scheme.tx)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(keys,
                  textAlign: TextAlign.end,
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: context.scheme.tx)),
            ),
          ]),
        ),
      );
}

class _MoreRow extends StatelessWidget {
  const _MoreRow({required this.open, required this.onTap});

  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final look = lookOn(context);
    return FocusTap(
      ring: context.scheme.tx,
      radius: look ? 0 : 9,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          children: [
            Flexible(
              flex: 3,
              child: Text(
                'More reader settings',
                style: TextStyle(
                    fontSize: look ? 16.5 : 15,
                    fontWeight: look ? FontWeight.w700 : null,
                    color: context.scheme.tx),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: Text(
                isMac
                    ? 'Clean up, tap zones, page turn…'
                    : 'Tint, clean up, page turn…',
                textAlign: TextAlign.end,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: context.scheme.t3),
              ),
            ),
            const SizedBox(width: 6),
            Icon(
              open ? Icons.expand_less : Icons.chevron_right,
              size: look ? 24 : 16,
              color: look ? context.scheme.tx : context.scheme.t2,
            ),
          ],
        ),
      ),
    );
  }
}
