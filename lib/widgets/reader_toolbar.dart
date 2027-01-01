// lib/widgets/reader_toolbar.dart
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../config/app_theme.dart';
import '../config/comic_style.dart';
import '../config/layout_breakpoint.dart';
import '../config/platform.dart';
import '../config/reading_estimate.dart';
import '../providers/reading_pace_provider.dart';
import '../config/scheme.dart';
import '../config/shop_colors.dart';
import '../services/sleep_timer.dart';
import 'claude_panel.dart';
import 'focus_tap.dart';
import 'icon_swap.dart';
import 'liquid_glass.dart';
import 'look_motion.dart';
import 'look_reader.dart';
import 'look_theme.dart';
import 'reader_more_menu.dart' show MoreItem;

/// Slim glass top bar: back, title + sub-line, moon, bookmark, Aa, more.
///
/// With [rail] (iPad) the same controls stack in a vertical rail on one
/// edge and the title becomes a tag in the opposite top corner; place it with
/// `Positioned.fill` (the empty space between them lets taps through).
class ReaderTopBar extends ConsumerWidget {
  final String title;

  /// The end of [title] that look D never cuts: "#80".
  final String issue;

  /// Issue title or current chapter; shown uppercased before the time left.
  final String? subtitleLead;

  /// Reading privately: marked beside the title.
  final bool private;

  /// Pages after the current one; the time left comes from [formatMinutesLeft].
  final int pagesLeft;
  final bool isBookmarked;

  /// Whether the Aa panel / more menu is showing, so its button lights up.
  final bool isSettingsOpen;
  final bool isMoreOpen;
  final VoidCallback onClose;
  final VoidCallback onBookmark;
  final VoidCallback onSettings;

  /// On the Aa button, so the reader can find where its menu pops from.
  final Key? settingsKey;
  final VoidCallback onMore;

  /// Mac: whether the app fills the screen; null leaves the button out.
  final bool? fullScreen;
  final VoidCallback? onFullScreen;

  /// When set, these replace the More button, one bar button each.
  final List<MoreItem>? inlineMore;
  final VoidCallback? onTitleTap;

  /// Sleep-timer time left (null = off), re-read while mounted. The moon is
  /// hidden when [onSleepTimer] is null.
  final Duration? Function()? sleepRemaining;
  final VoidCallback? onSleepTimer;

  /// Claude panel state; the button shows on the rail only, when
  /// [onClaude] is set.
  final ClaudePanelMode claudeMode;
  final VoidCallback? onClaude;
  final Color accent;
  final bool rail;

  /// Rail on the left edge (title tag then goes top-right).
  final bool railOnLeft;

  /// Look D: the rail's parts slide in with this, each from its own edge.
  final Animation<double>? entrance;

  const ReaderTopBar({
    super.key,
    required this.title,
    this.issue = '',
    this.subtitleLead,
    this.private = false,
    required this.pagesLeft,
    required this.isBookmarked,
    required this.isSettingsOpen,
    required this.isMoreOpen,
    required this.onClose,
    required this.onBookmark,
    required this.onSettings,
    this.settingsKey,
    required this.onMore,
    this.fullScreen,
    this.onFullScreen,
    this.inlineMore,
    this.onTitleTap,
    this.sleepRemaining,
    this.onSleepTimer,
    this.claudeMode = ClaudePanelMode.off,
    this.onClaude,
    this.accent = AppTheme.accent,
    this.rail = false,
    this.railOnLeft = false,
    this.entrance,
  });

  /// Rail glass sits [railMargin] in from the edge, [railWidth] wide;
  /// popovers anchor against it.
  static const double railMargin = 16;

  /// Rail top below the safe area: about three inches down, nearer the
  /// thumb.
  static const double railTop = 208;
  static const double railWidth = 60;

  /// The Mac's bar, over the whole width of the window.
  static const double macHeight = 44;

