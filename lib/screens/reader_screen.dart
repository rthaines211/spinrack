import 'package:clock/clock.dart';
import '../providers/pro_provider.dart';
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/gestures.dart'
    show DragStartBehavior, GestureBinding, PointerScrollEvent;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/reader_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/providers.dart';
import '../providers/stats_provider.dart';
import '../models/reader_settings.dart';
import '../services/opened_comic.dart';
import '../services/handoff.dart';
import '../services/lcs_identity.dart';
import '../services/page_sound.dart';
import '../models/series.dart';
import '../widgets/cover_flight_route.dart';
import '../config/reading_estimate.dart';
import '../providers/reading_pace_provider.dart';
import '../widgets/look_controls.dart';
import '../widgets/look_motion.dart';
import '../widgets/look_reader.dart';
import '../widgets/look_theme.dart';
import '../widgets/end_card_page.dart';
import '../widgets/jump_back_chip.dart';
import '../services/review_prompt.dart';
import '../services/api_client.dart';
import '../widgets/page_reader.dart';
import '../widgets/retry_page.dart';
import '../widgets/scroll_reader.dart';
import '../widgets/spread_reader.dart';
import '../services/spread_pairing.dart';
import '../services/turned_page_image.dart';
import '../services/panel_detector.dart' show warmPanels;
import '../widgets/tap_zone_overlay.dart';
import '../widgets/tap_zone_onboarding.dart';
import '../widgets/one_hand_menu.dart';
import '../widgets/reader_toolbar.dart';
import '../providers/rail_side_provider.dart';
import '../services/clean_page_image.dart';
import '../services/local_pages.dart';
import '../services/page_prefetcher.dart';
import '../services/reading_order.dart';
import '../providers/annuals_provider.dart';
import '../services/spread_detector.dart';
import '../services/display_rect_calculator.dart';
import '../services/page_transform_calculator.dart';
import '../services/zoom_math.dart';
import '../services/pan_sequence_controller.dart';
import '../services/curl_geometry.dart';
import '../widgets/volume_key_listener.dart';
import '../config/app_theme.dart';
import '../config/flavor.dart';
import '../config/platform.dart';
import '../models/reading_progress.dart';
import '../config/source_urls.dart';
import '../widgets/pro_sheet.dart';
import '../widgets/ambient_progress_rail.dart';
import '../widgets/floating_page_pill.dart';
import '../widgets/filmstrip_scrubber.dart';
import '../widgets/page_grid_overlay.dart';
import '../widgets/sleep_warning_overlay.dart';
import '../widgets/claude_panel.dart';
import '../widgets/bedtime_card.dart';
import '../providers/cache_providers.dart';
import '../providers/connectivity_provider.dart';
import '../providers/download_provider.dart';
import '../services/cloud/cloud_client.dart' show isCloudWholeFile;
import '../services/opds_client.dart' show isOpdsFileComic;
import '../services/download_manager.dart';
import '../providers/mirror_provider.dart';
import '../providers/source_provider.dart';
import '../providers/accent_provider.dart';
import '../providers/zone_peek_provider.dart';
import 'series_detail_screen.dart';
import 'recap_screen.dart';
import '../widgets/reader_aa_panel.dart';
import '../widgets/flag_reason_card.dart';
import '../widgets/reader_more_menu.dart';
import '../services/label_client.dart';
import '../services/label_editor.dart';
import 'label_screen.dart';
import '../config/scheme.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/menu_pop.dart';
import '../config/layout_breakpoint.dart';
import '../services/sleep_timer.dart';
import '../services/sleep_shortcut.dart';
import '../services/bedtime_reminder.dart';
import '../services/device_lock.dart';
import '../services/reading_session_tracker.dart';
import '../providers/lock_provider.dart';
import '../providers/private_reading_provider.dart';
import '../providers/reader_menu_provider.dart';
import '../widgets/series_lock.dart' show privateReadingIsPro;
import '../services/reader_screen_controller.dart';
import '../services/chapter_merge.dart';
import '../widgets/chapter_list_sheet.dart';
import '../providers/scan_provider.dart';
import '../providers/remote_provider.dart';
import '../providers/series_direction_provider.dart';
import '../providers/series_layout_provider.dart';
import '../providers/shifted_pairs_provider.dart';
import '../providers/turned_pages_provider.dart';
import '../providers/mac_library_provider.dart' show iPadLineProvider;
import '../providers/mac_server_provider.dart';
import '../widgets/connect_device.dart' show showScanCode;
import '../widgets/mac_help.dart' show mentionSpinRack, openGetSpinRack;
import '../widgets/mac_side_panel.dart';
import '../widgets/series_over_reader.dart';
import '../widgets/shop_parts.dart' show ShopMenuItem, menuKeys, showShopMenu;
import '../services/remote_session.dart';
import '../widgets/page_ahead.dart' show pageCleanupOf;
import '../services/reader_intents.dart';
import '../widgets/remote_control_listener.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../models/page_bubbles.dart';
import '../services/bubble_art.dart';
import '../services/bubble_mask.dart';
import '../services/bubble_repository.dart';
import '../services/bubble_scroll.dart';
import '../services/panel_steps.dart';
import '../widgets/bubble_pop_overlay.dart';
import '../widgets/panel_dim_overlay.dart';
import '../widgets/creator_detail_panel.dart' show openCreator;
import '../widgets/issue_credits_sheet.dart';
import '../config/string_utils.dart';


/// The series a comic belongs to, from its folder: the id is the folder's
/// slug, as the server makes it, or null when only the server knows it. Null
/// for a comic at the library root.
({String? id, String name})? seriesFromComicPath(String path) {
  final parts = path.split('/');
  if (parts.length < 2) return null;
  final name = parts[parts.length - 2];
  return (id: serverSeriesSlug(name), name: name);
}

/// "Delete issues when I finish them": true when closing on the last page.
/// Never for the local source: an imported comic is the only copy.
bool autoCleanupDeletes({
  required bool enabled,
  required bool isLocal,
  required int pageCount,
  required int currentPage,
}) =>
    enabled && !isLocal && pageCount > 0 && currentPage >= pageCount - 1;

/// What the steps of the two-page layout depend on.
typedef _PairKey = ({
  String unit,
  String rects,
  double? actual,
  Size window,
  double dpr,
  String fit,
});

class ReaderScreen extends ConsumerStatefulWidget {
  final String comicId;
  final String comicPath;
  final int initialPage;
  final List<SeriesIssue>? seriesIssues;
  final int? currentIssueIndex;
  final String? seriesId;
  final String? seriesName;

  /// Keeps no history and tells no server ([PrivateReadingNotifier]). A comic
  /// left part way privately, or with every comic private, needs no asking.
  final bool private;

  const ReaderScreen({
    super.key,
    required this.comicId,
    required this.comicPath,
    this.initialPage = 0,
    this.seriesIssues,
    this.currentIssueIndex,
    this.seriesId,
    this.seriesName,
    this.private = false,
  });

  @override
  ConsumerState<ReaderScreen> createState() => ReaderScreenState();
}