  String _subtitle(double secondsPerPage) {
    final parts = [
      if (private) 'Private',
      subtitleLead?.trim() ?? '',
      // Empty at 0 pages.
      formatMinutesLeft(pagesLeft, secondsPerPage: secondsPerPage),
    ].where((p) => p.isNotEmpty);
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => isMac
      ? _macBar(context, ref)
      : LookChrome(builder: (context) => _build(context, ref));

  Widget _macBar(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    final more = _subtitle(ref.watch(readingPaceProvider));
    Widget button(String key, String label, IconData icon, VoidCallback onTap,
            {Color? color, Color? fill, String? text}) =>
        _ActionButton(
            key: Key('reader.$key'),
            label: label,
            icon: icon,
            text: text,
            size: 32,
            iconColor: color ?? c.tx,
            fill: fill,
            onTap: onTap);
    return Container(
      key: const Key('reader.macBar'),
      height: macHeight,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
          color: c.bg, border: Border(bottom: BorderSide(color: c.hair))),
      child: Row(children: [
        button('back', 'Close', Icons.close, onClose),
        const SizedBox(width: 6),
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: Semantics(
              button: onTitleTap != null,
              onTap: onTitleTap,
              child: _MacHover(
                name: onTitleTap == null ? '' : 'Show the Series',
                round: false,
                radius: 6,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onTitleTap,
                  child: Container(
                    height: 28,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    alignment: Alignment.centerLeft,
                    // As wide as the words.
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Flexible(
                        flex: 3,
                        child: Text(title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: c.tx)),
                      ),
                      if (more.isNotEmpty) ...[
                        const SizedBox(width: 10),
                        Flexible(
                          flex: 2,
                          child: Text(more,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12.5, color: c.t2)),
                        ),
                      ],
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        button(
            'bookmark',
            isBookmarked ? 'Remove Bookmark' : 'Bookmark',
            isBookmarked ? Icons.bookmark : Icons.bookmark_border,
            onBookmark,
            color: isBookmarked ? c.accent : null),
        const SizedBox(width: 4),
        Semantics(
          key: settingsKey,
          selected: isSettingsOpen,
          child: button('aa', 'Reader settings', Icons.text_fields, onSettings,
              text: 'Aa',
              color: isSettingsOpen ? c.onAccent : null,
              fill: isSettingsOpen ? c.accent : null),
        ),
        if (fullScreen case final full?) ...[
          const SizedBox(width: 4),
          button(
              'fullScreen',
              full ? 'Exit Full Screen' : 'Enter Full Screen',
              full ? Icons.fullscreen_exit : Icons.fullscreen,
              () => onFullScreen?.call()),
        ],
        const SizedBox(width: 4),
        button('more', 'More', Icons.more_horiz, onMore,
            fill: isMoreOpen ? c.well : null),
      ]),
    );
  }

  Widget _build(BuildContext context, WidgetRef ref) {
    final look = lookOn(context);
    final comic = ComicTokens.watch(ref, context, accent);
    final scheme = context.scheme;

    // Phone bar: Close beside the title. Rail: Close alone in the top corner
    // away from the rail, the title on the rail's side (a title tap opens a
    // sheet, and a near miss beside it exited the comic).
    final back = _ActionButton(
      key: const Key('reader.back'),
      label: 'Close',
      icon: Icons.close,
      onTap: onClose,
    );
    final titleBlock = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTitleTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: scheme.tx,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          Text(
            _subtitle(ref.watch(readingPaceProvider)),
            style: context.monoCaption.copyWith(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              letterSpacing: 0.2,
              color: scheme.t2,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
    final actions = <Widget>[
      // Look D on a phone: the moon is in More until the timer runs, which
      // leaves the comic's name room beside the buttons.
      if (onSleepTimer != null &&
          (!look || rail || sleepRemaining?.call() != null))
        _SleepButton(
          key: const Key('reader.sleep'),
          remaining: sleepRemaining ?? () => null,
          onTap: onSleepTimer!,
          accent: accent,
        ),
      _ActionButton(
        key: const Key('reader.bookmark'),
        label: 'Bookmark',
        icon: isBookmarked ? Icons.bookmark : Icons.bookmark_border,
        iconColor: isBookmarked ? accent : null,
        onTap: () {
          HapticFeedback.mediumImpact();
          onBookmark();
        },
      ),
      Semantics(
        key: settingsKey,
        label: 'Reader settings',
        button: true,
        selected: isSettingsOpen,
        excludeSemantics: true,
        onTap: onSettings,
        child: _MacHover(
          name: 'Reader settings',
          round: false,
          child: FocusTap(
          key: const Key('reader.aa'),
          ring: scheme.tx,
          radius: look ? 0 : 22,
          pressedScale: 0.9,
          onTap: () {
            HapticFeedback.selectionClick();
            onSettings();
          },
          // 44pt tall hit area around the 36pt pill.
          child: SizedBox(
            height: 44,
            child: Center(
              child: Container(
                height: look ? 44 : 36,
                constraints: const BoxConstraints(minWidth: 44),
                padding: EdgeInsets.symmetric(horizontal: rail || look ? 0 : 14),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: isSettingsOpen
                      ? accent
                      : look
                          ? null
                          : scheme.hairStrong,
                  borderRadius: look ? null : BorderRadius.circular(18),
                ),
                child: Text(
                  'Aa',
                  textScaler: look
                      ? MediaQuery.textScalerOf(context)
                          .clamp(maxScaleFactor: 1.3)
                      : null,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: isSettingsOpen ? Scheme.onAccent(accent) : scheme.tx,
                  ),
                ),
              ),
            ),
          ),
        )),
      ),
      if (fullScreen case final full?)
        _ActionButton(
          key: const Key('reader.fullScreen'),
          label: full ? 'Exit Full Screen' : 'Enter Full Screen',
          icon: full ? Icons.fullscreen_exit : Icons.fullscreen,
          onTap: () => onFullScreen?.call(),
        ),
      if (inlineMore case final items?)
        for (final (icon, label, onTap) in items)
          _ActionButton(
            label: label,
            icon: icon,
            onTap: () {
              HapticFeedback.selectionClick();
              onTap();
            },
          )
      else
        _ActionButton(
          key: const Key('reader.more'),
          label: 'More',
          icon: Icons.more_horiz,
          fill: isMoreOpen ? (look ? accent : scheme.hairStrong) : null,
          iconColor: look && isMoreOpen ? Scheme.onAccent(accent) : null,
          onTap: () {
            HapticFeedback.selectionClick();
            onMore();
          },
        ),
      if (rail && onClaude != null)
        Opacity(
          opacity: claudeMode == ClaudePanelMode.ghost ? 0.5 : 1,
          child: _ActionButton(
            key: const Key('reader.claude'),
            label: 'Claude',
            icon: claudeMode == ClaudePanelMode.off
                ? Icons.auto_awesome_outlined
                : Icons.auto_awesome,
            iconColor: claudeMode == ClaudePanelMode.off ? null : accent,
            onTap: () {
              HapticFeedback.selectionClick();
              onClaude!();
            },
          ),
        ),
    ];

    Widget glass(Widget child, {required EdgeInsets padding}) => look
        ? LookChromeBox(padding: padding, child: child)
        : Container(
      decoration: comic.hardShadow
          ? BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: comic.ink, width: comic.borderWidth),
              boxShadow: comic.cardShadow,
            )
          : null,
      child: LiquidGlass(radius: 22, padding: padding, child: child),
    );

    // Look D: a part of the rail comes in from its own edge.
    Widget slide(Offset from, Widget child) =>
        !look || entrance == null || lookStill(context)
            ? child
            : SlideTransition(
                position: entrance!.drive(
                    Tween(begin: from, end: Offset.zero)
                        .chain(CurveTween(curve: lookCurve))),
                child: child);

    if (rail) {
      const gap = SizedBox(height: 8);
      return Stack(
        children: [
          Positioned(
            top: 0,
            left: railOnLeft ? 0 : null,
            right: railOnLeft ? null : 0,
            child: SafeArea(
              left: railOnLeft,
              right: !railOnLeft,
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  railMargin,
                  railTop,
                  railMargin,
                  railMargin,
                ),
                child: slide(Offset(railOnLeft ? -1.4 : 1.4, 0), glass(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  SizedBox(
                    width: railWidth,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // The running sleep pill ("45m") is wider than the
                        // rail; scale it down rather than overflow.
                        for (final (i, a) in actions.indexed) ...[
                          if (i > 0) gap,
                          FittedBox(fit: BoxFit.scaleDown, child: a),
                        ],
                      ],
                    ),
                  ),
                )),
              ),
            ),
          ),
          // Close alone in the top corner away from the rail.
          Positioned(
            top: 0,
            left: railOnLeft ? null : 0,
            right: railOnLeft ? 0 : null,
            child: SafeArea(
              left: !railOnLeft,
              right: railOnLeft,
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.all(railMargin),
                child: slide(const Offset(0, -1.6),
                    glass(padding: EdgeInsets.all(look ? 2 : 4), back)),
              ),
            ),
          ),
          // Title above the rail, on the rail's side.
          Positioned(
            top: 0,
            left: railOnLeft ? 0 : null,
            right: railOnLeft ? null : 0,
            child: SafeArea(
              left: railOnLeft,
              right: !railOnLeft,
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.all(railMargin),
                child: look
                    ? slide(
                        const Offset(0, -1.6),
                        ConstrainedBox(
                          // Clear of Close in the other corner.
                          constraints: BoxConstraints(
                              maxWidth: MediaQuery.sizeOf(context).width * .6),
                          // The tag is as tall as a finger, the words' own box
                          // less: the color fills the frame.
                          child: Container(
                            color: accent,
                            foregroundDecoration: BoxDecoration(
                                border:
                                    Border.all(color: Colors.black, width: 3)),
                            child: LookReaderTitle(title,
                                private: private,
                                issue: issue,
                                fontSize: 24,
                                onTap: onTitleTap),
                          ),
                        ))
                    : glass(
                        padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 320),
                          child: titleBlock,
                        ),
                      ),
              ),
            ),
          ),
        ],
      );
    }

    if (look) {
      return ColoredBox(
        color: Colors.black,
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
            child: LayoutBuilder(builder: (context, box) {
              // A long name gets a line of its own under the buttons rather
              // than being cut to a few letters between them.
              const size = 20.0;
              final room = box.maxWidth - 44 * (actions.length + 1) -
                  18 -
                  (sleepRemaining?.call() == null ? 0 : 34);
              final fits = LookReaderTitle.fitsLine(context, title, size, room,
                  private: private);
              final tag = LookReaderTitle(title,
                  issue: issue,
                  private: private,
                  fontSize: size,
                  onTap: onTitleTap);
              final row = Row(children: [
                back,
                const SizedBox(width: 6),
                Expanded(child: fits ? tag : const SizedBox.shrink()),
                for (final a in actions) a,
              ]);
              if (fits) return row;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  row,
                  Padding(
                      padding: const EdgeInsets.only(left: 10, right: 10),
                      child: tag),
                ],
              );
            }),
          ),
        ),
      );
    }

    final inset = LayoutBreakpoint.isTablet(context) ? 20.0 : 12.0;
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(inset, 8, inset, 0),
        child: glass(
          padding: const EdgeInsets.fromLTRB(4, 4, 8, 4),
          Row(
            children: [
              back,
              const SizedBox(width: 8),
              Expanded(child: titleBlock),
              for (final a in actions) ...[const SizedBox(width: 8), a],
            ],
          ),
        ),
      ),
    );
  }
}