class ReaderScreenState extends ConsumerState<ReaderScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  Color get accent => lookOn(context)
      ? ref.watch(highlightProvider)
      : ref.watch(accentProvider).value ?? AppTheme.accent;

  /// The page this reader opens at.
  late final int _startPage;
  late bool _private;
  late final PrivateComics _privateComics;
  late final LockedPlaces _places;

  bool _showToolbar = false;

  /// The controls came up in this open, so the reader knows how.
  bool _foundControls = false;
  // Mac: the page-jump field is open (⌘G opens it, Esc closes it).
  final _jumpEditing = ValueNotifier(false);
  // Mac: chrome shows on mouse move and hides after this long idle, unless
  // the pointer is over the bars.
  Timer? _idleTimer;
  bool _overChrome = false;
  final _scrollReaderKey = GlobalKey<ScrollReaderState>();

  /// A download-only comic's pages are looked for again once its file is
  /// here (the first look, at open, finds nothing yet).
  bool _relookedForPages = false;
  // Rightward travel of a drag that began on the left-edge exit strip.
  double _edgeDrag = 0;
  // Curl mode's drag layer: what this drag does, set on its first move.
  // delta 0 = ignored; advance = the steps' way (see [_planCurlDrag]).
  ({int delta, bool advance, bool curl})? _curlDrag;
  double _curlDragDx = 0;
  bool _showOnboarding = false;
  // Brief zone map on open (zonePeekProvider); taps pass through it.
  bool _peekZones = false;
  bool _onboardingChecked = false;
  late PageController _pageController;
  PagePrefetcher? _prefetcher;

  /// Two-page layout: its own controller over spread units, alive only while
  /// that layout shows; the units it pages through; decoded sizes for pairing
  /// when the server has no manifest.
  PageController? _spreadController;
  List<List<int>> _units = const [];
  final Map<int, Size> _spreadSizes = {};
  bool _spreadJumping = false;

  /// Mac: what the menu bar knows about this comic.
  late final ReaderMenuNotifier _menuBar;
  late final ReaderWindowNotifier _window;

  /// Mac: this comic's pages can be had drawn larger (a PDF on LCS), and which
  /// of those on screen are, because they are zoomed in.
  bool _larger = false;
  Set<int> _sharp = const {};
  Timer? _sharpWait;

  /// Mac: LCS fills the screen.
  bool _fullScreen = false;

  /// Mac: what the two-page layout's steps were made for ([_pairKeyNow]).
  _PairKey? _pairKey;

  /// Mac: the server has balloons for this comic.
  bool _hasBalloons = false;

  /// A page turn brought up the unit on screen, so the page reported is the
  /// unit's, not one the reader was already on.
  bool _spreadTurned = false;

  /// The page view last put on the current page, and whether one is being put
  /// there now: a move that isn't a page turn.
  PageReaderState? _placedReader;
  bool _placing = false;
  late AnimationController _overlayAnim;

  final PanSequenceController _panController = PanSequenceController();
  BubbleRepository? _bubbleRepo;
  bool _serverBubbles = false;
  final Map<int, PageBubbles> _bubbles = {};
  final Map<int, Map<int, BubbleMask>> _bubbleMasks = {};

  /// Where each page has detailed art, for placing pop-outs off it. Built with
  /// the masks, from the same decoded page.
  final Map<int, ArtMap> _bubbleArt = {};
  static const _swapHintKey = 'bubble_swap_hint_shown';
  bool _swapHintQueued = false;

  /// The balloon steps the pan controller holds for each page, fixed when its
  /// steps were set: cut-outs arriving mid-page don't shift what a step shows.
  final Map<int, List<List<Bubble>>> _bubbleSteps = {};
  final Map<int, ImageProvider> _pageProviders = {};

  /// Page cleanup: the part of each page its image shows (0 to 1 both ways).
  /// Panels, balloons and their cut-outs are stored for the whole page and
  /// placed through this; absent = the whole page.
  final Map<int, Rect> _pageParts = {};
  final Set<int> _bubbleLoading = {};
  final Set<int> _maskBuilding = {};
  final TransformationController _transformController = TransformationController();
  late AnimationController _panAnim;
  Animation<Matrix4>? _panTween;

  /// Where [_panAnim] is taking the page, or took it last.
  Matrix4? _panGoal;
  final Map<int, (int, int)> _imageDimensions = {};
  final Set<int> _readyPages = {};
  bool? _lastPortrait;
  String? _lastReadingDirection;
  String? _lastReadingMode;
  bool _isZoomed = false;
  String? _lastPageFit;
  Matrix4? _lockedTransform;
  @visibleForTesting
  bool get zoomLocked => _lockedTransform != null;

  /// Set before a backward page turn so the next transform recalculation
  /// lands on the page's LAST step (a spread's right half), not step 0.
  /// Consumed in [_recalculateTransforms]; a flag rather than a post-frame
  /// jumpToEnd because fade lands 300ms later and none lands synchronously.
  bool _landAtEnd = false;
  final GlobalKey<PageReaderState> _pageReaderKey = GlobalKey<PageReaderState>();
  // True while PageReader runs a curl: the panel pop-out and dim step aside.
  final _curling = ValueNotifier<bool>(false);
  // The zoom trial's Pro sheet showed in this open (see the settings listener).
  bool _zoomSheetShown = false;

  late ReadingSessionTracker _sessionTracker;
  late ReaderScreenController _screenController;

  late String _comicId;
  late String _comicPath;
  List<SeriesIssue>? _seriesIssues;
  int? _currentIssueIndex;
  String? _seriesId;
  String? _seriesName;
  /// The Aa menu is open (it may still be on screen, closing, when false).
  bool _quickSettingsOpen = false;
  final _aaKey = GlobalKey();

  /// Switching Pages/Scroll rewraps the reader's stack; the open menu it was
  /// switched from must survive that.
  final _menuKey = GlobalKey();
  Offset? _settingsFrom;

  /// One-handed controls are open; where the thumb pressed for them.
  Offset? _oneHandAt;
  bool _moreOpen = false;
  Route<void>? _moreRoute;

  /// One-shot from "Clip a panel": the next tap clips the panel under it
  /// instead of being a normal reader tap (see the armed layer in the stack).
  bool _clipArmed = false;
  bool _showSleepWarning = false;
  bool _showBedtime = false;
  Timer? _bedtimeSnooze;

  ClaudePanelMode _claudeMode = ClaudePanelMode.off;

  /// Mounted on first open, then kept for this reader so toggling never
  /// reloads.
  bool _claudeOpened = false;

  /// Set when the sleep timer fired; the next resume or reader interaction
  /// restores the wakelock (per "Keep screen on") and clears it.
  bool _sleptSinceActivity = false;

  /// True while a screen the reader pushed (series detail, a creator page)
  /// covers it; it releases the wakelock, so restores wait for the return
  /// path.
  bool _awayFromReader = false;

  /// Mac: LCS or its window is hidden, closed or covered, so nobody is reading.
  /// The app's own state isn't enough: the menu bar item keeps it visible.
  bool _appHidden = false;
  bool _windowHidden = false;
  bool get _outOfSight => _appHidden || _windowHidden;

  /// Mac: the last turn of the wheel, whether it has moved the page, and when
  /// one last turned a page or took a step.
  DateTime? _wheelAt;
  DateTime? _wheelStepAt;
  bool _wheelMoved = false;

  /// Mac: when the end page came up. A key held or pressed twice on the last
  /// page mustn't go on to the next issue as well.
  DateTime? _endPageAt;
  bool _goingOn = false;

  /// Mac: the window's size and pixels per point the steps were made for.
  (Size, double)? _lastWindow;

  /// The session tracker was paused by the app going to the background.
  bool _sessionPausedByLifecycle = false;

  /// Undoable jump. [_jumpOrigin] is the page read before the first jump
  /// (null = no chip); [_jumpTarget] the page jumped to. [_jumpUndone] means
  /// the reader is back on the origin and the chip offers Forward.
  /// [_jumpAt] is the page turns are counted from.
  int? _jumpOrigin;
  int _jumpTarget = 0;
  bool _jumpUndone = false;
  int _jumpTurns = 0;
  int _jumpAt = -1;

  /// Guards _markCurrentCompletedAndFlushSession against duplicate work.
  /// Reset to false implicitly when a fresh ReaderScreen mounts for the next comic.
  bool _completionFlushed = false;

  /// The rating ask came up on this issue's end page: no Pro offer as well.
  bool _ratingAsked = false;

  // Captured values for safe access in dispose() — ref is invalid after unmount
  bool _autoCleanupCapture = false;
  bool _isLocalCapture = false;
  String _sourceIdCapture = 'default';
  DownloadManager? _downloadManagerCapture;
  ReaderState? _lastReaderStateCapture;
  bool _pendingPostFrame = false;

  ReaderKey get _readerKey => (
    comicId: _comicId,
    comicPath: _comicPath,
    seriesIssues: _seriesIssues,
    currentIssueIndex: _currentIssueIndex,
  );

  bool _initialPageApplied = false;

  /// Set once scroll mode has reported a page: from then on the provider's
  /// current page is real, not its starting 0.
  bool _scrollReported = false;
  String? _localPagesPath;

  /// Opened once per reader session and cancelled when RemoteControlListener
  /// disposes — that cancel is what tells the relay this iPad stopped
  /// reading. Must not be re-resolved in build(): a new stream per frame
  /// would reconnect in a loop, and re-reading it on an active-source switch
  /// would bind to a disposed session.
  late final Stream<Map<String, dynamic>> _remoteCommands;

  /// Readers currently mounted. A replaced reader is disposed after its
  /// successor's initState, so it must leave process-wide state (system UI,
  /// wakelock, brightness, image cache) alone while another reader is live.
  static int _liveReaders = 0;

  /// The Mac's native side sends `smartZoom {x, y}` here
  /// (`MainFlutterWindow.swift`).
  static const _readerChannel = MethodChannel('app.spinrack/reader');

  StreamSubscription<ReadingProgress?>? _progressWatch;
  bool _progressSeeded = false;
  int? _promptedPage;

  /// Mac: the mirror's progress row changed. A page this reader didn't write
  /// and that is 2+ pages from the one on screen is another device; offer to
  /// follow it. The first emission is the starting row, not a change.
  void _onProgressRow(ReadingProgress? row) {
    if (!_progressSeeded) {
      _progressSeeded = true;
      return;
    }
    if (row == null || !mounted) return;
    final p = row.currentPage;
    final state = ref.read(readerProvider(_readerKey)).value;
    final count = state?.info?.pageCount ?? 0;
    final shown = state?.currentPage ?? 0;
    final notifier = ref.read(readerProvider(_readerKey).notifier);
    // ponytail: a finished issue elsewhere (p >= count) has nothing to jump to.
    if (p >= count || p == notifier.lastWrittenPage || p == _promptedPage) return;
    if ((p - shown).abs() < 2) return;
    _promptedPage = p;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('Another device is on page ${p + 1}.'),
        action: SnackBarAction(label: 'Jump', onPressed: () => _moveTo(p)),
      ));
  }

  @override
  void initState() {
    super.initState();
    _liveReaders++;
    _comicId = widget.comicId;
    _comicPath = widget.comicPath;
    _seriesIssues = widget.seriesIssues;
    _currentIssueIndex = widget.currentIssueIndex;
    final privacy = ref.read(privateReadingProvider.notifier);
    _private = widget.private || privacy.opensPrivately(_comicId);
    privacy.set(_comicId, _private);
    _startPage = (_private ? privacy.placeOf(_comicId) : null) ??
        widget.initialPage;
    _privateComics = ref.read(privateComicsProvider);
    if (_private) _privateComics.onScreen.value++;
    _places = ref.read(lockedPlacesProvider)..enter(this, () => _seriesId);
    // Openers that only know the file (Read home, Files) leave these out:
    // the comic's folder is its series.
    final folder = seriesFromComicPath(_comicPath);
    _seriesId = (widget.seriesId?.isNotEmpty ?? false) ? widget.seriesId : folder?.id;
    _seriesName = (widget.seriesName?.isNotEmpty ?? false) ? widget.seriesName : folder?.name;
    // Komga ids carry no folder, and some names aren't in the id: ask the mirror.
    if (_seriesId == null) {
      ref.read(mirrorDbProvider).seriesIdForComic(_comicId).then((id) {
        if (mounted) setState(() => _seriesId ??= id);
      }).ignore();
    }
    _pageController = PageController(initialPage: _startPage);
    if (isMac) {
      _readerChannel.setMethodCallHandler(_onReaderChannel);
      _menuBar = ref.read(readerMenuProvider)..show(this, null);
      _window = ref.read(readerWindowProvider);
      _transformController.addListener(_lookCloser);
      _readerChannel.invokeMethod<bool>('isFullScreen').then((on) {
        if (mounted && on == true) setState(() => _fullScreen = true);
      }).ignore();
      _progressWatch = ref
          .read(mirrorDbProvider)
          .watchComicProgress(_comicId)
          .listen(_onProgressRow);
    }
    _remoteCommands = ref.read(remoteCommandsProvider)();
    _overlayAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
    );
    _panAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 350),
    )
      ..addListener(() {
        if (_panTween != null) {
          _transformController.value = _panTween!.value;
        }
      })
      ..addStatusListener((status) {
        // After a programmatic transform animation (e.g., double-tap zoom or
        // spread step), sync _isZoomed and the zoom-lock pipeline with the
        // controller's final scale. Without this, ZoomWrapper's panEnabled
        // stays stale (PageView keeps owning horizontal swipe), and zoom lock
        // never captures the new transform.
        if (status == AnimationStatus.completed && mounted) _onPanEnd();
      });
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersive);
    WidgetsBinding.instance.addObserver(this);
    _sessionTracker = ReadingSessionTracker(
      comicId: _comicId,
      deriveSeriesId: _deriveSeriesId,
      initialPage: _startPage,
    )..private = _private;
    _screenController = ReaderScreenController();
    SleepTimer.instance.attach(
      this,
      // Release the wakelock and let iOS auto-lock on its own idle timer. The
      // reader stays open, so waking the device returns to the current page.
      // Dim to the floor meanwhile, and optionally hand off to the user's
      // Shortcut (Focus / DND — no app API for those).
      onFired: () async {
        if (!mounted) return;
        _screenController.setKeepScreenOn(false);
        _sleptSinceActivity = true;
        setState(() => _showSleepWarning = false);
        await _screenController.dimForSleep();
        if (mounted && await ref.read(sleepShortcutProvider.future)) {
          runSleepShortcut();
        }
      },
      onWarning: () {
        if (mounted) setState(() => _showSleepWarning = true);
      },
    );
    // Sidecars come from a Gutter server; other sources have none, so don't
    // ask them on every page. Panels mode still finds panels on the device.
    _serverBubbles = ref.read(isCustomSourceProvider);
    _bubbleRepo = BubbleRepository(
      client: ref.read(apiClientProvider),
      queue: ref.read(syncQueueProvider),
      mirror: ref.read(mirrorDbProvider),
    );
    if (isMac && !_private && !isOpenedComic(_comicId)) {
      ref.listenManual(readerProvider(_readerKey), (_, next) {
        final now = next.value;
        if (now == null) return;
        Handoff.show(
            this,
            HandoffPage.of(
                server: ref.read(sharedPrefsProvider).getString(lcsIdKey(ref.read(activeSourceProvider).id)),
                comic: _comicId,
                info: now.info,
                // Before the first page is in place, the page here is still 0.
                page: _initialPageApplied || _scrollReported ? now.currentPage : _startPage));
      });
    }
    // Fires at once when settings are already loaded (every reader after the first),
    // and again when they arrive or change. Only bubble-relevant changes act.
    ref.listenManual<AsyncValue<ReaderSettings>>(settingsProvider, (prev, next) {
      final a = prev?.value, b = next.value;
      if (b == null) return;
      if (isMac && b.zoomMode != 'off') warmPanels();
      SleepTimer.instance.warningLead = Duration(seconds: b.sleepWarningSec);
      // Without Pro, guided zoom runs in a few free issues only. Elsewhere it
      // goes back to Off, so every reader of the setting agrees, with a note.
      // ponytail: on a Gutter server this also turns it off for the user's
      // other devices; fine unless one of them has Pro and this one doesn't.
      // The first free issue is the first one opened, with zoom already on
      // (the save fires this listener again, which shows the "free" note);
      // the others are the next ones it is on in.
      if (b.zoomMode == 'off' &&
          !ref.read(proProvider) &&
          (_serverBubbles || onDevicePanels) &&
          claimZoomTrial(ref.read(sharedPrefsProvider), _comicId)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            ref.read(settingsProvider.notifier).save(b.copyWith(zoomMode: 'panels'));
          }
        });
        return;
      }
      if (b.zoomMode != 'off' && !ref.read(proProvider)) {
        final prefs = ref.read(sharedPrefsProvider);
        final wasFree = inZoomTrial(prefs, _comicId);
        final free = zoomTrialCovers(prefs, _comicId);
        if (!free) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            ref.read(settingsProvider.notifier).save(b.copyWith(zoomMode: 'off'));
            // The offer is due at the end of the last free issue; this is
            // the fallback when that issue wasn't finished.
            if (takeZoomTrialOffer(prefs)) {
              _zoomSheetShown = true;
              showProSheet(context,
                  reason: zoomTrialOver, feature: ProFeature.zoom);
            } else {
              _clipHint(zoomTrialOver);
            }
          });
          return;
        }
        if (!wasFree || (a != null && a.zoomMode == 'off')) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _clipHint(zoomTrialNote(prefs, _comicId));
          });
        }
      }
      // Page curl without Pro: one free issue, opt-in (nothing turns it on).
      // Elsewhere it goes back to Slide. After the zoom block, which returns
      // when it saves, so two saves never race on a stale copy. Scroll mode
      // runs no curl, so it claims nothing; switching to page mode does.
      if (b.pageAnimation == 'curl' && b.readingMode == 'page' && !ref.read(proProvider)) {
        final prefs = ref.read(sharedPrefsProvider);
        final wasFree = inCurlTrial(prefs, _comicId);
        if (!curlTrialCovers(prefs, _comicId)) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            final now = ref.read(settingsProvider).value ?? b;
            ref.read(settingsProvider.notifier).save(now.copyWith(pageAnimation: 'slide'));
            // One Pro sheet per open: after the zoom one, a note (and the
            // curl offer stays due).
            if (!_zoomSheetShown && takeCurlTrialOffer(prefs)) {
              showProSheet(context,
                  reason: curlTrialOver, feature: ProFeature.curl);
            } else {
              _clipHint(curlTrialOver);
            }
          });
        } else if (!wasFree || (a != null && a.pageAnimation != 'curl')) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _clipHint(curlTrialNote);
          });
        }
      }
      final zoomChanged = (a?.zoomMode ?? 'off') != b.zoomMode; // dim is read at build; no re-step
      final lockChanged = (a?.zoomLock ?? false) != b.zoomLock && (b.zoomMode != 'off' || (a?.zoomMode ?? 'off') != 'off');
      if (zoomChanged || lockChanged) _refreshBubbleSteps();
      // Picking a new tap layout shows its map until the next tap.
      if (a != null && a.tapZoneLayout != b.tapZoneLayout && b.tapZoneLayout != 'disabled') {
        setState(() {
          _showOnboarding = true;
          _peekZones = false;
        });
      }
    }, fireImmediately: true);
    _checkLocalDownload();
    // Enable wakelock if setting is on. Opening a comic never arms the
    // sleep timer — only the moon button does.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // The notifier is keyed by comic: a stale hold from a previous reader
      // of the same comic would have no chip to release it.
      ref.read(readerProvider(_readerKey).notifier).releaseHold();
      _showWarningIfInLead(); // carried over from the previous reader
      _maybeBedtimeReminder();
      // With every comic private, a note on each would only be in the way.
      if (_private && !ref.read(privateReadingProvider).always) {
        _clipHint('Reading privately');
      }
      final settings = ref.read(settingsProvider).value;
      if (settings == null) return;
      if (settings.keepScreenOn) {
        _screenController.setKeepScreenOn(true);
      }
    });
  }

  Future<void> _checkLocalDownload() async {
    final sourceId = ref.read(activeSourceProvider).id;
    final path = await downloadedPagesPath(sourceId, _comicId);
    if (mounted && path != null) {
      setState(() => _localPagesPath = path);
      _bubbleRepo?.localDir = p.dirname(path);
      _bubbles.clear();
      _bubbleSteps.clear();
      _loadBubbles(_shownPage);
    }
  }


  @override
  void dispose() {
    _progressWatch?.cancel();
    // Not now: it rebuilds the menus while this screen is being taken down.
    if (isMac) {
      Handoff.leave(this);
      final menu = _menuBar, window = _window;
      scheduleMicrotask(() {
        menu.leave(this);
        window.leave(this);
      });
    }
    _sharpWait?.cancel();
    _idleTimer?.cancel();
    _jumpEditing.dispose();
    WidgetsBinding.instance.removeObserver(this);
    SleepTimer.instance.detach(this);
    _bedtimeSnooze?.cancel();
    _places.leave(this);
    if (_private) _privateComics.onScreen.value--;

    // Use captured values — ref is invalid after unmount
    if (_localPagesPath != null &&
        !_private &&
        autoCleanupDeletes(
          enabled: _autoCleanupCapture,
          isLocal: _isLocalCapture,
          pageCount: _lastReaderStateCapture?.info?.pageCount ?? 0,
          currentPage: _lastReaderStateCapture?.currentPage ?? 0,
        )) {
      _downloadManagerCapture?.delete(_comicId, _sourceIdCapture);
    }
    // A copy got only to read this, if there is one (a catalog that serves
    // whole files, a CBR or PDF in a cloud).
    _downloadManagerCapture?.discardTemporary(_comicId, _sourceIdCapture);

    final currentPage = _lastReaderStateCapture?.currentPage ?? _startPage;
    _sessionTracker.endSessionWithPage(currentPage);
    _pageController.dispose();
    _spreadController?.dispose();
    _panController.dispose();
    for (final masks in _bubbleMasks.values) {
      for (final m in masks.values) {
        m.image.dispose();
      }
    }
    _transformController.dispose();
    _curling.dispose();
    _panAnim.dispose();
    _overlayAnim.dispose();
    _prefetcher?.dispose();
    if (--_liveReaders == 0) {
      // A successor reader set its own handler in initState; keep it.
      if (isMac) _readerChannel.setMethodCallHandler(null);
      // Closing the reader (back to the library) turns the timer off.
      SleepTimer.instance.cancel();
      _screenController.dispose();
      // Free comic page images from memory when leaving the reader.
      PaintingBinding.instance.imageCache.clear();
      CleanPageImage.forget();
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    // Else: another reader is already live (pushReplacement for end card ->
    // next issue, or picking an issue from series detail) and owns the
    // shared deadline now. detach(this) above already dropped this reader's
    // callbacks; cancelling here would kill the carry-over deadline the new
    // reader is relying on.
    super.dispose();
  }

  String _deriveSeriesId() {
    if (_seriesId != null && _seriesId!.isNotEmpty) return _seriesId!;
    return seriesFromComicPath(_comicPath)?.id ?? '';
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (isMac) {
      _setOutOfSight(
          app: state == AppLifecycleState.hidden ||
              state == AppLifecycleState.paused);
    }
    final currentPage = _lastReaderStateCapture?.currentPage ?? _startPage;
    // Not on inactive: in iPhone Duo / iPad Split View the reader stays on
    // screen while inactive, and Control Center or a notification only
    // makes it inactive. Only a real pause ends the session.
    if (state == AppLifecycleState.paused) {
      _sessionTracker.pause(currentPage);
      _sessionPausedByLifecycle = true;
    } else if (state == AppLifecycleState.resumed) {
      // resume() restarts the clock, so only after a real pause.
      if (_sessionPausedByLifecycle) _sessionTracker.resume(currentPage);
      _sessionPausedByLifecycle = false;
      // Timers do not run reliably while suspended — recheck the deadline.
      SleepTimer.instance.resync();
      // resync() cancels any overdue warn timer and _armFor won't reschedule
      // one at/under the lead, so a lock/unlock inside the lead needs this
      // to re-show the warning.
      _showWarningIfInLead();
      _noteReaderActivity();
    }
  }

  /// Mac: the clock stops and the screen may sleep while the comic is out of
  /// sight, and both go on when it's back.
  void _setOutOfSight({bool? app, bool? window}) {
    final was = _outOfSight;
    _appHidden = app ?? _appHidden;
    _windowHidden = window ?? _windowHidden;
    // With a page over the reader both have stopped, until it closes.
    if (_outOfSight == was || _awayFromReader) return;
    final page = _lastReaderStateCapture?.currentPage ?? _startPage;
    if (_outOfSight) {
      _sessionTracker
        ..pause(page)
        ..stop();
      _screenController.setKeepScreenOn(false);
    } else {
      _sessionTracker.resume(page);
      // After the sleep timer the screen stays free to sleep until someone
      // reads on.
      if (!_sleptSinceActivity) _restoreWakelock();
    }
  }

  /// Mac: LCS is quitting (`AppDelegate.swift` asks, and waits a moment). The
  /// page waits two seconds to be saved, and the sitting for the comic to
  /// close: both go now.
  @override
  Future<ui.AppExitResponse> didRequestAppExit() async {
    if (isMac && mounted) {
      if (!_outOfSight && !_awayFromReader) {
        _sessionTracker
          ..pause(_lastReaderStateCapture?.currentPage ?? _startPage)
          ..stop();
      }
      try {
        await Future.wait([
          // Before the first page is in place, the page here is still 0.
          if (_initialPageApplied || _scrollReported)
            ref.read(readerProvider(_readerKey).notifier).saveProgressNow(),
          _sessionTracker.saved,
        ]);
      } catch (e) {
        debugPrint('saving before quitting failed: $e');
      }
    }
    return ui.AppExitResponse.exit;
  }

  /// Ryan is reading again: if the timer fired since the last activity,
  /// put the wakelock back the way the setting wants it.
  void _noteReaderActivity() {
    // Series page open: leave the flag for the return path to restore.
    if (_sleptSinceActivity && !_awayFromReader) _restoreWakelock();
  }

  /// Wakelock back per "Keep screen on"; any pending fire is answered.
  void _restoreWakelock() {
    _sleptSinceActivity = false;
    _screenController.undoSleepDim();
    final settings = ref.read(settingsProvider).value;
    if (settings != null) {
      _screenController.setKeepScreenOn(settings.keepScreenOn && !_outOfSight);
    }
  }

  /// A deadline already inside the warning lead (carried over from another
  /// reader or the series page) has had its warning timer go by: show it now.
  void _showWarningIfInLead() {
    final left = SleepTimer.instance.remaining;
    if (left != null && left > Duration.zero &&
        left <= SleepTimer.instance.warningLead && mounted) {
      setState(() => _showSleepWarning = true);
    }
  }

  /// Late, timer off, not yet nagged tonight (or a snooze is up): offer to
  /// start it. A snooze still running re-checks when it's due.
  Future<void> _maybeBedtimeReminder() async {
    // The bedtime card and the sleep timer are for a device in bed.
    if (isMac) return;
    if (SleepTimer.instance.remaining != null) return;
    final reminder = ref.read(bedtimeReminderProvider.notifier);
    if (!await reminder.claim(clock.now())) {
      final until = await reminder.snoozedUntil();
      final wait = until?.difference(clock.now());
      if (!mounted || wait == null || wait.isNegative) return;
      _bedtimeSnooze?.cancel();
      _bedtimeSnooze = Timer(wait, _maybeBedtimeReminder);
      return;
    }
    if (!mounted || SleepTimer.instance.remaining != null) return;
    setState(() => _showBedtime = true);
  }

  void _onMoonTap() {
    final settings = _settingsNow;
    SleepTimer.instance.start(nextMoonStep(
        remaining: SleepTimer.instance.remaining,
        startingMin: settings.sleepTimerMin));
    setState(() => _showSleepWarning = false);
  }

  /// Any banner action means the warning is answered — run it and hide.
  void _resolveSleepWarning(VoidCallback action) {
    action();
    setState(() => _showSleepWarning = false);
  }

  /// Public for the reader test harness.
  /// A tap in the middle turns nothing and shows nothing, which strands
  /// someone who forgot the first comic's hint: say it again, until they have
  /// had the controls up.
  void _onIdleTap(ReaderSettings settings) {
    if (!_foundControls) _clipHint(controlsHint(settings.tapZoneLayout));
  }

  void showChrome() {
    _foundControls = true;
    _noteReaderActivity();
    // Mid-hide counts as hidden: forward() cancels the reverse, whose
    // completion callback then never runs.
    if (_showToolbar && _overlayAnim.status != AnimationStatus.reverse) return;
    setState(() => _showToolbar = true);
    _overlayAnim.forward();
  }

  void hideChrome() {
    _noteReaderActivity();
    // The Aa and more menus hang off the bar; close them too (a volume-key
    // or remote page turn hides the bar under them).
    _closeSettings();
    if (_moreRoute case final r? when r.isActive) {
      Navigator.of(context).removeRoute(r);
    }
    if (!_showToolbar) return;
    _overlayAnim.reverse().then((_) {
      // A bar going away under the pointer sends no exit.
      _overChrome = false;
      if (mounted) setState(() => _showToolbar = false);
    });
  }

  /// Mac: the mouse moved over the reader.
  void _onMouseMove() {
    showChrome();
    if (!_overChrome) _restartIdle();
  }

  void _restartIdle() {
    _idleTimer?.cancel();
    _idleTimer = Timer(const Duration(seconds: 2), () {
      // Held up while something hangs off the chrome or covers the reader.
      if (_overChrome ||
          _quickSettingsOpen ||
          _moreOpen ||
          _jumpEditing.value ||
          _oneHandAt != null ||
          // Tab brought the keyboard to one of the controls.
          _onAControl ||
          ModalRoute.of(context)?.isCurrent == false) {
        return;
      }
      hideChrome();
    });
  }

  bool get _onAControl {
    final at = FocusManager.instance.primaryFocus;
    return isMac && at != null && at is! FocusScopeNode;
  }

  /// Mac: the pointer over a bar keeps the chrome up.
  Widget _holdsChrome(Widget child) => !isMac
      ? child
      : MouseRegion(
          // Only where the bar paints: the iPad-style rail fills the screen.
          hitTestBehavior: HitTestBehavior.deferToChild,
          onEnter: (_) {
            _overChrome = true;
            _idleTimer?.cancel();
          },
          onExit: (_) {
            _overChrome = false;
            _restartIdle();
          },
          child: child,
        );

  void _handleLeft(ReaderSettings settings) {
    if (_dir(settings) == 'rtl') {
      _handleVolumeUp();
    } else {
      _handleVolumeDown();
    }
  }

  void _handleRight(ReaderSettings settings) {
    if (_dir(settings) == 'rtl') {
      _handleVolumeDown();
    } else {
      _handleVolumeUp();
    }
  }

  void _onZoomChanged(bool zoomed) {
    if (_isZoomed != zoomed) {
      setState(() => _isZoomed = zoomed);
      if (!zoomed) {
        _lockedTransform = null;
        if (_bubbleStepsStale) {
          _bubbleStepsStale = false;
          _refreshBubbleSteps();
        }
      }
    }
  }

  void _onTransformEnd(Matrix4 transform) {
    final settings = _settingsNow;
    if (!settings.zoomLock) return;
    final scale = transform.entry(0, 0);
    if (scale <= 1.01) {
      _lockedTransform = null;
    } else if (_offStep) {
      // Only a real user zoom locks. A reader-set step (fit width, auto-zoom,
      // spread/panel/bubble) also ends interactions — a one-finger swipe up
      // does — and locking it would make every later swipe pan, not show chrome.
      _lockedTransform = transform.clone();
    }
  }

  Color _bgColor(String theme) {
    switch (theme) {
      case 'white':
      case 'paper': // legacy value
        return Colors.white;
      case 'sepia':
        return const Color(0xFFF4ECD8);
      default:
        return Colors.black;
    }
  }



  void _onImageLoaded(int page, int width, int height) {
    if (_imageDimensions[page] == (width, height) &&
        _readyPages.contains(page) &&
        !_partChanged.remove(page)) {
      return;
    }
    _partChanged.remove(page);
    // Cleanup was switched: the page on screen changes under the reader.
    final again = _readyPages.contains(page);
    _imageDimensions[page] = (width, height);
    _lookCloser();
    final isCurrent =
        ref.read(readerProvider(_readerKey)).value?.currentPage == page;
    try {
      if (isCurrent) {
        final settings = _settingsNow;
        if (settings.zoomLock && _lockedTransform != null) {
          _transformController.value = _lockedTransform!;
          _panController.setTransforms([_lockedTransform!]);
        } else {
          _recalculateTransforms(page, width, height,
              instant: true, keepPlace: again);
          _easeFromCover();
        }
      }
    } catch (e) {
      debugPrint('Transform calculation failed for page $page: $e');
    }
    // Always mark page as ready so it becomes visible even if transforms failed
    setState(() => _readyPages.add(page));
    if (isCurrent) CoverReveal.of(context)?.ready();

    _checkOnboarding();
  }

  /// Pages whose [_pageParts] changed since their size was last used.
  final Set<int> _partChanged = {};

  void _onPagePart(int page, Rect part) {
    if ((_pageParts[page] ?? CleanPageInfo.wholePage) == part) return;
    _pageParts[page] = part;
    _partChanged.add(page);
  }

  /// The part of [page] on show, in its sidecar's pixels.
  Rect _shownPart(int page, PageBubbles pb) {
    final part = _pageParts[page] ?? CleanPageInfo.wholePage;
    return Rect.fromLTRB(part.left * pb.width, part.top * pb.height,
        part.right * pb.width, part.bottom * pb.height);
  }

  /// Where the whole of [page] would sit on screen, cut borders included:
  /// [_displayRectFor] is the part on show.
  Rect? _wholePageRectFor(int page, Size viewport) {
    final shown = _displayRectFor(page, viewport);
    final part = _pageParts[page];
    if (shown == null || part == null) return shown;
    final w = shown.width / part.width, h = shown.height / part.height;
    return Rect.fromLTWH(
        shown.left - part.left * w, shown.top - part.top * h, w, h);
  }

  /// First-run hint: check once per reader session, after the first page
  /// the user sees has loaded.
  void _checkOnboarding() {
    if (_onboardingChecked) return;
    _onboardingChecked = true;
    // Opened part way through, its neighbors are loaded now, not at the first
    // turn.
    if (isMac) {
      final page = _initialPageApplied ? _shownPage : _startPage;
      _prefetcher?.onPageJump(
        targetPage: _spreadController == null || _units.isEmpty
            ? page
            : _units[unitOf(_units, page)].last,
        context: context,
      );
    }
    shouldShowTapZoneOnboarding().then((show) {
      if (!mounted) return;
      if (show) {
        setState(() => _showOnboarding = true);
      } else if (ref.read(zonePeekProvider) &&
          ref.read(settingsProvider).value?.tapZoneLayout != 'disabled') {
        setState(() => _peekZones = true);
      }
    });
  }

  /// Mac: a key was pressed over the first comic's hint, so it's done.
  void _dismissHint() {
    setState(() => _showOnboarding = false);
    markTapZoneOnboardingShown().ignore();
  }

  bool _coverEasePending = true;

  /// Under a cover flight the first page shows where the cover landed (the
  /// contain rect, identity) and eases to its first step once the cover has
  /// handed over, instead of appearing already zoomed.
  void _easeFromCover() {
    final reveal = CoverReveal.of(context);
    if (reveal == null || !_coverEasePending) return;
    _coverEasePending = false;
    final target = _transformController.value.clone();
    if (target.isIdentity()) return;
    _transformController.value = Matrix4.identity();
    reveal.shown.then((_) {
      if (mounted && _transformController.value.isIdentity()) {
        _animateTo(target);
      }
    });
  }

  Rect? _displayRectFor(int page, Size viewport) {
    final dims = _imageDimensions[page];
    if (dims == null) return null;
    return calculateDisplayRect(
      imageWidth: dims.$1,
      imageHeight: dims.$2,
      viewportWidth: viewport.width,
      viewportHeight: viewport.height,
      fit: BoxFit.contain,
    );
  }

  void _handleDoubleTap(Offset positionInOverlay) {
    if (isMac && _settingsNow.readingMode == 'scroll') {
      _scrollReaderKey.currentState?.toggleZoom(positionInOverlay);
      return;
    }
    final state = ref.read(readerProvider(_readerKey)).value;
    if (state == null) return;
    final page = state.currentPage;
    final viewport = MediaQuery.of(context).size;
    final displayRect = _spreadController != null
        ? _spreadPageRects()
            .values
            .fold<Rect?>(null, (all, r) => all?.expandToInclude(r) ?? r)
        : _displayRectFor(page, viewport);
    if (displayRect == null) return;

    // Collapse any active multi-step sequence so InteractiveViewer is in single-step mode.
    // Balloon steps stay: the next tap animates back to the next balloon's step.
    final settings = _settingsNow;
    if (_panController.hasMultipleSteps && !_bubbleActive(page, settings) && !_panelActive(page, settings)) {
      _panController.setTransforms([Matrix4.identity()]);
    }

    final currentScale = _transformController.value.entry(0, 0);
    final isCurrentlyZoomed = currentScale > 1.5;

    final Matrix4 target;
    if (isCurrentlyZoomed) {
      target = Matrix4.identity();
    } else {
      target = zoomAroundPoint(
        imagePoint: positionInOverlay,
        targetScale: 2.5,
        viewport: viewport,
        displayRect: displayRect,
      );
    }

    _animateTo(target);
  }

  /// The pan-sequence steps for an image of the given size in [viewport].
  List<Matrix4> _transformsFor(
      int imageWidth, int imageHeight, Size viewport, ReaderSettings settings) {
    // Always compute where the image actually renders (contain)
    final containRect = calculateDisplayRect(
      imageWidth: imageWidth,
      imageHeight: imageHeight,
      viewportWidth: viewport.width,
      viewportHeight: viewport.height,
      fit: BoxFit.contain,
    );
    return calculatePageTransforms(
      containRect: containRect,
      viewportSize: viewport,
      // Spread zoom steps are Pro, and free in the guided-zoom trial
      // issues; elsewhere a spread shows whole.
      isSpread: (ref.read(proProvider) ||
              inZoomTrial(ref.read(sharedPrefsProvider), _comicId)) &&
          isSpread(imageWidth, imageHeight),
      isPortrait: viewport.height > viewport.width,
      isRtl: _dir(settings) == 'rtl',
      fitMode: macFit(settings.pageFit),
      imageSize: Size(imageWidth.toDouble(), imageHeight.toDouble()),
      devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
    );
  }

  /// The Mac's two-finger double tap (smart magnify), at [viewPoint] in view
  /// coordinates: from the page's fit step to 100% with that point held
  /// still, from anywhere else back to the fit step. In Continuous all pages
  /// get bigger together.
  void handleSmartZoom(Offset viewPoint) {
    final settings = _settingsNow;
    if (settings.readingMode != 'page') {
      _scrollReaderKey.currentState?.toggleZoom(viewPoint);
      return;
    }
    if (_spreadController != null) return _smartZoomPair(viewPoint);
    final page = ref.read(readerProvider(_readerKey)).value?.currentPage;
    final dims = page == null ? null : _imageDimensions[page];
    if (page == null || dims == null) return;
    final viewport = MediaQuery.sizeOf(context);
    final fit = _stepsFor(page, dims.$1, dims.$2, viewport, settings).first;
    final m = _transformController.value;
    final atFit = (m.entry(0, 0) - fit.entry(0, 0)).abs() < 0.01 * fit.entry(0, 0) &&
        (m.getTranslation() - fit.getTranslation()).length < 4;
    if (!atFit) {
      _recalculateTransforms(page, dims.$1, dims.$2);
      return;
    }
    final display = _displayRectFor(page, viewport)!;
    _animateTo(zoomAroundPoint(
      imagePoint: _transformController.toScene(viewPoint),
      screenPoint: viewPoint,
      targetScale: originalScale(Size(dims.$1.toDouble(), dims.$2.toDouble()),
          MediaQuery.devicePixelRatioOf(context), display),
      viewport: viewport,
      displayRect: display,
    ));
  }

  /// [handleSmartZoom] in Two Pages: 100% of the page under the fingers.
  void _smartZoomPair(Offset viewPoint) {
    final rects = _spreadPageRects();
    if (rects.isEmpty) return;
    if (_offStep) return _animateTo(_panController.currentTransform);
    final at = _transformController.toScene(viewPoint);
    // Beside the pages, or between them: the nearest.
    double away(Rect r) => (at.dx - r.center.dx).abs();
    final (page, rect) = rects.entries
        .map((e) => (e.key, e.value))
        .reduce((a, b) => away(b.$2) < away(a.$2) ? b : a);
    final size = _pairSize(page);
    if (size == null) return;
    _animateTo(zoomAroundPoint(
      imagePoint: at,
      screenPoint: viewPoint,
      targetScale:
          originalScale(size, MediaQuery.devicePixelRatioOf(context), rect),
      viewport: MediaQuery.sizeOf(context),
      displayRect: rects.values.reduce((a, b) => a.expandToInclude(b)),
    ));
  }

  /// Mac: the wheel moves a page that is bigger than the window, and at its
  /// edge, or on a page that fits, does what the arrow keys do. A page read to
  /// its edge turns only with a new turn of the wheel, so rolling on doesn't
  /// skip the page's end.
  void _onWheel(Offset delta) {
    final now = clock.now();
    if (_wheelAt == null || now.difference(_wheelAt!) > const Duration(milliseconds: 250)) {
      _wheelMoved = false;
    }
    _wheelAt = now;
    _noteReaderActivity();
    // One notch can be many events: one step for all of them.
    if (_panAnim.isAnimating ||
        (_wheelStepAt != null &&
            now.difference(_wheelStepAt!) < const Duration(milliseconds: 400))) {
      return;
    }
    if (_moveZoomed(delta)) {
      _wheelMoved = true;
      return;
    }
    if (_wheelMoved || delta.dy == 0) return;
    _wheelStepAt = now;
    _keyStep(delta.dy > 0,
        _settingsNow);
  }

  /// Moves a page that is bigger than the window by [delta], as far as its
  /// edges. False when it can't go that way. [glide] is for the keys: another
  /// press on the way goes on from where the last one ends.
  bool _moveZoomed(Offset delta, {bool glide = false}) {
    final page = ref.read(readerProvider(_readerKey)).value?.currentPage;
    final settings = _settingsNow;
    final m = glide && _panAnim.isAnimating && _panGoal != null
        ? _panGoal!
        : _transformController.value;
    final scale = m.entry(0, 0);
    if (page == null || scale <= 1.01) return false;
    // Guided zoom puts the page where each panel or balloon needs it.
    if ((!_offStep || _panAnim.isAnimating) &&
        (_panelActive(page, settings) || _bubbleActive(page, settings))) {
      return false;
    }
    final view = MediaQuery.sizeOf(context);
    final rect = _spreadController != null
        ? _spreadPageRects()
            .values
            .fold<Rect?>(null, (all, r) => all?.expandToInclude(r) ?? r)
        : _displayRectFor(page, view);
    if (rect == null) return false;
    double along(double at, double by, double start, double end, double room) =>
        (end - start) * scale <= room + 0.5
            ? at
            : (at - by).clamp(room - end * scale, -start * scale);
    final x = along(m.entry(0, 3), delta.dx, rect.left, rect.right, view.width);
    final y = along(m.entry(1, 3), delta.dy, rect.top, rect.bottom, view.height);
    if ((x - m.entry(0, 3)).abs() < 0.5 && (y - m.entry(1, 3)).abs() < 0.5) {
      return false;
    }
    final to = m.clone()
      ..setEntry(0, 3, x)
      ..setEntry(1, 3, y);
    if (glide) {
      _animateTo(to);
    } else {
      _transformController.value = to;
    }
    if (_lockedTransform != null) _lockedTransform = to.clone();
    // The next arrow goes on from here.
    _panController.jumpToNearest(to, view);
    return true;
  }

  Future<Object?> _onReaderChannel(MethodCall call) async {
    if (call.method == 'visible' && mounted) {
      _setOutOfSight(window: call.arguments != true);
    }
    if (call.method == 'fullScreen' && mounted) {
      setState(() => _fullScreen = call.arguments == true);
    }
    if (call.method == 'smartZoom' && mounted) {
      final a = call.arguments as Map;
      handleSmartZoom(Offset((a['x'] as num).toDouble(), (a['y'] as num).toDouble()));
    }
    return null;
  }

  /// The page has been pinched or dragged away from what the current step shows.
  /// Not the same as [_isZoomed]: fit-width steps are scaled but not zoomed.
  bool get _offStep {
    final m = _transformController.value, step = _panController.currentTransform;
    if ((m.entry(0, 0) - step.entry(0, 0)).abs() > 0.01 * step.entry(0, 0)) return true;
    // mid-step the page is still travelling to the step's place; that's not off it
    if (_panAnim.isAnimating) return false;
    return (m.getTranslation() - step.getTranslation()).length > 4;
  }

  /// The user owns the transform: pinched off the step, or a zoom-lock carried
  /// over a page turn (which makes the locked transform the step). One-finger
  /// drags pan, and a swipe up doesn't show the chrome.
  bool get _userZoomed {
    final settings = _settingsNow;
    return _offStep || (settings.zoomLock && _lockedTransform != null);
  }

  /// Bubble steps replace chunk pan on [page] only when every condition in the
  /// spec's "Fallback" list holds.
  bool _bubbleActive(int page, ReaderSettings settings) {
    final pb = _bubbles[page];
    if (!settings.bubbleZoom || settings.zoomLock || settings.readingMode != 'page') return false;
    if (pb == null || pb.bubbles.isEmpty) return false;
    // A spread on a portrait screen renders too small for readable pop-outs; keep its spread pan.
    final view = MediaQuery.sizeOf(context);
    return !(isSpread(pb.width, pb.height) && view.height > view.width);
  }

  /// Panel steps replace chunk pan on [page] with panels mode and at least two
  /// panels. Unlike balloons, a spread on a portrait screen keeps them.
  bool _panelActive(int page, ReaderSettings settings) {
    final pb = _bubbles[page];
    if (settings.zoomMode != 'panels' || settings.zoomLock || settings.readingMode != 'page') return false;
    return pb != null && pb.panels.length >= 2;
  }

  /// [pb]'s panels in the reading direction in force. Anything that
  /// goes by step number indexes this list, never [PageBubbles.panels].
  List<Rect> _panelsOf(PageBubbles pb, ReaderSettings settings) =>
      pb.panelsFor(rtl: _dir(settings) == 'rtl');

  /// [_panelsOf] on the page's image: measured from the shown part's corner.
  List<Rect> _panelsShown(int page, PageBubbles pb, ReaderSettings settings) {
    final from = _shownPart(page, pb).topLeft;
    return [for (final p in _panelsOf(pb, settings)) p.shift(-from)];
  }

  /// Panel step k's box on the unmoved page, in screen coordinates.
  Rect? _panelRectOnScreen(int page, int k, Size viewport, ReaderSettings settings) {
    final pb = _bubbles[page];
    final display = _displayRectFor(page, viewport);
    if (pb == null || display == null || k < 1 || k > pb.panels.length) return null;
    return panelOnScreen(display, _shownPart(page, pb).size, _panelsShown(page, pb, settings)[k - 1]);
  }

  /// The steps for [page]: n + 1 for a page with n balloons (a chain of joined
  /// balloons counts as one), else today's transforms.
  List<Matrix4> _stepsFor(int page, int imageWidth, int imageHeight, Size viewport,
      ReaderSettings settings) {
    if (_panelActive(page, settings)) {
      final pb = _bubbles[page]!;
      final display = _displayRectFor(page, viewport);
      if (display != null) {
        // iPad, fit width on a sideways screen: the page keeps that scale and
        // each step scrolls the panel into view under its pop-out.
        final fit = _transformsFor(imageWidth, imageHeight, viewport, settings).first.entry(0, 0);
        if (LayoutBreakpoint.isTablet(context) && fit > 1.001 && !isSpread(imageWidth, imageHeight)) {
          final px = _shownPart(page, pb).size;
          return bubbleScrollSteps(
            scale: fit,
            page: display,
            screen: viewport,
            steps: [for (final p in _panelsShown(page, pb, settings)) (panelOnScreen(display, px, p), null)],
          );
        }
        return panelSteps(
          page: display,
          pagePx: _shownPart(page, pb).size,
          screen: viewport,
          panels: _panelsShown(page, pb, settings),
          popout: LayoutBreakpoint.isTablet(context),
        );
      }
    }
    if (!_bubbleActive(page, settings)) {
      return _transformsFor(imageWidth, imageHeight, viewport, settings);
    }
    // ponytail: n + 1 contain-fit steps. The overlay draws balloon step
    // `currentIndex` (0 = whole page), so tap zones, volume keys and land-at-end
    // on page-back all step balloons with no new code paths. The page only
    // slides, never scales: just far enough for a tailed pop-out to grow out
    // of its tail and still fit on screen.
    final groups = bubbleGroups(_bubbles[page]!, _bubbleMasks[page]);
    // Fit width on a sideways screen: the page stays at that scale and each
    // step scrolls it (bubbleScrollSteps).
    final fit = _transformsFor(imageWidth, imageHeight, viewport, settings).first.entry(0, 0);
    final display = _displayRectFor(page, viewport);
    if (fit > 1.001 && display != null && !isSpread(imageWidth, imageHeight)) {
      return bubbleScrollSteps(
        scale: fit,
        page: display,
        screen: viewport,
        steps: [for (final g in groups) _bubbleStepRect(page, g, viewport) ?? (Rect.zero, null)],
      );
    }
    return [
      Matrix4.identity(),
      for (final g in groups)
        () {
          final (on, tail) = _bubbleStepRect(page, g, viewport) ?? (Rect.zero, null);
          if (tail == null) return Matrix4.identity();
          final slide = popoutSlide(
            popoutRect(
              on,
              viewport,
              tail: tail,
              clamp: false,
              maxScale: g.length > 1 ? chainPopScale : maxPopScale,
            ),
            viewport,
          );
          return Matrix4.translationValues(slide.dx, slide.dy, 0);
        }(),
    ];
  }

  /// Where balloon step [group]'s crops and tail tip sit on the unmoved page.
  (Rect, Offset?)? _bubbleStepRect(int page, List<Bubble> group, Size viewport) {
    final pb = _bubbles[page];
    final display = _wholePageRectFor(page, viewport);
    if (pb == null || display == null) return null;
    final s = display.width / pb.width;
    Offset onScreen(Offset p) => display.topLeft + p * s;
    final masks = _bubbleMasks[page];
    final all = group
        .map((b) => masks?[b.label]?.pageRect ?? paddedBubbleRect(b, pb))
        .reduce((a, b) => a.expandToInclude(b));
    final tail = group.map((b) => masks?[b.label]?.tail).nonNulls.firstOrNull;
    return (
      Rect.fromPoints(onScreen(all.topLeft), onScreen(all.bottomRight)),
      tail == null ? null : onScreen(tail),
    );
  }

  Future<void> _loadBubbles(int page) async {
    final settings = _settingsNow;
    final repo = _bubbleRepo;
    if (settings.zoomMode == 'off' || settings.zoomLock || repo == null) return;
    if (!_bubbleLoading.add(page)) return;
    final turns = _turnsOf(page);
    try {
      // What the server has is for the page as it lies in the file.
      var pb = _bubbles[page] ??
          (_serverBubbles && turns == 0 ? await repo.forPage(_comicId, page) : null);
      if (pb == null && settings.zoomMode == 'panels') {
        pb = await repo.detectedPanels(_comicId, page, () => _pageImageFor(page),
            turns: turns);
      }
      if (mounted && _turnsOf(page) != turns) {
        // Turned meanwhile: these are for how it was.
        scheduleMicrotask(() => _loadBubbles(page));
        return;
      }
      if (!mounted || pb == null || (pb.bubbles.isEmpty && pb.panels.isEmpty)) return;
      final isNew = !_bubbles.containsKey(page);
      _bubbles[page] = pb;
      final dims = _imageDimensions[page];
      // A late sidecar only takes over a page the reader hasn't started panning or zoomed.
      if (isNew && _shownPage == page && dims != null && _panController.currentIndex == 0 && !_offStep) {
        _recalculateTransforms(page, dims.$1, dims.$2, instant: true);
      }
      setState(() {});
      if (pb.bubbles.isNotEmpty) _ensureMasks(page);
    } catch (e) {
      debugPrint('bubbles: page $page: $e'); // the page keeps chunk pan
    } finally {
      _bubbleLoading.remove(page);
    }
  }

  /// Builds a page's balloon cut-outs once both its sidecar and its image
  /// provider are known: from the full-resolution page when it resolves, else
  /// from the stored label alone. Until then balloons pop out as rounded rects.
  Future<void> _ensureMasks(int page) async {
    // Only bubble zoom uses cut-outs and the art map; panels mode skips the page decode.
    if (!(_settingsNow.bubbleZoom)) return;
    final pb = _bubbles[page], provider = _pageProviders[page];
    if (pb == null || provider == null || _bubbleMasks.containsKey(page)) return;
    if (!_maskBuilding.add(page)) return;
    ui.Image? image;
    try {
      try {
        image = await _wholePageImage(provider).timeout(const Duration(seconds: 10));
      } catch (e) {
        debugPrint('bubbles: page $page image unavailable, using the stored mask: $e');
      }
      Map<int, BubbleMask> masks;
      try {
        masks = await buildBubbleMasks(pb, page: image);
      } catch (e) {
        // Bad mask PNG from the host job: pop out with the rounded-rect fallback.
        debugPrint('bubbles: page $page mask unusable: $e');
        masks = {};
      }
      if (!mounted) {
        for (final m in masks.values) {
          m.image.dispose();
        }
        return;
      }
      _bubbleMasks[page] = masks;
      if (image != null) {
        try {
          _bubbleArt[page] = await buildArtMap(pb, image); // ponytail: reads the page's pixels a second time
        } catch (e) {
          debugPrint('bubbles: page $page no art map: $e'); // pop-outs place by tail alone
        }
        if (!mounted) return;
      }
      // Cut-outs merge chains into one step and give tails their slide:
      // re-step a page not yet started.
      final dims = _imageDimensions[page];
      if (_shownPage == page && dims != null && _panController.currentIndex == 0 && !_offStep &&
          _bubbleActive(page, _settingsNow)) {
        _recalculateTransforms(page, dims.$1, dims.$2, instant: true);
      }
      setState(() {});
    } finally {
      image?.dispose();
      _maskBuilding.remove(page);
    }
  }

  /// The decoded page behind [provider] (an image-cache hit for the page on screen).
  /// The decoded page for on-device panels: the provider the page view built,
  /// else the network page under the prefetcher's cache key. Null for a
  /// downloaded page the view hasn't built yet ([onPageProvider] retries it).
  Future<ui.Image?> _pageImageFor(int page) async {
    final provider = _pageProviders[page] ??
        (_localPagesPath == null
            ? TurnedPageImage.of(
                CachedNetworkImageProvider(
                    ref.read(apiClientProvider).pageUrl(_comicId, page)),
                _turnsOf(page))
            : null);
    if (provider == null) return null;
    try {
      return await _wholePageImage(provider).timeout(const Duration(seconds: 10));
    } catch (e) {
      debugPrint('panels: page $page image unavailable: $e');
      return null;
    }
  }

  /// The page as it comes from the server or the disk, for what is stored per
  /// whole page (panels, balloon cut-outs). Not left in the image cache beside
  /// the cleaned one.
  Future<ui.Image> _wholePageImage(ImageProvider shown) async {
    if (shown is! CleanPageImage) return _resolvePageImage(shown);
    try {
      return await _resolvePageImage(shown.page);
    } finally {
      shown.page.evict().ignore();
    }
  }

  Future<ui.Image> _resolvePageImage(ImageProvider provider) {
    final done = Completer<ui.Image>();
    final stream = provider.resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    listener = ImageStreamListener((info, _) {
      stream.removeListener(listener);
      if (!done.isCompleted) done.complete(info.image.clone());
      info.dispose();
    }, onError: (Object e, StackTrace? st) {
      stream.removeListener(listener);
      if (!done.isCompleted) done.completeError(e, st);
    });
    stream.addListener(listener);
    return done.future;
  }

  /// Mask images are small but add up over a 1,000-page collection: keep ±2 pages.
  void _evictBubbleMasks(int current) {
    _bubbleArt.removeWhere((page, _) => (page - current).abs() > 2);
    _bubbleMasks.removeWhere((page, masks) {
      if ((page - current).abs() <= 2) return false;
      for (final m in masks.values) {
        m.image.dispose();
      }
      return true;
    });
  }

  /// The page on screen. Reader state lags the PageView until the first
  /// post-frame goToPage, so prefer the controller, then initialPage.
  int get _shownPage => _pageController.hasClients
      ? (_pageController.page?.round() ?? _startPage)
      : _startPage;

  /// Set when a settings change arrives while the page is zoomed; applied on unzoom.
  bool _bubbleStepsStale = false;

  /// Setting or zoom lock changed: rebuild the current page's steps from scratch,
  /// but never snap a zoomed page back to fit.
  void _refreshBubbleSteps() {
    final page = _shownPage;
    final dims = _imageDimensions[page];
    if (_offStep) {
      _bubbleStepsStale = true;
    } else if (dims != null) {
      _recalculateTransforms(page, dims.$1, dims.$2,
          instant: true, keepPlace: true);
    }
    _loadBubbles(page);
    _loadBubbles(page + 1);
  }

  /// Long-press swaps a popped-out balloon with the next. It does not clip a
  /// panel: a thumb resting on the page while carrying the iPad set that off.
  /// Clipping is ⋯ → Clip a panel (the armed tap) only.
  ///
  /// With the one-handed Thumb layout it opens the thumb's controls instead,
  /// balloon steps included. A resting thumb can open them too, which is why
  /// they act only on a tap and close on a tap anywhere else; the other
  /// layouts keep the long press to balloons.
  void _handleLongPress(ReaderSettings settings, Offset pos) {
    if (settings.tapZoneLayout == 'thumb' && settings.readingMode == 'page') {
      _openOneHandMenu(pos);
      return;
    }
    _handleBubbleLongPress(settings);
  }

  // ponytail: one-handed reading is free. A Pro gate would go here, the
  // one place the menu opens (and on the Thumb option in ControlsGroup).
  void _openOneHandMenu(Offset pos) {
    hideChrome();
    setState(() => _oneHandAt = pos);
  }

  void _closeOneHandMenu() {
    if (_oneHandAt != null) setState(() => _oneHandAt = null);
  }

  /// The menu's Panels button: guided zoom on or off. Turning it on is
  /// gated as the Aa panel's ZOOM row is (Pro, or a free trial issue).
  void _toggleOneHandPanels(ReaderSettings global) {
    _closeOneHandMenu();
    final settings = _effective(global);
    // Zoom left on for upright reading isn't showing over two pages.
    if (settings.zoomMode != 'off' && _spreadController == null) {
      _saveSettings(settings.copyWith(zoomMode: 'off'), settings);
      return;
    }
    if (!ref.read(proProvider) &&
        !zoomTrialCovers(ref.read(sharedPrefsProvider), _comicId)) {
      showProSheet(context,
                  reason: zoomTrialOver, feature: ProFeature.zoom);
      return;
    }
    _saveSettings(
        settings.copyWith(
            zoomMode: settings.zoomMode == 'off' ? 'panels' : null,
            // Two pages have no zoom steps. (On the Mac [_keepLayout] does this.)
            pageLayout: _spreadController != null && !isMac ? 'single' : null),
        settings);
  }

  /// Mac: ⌘4 and View → Guided View.
  void _toggleGuided() {
    if (!offersZoom(gutter: ref.read(isCustomSourceProvider))) return;
    final s = _effective(_settingsNow);
    final on = !_guided(s);
    _saveSettings(
        on
            ? s.copyWith(
                zoomMode: 'panels',
                zoomLock: false,
                readingMode: 'page',
                pageLayout: 'single')
            : s.copyWith(zoomMode: 'off'),
        s);
    _clipHint(on ? 'Guided View is on.' : 'Guided View is off.');
  }

  /// Whether pages are read panel by panel (or balloon by balloon).
  bool _guided(ReaderSettings s) =>
      s.zoomMode != 'off' && layoutOf(s) == 'single' && !s.zoomLock;

  /// Mac: tells the menu bar about the comic, once this frame is done.
  void _tellMenuBar(ReaderState state, ReaderSettings settings) {
    final page = state.currentPage, count = state.info?.pageCount ?? 0;
    // A page inside this comic (a panel, Settings) has the menus then.
    final inFront = ModalRoute.isCurrentOf(context) ?? true;
    final scroll = settings.readingMode == 'scroll';
    // The jump field and the Aa menu have the arrow keys.
    final turns = !_jumpEditing.value && !_quickSettingsOpen;
    final ReaderMenu? menu = !inFront
        ? null
        : (
            layout: layoutOf(settings),
            guided: _guided(settings),
            canGuide: offersZoom(gutter: ref.read(isCustomSourceProvider)),
            canGoOn: turns &&
                page < count &&
                (page < count - 1 ||
                    state.hasSeriesContext ||
                    scroll ||
                    _panController.hasMultipleSteps),
            canGoBack:
                turns && (page > 0 || scroll || _panController.hasMultipleSteps),
            hasNextIssue: _nextReadable(state).issue != null,
            onPage: page < count,
            bookmarked: state.bookmarks.any((b) => b.pageNum == page),
            rtl: _dir(settings) == 'rtl',
          );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _menuBar.show(this, menu);
    });
  }

  /// Mac: the window has the comic's name, and its title bar the page's color.
  void _tellWindow(ReaderState? state, ReaderSettings settings) {
    final now = (
      title: _topBarTitle(state),
      background: _bgColor(settings.theme),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _window.show(this, now);
    });
  }

  /// The quarter turns [page] is shown with; only the Mac has any.
  Map<int, int> get _turned => isMac
      ? ref.read(turnedPagesProvider)[_comicId] ?? const {}
      : const {};
  int _turnsOf(int page) => _turned[page] ?? 0;

  /// Mac: shows [page] a quarter turn further to the right, now and each time
  /// this comic is read.
  void _rotatePage([int? page]) {
    final state = ref.read(readerProvider(_readerKey)).value;
    page ??= state?.currentPage;
    if (page == null || page >= (state?.info?.pageCount ?? 0)) return;
    ref.read(turnedPagesProvider.notifier).turn(_comicId, page).ignore();
    // All of it was measured on the page as it was.
    _bubbles.remove(page);
    _bubbleSteps.remove(page);
    _bubbleArt.remove(page);
    for (final m in _bubbleMasks.remove(page)?.values ?? const <BubbleMask>[]) {
      m.image.dispose();
    }
    _pageProviders.remove(page);
    _pageParts.remove(page);
    _spreadSizes.remove(page);
    _panAnim.stop();
    _lockedTransform = null;
    setState(() {});
  }

  /// Mac: pages shown with more pixels than they came with are asked for
  /// larger, once nothing has moved for a moment. They stay until the page is
  /// turned.
  void _lookCloser() {
    if (!_larger) return;
    _sharpWait?.cancel();
    _sharpWait = Timer(const Duration(milliseconds: 200), () {
      if (!mounted) return;
      final page = ref.read(readerProvider(_readerKey)).value?.currentPage;
      final rect = page == null
          ? null
          : _displayRectFor(page, MediaQuery.sizeOf(context));
      final shown = _spreadController != null
          ? _spreadPageRects()
          : {?page: ?rect};
      final scale = _transformController.value.entry(0, 0) *
          MediaQuery.devicePixelRatioOf(context);
      final sharp = {
        for (final MapEntry(key: p, value: rect) in shown.entries)
          if (_sharp.contains(p) ||
              rect.width * scale > (_decodedSize(p)?.width ?? double.infinity) * 1.1)
            p,
      };
      if (!setEquals(sharp, _sharp)) setState(() => _sharp = sharp);
    });
  }

  String _sharpUrl(int page) =>
      '${ref.read(apiClientProvider).pageUrl(_comicId, page)}?zoom=2';

  void _toggleBookmark() {
    final state = ref.read(readerProvider(_readerKey)).value;
    if (state == null || state.currentPage >= (state.info?.pageCount ?? 0)) return;
    final notifier = ref.read(readerProvider(_readerKey).notifier);
    notifier.toggleBookmark(state.currentPage);
    // The button that shows it may be out of sight.
    _clipHint(notifier.isBookmarked(state.currentPage)
        ? 'Page ${state.currentPage + 1} is bookmarked.'
        : 'Bookmark removed.');
    setState(() {});
  }

  void _openSettingsFromMenu() {
    final from = _oneHandAt;
    _closeOneHandMenu();
    _openSettings(from: from);
  }

  bool _handleBubbleLongPress(ReaderSettings settings) {
    final page = ref.read(readerProvider(_readerKey)).value?.currentPage;
    if (page == null || _offStep || !_bubbleActive(page, settings)) return false;
    final pb = _bubbles[page]!;
    final steps = _bubbleSteps[page];
    final k = _panController.currentIndex; // 0 = whole page, k = step k
    if (steps == null || k < 1 || k >= steps.length) return false;
    final g = steps[k - 1];
    steps[k - 1] = steps[k];
    steps[k] = g;
    pb.applyOrder([for (final s in steps) for (final b in s) b.label]);
    HapticFeedback.selectionClick();
    setState(() {});
    _bubbleRepo?.saveOrder(_comicId, page, pb);
    return true;
  }

  /// The panel being clipped, on screen; outlined until the share sheet closes.
  Rect? _clipOutline;

  /// Crops the panel under [pos] from the full page and opens the share sheet
  /// (Save Image, Copy, Messages...). Off a panel, or on a page without panel
  /// data, says so instead.
  Future<void> _clipPanel(ReaderSettings settings, Offset pos) async {
    var page = ref.read(readerProvider(_readerKey)).value?.currentPage;
    Rect? spreadRect;
    if (_spreadController != null) {
      // Two pages: the one under the tap.
      final at = _transformController.toScene(pos);
      final hit = _spreadPageRects().entries.where((e) => e.value.contains(at)).firstOrNull;
      if (hit == null) return _clipHint('No panel here. Tap inside a panel to clip it.');
      (page, spreadRect) = (hit.key, hit.value);
    }
    final provider = page == null ? null : _pageProviders[page];
    if (page == null || provider == null || settings.readingMode != 'page' || _clipOutline != null) return;
    ui.Image? image;
    try {
      // Sidecars load only with zoom on; with it off, fetch this one now.
      final clipped = page;
      final turns = _turnsOf(page);
      var pb = _bubbles[page] ??
          (turns == 0 ? await _bubbleRepo?.forPage(_comicId, page) : null);
      // LCS sends no panels: the Mac finds them itself, as guided zoom does.
      if (isMac && (pb == null || pb.panels.isEmpty)) {
        pb = await _bubbleRepo?.detectedPanels(
            _comicId, clipped, () => _pageImageFor(clipped), turns: turns);
      }
      final display = !mounted
          ? null
          : spreadRect ?? _displayRectFor(page, MediaQuery.sizeOf(context));
      if (display == null || !mounted) return;
      if (pb == null || pb.panels.isEmpty) {
        return _clipHint(isMac
            ? 'No panels found on this page.'
            : 'No panels detected on this page yet.');
      }
      final part = _shownPart(page, pb);
      final pagePx = part.size;
      final m = _transformController.value;
      final k = _panController.currentIndex;
      // A panel step clips its panel wherever the press lands: on the iPad it covers the page.
      final Rect? panel = spreadRect == null && _panelActive(page, settings) && k >= 1 && k <= pb.panels.length && !_offStep
          ? _panelsShown(page, pb, settings)[k - 1]
          : panelAt([for (final p in pb.panels) p.shift(-part.topLeft)], (MatrixUtils.transformPoint(Matrix4.inverted(m), pos) - display.topLeft) /
              (display.width / pagePx.width));
      if (panel == null) return _clipHint('No panel here. Tap inside a panel to clip it.');
      final outline = MatrixUtils.transformRect(m, panelOnScreen(display, pagePx, panel));
      HapticFeedback.mediumImpact();
      setState(() => _clipOutline = outline);
      image = await _resolvePageImage(provider).timeout(const Duration(seconds: 10));
      final file = await _panelPng(image, panel, pagePx, page);
      if (!mounted) return;
      await Share.shareXFiles([XFile(file.path, mimeType: 'image/png')], sharePositionOrigin: outline);
    } catch (e) {
      debugPrint('clip: page $page: $e');
    } finally {
      image?.dispose();
      if (mounted && _clipOutline != null) setState(() => _clipOutline = null);
    }
  }

  void _clipHint(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 2)));
  }

  /// [panel] cut from the decoded [image] (both the page's shown part, [pagePx]
  /// in the sidecar's pixels), as a PNG in the temp dir.
  Future<File> _panelPng(ui.Image image, Rect panel, Size pagePx, int page) async {
    final k = image.width / pagePx.width; // the decoded page can differ in size from the sidecar's
    final r = panel.intersect(Offset.zero & pagePx);
    final src = Rect.fromLTRB(r.left * k, r.top * k, r.right * k, r.bottom * k);
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawImageRect(image, src, Offset.zero & src.size, Paint());
    final picture = recorder.endRecording();
    final clip = await picture.toImage(src.width.round(), src.height.round());
    try {
      final png = await clip.toByteData(format: ui.ImageByteFormat.png);
      final file = File(p.join((await getTemporaryDirectory()).path, 'panel-p${page + 1}.png'));
      return file.writeAsBytes(png!.buffer.asUint8List());
    } finally {
      clip.dispose();
      picture.dispose();
    }
  }

  /// The first time a balloon pops out, say how to fix a wrong order; never again.
  void _queueSwapHint() {
    final prefs = ref.read(sharedPrefsProvider);
    if (_swapHintQueued || (prefs.getBool(_swapHintKey) ?? false)) return;
    _swapHintQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      prefs.setBool(_swapHintKey, true);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Wrong order? Long-press to swap this balloon with the next.')),
      );
    });
  }

  Widget? _buildBubbleOverlay(int page, ReaderSettings settings) {
    final k = _panController.currentIndex;
    final pb = _bubbles[page];
    final steps = _bubbleSteps[page];
    final provider = _pageProviders[page];
    if (k == 0 || _offStep || pb == null || steps == null || provider == null) return null;
    if (!_bubbleActive(page, settings) || k > steps.length) return null;
    _queueSwapHint();
    final at = _bubbleStepRect(page, steps[k - 1], MediaQuery.sizeOf(context));
    if (at == null) return null;
    final (on, tail) = at;
    // Placed against where the step's slide is taking the page, not where it is now.
    final m = _panController.currentTransform;
    final masks = _bubbleMasks[page];
    final parts = [
      for (final b in steps[k - 1])
        (src: masks?[b.label]?.pageRect ?? paddedBubbleRect(b, pb), mask: masks?[b.label]?.image),
    ];
    // The image is the shown part of the page.
    final from = _shownPart(page, pb).topLeft;
    return BubblePopOverlay(
      pageImage: provider,
      parts: [for (final p in parts) (src: p.src.shift(-from), mask: p.mask)],
      onScreen: MatrixUtils.transformRect(m, on),
      tail: tail == null ? null : MatrixUtils.transformPoint(m, tail),
      artCost: _artCost(page, m, parts.map((p) => p.src).reduce((a, b) => a.expandToInclude(b))),
      label: steps[k - 1].first.label,
    );
  }

  /// iPad panel zoom: the current panel lifted out over the unmoved page.
  Widget? _buildPanelOverlay(int page, ReaderSettings settings) {
    final k = _panController.currentIndex;
    final provider = _pageProviders[page];
    if (k == 0 || _offStep || provider == null || !LayoutBreakpoint.isTablet(context)) return null;
    if (!_panelActive(page, settings)) return null;
    final pb = _bubbles[page]!;
    final on = _panelRectOnScreen(page, k, MediaQuery.sizeOf(context), settings);
    if (on == null) return null;
    return BubblePopOverlay(
      pageImage: provider,
      parts: [(src: _panelsShown(page, pb, settings)[k - 1], mask: null)],
      onScreen: MatrixUtils.transformRect(_panController.currentTransform, on),
      label: k,
      maxScale: 1.5,
      heightCap: 0.85,
      // A panel too wide to grow still lifts out at its own size, so every
      // step shows which panel is current.
      minScale: 1,
      minGrowth: 1,
    );
  }

  /// Panel zoom's dim: a hole at the current panel, or none between steps.
  Widget _buildPanelDim(int page, ReaderSettings settings) {
    final k = _panController.currentIndex;
    Rect? hole;
    // Mid-slide the scale is off the step's; that's travel, not a pinch: keep the hole.
    if (settings.panelDim && k > 0 && (_panAnim.isAnimating || !_offStep) && _panelActive(page, settings)) {
      final on = _panelRectOnScreen(page, k, MediaQuery.sizeOf(context), settings);
      if (on != null) hole = MatrixUtils.transformRect(_transformController.value, on);
    }
    return PanelDimOverlay(hole: hole);
  }

  /// Art (page px²) a pop-out at a screen rect would hide on [page] under
  /// transform [m], not counting the balloon's own spot [own] (page px).
  double Function(Rect)? _artCost(int page, Matrix4 m, Rect own) {
    final art = _bubbleArt[page], pb = _bubbles[page];
    final display = _wholePageRectFor(page, MediaQuery.sizeOf(context));
    if (art == null || pb == null || display == null) return null;
    final s = display.width / pb.width;
    final toPage = Matrix4.tryInvert(
      m.clone()
        ..translateByDouble(display.left, display.top, 0, 1)
        ..scaleByDouble(s, s, 1, 1),
    );
    if (toPage == null) return null;
    return (r) => art.cover(MatrixUtils.transformRect(toPage, r), except: own);
  }

  /// What [_recalculateTransforms] will apply when [page] becomes current.
  /// Drives the incoming fade overlay. Null when the page's size is unknown.
  Matrix4? _landingTransformFor(int page, Size viewport) {
    final settings = _settingsNow;
    if (settings.zoomLock && _lockedTransform != null) return _lockedTransform;
    final dims = _imageDimensions[page];
    if (dims == null) return null;
    final transforms = _stepsFor(page, dims.$1, dims.$2, viewport, settings);
    if (transforms.isEmpty) return null;
    return _landAtEnd ? transforms.last : transforms.first;
  }

  /// Width / height of [page] if its size is known, else of any page seen
  /// (a comic's pages are nearly all one shape), else a typical 2:3.
  double _knownPageAspect(int page) {
    final d = _imageDimensions[page] ??
        (_imageDimensions.isEmpty ? null : _imageDimensions.values.first);
    return d == null || d.$2 == 0 ? 2 / 3 : d.$1 / d.$2;
  }

  /// [keepPlace]: the steps are being rebuilt for the page already on screen
  /// (a setting or the orientation changed), so land on the step showing
  /// what was in view instead of the page's first step.
  void _recalculateTransforms(int page, int imageWidth, int imageHeight,
      {bool instant = false, bool keepPlace = false}) {
    // Double layout has no zoom steps: steps built here (from sizes decoded
    // in single) would make arrows and clicks step through invisible ones.
    if (!mounted || _spreadController != null) return;
    final size = MediaQuery.sizeOf(context);
    final settings = _settingsNow;
    final transforms = _stepsFor(page, imageWidth, imageHeight, size, settings);
    final previous = _transformController.value.clone();

    _panController.setTransforms(transforms);
    // ponytail: after a rotation `previous` was framed for the old viewport;
    // inverting it at the new centre is close enough to pick a step.
    if (keepPlace) _panController.jumpToNearest(previous, size);
    final pb = _bubbles[page];
    if (pb != null) _bubbleSteps[page] = bubbleGroups(pb, _bubbleMasks[page]);
    if (_landAtEnd) {
      _landAtEnd = false;
      _panController.jumpToEnd();
    }
    if (instant) {
      _transformController.value = _panController.currentTransform;
    } else {
      _animateTo(_panController.currentTransform);
    }
  }

  /// Mac: the window changed size, or went to a screen with other pixels. The
  /// page is fitted again at once, where it was being read; a zoom made for the
  /// old size goes, unless it's locked.
  void _refit() {
    if (!mounted || _lockedTransform != null) return;
    _panAnim.stop();
    if (_spreadController != null) {
      _fitPair(keepPlace: true);
      return;
    }
    final page = _shownPage;
    final dims = _imageDimensions[page];
    if (dims == null) return;
    _recalculateTransforms(page, dims.$1, dims.$2, instant: true, keepPlace: true);
    if (_isZoomed) setState(() => _isZoomed = false);
  }

  /// Turn the page directly via PageController instead of going through the
  /// provider→rebuild→sync path. [delta] is +1 (forward) or -1 (backward).
  /// The PageView's onPageChanged callback updates the provider state.
  /// Returns false when there was no page to turn to.
  bool _turnPage(int delta, ReaderSettings settings) {
    _noteReaderActivity();
    if (_spreadController case final spread? when spread.hasClients) {
      final target = (spread.page?.round() ?? 0) + delta;
      // One past the last unit is the end card, with series context.
      final endCard =
          ref.read(readerProvider(_readerKey)).value?.hasSeriesContext == true;
      if (target < 0 || target > _units.length - (endCard ? 0 : 1)) return false;
      if (_turnOf(settings) == 'none') {
        spread.jumpToPage(target);
      } else {
        spread.animateToPage(target,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeInOutCubic);
      }
      return true;
    }
    final target = _turnTarget(delta);
    if (target == null) return false;

    if (_turnOf(settings) == 'fade') {
      _pageReaderKey.currentState?.fadeToPage(target);
    } else if (_turnOf(settings) == 'curl') {
      final reader = _pageReaderKey.currentState;
      if (reader == null || reader.isCurling) return false;
      // A cancelled curl never calls onPageChanged: drop _turnPageBack's flag.
      reader.curlToPage(target).then((turned) {
        if (!turned) _landAtEnd = false;
      });
    } else if (_turnOf(settings) == 'none') {
      _pageController.jumpToPage(target);
    } else {
      _pageController.animateToPage(
        target,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOutCubic,
      );
    }
    return true;
  }

  /// The page [delta] turns to; null past either end (the end card counts).
  int? _turnTarget(int delta) {
    if (!_pageController.hasClients) return null;
    final current = _pageController.page?.round() ?? 0;
    final target = current + delta;
    final pageCount =
        ref.read(readerProvider(_readerKey)).value?.info?.pageCount ?? 0;
    final hasSeriesContext =
        ref.read(readerProvider(_readerKey)).value?.hasSeriesContext == true;
    final maxTarget = hasSeriesContext ? pageCount : pageCount - 1;
    return target < 0 || target > maxTarget ? null : target;
  }

  /// Turn to the previous page in reading order and land on its last step.
  /// The flag is set first because 'none' fires onPageChanged synchronously.
  void _turnPageBack(int delta, ReaderSettings settings) {
    _landAtEnd = true;
    if (!_turnPage(delta, settings)) _landAtEnd = false;
  }

  void _onPanEnd() {
    final zoomed = _transformController.value.entry(0, 0) > 1.01;
    if (_isZoomed != zoomed) setState(() => _isZoomed = zoomed);
    _onTransformEnd(_transformController.value);
  }

  /// Mac: Reduce Motion is on, so pages and zoom steps change at once.
  bool get _still => isMac && lookStill(context);
  String _turnOf(ReaderSettings s) => _still ? 'none' : s.pageAnimation;

  void _animateTo(Matrix4 target) {
    if (!mounted) return;
    _panGoal = target;
    if (_still) {
      _panAnim.stop();
      _transformController.value = target.clone();
      return _onPanEnd();
    }
    final begin = _transformController.value.clone();
    _panTween = Matrix4Tween(begin: begin, end: target).animate(
      CurvedAnimation(parent: _panAnim, curve: Curves.easeInOut),
    );
    _panAnim.forward(from: 0.0);
  }

  /// Every jump lands here: scrubber release, thumbnail, go-to field, page
  /// grid, chapter list, remote `goto`. Offers the Back chip and holds saved
  /// progress at the origin until the reader reads on.
  void _jumpToPage(int page) {
    final state = ref.read(readerProvider(_readerKey)).value;
    final from = state?.currentPage ?? 0;
    final to = _moveTo(page);
    final scroll = _settingsNow.readingMode == 'scroll';
    // ponytail: no chip in scroll mode (no turn counting there to dismiss it).
    // The end card completes the issue, so it isn't undoable.
    if (to == from || scroll || to >= (state?.info?.pageCount ?? 0)) return;
    final origin = _jumpOrigin ?? from;
    setState(() {
      _jumpOrigin = origin;
      _jumpUndone = to == origin;
      _jumpTarget = to == origin ? from : to;
      _jumpTurns = 0;
    });
    ref.read(readerProvider(_readerKey).notifier).holdProgressAt(origin);
  }

  /// Move to [page] (provider state + PageController for page mode +
  /// prefetch warm-up) without offering the chip. Returns the landed page.
  int _moveTo(int page) {
    final settings =
        _settingsNow;
    final notifier = ref.read(readerProvider(_readerKey).notifier);
    final from = ref.read(readerProvider(_readerKey)).value?.currentPage ?? 0;
    notifier.goToPage(page);
    // Follow the provider's clamped result rather than the caller's number.
    // goToPage() already bounds the page; jumping the PageController to the
    // raw value desynced the view from the state, and `page` can come off
    // the network (a remote `goto`) where nothing validated it at all.
    final target = ref.read(readerProvider(_readerKey)).value?.currentPage ?? 0;
    // Set before jumpToPage, whose onPageChanged must not count as a turn.
    _jumpAt = target;
    _sessionTracker.jumped(from, target);
    _spreadTurned = false;
    if (_spreadController case final spread? when spread.hasClients) {
      _jumpSpread(_spreadIndex(_units, target));
    } else if (settings.readingMode != 'scroll') {
      _pageController.jumpToPage(target);
    } else {
      _scrollReaderKey.currentState?.jumpToPage(target);
    }
    _prefetcher?.onPageJump(
      targetPage: target,
      context: context,
    );
    return target;
  }

  /// Show spread unit [unit] without reporting a page: the caller already
  /// knows the page (a jump, or units rebuilt around the current page).
  void _jumpSpread(int unit) {
    final spread = _spreadController;
    if (spread == null || !spread.hasClients) return;
    if ((spread.page?.round() ?? -1) == unit) return;
    _spreadJumping = true;
    spread.jumpToPage(unit);
    _spreadJumping = false;
  }

  /// The spread view's index for [page]; past the last page is the end card.
  int _spreadIndex(List<List<int>> units, int page) =>
      page > units.last.last ? units.length : unitOf(units, page);

  /// Two pages at once: picked, and there's room for them. Zoom left on is for
  /// the single pages of an upright iPad.
  bool _twoUp(ReaderSettings s) =>
      s.readingMode == 'page' &&
      s.pageLayout == 'double' &&
      (isMac || LayoutBreakpoint.fitsTwoPages(context));

  /// Page [i]'s size as decoded in either layout.
  Size? _decodedSize(int i) =>
      _spreadSizes[i] ??
      switch (_imageDimensions[i]) {
        (final w, final h) => Size(w.toDouble(), h.toDouble()),
        null => null,
      };

  /// The two-page layout's pages on screen and where each sits, unzoomed.
  Map<int, Rect> _spreadPageRects() {
    final page = ref.read(readerProvider(_readerKey)).value?.currentPage;
    if (page == null || _units.isEmpty || page > _units.last.last) return const {};
    final unit = _units[unitOf(_units, page)];
    final settings = _settingsNow;
    final shown = _dir(settings) == 'rtl' ? unit.reversed.toList() : unit;
    return Map.fromIterables(
        shown,
        unitRects([for (final p in shown) _pairSize(p)],
            MediaQuery.sizeOf(context)));
  }

  /// [manifest] when it has a size for every page.
  List<Size?>? _goodManifest(List<Size?>? manifest) => manifest != null &&
          manifest.length ==
              ref.read(readerProvider(_readerKey)).value?.info?.pageCount
      ? turnSizes(manifest, _turned)
      : null;

  /// Page [i]'s size in the two-page layout. The Mac has it before the page
  /// has loaded, so the pair is fitted once.
  Size? _pairSize(int i) {
    final manifest = isMac
        ? _goodManifest(ref.read(pageManifestProvider(_comicId)).value)
        : null;
    return _decodedSize(i) ?? manifest?[i];
  }

  /// The size pairing goes by for each page.
  List<Size?> _pairingSizes(int pageCount) =>
      _goodManifest(ref.read(pageManifestProvider(_comicId)).value) ??
      [for (var i = 0; i < pageCount; i++) _decodedSize(i)];

  /// Mac: puts the pages around [page] side by side the other way.
  void _shiftPairs(int page) {
    final count = ref.read(readerProvider(_readerKey)).value?.info?.pageCount ?? 0;
    ref
        .read(shiftedPairsProvider.notifier)
        .toggle(_comicId, shiftPoint(_pairingSizes(count), page));
  }

  bool _pairsShifted(int page) {
    final count = ref.read(readerProvider(_readerKey)).value?.info?.pageCount ?? 0;
    return ref
            .read(shiftedPairsProvider)[_comicId]
            ?.contains(shiftPoint(_pairingSizes(count), page)) ??
        false;
  }

  _PairKey _pairKeyNow() {
    final settings = _settingsNow;
    final rects = _spreadPageRects();
    return (
      unit: rects.keys.join(','),
      rects: rects.values.join(),
      actual: _actualScale(),
      window: MediaQuery.sizeOf(context),
      dpr: MediaQuery.devicePixelRatioOf(context),
      fit: settings.pageFit,
    );
  }

  /// Mac: the scale that shows the page on screen at 100%; in two pages the
  /// first of them. Null while its size isn't known.
  double? _actualScale() {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    if (_spreadController != null) {
      final first = _spreadPageRects().entries.firstOrNull;
      final size = first == null ? null : _pairSize(first.key);
      return size == null ? null : originalScale(size, dpr, first!.value);
    }
    final page = ref.read(readerProvider(_readerKey)).value?.currentPage;
    final size = page == null ? null : _decodedSize(page);
    final rect =
        page == null ? null : _displayRectFor(page, MediaQuery.sizeOf(context));
    return size == null || rect == null ? null : originalScale(size, dpr, rect);
  }

  /// Mac: fits the pages on screen in the two-page layout as Fit says, and
  /// makes the steps through them. [keepPlace] stays where it was being read.
  void _fitPair({bool keepPlace = false}) {
    if (!mounted || _spreadController == null) return;
    _pairKey = _pairKeyNow();
    final atEnd = _landAtEnd;
    _landAtEnd = false;
    if (_lockedTransform != null) return;
    final view = MediaQuery.sizeOf(context);
    final settings = _settingsNow;
    final rects = _spreadPageRects();
    final all = rects.values
        .fold<Rect?>(null, (all, r) => all?.expandToInclude(r) ?? r);
    // One page alone is as large as those in a pair, unless it is a spread.
    final alone = rects.length == 1 && all!.height >= all.width;
    final scale = all == null
        ? 1.0
        : switch (macFit(settings.pageFit)) {
            'fitWidth' => (alone ? view.width / 2 : view.width) / all.width,
            'original' => _actualScale() ?? 1.0,
            _ => 1.0,
          };
    final before = _transformController.value.clone();
    // From a whole pair there is no place to keep: start at its first step.
    final keep = keepPlace && _panController.hasMultipleSteps;
    _panAnim.stop();
    _panController.setTransforms(all == null
        ? const []
        : pairSteps(
            rect: all,
            viewport: view,
            scale: scale,
            isRtl: _dir(settings) == 'rtl'));
    if (keep) {
      _panController.jumpToNearest(before, view);
    } else if (atEnd) {
      _panController.jumpToEnd();
    }
    _transformController.value = _panController.currentTransform;
    if (_isZoomed) setState(() => _isZoomed = false);
  }

  /// Mac: ⌘+, ⌘- and ⌘0. In Continuous they pick a wider or narrower page, and
  /// zoom once the pages are as wide as the window.
  void _zoomBy(int way) {
    _noteReaderActivity();
    final settings = _settingsNow;
    if (settings.readingMode == 'scroll') {
      final pages = _scrollReaderKey.currentState;
      const widths = ['narrow', 'medium', 'full'];
      final to = widths.indexOf(settings.scrollWidth) + way;
      final zoomed = pages?.zoomed ?? false;
      if (way == 0) {
        pages?.zoomTo(1);
      } else if (!zoomed && to >= 0 && to < widths.length) {
        _saveSettings(settings.copyWith(scrollWidth: widths[to]), settings);
      } else {
        pages?.zoomBy(way > 0 ? 1.25 : 0.8);
      }
      return;
    }
    final page = ref.read(readerProvider(_readerKey)).value?.currentPage;
    if (page == null) return;
    final view = MediaQuery.sizeOf(context);
    final rect = _spreadController != null
        ? _spreadPageRects()
            .values
            .fold<Rect?>(null, (all, r) => all?.expandToInclude(r) ?? r)
        : _displayRectFor(page, view);
    if (rect == null) return;
    // Pressed again on the way: from where it is going.
    final from = _panAnim.isAnimating && _panGoal != null
        ? _panGoal!
        : _transformController.value;
    final scale = from.entry(0, 0);
    final to = way == 0
        ? _actualScale()
        : (scale * (way > 0 ? 1.25 : 0.8)).clamp(1.0, math.max(5.0, scale)).toDouble();
    if (to == null) return;
    final middle = view.center(Offset.zero);
    _animateTo(zoomAroundPoint(
      imagePoint: MatrixUtils.transformPoint(Matrix4.inverted(from), middle),
      screenPoint: middle,
      targetScale: to,
      viewport: view,
      displayRect: rect,
    ));
  }

  /// Mac: the menu of the page at [at] on the screen, or of the one being read.
  Future<void> _openPageMenu([Offset? at]) async {
    final state = ref.read(readerProvider(_readerKey)).value;
    final count = state?.info?.pageCount ?? 0;
    var page = state?.currentPage ?? 0;
    if (state == null || page >= count) return;
    if (at != null) {
      page = _spreadController != null
          ? _spreadPageRects()
                  .entries
                  .where((e) => e.value.contains(_transformController.toScene(at)))
                  .firstOrNull
                  ?.key ??
              page
          : _scrollReaderKey.currentState?.pageAt(at.dy) ?? page;
    }
    final notifier = ref.read(readerProvider(_readerKey).notifier);
    final act = await showShopMenu<VoidCallback>(
      context,
      at ?? MediaQuery.sizeOf(context).center(Offset.zero),
      [
        ShopMenuItem(() => _takePage(page, save: false), 'Copy Page'),
        ShopMenuItem(() => _takePage(page, save: true), 'Save Page…'),
        ShopMenuItem(() => notifier.toggleBookmark(page),
            notifier.isBookmarked(page) ? 'Remove Bookmark' : 'Bookmark Page ${page + 1}',
            divided: true),
        ShopMenuItem(() => _rotatePage(page), 'Rotate Page'),
        if (_spreadController != null)
          ShopMenuItem(() => _shiftPairs(page), 'Shift Pairs by One Page'),
        if (!isOpenedComic(_comicId))
          ShopMenuItem(_readOnIPad, 'Read on iPad…', divided: true),
      ],
    );
    if (act == null || !mounted) return;
    act();
    setState(() {});
  }

  /// Mac: the file of [page], as the server sent it, to the clipboard or to
  /// where the person says.
  Future<void> _takePage(int page, {required bool save}) async {
    final title = ref.read(readerProvider(_readerKey)).value?.info?.title ?? '';
    try {
      final dir = _localPagesPath;
      final file = (dir == null ? null : localPageFile(dir, page)) ??
          await CachedNetworkImageProvider.defaultCacheManager.getSingleFile(
              ref.read(apiClientProvider).pageUrl(_comicId, page));
      final bytes = await file.readAsBytes();
      final name = pageFileName(title, page, bytes);
      final done = await _readerChannel.invokeMethod<bool>(
          save ? 'savePage' : 'copyPage', {'bytes': bytes, 'name': name});
      if (!mounted || (save && done != true)) return; // cancelled
      _clipHint(done != true
          ? "This page couldn't be copied."
          : save
              ? 'Page saved.'
              : 'Page copied.');
    } catch (e) {
      final why = e is PlatformException ? e.message : null;
      if (mounted) {
        _clipHint(why ?? "This page couldn't be ${save ? 'saved' : 'copied'}.");
      }
    }
  }

  /// Mac: how to go on in SpinRack, at the page that is open here.
  void _readOnIPad() {
    // Now, not in two seconds: the iPad asks LCS for the page.
    ref.read(readerProvider(_readerKey).notifier).saveProgressNow().ignore();
    showScanCode(context,
        note: 'Open this comic in SpinRack, and it starts at the page you have '
            'open here.');
  }

  /// Zoom from the other layout means nothing in this one.
  void _dropZoom() {
    _panAnim.stop();
    _isZoomed = false;
    _lockedTransform = null;
    _transformController.value = Matrix4.identity();
  }

  /// The two-page layout. Units come from the manifest, else from the sizes
  /// decoded so far (unknown = portrait), and are rebuilt as those arrive,
  /// keeping the current page in view.
  Widget _buildSpreadReader(ReaderState readerState, ReaderSettings settings,
      int pageCount, ApiClient client) {
    final manifest = ref.watch(pageManifestProvider(_comicId)).value;
    final useManifest = manifest != null && manifest.length == pageCount;
    final units = pairPages(
        useManifest
            ? turnSizes(manifest, _turned)
            : [for (var i = 0; i < pageCount; i++) _decodedSize(i)],
        alone: isMac
            ? ref.watch(shiftedPairsProvider)[_comicId] ?? const {}
            : const {});
    // Before the first report the provider's page is still its starting 0.
    final page = _initialPageApplied || _scrollReported
        ? readerState.currentPage
        : _startPage;
    if (_spreadController == null) {
      _units = units;
      _spreadController = PageController(initialPage: _spreadIndex(units, page));
      _spreadTurned = false;
      _landAtEnd = false;
      _panController.reset();
      _dropZoom();
      // A curl cut short by the turn sideways can't say it's over itself.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _curling.value = false;
      });
      if (!_initialPageApplied) {
        _initialPageApplied = true;
        if (page != readerState.currentPage) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              ref.read(readerProvider(_readerKey).notifier).goToPage(page);
            }
          });
        }
      }
    } else if (units.join() != _units.join()) {
      _units = units;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _jumpSpread(_spreadIndex(units, page));
      });
    }
    if (isMac && _pairKeyNow() != _pairKey) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _spreadController == null) return;
        final was = _pairKey, now = _pairKeyNow();
        if (now == was) return;
        // The pages' sizes came while it was being zoomed: leave it.
        if (was != null &&
            now ==
                (
                  unit: was.unit,
                  rects: now.rects,
                  actual: now.actual,
                  window: was.window,
                  dpr: was.dpr,
                  fit: was.fit,
                ) &&
            _offStep) {
          _pairKey = now;
          return;
        }
        _fitPair(keepPlace: now.unit == was?.unit);
      });
    }
    return SpreadReader(
      endCardBuilder: _buildEndCardBuilder(readerState),
      controller: _spreadController!,
      units: units,
      pageUrlBuilder: (p) => client.pageUrl(_comicId, p),
      localPagesPath: _localPagesPath,
      rtl: _dir(settings) == 'rtl',
      background: _bgColor(settings.theme),
      transformationController: _transformController,
      isZoomed: _isZoomed,
      onZoomChanged: _onZoomChanged,
      onTransformEnd: _onTransformEnd,
      allowPan: () => _userZoomed,
      onWheel: isMac ? _onWheel : null,
      onPageProvider: (p, provider) => _pageProviders[p] = provider,
      cleanup: pageCleanupOf(settings),
      onPagePart: _onPagePart,
      turned: _turned,
      sharpUrl:
          _larger ? (p) => _sharp.contains(p) ? _sharpUrl(p) : null : null,
      onSwipe: _still ? (delta) => _turnPage(delta, settings) : null,
      onImageLoaded: (p, w, h) {
        CoverReveal.of(context)?.ready();
        _checkOnboarding();
        final size = Size(w.toDouble(), h.toDouble());
        if (_spreadSizes[p] == size) return;
        _spreadSizes[p] = size;
        _lookCloser();
        // Only pairing from decoded sizes needs a rebuild, and the Mac's Fit.
        if (!useManifest || isMac) setState(() {});
      },
      // A page that never shows still ends the cover flight's hold.
      onPageFailed: () => CoverReveal.of(context)?.ready(),
      onPageChanged: (p) {
        if (_spreadJumping) return;
        if (!isMac) _landAtEnd = false;
        _spreadTurned = true;
        // As in single pages: a locked zoom carries over, any other ends here.
        final locked = settings.zoomLock ? _lockedTransform : null;
        if (locked == null) {
          setState(_dropZoom);
        } else {
          _transformController.value = locked;
          _panController.setTransforms([locked]);
        }
        ref.read(readerProvider(_readerKey).notifier).goToPage(p);
        if (isMac) _fitPair();
        _lookCloser();
        _countTurn(p);
        hideChrome();
        // The end card (series context): finished, as in single pages.
        if (p == pageCount) {
          _onEndPage(pageCount);
          return;
        }
        _prefetcher?.onPageChanged(
          currentPage: _units[unitOf(_units, p)].last,
          context: context,
        );
      },
    );
  }

  /// The chip: back to the origin, or forward again. Never a new origin.
  void _toggleJump() {
    final dest = _jumpUndone ? _jumpTarget : _jumpOrigin!;
    _moveTo(dest);
    setState(() {
      _jumpUndone = !_jumpUndone;
      _jumpTurns = 0;
    });
  }

  /// Chip gone (×, read on, issue done): progress saves the current page again.
  void _dismissJump() {
    if (_jumpOrigin == null) return;
    if (mounted) setState(() => _jumpOrigin = null);
    ref.read(readerProvider(_readerKey).notifier).holdProgressAt(null);
  }

  /// An ordinary page turn landed on [page]; three of them dismiss the chip.
  void _countTurn(int page) {
    if (_jumpOrigin == null || page == _jumpAt) return;
    _jumpAt = page;
    if (++_jumpTurns >= 3) _dismissJump();
  }

  Widget? _buildJumpChip() {
    final origin = _jumpOrigin;
    if (origin == null) return null;
    return JumpBackChip(
      page: (_jumpUndone ? _jumpTarget : origin) + 1,
      forward: _jumpUndone,
      onTap: _toggleJump,
      onDismiss: _dismissJump,
    );
  }

  Future<void> _openPageGrid() async {
    final state = ref.read(readerProvider(_readerKey)).value;
    if (state == null) return;
    final pageCount = state.info?.pageCount ?? 0;
    if (pageCount <= 0) return;
    final client = ref.read(apiClientProvider);
    final selected = await Navigator.of(context).push<int>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => PageGridOverlay(
          accent: lookOn(context)
              ? ref.read(highlightProvider)
              : AppTheme.accent,
          totalPages: pageCount,
          currentPage: state.currentPage,
          // LCS makes small pictures of its pages; the Mac asks for those.
          pageUrlBuilder: isMac
              ? (p) => ref
                  .read(activeSourceProvider)
                  .pageThumbnail(widget.comicId, p)
              : (p) => client.pageUrl(widget.comicId, p),
          localPagesPath: _localPagesPath,
          bookmarkPages: state.bookmarks.map((b) => b.pageNum).toList(),
          chapters: mergeChapters(
            comicInfo: state.info?.chapters ?? const [],
            user: state.chapters,
          ),
          onAddChapter: (page) =>
              ref.read(readerProvider(_readerKey).notifier).addChapter(page, ''),
        ),
      ),
    );
    if (selected == null || !mounted) return;
    _jumpToPage(selected);
  }

  void _openChapterList() {
    final state = ref.read(readerProvider(_readerKey)).value;
    if (state == null) return;
    final notifier = ref.read(readerProvider(_readerKey).notifier);
    final merged = mergeChapters(
      comicInfo: state.info?.chapters ?? const [],
      user: state.chapters,
    );
    showChapterListSheet(
      context,
      chapters: merged,
      currentPage: state.currentPage,
      onJump: _jumpToPage,
      onAdd: notifier.addChapter,
      onRename: notifier.renameChapter,
      onDelete: notifier.deleteChapter,
      onDetect: ref.read(isCustomSourceProvider) ? _detectChapters : null,
    );
  }

  void _detectChapters() {
    final st = ref.read(readerProvider(_readerKey)).value;
    final title = st?.info?.title.trim().isNotEmpty == true ? st!.info!.title : 'comic';
    ref.read(scanProvider.notifier).start(
          comicId: widget.comicId,
          title: title,
          exemplarPage: st?.currentPage,
        );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Scanning for chapters in the background…')),
      );
    }
  }

  void _handleVolumeUp() {
    // If we're parked on the end card, treat volume-up as "next issue".
    final state = ref.read(readerProvider(_readerKey)).value;
    final pageCount = state?.info?.pageCount ?? 0;
    final onEndCard = state != null &&
        state.hasSeriesContext &&
        pageCount > 0 &&
        state.currentPage == pageCount;
    if (onEndCard && _nextReadable(state).issue != null) {
      _advanceToNextIssue();
      return;
    }

    final result = _panController.advance();
    if (result == PanResult.viewportChanged) {
      _animateTo(_panController.currentTransform);
    } else if (result == PanResult.sequenceEnd) {
      // Reading order is +1 in RTL too; only the PageView is reversed.
      final settings = _settingsNow;
      _turnPage(1, settings);
    }
  }

  /// The issue "Next" opens. Online: the next in the series. Offline: the
  /// next one on the device, with [skipped] = the one in order that isn't.
  ({SeriesIssue? issue, int index, SeriesIssue? skipped}) _nextReadable(
      ReaderState state) {
    final issues = state.seriesIssues;
    final cur = state.currentIssueIndex;
    if (issues == null || cur == null || cur + 1 >= issues.length) {
      return (issue: null, index: -1, skipped: null);
    }
    if (ref.read(connectivityProvider)) {
      return (issue: issues[cur + 1], index: cur + 1, skipped: null);
    }
    final onDevice = ref.read(onDeviceProvider).comicIds;
    final skipped = onDevice.contains(issues[cur + 1].id) ? null : issues[cur + 1];
    for (var i = cur + 1; i < issues.length; i++) {
      if (onDevice.contains(issues[i].id)) {
        return (issue: issues[i], index: i, skipped: skipped);
      }
    }
    return (issue: null, index: -1, skipped: skipped);
  }

  /// The Pro offer this issue's end page showed, if it did: the free issues of
  /// guided zoom or page curl ended with it. Nothing else is asked then, not
  /// even for a rating, which stays due for the next finished issue.
  String? _endOffer;

  /// What the end page offers. Used up only once that page is [onScreen].
  String? _proOffer({required bool onScreen}) {
    if (!isStore || ref.read(proProvider) || !lookOn(context)) return null;
    if (_endOffer != null || _ratingAsked) return _endOffer;
    final settings = ref.read(settingsProvider).value;
    final prefs = ref.read(sharedPrefsProvider);
    final offer = onScreen ? trialExitOffer : trialOfferDue;
    final text = offer(prefs, _comicId,
        zoomOn: (settings?.zoomMode ?? 'off') != 'off',
        curlOn: settings?.pageAnimation == 'curl');
    if (onScreen) _endOffer = text;
    return text;
  }

  WidgetBuilder? _buildEndCardBuilder(ReaderState state) {
    if (!state.hasSeriesContext) return null;

    final run = state.seriesIssues!;
    final current = state.currentIssue;
    // An arc's issues name their series, and all of them count there.
    final issues = ref.read(countAnnualsProvider) || current?.seriesId != null
        ? run
        : [
            for (final i in run)
              if (!i.annual) i,
          ];
    final baseReadCount = issues.where((i) {
      final cp = i.currentPage;
      final tp = i.totalPages;
      return cp != null && tp != null && tp > 0 && cp >= tp;
    }).length;
    // The seriesIssues snapshot is captured at reader-open time, so the
    // current issue isn't reflected as read even after we mark it complete.
    // If the user is on the end card, count the current issue too.
    final pageCount = state.info?.pageCount ?? 0;
    final onEndCard = pageCount > 0 && state.currentPage == pageCount;
    final readCount = onEndCard && issues.contains(current)
        ? (baseReadCount + 1).clamp(0, issues.length)
        : baseReadCount;

    final info = state.info;
    final currentTitle = info?.title ?? state.comicPath.split('/').last;
    final currentSeries = _seriesName ?? info?.series ?? '';
    final source = ref.read(activeSourceProvider);
    final baseUrl = source.baseUrl;
    final currentCover = ref.read(issueCoverUrlProvider(state.comicId));

    // Server returns relative cover URLs (e.g. "/comics/<id>/cover"); resolve
    // against the active source baseUrl so CachedNetworkImage can fetch it.
    final readable = _nextReadable(state);
    final rawNext = readable.issue;
    final skipped = readable.skipped;
    final resolvedNext = rawNext?.copyWith(
        coverUrl: rawNext.coverUrl.isEmpty || rawNext.coverUrl.startsWith('http')
            ? rawNext.coverUrl
            : '$baseUrl${rawNext.coverUrl}');

    final endPage = buildEndCardPageBuilder(
      currentIssueTitle: currentTitle,
      currentSeriesName: currentSeries,
      currentCoverUrl: currentCover,
      readCount: readCount,
      totalCount: issues.length,
      nextIssue: resolvedNext,
      offlineNote: skipped == null
          ? null
          : '${skipped.isNumbered ? skipped.displayName : skipped.name} isn\'t on this ${LayoutBreakpoint.deviceNoun}',
      onNext: _advanceToNextIssue,
      onBackToSeries: _leaveFinished,
      onClose: _leaveFinished,
      comicId: state.comicId,
      currentIssueName: current?.annual ?? false
          ? current!.displayName
          : (info?.number ?? '').isEmpty
              ? null
              : 'Issue #${info!.number}',
      onPick: _openPick,
      proOffer: _proOffer(onScreen: onEndCard),
      // Hidden for good on a series' page: it stays away here too.
      onReadOnIPad: isMac && !isOpenedComic(_comicId) && ref.read(iPadLineProvider)
          ? () => openGetSpinRack(context)
          : null,
    );
    if (!isMac || _settingsNow.readingMode == 'scroll') {
      return endPage;
    }
    // The wheel goes back from the end page as it came.
    return (context) => Listener(
          onPointerSignal: (e) {
            if (e is PointerScrollEvent) {
              GestureBinding.instance.pointerSignalResolver
                  .register(e, (_) => _onWheel(e.scrollDelta));
            }
          },
          child: endPage(context),
        );
  }

  /// Look D, at the end of a series: another comic that is being read.
  Future<void> _openPick(ReadingProgress pick) async {
    await _markCurrentCompletedAndFlushSession();
    if (!mounted) return;
    final path = comicIdToPath(pick.comicId);
    unawaited(Navigator.of(context).pushReplacement(readerRoute(
      context,
      comicId: pick.comicId,
      builder: (_) => ReaderScreen(
        comicId: pick.comicId,
        comicPath: path != pick.comicId ? path : pick.issueName ?? path,
        initialPage: pick.currentPage,
      ),
    )));
  }

  /// The end page came up: the issue is finished. The one moment to ask for a
  /// rating, when due: nobody is mid-page, and it comes before any button.
  /// One ask per finished issue: a trial's Pro offer goes first, and the
  /// rating then waits for the next issue.
  Future<void> _onEndPage(int endPage) async {
    _endPageAt = clock.now();
    // Not awaited: it ends with the server, which can be slow or away. The
    // count the ask reads is written first, well within the wait below.
    unawaited(_markCurrentCompletedAndFlushSession());
    if (!isStore || _private || _ratingAsked) return;
    // Let the page land and be seen first.
    await Future<void>.delayed(const Duration(milliseconds: 800));
    // Turned back or already leaving: it stays due for the next issue.
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
    if (ref.read(readerProvider(_readerKey)).value?.currentPage != endPage) return;
    if (_endOffer != null) return;
    if (isStore && !ref.read(proProvider)) {
      final settings = ref.read(settingsProvider).value;
      final due = trialOfferDue(ref.read(sharedPrefsProvider), _comicId,
          zoomOn: (settings?.zoomMode ?? 'off') != 'off',
          curlOn: settings?.pageAnimation == 'curl');
      if (due != null) return;
    }
    if (await ReviewPrompt.maybeAsk()) _ratingAsked = true;
  }

  /// Leaves a finished issue, then offers Pro once, unless the rating ask
  /// showed on its end page: first when this was the last free guided-zoom
  /// issue, then the free curl issue, else after the 3rd finished issue. In
  /// look D the end page made the trials' offers itself ([_endOffer]).
  Future<void> _leaveFinished() async {
    await _markCurrentCompletedAndFlushSession();
    if (!mounted) return;
    final nav = Navigator.of(context);
    final pro = ref.read(proProvider);
    final prefs = ref.read(sharedPrefsProvider);
    final settings = ref.read(settingsProvider).value;
    final zoomOn = (settings?.zoomMode ?? 'off') != 'off';
    final curlOn = settings?.pageAnimation == 'curl';
    final container = ProviderScope.containerOf(context, listen: false);
    nav.pop();
    if (isMac) return mentionSpinRack(nav, container);
    if (_ratingAsked || _endOffer != null) return; // one ask for each issue
    final String reason;
    final trial = isStore && !pro
        ? trialExitOffer(prefs, _comicId, zoomOn: zoomOn, curlOn: curlOn)
        : null;
    if (trial != null) {
      reason = trial;
    } else if (takeFinishOffer(prefs, pro: pro)) {
      reason = "You've finished ${ReviewPrompt.finishedCount(prefs)} comics in $appName. Here is what Pro adds.";
    } else {
      return;
    }
    // After the closing cover flight (420ms) lands.
    await Future<void>.delayed(const Duration(milliseconds: 600));
    final host = nav.overlay?.context;
    if (host == null || !host.mounted) return;
    unawaited(showProSheet(host, useRootNavigator: true, reason: reason));
  }

  Future<void> _markCurrentCompletedAndFlushSession() async {
    // A private comic does this each time: going back from the end page keeps
    // its place again, and there is nothing here to count twice.
    // Nor for one marked already, unless paging back made it unfinished.
    final reader = ref.read(readerProvider(_readerKey)).value;
    final pages = reader?.info?.pageCount ?? 0;
    if (_completionFlushed &&
        !_private &&
        (reader?.currentPage ?? 0) >= pages) {
      return;
    }
    _completionFlushed = !_private;
    // Reached the end: drop the chip, the hold and any queued mid-issue save,
    // so nothing written after this can undo the completion.
    if (_jumpOrigin != null && mounted) setState(() => _jumpOrigin = null);
    ref.read(readerProvider(_readerKey).notifier)
        .releaseHold(cancelPendingSave: true);
    // Finished privately is not finished: no mark, no queue moves on, nothing
    // is counted. Only the place goes, so it opens at the start again.
    if (_private) {
      ref.read(privateReadingProvider.notifier).forgetPlace(_comicId);
      return;
    }
    final state = ref.read(readerProvider(_readerKey)).value;
    final pageCount = state?.info?.pageCount ?? 0;
    if (pageCount > 0) {
      // Read before the first wait: the reader may close during it, and the
      // rest must still be saved.
      final sourceId = ref.read(activeSourceProvider).id;
      final mirror = ref.read(mirrorDbProvider);
      final syncQueue = ref.read(syncQueueProvider);
      final client = ref.read(apiClientProvider);
      // Awaited: the rating check right after this reads the count.
      await ReviewPrompt.recordFinish('$sourceId/$_comicId');
      // Local-first: mark completed in the mirror so shelves update instantly
      // even if the network write fails.
      await mirror.saveProgressLocal(
            comicId: _comicId,
            currentPage: pageCount,
            totalPages: pageCount,
          );
      for (final q in await mirror.autoRemoveOnComplete(_comicId)) {
        await syncQueue?.enqueue({'type': 'queue_upsert', 'payload': q.toSyncJson()});
      }
      try {
        // The cancelled debounce may have been carrying a fresh bookmark.
        await client.updateProgress(
          comicId: _comicId,
          currentPage: pageCount,
          totalPages: pageCount,
          bookmarks: state?.bookmarks,
        );
      } catch (_) {
        // Offline (or PUT failed): queue the completion so the next sync push
        // delivers it — and so the sync pull won't revert the local row.
        await syncQueue?.enqueue({
          'type': 'progress',
          'payload': {
            'comic_id': _comicId,
            'current_page': pageCount,
            'total_pages': pageCount,
            'bookmarks': [...?state?.bookmarks.map((b) => b.toJson())],
          },
        });
      }
    }
    final currentPage =
        _lastReaderStateCapture?.currentPage ?? _startPage;
    _sessionTracker.endSessionWithPage(currentPage);
  }

  /// Mac: Next Issue in the menu. Part way through, this one stays unfinished.
  Future<void> _skipToNextIssue() async {
    final state = ref.read(readerProvider(_readerKey)).value;
    if (state == null || _nextReadable(state).issue == null) return;
    if (state.currentPage < (state.info?.pageCount ?? 0)) {
      ref.read(readerProvider(_readerKey).notifier).saveProgressNow().ignore();
    }
    await _advanceToNextIssue();
  }

  Future<void> _advanceToNextIssue() async {
    // Read the next issue from current state before doing anything
    final currentState = ref.read(readerProvider(_readerKey)).value;
    if (currentState == null) return;
    final readable = _nextReadable(currentState);
    final next = readable.issue;
    if (next == null || !mounted) return;
    final mirror = ref.read(mirrorDbProvider);

    // Mark current comic as completed + flush session via the shared helper.
    // Left before its end from the Mac's menu, it isn't: its place is kept.
    if (!isMac || currentState.currentPage >= (currentState.info?.pageCount ?? 0)) {
      await _markCurrentCompletedAndFlushSession();
    }

    // Begun before, it opens where it was left, as from its series page; a
    // finished one opens at the start. From the mirror: [next] is as old as
    // this opening. Read privately, the place kept for that still wins.
    final place = await mirror.progressForComic(next.id);
    final startPage = place == null || place.currentPage >= place.totalPages
        ? 0
        : place.currentPage;

    if (!mounted) return;

    // Push a fresh ReaderScreen — guarantees clean state (controllers,
    // animations, tap zones) via the normal widget lifecycle.
    final newIndex = readable.index;
    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        settings: const RouteSettings(name: '/reader'),
        transitionDuration: const Duration(milliseconds: 250),
        reverseTransitionDuration: const Duration(milliseconds: 250),
        pageBuilder: (_, _, _) => readerSized(ReaderScreen(
          comicId: next.id,
          comicPath: next.name,
          initialPage: startPage,
          seriesIssues: currentState.seriesIssues,
          currentIssueIndex: newIndex,
          seriesId: _seriesId,
          seriesName: _seriesName,
          private: _private,
        )),
        transitionsBuilder: (_, animation, _, child) => FadeTransition(
          opacity: CurvedAnimation(parent: animation, curve: Curves.easeInOut),
          child: child,
        ),
      ),
    );
  }

  void _handleVolumeDown() {
    final result = _panController.retreat();
    if (result == PanResult.viewportChanged) {
      _animateTo(_panController.currentTransform);
    } else if (result == PanResult.sequenceStart) {
      final settings = _settingsNow;
      _turnPageBack(-1, settings);
    }
  }

  void _handleOverscroll(EdgeDirection direction) {
    // Only handle when in a multi-step sequence — otherwise PageView's swipe
    // owns horizontal navigation and we'd double-fire page turns.
    if (!_panController.hasMultipleSteps) return;

    final settings = _settingsNow;
    // The curl drag layer owns unzoomed drags; a pinched or zoom-locked page
    // pans, and its overscroll moves steps and turns pages as in other modes.
    if (settings.pageAnimation == 'curl' && !_userZoomed) return;
    final isRtl = _dir(settings) == 'rtl';

    // Map physical edge to logical advance/retreat. RTL inverts.
    final shouldAdvance = isRtl
        ? direction == EdgeDirection.leftEdge
        : direction == EdgeDirection.rightEdge;

    if (shouldAdvance) {
      final result = _panController.advance();
      if (result == PanResult.viewportChanged) {
        _animateTo(_panController.currentTransform);
      } else if (result == PanResult.sequenceEnd) {
        _turnPage(1, settings);
      }
    } else {
      final result = _panController.retreat();
      if (result == PanResult.viewportChanged) {
        _animateTo(_panController.currentTransform);
      } else if (result == PanResult.sequenceStart) {
        _turnPageBack(-1, settings);
      }
    }
  }

  void _onCurlDragUpdate(DragUpdateDetails d, Size size) {
    _curlDragDx += d.delta.dx;
    final dy = d.localPosition.dy - size.height / 2;
    final plan = _curlDrag;
    if (plan == null) {
      if (_curlDragDx != 0) _curlDrag = _planCurlDrag(dy);
    } else if (plan.curl) {
      _pageReaderKey.currentState?.updateCurl(_curlDragDx, dy: dy);
    }
  }

  /// Decided once per drag, on its first move. A guided-zoom step page
  /// moves a step first (as `_handleOverscroll` does in the other modes);
  /// only the boundary step, or a page with one step, curls.
  ({int delta, bool advance, bool curl}) _planCurlDrag(double dy) {
    const ignore = (delta: 0, advance: false, curl: false);
    final settings = _settingsNow;
    final rtl = _dir(settings) == 'rtl';
    // The page the finger pulls in, as the PageView has it (reversed in RTL),
    // so the curl grows with the finger (CurlGeometry).
    final delta = (_curlDragDx < 0) != rtl ? 1 : -1;
    // The steps go the way the tap that reaches that page goes:
    // _handleVolumeUp/_handleVolumeDown, mirrored in RTL.
    final advance = (delta == 1) != rtl;
    final reader = _pageReaderKey.currentState;
    if (reader == null || reader.isCurling) return ignore;
    if (advance ? !_panController.atLastStep : !_panController.atFirstStep) {
      return (delta: delta, advance: advance, curl: false);
    }
    // Back on page 0, or forward past the last page with no end card.
    if (_turnTarget(delta) == null) return ignore;
    _noteReaderActivity();
    if (!advance) _landAtEnd = true; // as _turnPageBack
    reader.beginCurl(delta > 0 ? CurlDirection.forward : CurlDirection.back, dy: dy);
    return (delta: delta, advance: advance, curl: true);
  }

  Future<void> _onCurlDragEnd(DragEndDetails d, Size size) async {
    final plan = _curlDrag;
    final dx = _curlDragDx;
    _curlDrag = null;
    _curlDragDx = 0;
    if (plan == null || plan.delta == 0) return;
    if (!plan.curl) {
      final r = plan.advance ? _panController.advance() : _panController.retreat();
      if (r == PanResult.viewportChanged) _animateTo(_panController.currentTransform);
      return;
    }
    final settings = _settingsNow;
    final v = d.primaryVelocity ?? 0;
    final geo = CurlGeometry(
      size: size,
      rtl: _dir(settings) == 'rtl',
      direction: plan.delta > 0 ? CurlDirection.forward : CurlDirection.back,
    );
    final complete = geo.shouldComplete(geo.progressForDrag(dx), v);
    final turned = await _pageReaderKey.currentState?.endCurl(v) ?? false;
    if (turned || !mounted) return;
    _landAtEnd = false;
    // The curl never ran (no snapshot, or back to a page never shown): a
    // drag that would have turned still turns, by the programmatic path.
    if (complete) {
      plan.advance ? _turnPage(plan.delta, settings) : _turnPageBack(plan.delta, settings);
    }
  }

  /// The settings this comic shows with.
  ReaderSettings get _settingsNow =>
      _withLayout(ref.read(settingsProvider).value ?? const ReaderSettings());

  /// Mac: [s] in the layout this series was last read in. Elsewhere [s] itself.
  ReaderSettings _withLayout(ReaderSettings s) => !isMac
      ? s
      : withLayout(s,
          own: ref.read(seriesLayoutProvider)[_seriesId],
          strip: isStripComic(ref.read(pageManifestProvider(_comicId)).value));

  /// Mac: what of [next] goes in the settings every comic shares. A layout
  /// picked here is this series' own, as is the zoom that Two Pages put away.
  ReaderSettings _keepLayout(ReaderSettings next) {
    final global = ref.read(settingsProvider).value ?? const ReaderSettings();
    final now = _withLayout(global);
    if (next.zoomMode != 'off' && now.zoomMode == 'off' && layoutOf(next) == 'double') {
      next = next.copyWith(pageLayout: 'single');
      _clipHint('Panels zoom uses single pages.');
    }
    final layout = layoutOf(next);
    if (next.zoomMode == now.zoomMode || layout == 'double') {
      next = next.copyWith(zoomMode: global.zoomMode);
    }
    final sid = _seriesId;
    // A comic of no series has nowhere else to keep it.
    if (sid == null || sid.isEmpty) {
      return layout == layoutOf(now)
          ? next.copyWith(readingMode: global.readingMode, pageLayout: global.pageLayout)
          : next;
    }
    if (layout != layoutOf(now)) {
      ref.read(seriesLayoutProvider.notifier).set(sid, layout).ignore();
    }
    return next.copyWith(readingMode: global.readingMode, pageLayout: global.pageLayout);
  }

  /// The reading direction in force: this series' own, else what the book
  /// says, else the global setting.
  String _dir(ReaderSettings s) => _effective(s).readingDirection;

  /// [s] with this series' direction: what Aa shows, and the base for any
  /// edit passed to [_saveSettings] (only a direction pick changes it).
  ReaderSettings _effective(ReaderSettings s) =>
      effectiveReaderSettings(s, _seriesId, ref.read(seriesDirectionProvider),
          bookIsRtl: _bookIsRtl);

  bool get _bookIsRtl =>
      ref.read(readerProvider(_readerKey)).value?.info?.rightToLeft ?? false;

  /// A right-to-left book makes its series one, so a downloaded issue opens
  /// that way offline too. A direction picked in Aa stays.
  void _rememberBookDirection() {
    final sid = _seriesId;
    if (!_bookIsRtl || sid == null || sid.isEmpty) return;
    if (ref.read(seriesDirectionProvider).containsKey(sid)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || ref.read(seriesDirectionProvider).containsKey(sid)) return;
      ref
          .read(seriesDirectionProvider.notifier)
          .set(sid, 'rtl', picked: false);
    });
  }

  void _saveSettings(ReaderSettings next, ReaderSettings prev) {
    if (isMac) next = _keepLayout(next);
    final sid = _seriesId;
    if (sid != null &&
        sid.isNotEmpty &&
        (isMac ||
            _bookIsRtl ||
            ref.read(seriesDirectionProvider).containsKey(sid))) {
      // Aa shows the effective settings; its direction is this series' only,
      // so the global value is saved as it was.
      // One baseline for both hosts: the current global settings.
      final global = ref.read(settingsProvider).value ?? prev;
      if (next.readingDirection != _dir(global)) {
        ref.read(seriesDirectionProvider.notifier).set(sid, next.readingDirection);
      }
      next = next.copyWith(readingDirection: global.readingDirection);
    }
    ref.read(settingsProvider.notifier).save(next);
    if (next.keepScreenOn != prev.keepScreenOn) {
      _screenController.setKeepScreenOn(next.keepScreenOn);
    }
  }

  /// The Aa menu, from the Aa button or (chrome hidden) the one-hand menu's
  /// press point [from].
  void _openSettings({Offset? from}) {
    setState(() {
      _settingsFrom = from;
      _quickSettingsOpen = true;
    });
    if (isMac && !_hasBalloons) _lookForBalloons().ignore();
  }

  /// Mac: whether the server has balloons for this comic, from this page and
  /// the next two: a cover may have none. Aa offers Bubbles only then.
  Future<void> _lookForBalloons() async {
    final state = ref.read(readerProvider(_readerKey)).value;
    final from = state?.currentPage ?? 0, count = state?.info?.pageCount ?? 0;
    if (!_serverBubbles) return;
    for (var p = from; p < count && p < from + 3; p++) {
      final found = await _bubbleRepo?.forPage(_comicId, p);
      if (!mounted) return;
      if (found?.bubbles.isNotEmpty ?? false) {
        return setState(() => _hasBalloons = true);
      }
    }
  }

  void _closeSettings() {
    if (_quickSettingsOpen) setState(() => _quickSettingsOpen = false);
  }

  /// A page view back from Scroll or two pages starts at the page first opened:
  /// put it on [page] in one step. True if it had to move.
  bool _placeFreshPage(int page) {
    final reader = _pageReaderKey.currentState;
    if (reader == null || reader == _placedReader || !_pageController.hasClients) {
      return false;
    }
    _placedReader = reader;
    if (_pageController.page?.round() == page) return false;
    _placing = true;
    _pageController.jumpToPage(page);
    _placing = false;
    return true;
  }

  /// Where the Aa menu pops from and sinks back to, on screen.
  Offset? _settingsAnchor() {
    if (_settingsFrom case final from?) return from;
    final box = _aaKey.currentContext?.findRenderObject() as RenderBox?;
    return box == null || !box.hasSize
        ? null
        : box.localToGlobal(box.size.center(Offset.zero));
  }

  /// Series name + issue number, e.g. "Batman #80".
  String _topBarTitle(ReaderState? state) {
    final info = state?.info;
    final current = state?.currentIssue;
    if (current != null && current.annual && _seriesName != null) {
      return current.nameIn(_seriesName!);
    }
    return issueTitle(
        _seriesName ?? info?.series ?? info?.title ?? '', info?.number,
        fileName: state?.comicPath ?? '');
  }

  /// The part of [_topBarTitle] after the series' name, which is never cut:
  /// "#80", "Annual 2".
  String _topBarIssue(ReaderState? state) {
    final name =
        _seriesName ?? state?.info?.series ?? state?.info?.title ?? '';
    final title = _topBarTitle(state);
    return title.startsWith(name) ? title.substring(name.length).trim() : '';
  }

  /// The issue's own title when it has one, else the current chapter's.
  String? _topBarLead(ReaderState state) {
    final own = state.info?.title.trim() ?? '';
    final series = _seriesName ?? state.info?.series ?? '';
    if (own.isNotEmpty && own != series) return own;
    return chapterTitleAt(
      mergeChapters(
        comicInfo: state.info?.chapters ?? const [],
        user: state.chapters,
      ),
      state.currentPage,
    );
  }

  /// Whether the controls stand in a rail. A big phone on its side is wide
  /// enough for one but not tall enough: look D keeps the bar there.
  /// The Mac has its bar at the top at any width.
  bool get _hasRail =>
      !isMac &&
      LayoutBreakpoint.isTablet(context) &&
      (!lookOn(context) || MediaQuery.sizeOf(context).height >= 600);

  /// Phone: popovers hang 6pt below the 52pt top bar (8pt under the safe
  /// area), inset 12pt plus the bar's 8pt end padding. iPad: they open
  /// beside the rail, level with its top.
  double get _popoverTop => isMac
      ? ReaderTopBar.macHeight + 6
      : _hasRail
      ? MediaQuery.paddingOf(context).top + ReaderTopBar.railTop
      : MediaQuery.paddingOf(context).top + 66;
  double? get _popoverRight => !_hasRail
      ? isMac ? 12 : 20
      : _railOnLeft
          ? null
          : MediaQuery.paddingOf(context).right + _besideRail;
  double? get _popoverLeft => _hasRail && _railOnLeft
      ? MediaQuery.paddingOf(context).left + _besideRail
      : null;
  static const _besideRail =
      ReaderTopBar.railMargin + ReaderTopBar.railWidth + 8;
  bool get _railOnLeft => ref.read(railSideProvider) == RailSide.left;

  /// Save progress and leave: the toolbar's close and the left-edge swipe.
  Future<void> _exitReader() async {
    // Opened or turned sideways on the last pair: both its pages were on
    // screen, so leaving from it is leaving from the last page.
    if (_spreadController != null && _units.isNotEmpty) {
      final page = ref.read(readerProvider(_readerKey)).value?.currentPage;
      if (page != null && page < _units.last.last && _units.last.contains(page)) {
        ref.read(readerProvider(_readerKey).notifier).goToPage(_units.last.last);
      }
    }
    await ref.read(readerProvider(_readerKey).notifier).saveProgressNow();
    if (!mounted) return;
    // No series around it means no end page: leaving from the last page is
    // the only sign it's finished, so it counts and asks here.
    final state = ref.read(readerProvider(_readerKey)).value;
    final pageCount = state?.info?.pageCount ?? 0;
    final finished = !_private &&
        state != null &&
        !state.hasSeriesContext &&
        pageCount > 0 &&
        state.currentPage == pageCount - 1;
    final issueKey = '${ref.read(activeSourceProvider).id}/$_comicId';
    Navigator.of(context).pop();
    if (!finished) return;
    await ReviewPrompt.recordFinish(issueKey);
    await ReviewPrompt.maybeAsk();
  }


  ReaderMoreMenu _moreMenu({String? sheetTitle, String sheetIssue = ''}) {
    final hasSeries = _seriesId != null && _seriesId!.isNotEmpty;
    final scrollMode =
        _settingsNow.readingMode == 'scroll';
    final flagPage = _flaggablePage();
    final fixPage = _fixablePage();
    // Chapters and clipping need a Gutter server's detection.
    final opened = isOpenedComic(_comicId); // of which no server knows anything
    final gutter = ref.read(isCustomSourceProvider) && !opened;
    return ReaderMoreMenu(
      onChapters: gutter ? _openChapterList : null,
      onAllPages: _openPageGrid,
      onRecap: hasSeries && !isStore ? _openRecap : null,
      // Clipping crops a paged page; scroll mode has none to crop.
      // macOS 13 can't find panels, and LCS has none to send.
      onClipPanel: scrollMode || !gutter || (isMac && !onDevicePanels)
          ? null
          : _armClip,
      onIssueDetails: hasSeries ? _openIssueDetails : null,
      onFlagPage: flagPage == null ? null : () => _flagPage(flagPage),
      onFixPanels:
          fixPage == null ? null : () => _fixPage(fixPage, LabelMode.panels),
      onFixBalloons:
          fixPage == null ? null : () => _fixPage(fixPage, LabelMode.balloons),
      onCredits: opened ? null : _showCredits,
      onReadOnIPad: isMac && !opened ? _readOnIPad : null,
      onPrivate: canReadPrivately && !opened ? _turnPrivate : null,
      private: _private,
      sheetTitle: sheetTitle,
      sheetIssue: sheetIssue,
      // The bar shows the moon only while the timer runs.
      onSleepTimer:
          sheetTitle != null && SleepTimer.instance.remaining == null
              ? _onMoonTap
              : null,
    );
  }

  /// Private reading on or off, from here on in this comic.
  Future<void> _turnPrivate() async {
    if (!_private && !requirePro(context, ref,
                reason: privateReadingIsPro, feature: ProFeature.private)) {
      return;
    }
    final on = !_private;
    final page = _lastReaderStateCapture?.currentPage ?? _startPage;
    setState(() => _private = on);
    _privateComics.onScreen.value += on ? 1 : -1;
    // This sitting so far goes unrecorded too; going back starts a new one.
    _sessionTracker.private = on;
    on
        ? unawaited(_sessionTracker.takeBack())
        : _sessionTracker.resume(page);
    _clipHint(on
        ? 'Reading privately. Only your place is kept, on this '
            '${LayoutBreakpoint.deviceNoun}.'
        : 'Saving your progress again');
    await ref.read(readerProvider(_readerKey).notifier).setPrivate(on);
  }

  void _showMoreMenu() {
    setState(() => _moreOpen = true);
    final sheet = lookOn(context) && !_hasRail;
    final state = ref.read(readerProvider(_readerKey)).value;
    final menu = _moreMenu(
        sheetTitle: sheet ? _topBarTitle(state) : null,
        sheetIssue: _topBarIssue(state));
    // Look D's list grows out of the bar beside it.
    final from = !lookOn(context) || lookStill(context)
        ? Offset.zero
        : Offset(_railOnLeft ? -.1 : .1, 0);
    // A route we hold, so hideChrome can close it (showGeneralDialog's
    // RawDialogRoute, built directly).
    final Route<void> route = _moreRoute = sheet
        ? lookSheetRoute<void>(context, (_) => menu)
        : RawDialogRoute<void>(
      barrierDismissible: true,
      barrierLabel: 'Close menu',
      barrierColor: context.scheme.scrim,
      transitionDuration: const Duration(milliseconds: 150),
      pageBuilder: (_, _, _) => Stack(
        children: [
          Positioned(
            top: _popoverTop,
            left: _popoverLeft,
            right: _popoverRight,
            child: menu,
          ),
        ],
      ),
      transitionBuilder: (_, anim, _, child) => FadeTransition(
          opacity: anim,
          child: SlideTransition(
              position: anim.drive(Tween(begin: from, end: Offset.zero)
                  .chain(CurveTween(curve: lookCurve))),
              child: child)),
    );
    Navigator.of(context).push(route).whenComplete(() {
      if (_moreRoute == route) _moreRoute = null;
      if (mounted) setState(() => _moreOpen = false);
    });
  }

  void _openRecap() => Navigator.of(context).push(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => RecapScreen(seriesId: _seriesId!),
        ),
      );

  /// The page a flag would name: only with panel or bubble zoom on, in paged
  /// mode, on a real page (not the end card). Null when flagging is off.
  int? _flaggablePage() {
    // Flags feed a Gutter server's labeller: personal builds only.
    if (isStore || !ref.read(isCustomSourceProvider)) return null;
    final settings = _settingsNow;
    if (settings.zoomMode == 'off' || settings.readingMode != 'page') return null;
    if (_spreadController != null) return null; // no zoom showing over two pages
    final reader = ref.read(readerProvider(_readerKey)).value;
    final page = reader?.currentPage;
    if (page == null || page >= (reader?.info?.pageCount ?? 0)) return null;
    return page;
  }

  void _onTwoFingerTap() {
    final page = _flaggablePage();
    if (page != null) _flagPage(page);
  }

  /// Asks what's wrong, then sends the page to the detector's labelling queue;
  /// the page itself stays as it is until a retrained detector ships.
  Future<void> _flagPage(int page) async {
    hideChrome();
    final zoom = _settingsNow.zoomMode;
    final reason = await showFlagReasonCard(context, zoom: zoom, page: page);
    if (reason == null || !mounted) return;
    try {
      await ref.read(apiClientProvider).flagPage(_comicId, page, reason: reason, zoom: zoom);
      if (mounted) _clipHint('Flagged page ${page + 1}');
    } catch (_) {
      if (mounted) _clipHint("Couldn't flag this page — is the server reachable?");
    }
  }

  /// The page a Fix… item would act on: like [_flaggablePage] but without
  /// the zoom-mode requirement — fixing doesn't need panel/bubble zoom on.
  int? _fixablePage() {
    // The labeller is a Gutter server's, and personal builds only.
    if (isStore || !ref.read(isCustomSourceProvider)) return null;
    final settings = _settingsNow;
    if (settings.readingMode != 'page') return null;
    final reader = ref.read(readerProvider(_readerKey)).value;
    final page = reader?.currentPage;
    if (page == null || page >= (reader?.info?.pageCount ?? 0)) return null;
    return page;
  }

  /// Flags [page] under [mode]'s reason, imports it into the labeller's
  /// queue, then opens the labeller straight to that one page.
  Future<void> _fixPage(int page, LabelMode mode) async {
    hideChrome();
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AlertDialog(
        content: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(width: 16),
            Text('Adding page to the label set…'),
          ],
        ),
      ),
    );
    try {
      final id = await fixPageId(
        api: ref.read(apiClientProvider),
        labels: ref.read(labelClientProvider),
        comicId: _comicId,
        page: page,
        mode: mode,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => LabelScreen(singleId: id, initialMode: mode),
        ),
      );
    } on LabelImportMissing {
      if (!mounted) return;
      Navigator.of(context).pop();
      _clipHint("This page can't be added to the label set");
    } on LabelFlagFailed {
      if (!mounted) return;
      Navigator.of(context).pop();
      _clipHint("Couldn't flag this page — is the server reachable?");
    } catch (_) {
      if (!mounted) return;
      Navigator.of(context).pop();
      _clipHint("Couldn't reach the label server");
    }
  }

  void _armClip() {
    hideChrome();
    setState(() => _clipArmed = true);
    _clipHint('Tap a panel to clip it');
  }

  /// The issue's series page, pushed over the reader so Back returns to the
  /// comic on the same page.
  Future<void> _openIssueDetails() async {
    if (_seriesId == null || _seriesId!.isEmpty) return;
    hideChrome();
    await ref.read(readerProvider(_readerKey).notifier).saveProgressNow();
    if (!mounted) return;
    // The series page covers the reader: show the status bar, stop counting
    // reading time and release the wakelock until it pops. The sleep
    // deadline keeps running.
    final page = _lastReaderStateCapture?.currentPage ?? _startPage;
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _sessionTracker.pause(page);
    _screenController.setKeepScreenOn(false);
    _awayFromReader = true;
    // iPad: a side panel over the reader, which stays in view behind it.
    // Phone: the full series page, as before.
    final result = await Navigator.of(context).push(
        // shortestSide, not isTablet: a big iPhone in landscape is 932 wide.
        isMac
            ? seriesOverReaderRoute(
                seriesId: _seriesId!,
                comicId: _comicId,
                from: _topBarTitle(ref.read(readerProvider(_readerKey)).value))
            : MediaQuery.sizeOf(context).shortestSide >= 600
            ? seriesSidePanelRoute(_seriesId!)
            : MaterialPageRoute<String>(
                settings: const RouteSettings(name: '/series-detail'),
                builder: (_) =>
                    SeriesDetailScreen(seriesId: _seriesId!, fromReader: true),
              ));
    _awayFromReader = false;
    // 'replaced': an issue was opened and this reader is about to be swapped
    // out — the new reader arms all of this itself.
    if (!mounted || result == SeriesDetailScreen.replacedResult) return;
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersive);
    _sessionTracker.resume(
        _lastReaderStateCapture?.currentPage ?? _startPage);
    // Back to reading: restore per the setting whether or not the timer
    // fired meanwhile, and show a warning that came due on the series page.
    _restoreWakelock();
    _showWarningIfInLead();
  }

  /// Reader "..." menu entry: the issue's credits, server-sourced when
  /// ComicVine enrichment has them, else from the raw ComicInfo fields.
  /// Tapping a row leaves the reader
  /// the same way `_openIssueDetails` does, via [_openCreatorFromSheet].
  void _showCredits() {
    final reader = ref.read(readerProvider(_readerKey)).value;
    final fallbackTitle =
        stripComicExtension((reader?.comicPath ?? _comicPath).split('/').last);
    if (isMac) {
      showMacSidePanel(
        context,
        title: 'Credits',
        builder: (_) => IssueCreditsSheet(
          comicId: _comicId,
          info: reader?.info,
          title: fallbackTitle,
          onOpen: ref.read(isCustomSourceProvider)
              ? (id, name) => _openCreatorFromSheet(id, name)
              : null,
        ),
      );
      return;
    }
    if (lookOn(context)) {
      showLookSheet<void>(
        context,
        (_) => IssueCreditsSheet(
          comicId: _comicId,
          info: reader?.info,
          title: fallbackTitle,
          onOpen: ref.read(isCustomSourceProvider)
              ? (id, name) => _openCreatorFromSheet(id, name)
              : null,
        ),
      );
      return;
    }
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: context.scheme.scrim,
      isScrollControlled: true,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.85,
      ),
      builder: (_) => LiquidGlass(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        padding: const EdgeInsets.only(top: 10),
        child: SafeArea(
          top: false,
          child: IssueCreditsSheet(
            comicId: _comicId,
            info: reader?.info,
            title: fallbackTitle,
            // Creator pages come from a Gutter server's credits index.
            onOpen: ref.read(isCustomSourceProvider)
                ? (id, name) => _openCreatorFromSheet(id, name)
                : null,
          ),
        ),
      ),
    );
  }

  /// Leaves the reader to show a creator page, then restores reader chrome
  /// on return — the credits-sheet equivalent of `_openIssueDetails`.
  Future<void> _openCreatorFromSheet(int id, String name) async {
    hideChrome();
    await ref.read(readerProvider(_readerKey).notifier).saveProgressNow();
    if (!mounted) return;
    final page = _lastReaderStateCapture?.currentPage ?? _startPage;
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _sessionTracker.pause(page);
    _screenController.setKeepScreenOn(false);
    _awayFromReader = true;
    await openCreator(context, ref, id: id, name: name);
    _awayFromReader = false;
    if (!mounted) return;
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersive);
    _sessionTracker.resume(
        _lastReaderStateCapture?.currentPage ?? _startPage);
    _restoreWakelock();
    _showWarningIfInLead();
  }

  @override
  Widget build(BuildContext context) {
    final readerAsync = ref.watch(readerProvider(_readerKey));
    final settingsAsync = ref.watch(settingsProvider);
    if (isMac) {
      // Its series' layout, and the pages' shapes: a strip scrolls.
      ref.watch(seriesLayoutProvider);
      ref.watch(pageManifestProvider(_comicId));
      ref.watch(turnedPagesProvider);
      _larger = _localPagesPath == null &&
          (ref.watch(largerPagesProvider(_comicId)).value ?? false);
    }
    final settings = _withLayout(settingsAsync.value ?? const ReaderSettings());
    if (isMac && settingsAsync.hasValue) {
      _tellWindow(readerAsync.value, settings);
    }
    ref.watch(seriesDirectionProvider); // rebuild when a series direction changes
    final client = ref.watch(apiClientProvider);

    // Capture for dispose() — ref is invalid after unmount
    _autoCleanupCapture = ref.watch(autoCleanupDownloadsProvider);
    _isLocalCapture = ref.watch(isLocalSourceProvider);
    _sourceIdCapture = ref.watch(activeSourceProvider).id;
    _downloadManagerCapture = ref.watch(downloadManagerProvider);
    _sessionTracker.updateCaptures(
      client: client,
      syncQueue: ref.watch(syncQueueProvider),
      // Read before dispose: the session is posted after this screen is gone.
      onRecorded: ref.read(sessionsRecordedProvider.notifier).bump,
    );

    // Wait for both reader data and settings before showing content
    // Spinner only before the first value: a refresh with data in hand must
    // not unmount the PageView, or the remount lands on the provider's page.
    if ((settingsAsync.isLoading && !settingsAsync.hasValue) ||
        (readerAsync.isLoading && !readerAsync.hasValue)) {
      final fetching = _localPagesPath == null &&
          (ref.watch(isCloudSourceProvider)
              ? isCloudWholeFile(_comicId)
              : isOpdsFileComic(_comicId));
      if (fetching) CoverReveal.of(context)?.ready();
      return Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            LookChrome(builder: (_) => const CircularProgressIndicator()),
            if (fetching) ...[
              const SizedBox(height: 16),
              const Text('Downloading this comic…',
                  style: TextStyle(color: Colors.white70, fontSize: 16)),
            ],
          ]),
        ),
      );
    }
    // Scroll mode has no first-page signal; its own placeholders show.
    if (settings.readingMode == 'scroll') CoverReveal.of(context)?.ready();

    return Scaffold(
      backgroundColor: _bgColor(settings.theme),
      // The keyboard (Claude panel) must not shrink and refit the comic;
      // the panel ends above it on its own.
      resizeToAvoidBottomInset: false,
      body: readerAsync.when(
        loading: () => Center(
            child: LookChrome(
                builder: (_) => const CircularProgressIndicator())),
        // Store users get plain words; personal builds keep the raw error.
        error: (e, _) => isMac
            ? _macDeadEnd(context, null,
                failed: e is ReaderOpenException ? e.message : null)
            : _deadEnd(context, e is ReaderOpenException
            ? e.message
            : isStore
            ? 'Couldn\'t open this comic. Check your connection and try again.'
            : 'Couldn\'t open this comic.\n$e',
            retry: true),
        data: (readerState) {
          final pageCount = readerState.info?.pageCount ?? 0;
          // Its file just landed: read the pages from it, never the network.
          if (pageCount > 0 &&
              _localPagesPath == null &&
              readerState.fromFile) {
            if (!_relookedForPages) {
              _relookedForPages = true;
              _checkLocalDownload();
            }
            return Center(
                child: LookChrome(
                    builder: (_) => const CircularProgressIndicator()));
          }
          if (pageCount == 0 && isMac) {
            return _macDeadEnd(context, readerState);
          }
          if (pageCount == 0) {
            final online = ref.watch(connectivityProvider);
            // The server couldn't open it, most likely as its drive is out.
            if (online && readerState.info == null) {
              return _deadEnd(
                  context,
                  "Couldn't open this comic. If it's on a drive or a network "
                  "folder, check that it's connected, then open the comic again.",
                  retry: true);
            }
            return _deadEnd(
                context,
                online
                    ? 'This comic has no pages.'
                    : 'Not on this ${LayoutBreakpoint.deviceNoun}, and you\'re offline.');
          }
          return _buildReaderBody(
              context, readerState, settings, pageCount, client);
        },
      ),
    );
  }

  /// Mac: why this comic has no pages to show, and what to do about it. It
  /// opens by itself once the server is back.
  Widget _macDeadEnd(BuildContext context, ReaderState? reader,
      {String? failed}) {
    CoverReveal.of(context)?.ready();
    void again() => ref.invalidate(readerProvider(_readerKey));
    ref.listen(macServerProvider.select((s) => s?.isUp ?? false),
        (_, up) => up ? again() : null);
    final server = ref.watch(macServerProvider);
    final mac = ref.read(macServerClientProvider);
    var action = 'Try Again';
    VoidCallback? onPressed = again;
    final String why;
    if (server == null || server.isUp) {
      why = failed ??
          reader?.problem ??
          (reader?.info == null
              ? "LCS couldn't open this comic. Try again in a moment."
              : "There are no pages in this comic's file.");
    } else if (server.state == 'starting') {
      why = 'The server is starting. This comic opens when it has.';
      onPressed = null;
    } else if (server.problem == 'offline') {
      why = "The drive your comics are on isn't connected to this Mac. "
          'Connect it, then try again.';
      onPressed = () {
        mac.retry().ignore();
        again();
      };
    } else {
      why = "The server is stopped, so this comic can't open.";
      action = 'Start Server';
      onPressed = () => mac.start().ignore();
    }
    return Center(
      child: Container(
        // Its own dark card: the page's color can be white or sepia.
        constraints: const BoxConstraints(maxWidth: 440),
        margin: const EdgeInsets.all(24),
        padding: const EdgeInsets.all(28),
        decoration: BoxDecoration(
          color: const Color(0xFF1C1C1E),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.menu_book_rounded, size: 40, color: Colors.white54),
            const SizedBox(height: 16),
            Text(why,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 16)),
            const SizedBox(height: 24),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 12,
              runSpacing: 12,
              children: [
                TextButton(
                    // The card is dark in the light theme too.
                    style: TextButton.styleFrom(foregroundColor: Colors.white),
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Back')),
                FilledButton(onPressed: onPressed, child: Text(action)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// A reader that can't show pages never strands you: why, and a way out.
  Widget _deadEnd(BuildContext context, String message, {bool retry = false}) {
    CoverReveal.of(context)?.ready();
    if (lookOn(context)) {
      final here = LayoutBreakpoint.deviceNoun;
      final online = ref.watch(connectivityProvider);
      return ColoredBox(
        color: Colors.black,
        child: LookDeadEnd(
          title: retry
              ? "This comic won't open"
              : online
                  ? 'No pages here'
                  : 'Not on this $here',
          line: retry || online
              ? message
              : "You're offline. Download comics before a trip and they open "
                  'anywhere.',
          onRetry: retry
              ? () => ref.invalidate(readerProvider(_readerKey))
              : null,
          onBack: () => Navigator.of(context).pop(),
        ),
      );
    }
    return SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off_rounded,
                  size: 40, color: Colors.white54),
              const SizedBox(height: 16),
              Text(message,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70, fontSize: 16)),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.arrow_back_rounded),
                label: const Text('Back'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The bars slide in from their own edge; with look D and Reduce Motion they
  /// fade.
  Widget _slideChrome(Offset from, Widget child) =>
      (isMac || lookOn(context)) && lookStill(context)
          ? FadeTransition(opacity: _overlayAnim, child: child)
          : SlideTransition(
              position: _overlayAnim.drive(
                  Tween<Offset>(begin: from, end: Offset.zero)
                      .chain(CurveTween(curve: Curves.easeOut))),
              child: child,
            );

  /// Look D: what the old bars wrote under the title, by the page count. The
  /// time left first: a long chapter name is what gets cut.
  String _scrubberLine(ReaderState state, int pageCount) => [
        formatMinutesLeft(
            (pageCount - state.currentPage - 1).clamp(0, pageCount),
            secondsPerPage: ref.watch(readingPaceProvider)),
        _topBarLead(state)?.trim() ?? '',
      ].where((p) => p.isNotEmpty).join(', ');

  Widget _buildReaderBody(
    BuildContext context,
    ReaderState readerState,
    ReaderSettings settings,
    int pageCount,
    ApiClient client,
  ) {
    final spread = _twoUp(settings);
    final leftSpread = !spread && _spreadController != null;
    if (leftSpread) {
      final old = _spreadController!;
      _spreadController = null;
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
      _dropZoom();
      if (isMac) {
        _pairKey = null;
        _panController.reset(); // the pair's steps
      }
      // The last pair reports its last page (finishing reads as finished).
      // Turned upright, start at its first: that one may not be read yet.
      if (_spreadTurned &&
          _units.last.length == 2 &&
          readerState.currentPage == _units.last.last) {
        final first = _units.last.first;
        readerState = readerState.copyWith(currentPage: first);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) ref.read(readerProvider(_readerKey).notifier).goToPage(first);
        });
      }
    }
    _lastReaderStateCapture = readerState;
    _rememberBookDirection();

    final isRtl = _dir(settings) == 'rtl';

    // Recalculate transforms when orientation, direction, mode, or fit changes
    final screenSize = MediaQuery.sizeOf(context);
    final isPortrait = screenSize.height > screenSize.width;
    final orientationChanged = _lastPortrait != null && _lastPortrait != isPortrait;
    final directionChanged = _lastReadingDirection != null &&
        _lastReadingDirection != _dir(settings);
    final modeChanged = _lastReadingMode != null &&
        _lastReadingMode != settings.readingMode;
    final fitChanged = _lastPageFit != null &&
        _lastPageFit != settings.pageFit;
    // Scroll mode has no chip (no turn counting there): drop it, as × would.
    if (modeChanged && settings.readingMode == 'scroll' && _jumpOrigin != null) {
      _jumpOrigin = null;
      ref.read(readerProvider(_readerKey).notifier).holdProgressAt(null);
    }
    if (orientationChanged || directionChanged || modeChanged || fitChanged || leftSpread) {
      // Use PageController as source of truth — provider state may be stale
      // due to the 2-second save debounce.
      final controllerPage = _pageController.hasClients
          ? (_pageController.page?.round() ?? readerState.currentPage)
          : readerState.currentPage;
      if (controllerPage != readerState.currentPage) {
        ref.read(readerProvider(_readerKey).notifier).goToPage(controllerPage);
      }
      final dims = _imageDimensions[controllerPage];
      if (dims != null && !_pendingPostFrame) {
        _pendingPostFrame = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _pendingPostFrame = false;
          if (mounted && !_placeFreshPage(controllerPage)) {
            _recalculateTransforms(controllerPage, dims.$1, dims.$2,
                keepPlace: true);
          }
        });
      }
    }
    if (isMac) {
      final window = (screenSize, MediaQuery.devicePixelRatioOf(context));
      if (_lastWindow != null &&
          _lastWindow != window &&
          settings.readingMode == 'page') {
        WidgetsBinding.instance.addPostFrameCallback((_) => _refit());
      }
      _lastWindow = window;
    }
    _lastPortrait = isPortrait;
    _lastReadingDirection = _dir(settings);
    _lastReadingMode = settings.readingMode;
    _lastPageFit = settings.pageFit;

    // Sync page controller to state changes
    if (!_pendingPostFrame) {
      _pendingPostFrame = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _pendingPostFrame = false;
        if (!mounted || !_pageController.hasClients) return;
        final current = _pageController.page?.round() ?? 0;
        // On first frame, update provider to match initialPage rather than
        // jumping controller to provider's default (0)
        if (!_initialPageApplied) {
          _initialPageApplied = true;
          if (_startPage > 0 &&
              current == _startPage &&
              !_scrollReported) {
            ref.read(readerProvider(_readerKey).notifier).goToPage(_startPage);
            return;
          }
        }
        if (_placeFreshPage(readerState.currentPage)) return;
        if (current != readerState.currentPage) {
          if (_turnOf(settings) == 'fade') {
            // Only trigger fade if not already mid-fade
            final pageReaderState = _pageReaderKey.currentState;
            if (pageReaderState != null && !pageReaderState.isFading) {
              pageReaderState.fadeToPage(readerState.currentPage);
            }
          } else if (_turnOf(settings) == 'curl') {
            final reader = _pageReaderKey.currentState;
            if (reader != null && !reader.isCurling) {
              reader.curlToPage(readerState.currentPage);
            }
          } else if (_turnOf(settings) == 'slide') {
            _pageController.animateToPage(
              readerState.currentPage,
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeInOutCubic,
            );
          } else {
            _pageController.jumpToPage(readerState.currentPage);
          }
        }
      });
    }

    final source = ref.read(activeSourceProvider);
    _prefetcher ??= PagePrefetcher(
      totalPages: pageCount,
      pageUrlBuilder: (p) => client.pageUrl(_comicId, p),
      headersFor: (url) => imageHeadersFor(source, url),
    );
    // In two pages it counts from the later page of the pair.
    if (isMac) _prefetcher!.behind = spread ? 3 : 1;
    final cleanup = pageCleanupOf(settings);
    // A page on the device is read from its file, cleaned or not.
    ImageProvider page(int p, ImageProvider image) {
      final dir = _localPagesPath;
      final file = dir == null ? null : localPageFile(dir, p);
      return TurnedPageImage.of(
          file == null ? image : FileImage(file), _turnsOf(p));
    }

    _prefetcher!.shownAs = cleanup == null
        ? page
        : (p, image) {
            final unit = _spreadController == null || _units.isEmpty
                ? const <int>[]
                : _units[unitOf(_units, p)];
            final mate = unit.where((q) => q != p).firstOrNull;
            return CleanPageImage(
              page(p, image),
              cleanup,
              mate: mate == null
                  ? null
                  : page(mate, _prefetcher!.pageImage(mate)),
            );
          };

    if (isMac) _tellMenuBar(readerState, settings);
    final jumpChip = _buildJumpChip();
    final isTablet = LayoutBreakpoint.isTablet(context);
    final rail = _hasRail;
    final railOnLeft = ref.watch(railSideProvider) == RailSide.left;
    final topBar = _holdsChrome(ReaderTopBar(
      rail: rail,
      railOnLeft: railOnLeft,
      entrance: _overlayAnim,
      title: _topBarTitle(readerState),
      issue: _topBarIssue(readerState),
      subtitleLead: _topBarLead(readerState),
      private: _private,
      pagesLeft: (pageCount - readerState.currentPage - 1)
          .clamp(0, pageCount),
      accent: accent,
      isBookmarked: ref
          .read(readerProvider(_readerKey).notifier)
          .isBookmarked(readerState.currentPage),
      isSettingsOpen: _quickSettingsOpen,
      isMoreOpen: _moreOpen,
      onClose: _exitReader,
      onBookmark: () {
        ref
            .read(readerProvider(_readerKey).notifier)
            .toggleBookmark(readerState.currentPage);
        setState(() {});
      },
      settingsKey: _aaKey,
      onSettings: () => _quickSettingsOpen ? _closeSettings() : _openSettings(),
      onMore: _showMoreMenu,
      fullScreen: isMac ? _fullScreen : null,
      onFullScreen: _toggleFullScreen,
      // A short menu isn't worth a tap: its items go straight on the rail.
      // On the phone's bar they would push the title off it.
      inlineMore: switch (_moreMenu().items) {
        final items when rail && items.length <= ReaderMoreMenu.inlineMax => items,
        _ => null,
      },
      sleepRemaining: () => SleepTimer.instance.remaining,
      onSleepTimer: isMac ? null : _onMoonTap,
      claudeMode: _claudeMode,
      // The Claude panel needs the server: no button offline. Personal only.
      onClaude: !isStore && ref.watch(connectivityProvider)
          ? () => setState(() {
                _claudeOpened = true;
                _claudeMode = _claudeMode.next;
              })
          : null,
      onTitleTap: _seriesId != null && _seriesId!.isNotEmpty
          ? _openIssueDetails
          : null,
    ));

    final stack = Stack(
      children: [
        // Main content
        if (settings.readingMode == 'scroll')
          NotificationListener<ScrollUpdateNotification>(
            onNotification: (notification) {
              // Under the open Aa menu only the reader itself scrolls (to its
              // page, after a switch to Scroll): that isn't reading on.
              if (!_quickSettingsOpen) hideChrome();
              return false;
            },
            child: ScrollReader(
              key: _scrollReaderKey,
              pageCount: pageCount,
              pageUrlBuilder: (p) => client.pageUrl(_comicId, p),
              localPagesPath: _localPagesPath,
              prefetcher: _prefetcher,
              endCardBuilder: _buildEndCardBuilder(readerState),
              // The page being read: the provider holds it once either mode
              // has synced; before that (opened straight into scroll) it's
              // still at 0, so use the page the reader was opened at.
              initialPage: _initialPageApplied || _scrollReported
                  ? readerState.currentPage
                  : _startPage,
              pageAspect: _knownPageAspect(readerState.currentPage),
              cleanup: cleanup,
              widthFactor: isMac ? settings.scrollWidthFactor : 1,
              gap: isMac ? settings.scrollGapSize : 0,
              turned: _turned,
              sharpUrl: _larger ? _sharpUrl : null,
              pageWidth: (p) =>
                  _goodManifest(ref.read(pageManifestProvider(_comicId)).value)?[p]
                      ?.width,
              onPageChanged: (page) {
                _scrollReported = true;
                ref.read(readerProvider(_readerKey).notifier).goToPage(page);
                if (pageCount > 0 && page == pageCount) _onEndPage(pageCount);
              },
            ),
          )
        else if (spread)
          _buildSpreadReader(readerState, settings, pageCount, client)
        else
          PageReader(
            key: _pageReaderKey,
            controller: _pageController,
            pageCount: pageCount,
            pageUrlBuilder: (p) => client.pageUrl(_comicId, p),
            localPagesPath: _localPagesPath,
            rtl: isRtl,
            isZoomed: _isZoomed,
            onZoomChanged: _onZoomChanged,
            readyPages: _readyPages,
            pageAnimation: _turnOf(settings),
            background: _bgColor(settings.theme),
            onTransformEnd: _onTransformEnd,
            onCurlTurned: () {
              if (settings.pageSound) PageSound.play();
            },
            curling: _curling,
            onPageChanged: (page) {
              ref.read(readerProvider(_readerKey).notifier).goToPage(page);
              _lookCloser();
              _countTurn(page);
              if (pageCount > 0 && page == pageCount) _onEndPage(pageCount);
              if (!_placing) hideChrome();
              _panController.reset();
              _evictBubbleMasks(page);
              _loadBubbles(page);
              _loadBubbles(page + 1);
              // Reset zoom state — new page's ZoomWrapper starts unzoomed
              // but won't call onZoomChanged(false), leaving _isZoomed stuck.
              if (_isZoomed) {
                setState(() => _isZoomed = false);
              }
              final settings = _settingsNow;
              if (settings.zoomLock && _lockedTransform != null) {
                _transformController.value = _lockedTransform!;
                _panController.setTransforms([_lockedTransform!]);
              } else {
                _transformController.value = Matrix4.identity();
                final dims = _imageDimensions[page];
                if (dims != null) {
                  // Slide hides the identity→fitted move under the page
                  // slide. Fade, curl and none land in a single frame, so
                  // the fitted transform must be there in that same frame.
                  final instant = _placing || _turnOf(settings) != 'slide';
                  _recalculateTransforms(page, dims.$1, dims.$2, instant: instant);
                }
              }
            },
            prefetcher: _prefetcher,
            onImageLoaded: _onImageLoaded,
            cleanup: cleanup,
            onPagePart: _onPagePart,
            turned: _turned,
            sharpUrl: _larger
                ? (p) => _sharp.contains(p) ? _sharpUrl(p) : null
                : null,
            onPageProvider: (page, provider) {
              _pageProviders[page] = provider;
              // Called during build: start the cut-outs once the frame is done.
              if (_bubbles[page]?.bubbles.isNotEmpty ?? false) scheduleMicrotask(() => _ensureMasks(page));
              // A downloaded page's image is only known now: on-device panels can run.
              if (!_bubbles.containsKey(page)) scheduleMicrotask(() => _loadBubbles(page));
            },
            transformationController: _transformController,
            displayRectForPage: _displayRectFor,
            landingTransformFor: _landingTransformFor,
            onOverscroll: _handleOverscroll,
            allowPan: () => _userZoomed,
            onWheel: isMac ? _onWheel : null,
            endCardBuilder: _buildEndCardBuilder(readerState),
          ),

        // Curl mode: a horizontal drag anywhere follows the finger (or moves
        // a guided-zoom step). Below the edge-exit strip, which wins; taps
        // and vertical swipes are not claimed.
        if (_turnOf(settings) == 'curl' && settings.readingMode == 'page' && !spread)
          Positioned.fill(
            child: LayoutBuilder(
              builder: (context, box) => ListenableBuilder(
                // A pinch off the step, or a captured zoom lock, hands
                // one-finger drags back to the pan.
                listenable: _transformController,
                builder: (context, _) => _userZoomed
                    ? const SizedBox()
                    : GestureDetector(
                        key: const Key('reader.curlDrag'),
                        behavior: HitTestBehavior.translucent,
                        // From the touch point, so the curl starts under the finger.
                        dragStartBehavior: DragStartBehavior.down,
                        onHorizontalDragStart: (_) {
                          _curlDrag = null;
                          _curlDragDx = 0;
                        },
                        onHorizontalDragUpdate: (d) => _onCurlDragUpdate(d, box.biggest),
                        onHorizontalDragEnd: (d) => _onCurlDragEnd(d, box.biggest),
                      ),
              ),
            ),
          ),

        // Bubble or panel zoom pop-out and the panel dim; rebuilt whenever
        // the pan step or transform changes.
        ListenableBuilder(
          // the transform too: a pinch off the step hides the pop-out
          // and the curl: the sheet curls from the last step, under these.
          listenable: Listenable.merge([_panController, _transformController, _curling]),
          builder: (context, _) => _curling.value ? const SizedBox.shrink() : Stack(
            children: [
              _buildPanelDim(readerState.currentPage, settings),
              _buildBubbleOverlay(readerState.currentPage, settings) ??
                  _buildPanelOverlay(readerState.currentPage, settings) ??
                  const SizedBox.shrink(),
            ],
          ),
        ),
        if (_clipOutline case final r?)
          Positioned.fromRect(
            rect: r.inflate(2),
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(
                      color: lookOn(context)
                          ? accent
                          : Theme.of(context).colorScheme.primary,
                      width: lookOn(context) ? 5 : 3),
                  borderRadius:
                      lookOn(context) ? null : BorderRadius.circular(4),
                ),
              ),
            ),
          ),
        // Tap zones — hidden on the end card so button taps aren't intercepted
        if (readerState.info != null &&
            readerState.currentPage < readerState.info!.pageCount)
          TapZoneOverlay(
            layout: settings.tapZoneLayout,
            leftHand: settings.leftHand,
            compact: !isTablet,
            onLeft: () => _handleLeft(settings),
            onRight: () => _handleRight(settings),
            onBack: _handleVolumeDown,
            onForward: _handleVolumeUp,
            chromeVisible: () => _showToolbar,
            scrollMode: () => settings.readingMode == 'scroll',
            offStep: () => _userZoomed,
            onShowChrome: showChrome,
            onHideChrome: hideChrome,
            onIdleTap: () => _onIdleTap(settings),
            onDoubleTap: _handleDoubleTap,
            onLongPress: (pos) => _handleLongPress(settings, pos),
            onTwoFingerTap: _onTwoFingerTap,
            isButton: isMac ? BrokenPage.buttonAt : null,
            onMenu: isMac ? _openPageMenu : null,
            page: readerState.currentPage,
            pageCount: readerState.info!.pageCount,
            onStep: (delta) {
              if (settings.readingMode == 'scroll') {
                // Nothing to step through here: go to the page itself.
                final to = readerState.currentPage + delta;
                if (to >= 0 && to < readerState.info!.pageCount) {
                  _jumpToPage(to);
                }
              } else {
                // The whole page, past any zoom steps left in it.
                _turnPage(delta, settings);
              }
            },
          ),

        // "Clip a panel" armed: this layer takes the next tap whole, so it
        // clips there and can never also turn the page or toggle chrome.
        if (_clipArmed)
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) {
                setState(() => _clipArmed = false);
                _clipPanel(settings, d.localPosition);
              },
              // A swipe or pinch disarms rather than being swallowed: that
              // gesture is lost, but the next one reaches the reader.
              // ponytail: forwarding it to the page needs a gesture-arena
              // handoff; add if users miss the first swipe.
              onScaleStart: (_) => setState(() => _clipArmed = false),
            ),
          ),

        // First-run hint: above the page and tap zones, below the chrome bars.
        if (_showOnboarding)
          TapZoneOnboarding(
            accent: accent,
            layout: settings.tapZoneLayout,
            rtl: isRtl,
            leftHand: settings.leftHand,
            compact: !isTablet,
            onDismiss: () => setState(() => _showOnboarding = false),
          )
        else if (_peekZones)
          IgnorePointer(
            child: TapZoneOnboarding(
              peek: true,
              accent: accent,
              layout: settings.tapZoneLayout,
              rtl: isRtl,
              leftHand: settings.leftHand,
              compact: !isTablet,
              onDismiss: () => setState(() => _peekZones = false),
            ),
          ),

        // Ambient progress (visible when chrome hidden)
        if (!_showToolbar) ...[
          // Swipe in from the left edge to leave, as iOS back does.
          // Translucent, so taps on the strip still reach the tap zones.
          // Not on the Mac: two fingers sideways turn the page there, wherever
          // the pointer is.
          if (!isMac) Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: 24,
            child: GestureDetector(
              key: const Key('reader.edgeExit'),
              behavior: HitTestBehavior.translucent,
              onHorizontalDragStart: (_) => _edgeDrag = 0,
              onHorizontalDragUpdate: (d) => _edgeDrag += d.delta.dx,
              onHorizontalDragEnd: (d) {
                if (_edgeDrag > 80 || (d.primaryVelocity ?? 0) > 300) _exitReader();
              },
            ),
          ),
          // Look D's end page is not page 29 of 28.
          if (!lookOn(context) || readerState.currentPage < pageCount) ...[
          AmbientProgressRail(
            progress: pageCount > 0 ? (readerState.currentPage + 1) / pageCount : 0,
            totalPages: pageCount,
            accent: lookOn(context) ? accent : AppTheme.accent,
            rtl: isRtl,
            bookmarkPages: readerState.bookmarks.map((b) => b.pageNum).toList(),
          ),
          FloatingPagePill(
            currentPage: readerState.currentPage,
            totalPages: pageCount,
          ),
          ],
          // Above the page pill; with chrome up it rides on the bottom bar.
          if (jumpChip != null)
            Positioned(
              left: 0,
              right: 0,
              // Pill: bottom 22, ~24 tall. The pill ignores the inset; the
              // chip adds it so it clears the home indicator too.
              bottom: 58 + MediaQuery.paddingOf(context).bottom,
              child: Center(child: jumpChip),
            ),
        ],

        // Bottom control bar
        if (_showToolbar)
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: _slideChrome(
              const Offset(0, 1),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (jumpChip != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: jumpChip,
                    ),
                  _holdsChrome(FilmstripScrubber(
                    // The end card is page pageCount, past the slider's max.
                    currentPage: pageCount > 0 && readerState.currentPage >= pageCount
                        ? pageCount - 1
                        : readerState.currentPage,
                    totalPages: pageCount,
                    pageUrlBuilder: (p) => client.pageUrl(widget.comicId, p),
                    // Mac only: server thumbnails, right-to-left.
                    thumbUrlBuilder: isMac
                        ? (p) => ref
                            .read(activeSourceProvider)
                            .pageThumbnail(widget.comicId, p)
                        : null,
                    rtl: isMac && _dir(settings) == 'rtl',
                    turned: _turned,
                    highlightPages:
                        // Nothing on the end card (unitOf would say the cover).
                        _spreadController != null && _units.isNotEmpty &&
                                readerState.currentPage < pageCount
                            ? _units[unitOf(_units, readerState.currentPage)].toSet()
                            : const {},
                    localPagesPath: _localPagesPath,
                    bookmarkPages:
                        readerState.bookmarks.map((b) => b.pageNum).toList(),
                    chapterPages: mergeChapters(
                      comicInfo: readerState.info?.chapters ?? const [],
                      user: readerState.chapters,
                    ).map((c) => c.pageNum).toList(),
                    onOpenGrid: _openPageGrid,
                    onPageSelected: _jumpToPage,
                    accent: accent,
                    jumpEditing: isMac ? _jumpEditing : null,
                    line: lookOn(context) ? _scrubberLine(readerState, pageCount) : '',
                  )),
                ],
              ),
            ),
          ),

        // Bedtime reminder card; only the card itself takes touches.
        if (_showBedtime)
          Positioned.fill(
            child: BedtimeCard(
              minutes: settings.sleepTimerMin,
              accent: accent,
              onStart: () {
                setState(() => _showBedtime = false);
                if (SleepTimer.instance.remaining == null) _onMoonTap();
              },
              onDismiss: () => setState(() => _showBedtime = false),
              onSnooze: () async {
                setState(() => _showBedtime = false);
                await ref.read(bedtimeReminderProvider.notifier).snooze(clock.now());
                _maybeBedtimeReminder();
              },
            ),
          ),

        // Sleep warning: over the bottom bar (its buttons sit there), under the
        // top bar so the moon stays tappable.
        if (_showSleepWarning)
          Positioned.fill(
            child: SleepWarningOverlay(
              accent: accent,
              remaining: () => SleepTimer.instance.remaining ?? Duration.zero,
              lead: SleepTimer.instance.warningLead,
              onExtend: () =>
                  _resolveSleepWarning(() => SleepTimer.instance.extend(15)),
              onRestart: () => _resolveSleepWarning(
                  () => SleepTimer.instance.start(settings.sleepTimerMin)),
              onCancel: () => _resolveSleepWarning(SleepTimer.instance.cancel),
              onDismiss: () => setState(() => _showSleepWarning = false),
            ),
          ),

        // Top info bar; on iPad the same controls as a right-edge rail,
        // faded rather than slid (rail and title tag sit on opposite sides).
        if (_showToolbar && rail)
          Positioned.fill(
            child: FadeTransition(opacity: _overlayAnim, child: topBar),
          )
        else if (_showToolbar)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: _slideChrome(const Offset(0, -1), topBar),
          ),

        // Claude panel: over the chrome so the filmstrip can't cover its reply
        // box; it starts below the title tag, under the Aa menu.
        if (_claudeOpened && rail && ref.watch(connectivityProvider))
          ClaudePanel(
            mode: _claudeMode,
            railOnLeft: railOnLeft,
          ),

        // The Aa menu, popping out of the Aa button.
        Positioned.fill(
          child: MenuPop(
            key: _menuKey,
            open: _quickSettingsOpen,
            anchor: _settingsAnchor,
            onDismiss: _closeSettings,
            top: _popoverTop,
            left: _popoverLeft,
            right: rail ? _popoverRight : 12,
            width: math.min(360, MediaQuery.sizeOf(context).width - 24),
            child: ReaderAaPanel(
              comicId: _comicId,
              settings: _effective(settings),
              onChanged: (next) => _saveSettings(next, settings),
              hasBalloons: _hasBalloons,
              pairsShifted: isMac && spread
                  ? _pairsShifted(readerState.currentPage)
                  : null,
              onShiftPairs: () => _shiftPairs(readerState.currentPage),
            ),
          ),
        ),

        // One-handed controls, over everything: they own the screen until a
        // button or the dimmed page is tapped.
        if (_oneHandAt case final at? when pageCount > 0)
          Positioned.fill(
            child: OneHandMenu(
              anchor: at,
              currentPage: readerState.currentPage.clamp(0, pageCount - 1),
              totalPages: pageCount,
              pageUrlBuilder: (p) => client.pageUrl(_comicId, p),
              localPagesPath: _localPagesPath,
              accent: accent,
              panelsOn: offersZoom(gutter: ref.read(isCustomSourceProvider))
                  ? settings.zoomMode != 'off' && !spread
                  : null,
              onPanels: () => _toggleOneHandPanels(settings),
              onBack: () {
                _closeOneHandMenu();
                _handleVolumeDown();
              },
              onSettings: _openSettingsFromMenu,
              onClose: () {
                _closeOneHandMenu();
                _exitReader();
              },
              onJump: (page) {
                _closeOneHandMenu();
                _jumpToPage(page);
              },
              onDismiss: _closeOneHandMenu,
            ),
          ),
      ],
    );

    Widget body = stack;
    if (isMac) {
      // The chrome follows the mouse; idle, both it and the cursor go.
      body = MouseRegion(
        key: const Key('reader.cursor'),
        cursor: _showToolbar ? MouseCursor.defer : SystemMouseCursors.none,
        onHover: (_) => _onMouseMove(),
        child: body,
      );
    }
    if (settings.readingMode != 'scroll' && settings.volumeKeys) {
      body = VolumeKeyListener(
        enabled: true,
        onVolumeUp: _handleVolumeUp,
        onVolumeDown: _handleVolumeDown,
        child: body,
      );
    }

    // Remote control wraps OUTERMOST and unconditionally: it must work
    // regardless of the volume-keys setting, and its slot must never change
    // widget type. _remoteCommands is single-subscription (one SSE
    // connection per reader session), so a re-inflate here would re-listen
    // and throw. Nesting the conditional VolumeKeyListener underneath keeps
    // this element stable across settings changes made inside the reader.
    // Neither listener intercepts the other's input, so the order is free.
    // Commands route into the very same handlers a volume press uses, so
    // spread stepping, fades and transforms behave identically.
    final wrapped = RemoteControlListener(
      commands: _remoteCommands,
      onNext: _handleVolumeUp,
      onPrev: _handleVolumeDown,
      onBookmark: () {
        final state = ref.read(readerProvider(_readerKey)).value;
        if (state == null) return;
        ref
            .read(readerProvider(_readerKey).notifier)
            .toggleBookmark(state.currentPage);
        setState(() {});
      },
      onNextIssue: _advanceToNextIssue,
      onGoto: _jumpToPage,
      child: body,
    );

    // Publish the snapshot the phone renders. Fire-and-forget, and safe to
    // call every build: RemoteSession dedupes, and it is the only object that
    // knows when its stream reconnected and the hub therefore forgot.
    final snapshot = RemoteSnapshot(
      comicId: readerState.comicId,
      series: readerState.info?.series ?? '',
      page: readerState.currentPage,
      totalPages: readerState.info?.pageCount ?? 0,
      bookmarked:
          readerState.bookmarks.any((b) => b.pageNum == readerState.currentPage),
      hasNextIssue: _nextReadable(readerState).issue != null,
      readingMode: settings.readingMode,
    );
    // The server passes it on to the remote: a private comic stays here.
    if (!_private) ref.read(remoteSessionProvider).publishState(snapshot);

    return isMac ? _macKeys(wrapped) : wrapped;
  }

  void _toggleFullScreen() =>
      _readerChannel.invokeMethod<void>('toggleFullScreen').ignore();

  /// Mac keyboard: arrows/space page, ⌘1–⌘3 layouts, ⌘G jump, Esc close.
  /// The View menu sends the same intents; the keys are bound only here, so
  /// Flutter handles them and the menu never sees them too. The scope keeps
  /// focus in the reader when the jump field closes.
  Widget _macKeys(Widget child) => Actions(
        actions: {
          ReaderLayoutIntent: CallbackAction<ReaderLayoutIntent>(
              onInvoke: (i) => _setLayout(i.layout)),
          GoToPageIntent:
              CallbackAction<GoToPageIntent>(onInvoke: (_) => _openPageJump()),
          ReaderZoomIntent:
              CallbackAction<ReaderZoomIntent>(onInvoke: (i) => _zoomBy(i.way)),
          PageMenuIntent:
              CallbackAction<PageMenuIntent>(onInvoke: (_) => _openPageMenu()),
          ReaderStepIntent: CallbackAction<ReaderStepIntent>(
              onInvoke: (i) => _step(i.forward)),
          NextIssueIntent: CallbackAction<NextIssueIntent>(
              onInvoke: (_) => _goToNextIssue(_skipToNextIssue)),
          BookmarkIntent:
              CallbackAction<BookmarkIntent>(onInvoke: (_) => _toggleBookmark()),
          RotatePageIntent: CallbackAction<RotatePageIntent>(
              onInvoke: (_) => _rotatePage()),
          AllPagesIntent:
              CallbackAction<AllPagesIntent>(onInvoke: (_) => _openPageGrid()),
          GuidedViewIntent:
              CallbackAction<GuidedViewIntent>(onInvoke: (_) => _toggleGuided()),
          CloseComicIntent:
              CallbackAction<CloseComicIntent>(onInvoke: (_) => _exitReader()),
        },
        child: Shortcuts(
          shortcuts: {
            for (final r in readerMenuItems) r.key: r.intent,
            ...readerZoomKeys,
            guidedViewKey: const GuidedViewIntent(),
            allPagesKey: const AllPagesIntent(),
            bookmarkKey: const BookmarkIntent(),
            nextIssueKey(rtl: _dir(_settingsNow) == 'rtl'):
                const NextIssueIntent(),
            for (final k in menuKeys) k: const PageMenuIntent(),
          },
          child: FocusScope(autofocus: true, onKeyEvent: _onMacKey, child: child),
        ),
      );

  KeyEventResult _onMacKey(FocusNode scope, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    if (keys.isMetaPressed || keys.isControlPressed || keys.isAltPressed) {
      return KeyEventResult.ignored;
    }
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.escape) {
      if (e is KeyDownEvent) _showOnboarding ? _dismissHint() : _onEscape();
      return KeyEventResult.handled;
    }
    if (_showOnboarding && e is KeyDownEvent) {
      _dismissHint();
      // It asked for a key: this one is the answer.
      if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) {
        return KeyEventResult.handled;
      }
    }
    // Tab goes to the controls, which may be hidden.
    if (k == LogicalKeyboardKey.tab && e is KeyDownEvent && !_showToolbar) {
      final state = ref.read(readerProvider(_readerKey)).value;
      if ((state?.currentPage ?? 0) < (state?.info?.pageCount ?? 0)) {
        final back = keys.isShiftPressed;
        showChrome();
        _restartIdle();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          back ? scope.previousFocus() : scope.nextFocus();
        });
        return KeyEventResult.handled;
      }
    }
    // The jump field is typing, the Aa menu is open: the keys are theirs.
    if (_jumpEditing.value || _quickSettingsOpen) return KeyEventResult.ignored;
    final settings = _settingsNow;
    final back = k == LogicalKeyboardKey.space && keys.isShiftPressed;
    final onEnd = _onEndPageKey(e, back: back, rtl: _dir(settings) == 'rtl');
    if (onEnd != null) return onEnd;
    if (k == LogicalKeyboardKey.keyF) {
      if (e is KeyDownEvent) _toggleFullScreen();
      return KeyEventResult.handled;
    }
    final state = ref.read(readerProvider(_readerKey)).value;
    final page = state?.currentPage ?? 0, count = state?.info?.pageCount ?? 0;
    if (k == LogicalKeyboardKey.home || k == LogicalKeyboardKey.end) {
      final to = k == LogicalKeyboardKey.home ? 0 : count - 1;
      if (e is KeyDownEvent && count > 0 && (to == 0 || page < count)) {
        _jumpToPage(to);
      }
      return KeyEventResult.handled;
    }
    final scroll = settings.readingMode == 'scroll';
    // Up and down move a page that is bigger than the window before they turn
    // it, and a held key stops at its edge.
    final by = switch (k) {
      LogicalKeyboardKey.arrowDown => 1,
      LogicalKeyboardKey.arrowUp => -1,
      _ => 0,
    };
    if (!scroll && by != 0) {
      final third = MediaQuery.sizeOf(context).height / 3;
      if (!_moveZoomed(Offset(0, by * third), glide: true) && e is KeyDownEvent) {
        _keyStep(by > 0, settings);
      }
      return KeyEventResult.handled;
    }
    final rtl = _dir(settings) == 'rtl';
    final forward = switch (k) {
      LogicalKeyboardKey.space => !back,
      LogicalKeyboardKey.pageDown => true,
      LogicalKeyboardKey.pageUp => false,
      // The list only goes down, also in a comic read right to left.
      LogicalKeyboardKey.arrowDown => true,
      LogicalKeyboardKey.arrowUp => false,
      LogicalKeyboardKey.arrowRight => scroll || !rtl,
      LogicalKeyboardKey.arrowLeft => !scroll && rtl,
      _ => null,
    };
    if (forward == null) return KeyEventResult.ignored;
    _step(forward, again: e is KeyRepeatEvent);
    return KeyEventResult.handled;
  }

  /// One step on or back: a screen in Continuous, else [_keyStep].
  void _step(bool forward, {bool again = false}) {
    final settings = _settingsNow;
    if (settings.readingMode == 'scroll') {
      _scrollReaderKey.currentState
          ?.scrollByScreens(forward ? 0.9 : -0.9, again: again);
    } else {
      _keyStep(forward, settings);
    }
  }

  /// On the end page Space, Return and the arrow that reads on open the next
  /// issue; after the last one they do nothing. Null for any other key.
  KeyEventResult? _onEndPageKey(KeyEvent e, {required bool back, required bool rtl}) {
    final state = ref.read(readerProvider(_readerKey)).value;
    final pages = state?.info?.pageCount ?? 0;
    if (state == null || pages == 0 || state.currentPage < pages) return null;
    final k = e.logicalKey;
    final presses = k == LogicalKeyboardKey.space ||
        k == LogicalKeyboardKey.enter ||
        k == LogicalKeyboardKey.numpadEnter;
    final on = presses
        ? !back
        : k == (rtl ? LogicalKeyboardKey.arrowLeft : LogicalKeyboardKey.arrowRight);
    if (!on) return null;
    // Tabbed to a button: they press that one.
    if (presses && FocusManager.instance.primaryFocus is! FocusScopeNode) {
      return KeyEventResult.ignored;
    }
    final landed = _endPageAt;
    if (e is KeyDownEvent &&
        !_goingOn &&
        (landed == null ||
            clock.now().difference(landed) >= const Duration(milliseconds: 500))) {
      _goToNextIssue(_advanceToNextIssue);
    }
    return KeyEventResult.handled;
  }

  /// Once, however often it is asked while the next issue opens.
  void _goToNextIssue(Future<void> Function() go) {
    if (_goingOn) return;
    _goingOn = true;
    go().whenComplete(() => _goingOn = false);
  }

  /// One step in reading order, zoom steps first. Not _handleLeft/_Right:
  /// their RTL turn is mirrored twice (a right tap goes to the next page in
  /// RTL too, see page_curl_test), and → must go back in RTL.
  void _keyStep(bool forward, ReaderSettings settings) {
    final r = forward ? _panController.advance() : _panController.retreat();
    if (r == PanResult.viewportChanged) {
      _animateTo(_panController.currentTransform);
    } else if (forward && r == PanResult.sequenceEnd) {
      _turnPage(1, settings);
    } else if (!forward && r == PanResult.sequenceStart) {
      _turnPageBack(-1, settings);
    }
  }

  void _onEscape() {
    if (_jumpEditing.value) {
      _jumpEditing.value = false;
    } else if (_quickSettingsOpen) {
      _closeSettings();
    } else {
      _exitReader();
    }
  }

  /// ⌘1–⌘3 / View menu: saved like the Aa layout controls.
  void _setLayout(String layout) {
    // Effective settings: built from the global ones, this series' direction
    // would read as a pick and be overwritten.
    final s = _effective(_settingsNow);
    final next = layout == 'scroll'
        ? s.copyWith(readingMode: 'scroll')
        : s.copyWith(
            readingMode: 'page',
            pageLayout: layout);
    if (layoutOf(next) == layoutOf(s)) return;
    _saveSettings(next, s);
  }

  /// Idempotent: a second ⌘G leaves the open field alone.
  void _openPageJump() {
    showChrome();
    _jumpEditing.value = true;
  }
}