/// 44pt circular top-bar action (Apple's minimum touch target).
class _ActionButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final Color? iconColor;
  final Color? fill;
  final double size;

  /// Shown instead of [icon].
  final String? text;

  const _ActionButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onTap,
    this.iconColor,
    this.fill,
    this.size = 44,
    this.text,
  });

  @override
  Widget build(BuildContext context) {
    final look = lookOn(context);
    final button = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: fill ?? Colors.transparent,
        shape: look ? BoxShape.rectangle : BoxShape.circle,
      ),
      child: text != null
          ? Text(text!,
              style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                  color: iconColor))
          : IconSwap(
              child: Icon(icon,
                  key: ValueKey(icon),
                  size: size < 44 ? 19 : look ? 25 : 22,
                  color: iconColor ?? context.scheme.tx),
            ),
    );
    return Semantics(
      label: label,
      button: true,
      excludeSemantics: true,
      onTap: onTap,
      child: isMac
          ? _MacHover(
              name: label,
              child: FocusTap(
                  ring: context.scheme.tx,
                  radius: size / 2,
                  onTap: onTap,
                  child: button),
            )
          : GestureDetector(
              behavior: HitTestBehavior.opaque, onTap: onTap, child: button),
    );
  }
}

/// Mac: a bar button says its name and lights up while the mouse is over it.
/// Elsewhere it is just [child].
class _MacHover extends StatefulWidget {
  final String name;
  final bool round;
  final double radius;
  final Widget child;
  const _MacHover(
      {required this.name,
      this.round = true,
      this.radius = 22,
      required this.child});

  @override
  State<_MacHover> createState() => _MacHoverState();
}

class _MacHoverState extends State<_MacHover> {
  bool _over = false;

  @override
  Widget build(BuildContext context) {
    if (!isMac) return widget.child;
    return Tooltip(
      message: widget.name,
      waitDuration: const Duration(milliseconds: 500),
      child: MouseRegion(
        onEnter: (_) => setState(() => _over = true),
        onExit: (_) => setState(() => _over = false),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: _over ? context.scheme.hairStrong : null,
            shape: widget.round ? BoxShape.circle : BoxShape.rectangle,
            borderRadius: widget.round ? null : BorderRadius.circular(widget.radius),
          ),
          child: widget.child,
        ),
      ),
    );
  }
}

/// Moon: plain outline when off; accent pill with ceiled minutes left when on.
class _SleepButton extends StatefulWidget {
  final Duration? Function() remaining;
  final VoidCallback onTap;
  final Color accent;

  const _SleepButton({
    super.key,
    required this.remaining,
    required this.onTap,
    required this.accent,
  });

  @override
  State<_SleepButton> createState() => _SleepButtonState();
}

class _SleepButtonState extends State<_SleepButton> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _syncTick();
  }

  @override
  void didUpdateWidget(_SleepButton old) {
    super.didUpdateWidget(old);
    _syncTick();
  }

  // ponytail: 1s re-read so the minute label flips on time; only while the
  // timer is on, so nothing ticks while it's off.
  void _syncTick() {
    final on = widget.remaining() != null;
    if (on && _tick == null) {
      _tick = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(_syncTick);
      });
    } else if (!on && _tick != null) {
      _tick?.cancel();
      _tick = null;
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = context.scheme;
    final left = widget.remaining();
    final mins = left == null ? null : ceilMinutes(left);
    final on = mins != null;
    final fg = Scheme.onAccent(widget.accent);
    return Semantics(
      label: on ? 'Sleep timer, $mins minutes left' : 'Sleep timer off',
      button: true,
      excludeSemantics: true,
      onTap: widget.onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.selectionClick();
          widget.onTap();
        },
        child: SizedBox(
          height: 44,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOut,
              height: on ? 36 : 44,
              constraints: const BoxConstraints(minWidth: 44),
              padding: EdgeInsets.symmetric(horizontal: on ? 12 : 0),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: on ? widget.accent : widget.accent.withValues(alpha: 0),
                borderRadius:
                    lookOn(context) ? null : BorderRadius.circular(22),
              ),
              child: AnimatedSize(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOut,
                child: on
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.bedtime, size: 18, color: fg),
                          const SizedBox(width: 4),
                          Text(
                            '${mins}m',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              fontFeatures: const [FontFeature.tabularFigures()],
                              color: fg,
                            ),
                          ),
                        ],
                      )
                    : Icon(Icons.bedtime_outlined, size: 22, color: scheme.tx),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
