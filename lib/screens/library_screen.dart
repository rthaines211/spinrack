// lib/screens/library_screen.dart
import 'dart:math' as math;
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../config/app_theme.dart';
import '../config/flavor.dart';
import '../config/layout_breakpoint.dart';
import '../config/platform.dart';
import '../widgets/no_comics_found.dart';
import '../widgets/local_import_button.dart';
import 'cloud_screens.dart';
import '../widgets/look_controls.dart';
import '../widgets/look_library.dart';
import '../widgets/look_nav.dart';
import '../widgets/look_parts.dart';
import '../widgets/look_series.dart';
import '../config/scheme.dart';
import '../config/library_sections.dart';
import '../models/library_filter.dart';
import '../models/series.dart';
import '../providers/free_shelf_provider.dart';
import '../providers/library_provider.dart';
import '../providers/lock_provider.dart';
import '../providers/grid_density_provider.dart';
import '../providers/mac_history_provider.dart';
import '../providers/mac_library_provider.dart';
import '../providers/mac_sizes.dart';
import '../providers/mac_offline.dart';
import '../providers/mac_server_provider.dart';
import '../providers/navigation_provider.dart';
import '../providers/new_look_provider.dart';
import '../providers/mirror_provider.dart';
import '../providers/providers.dart';
import '../providers/source_provider.dart';
import '../models/collection.dart';
import '../providers/collection_provider.dart';
import '../providers/smart_filter_provider.dart';
import '../providers/queue_provider.dart';
import '../providers/series_selection.dart';
import '../config/sort_title.dart';
import '../widgets/shelf_grid.dart';
import '../widgets/library_search_bar.dart';
import '../widgets/views_pill_row.dart';
import '../widgets/facet_picker_sheet.dart';
import '../widgets/series_list.dart';
import '../widgets/series_grid_tile.dart';
import '../widgets/series_list_tile.dart';
import '../widgets/shimmer_box.dart';
import '../widgets/sort_picker_sheet.dart';
import '../widgets/library_section_header.dart';
import '../providers/library_mode_provider.dart';
import '../widgets/library_index_rail.dart';
import '../widgets/mac_filter_panel.dart';
import '../widgets/match_key_form.dart';
import '../widgets/library_mode_pill.dart';
import 'free_shelf_screen.dart';
import 'series_detail_screen.dart';
import '../widgets/series_detail_panel.dart';
import '../widgets/series_action_sheet.dart' show setSeriesReadState;
import '../providers/download_provider.dart';
import '../providers/accent_provider.dart';
import '../providers/connectivity_provider.dart';
import '../providers/scan_status_provider.dart';
import '../services/device_lock.dart' show canLockSeries;
import '../widgets/scan_banner.dart';
import '../widgets/sync_progress_view.dart';
import '../widgets/creator_search_rows.dart';
import '../widgets/desktop_series_detail.dart';
import '../widgets/look_motion.dart';
import '../widgets/series_lock.dart';
import '../widgets/series_shelves.dart';
import '../widgets/shop_parts.dart';
import '../widgets/connect_device.dart' show showScanCode;

class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  Color get accent => ref.watch(accentProvider).value ?? AppTheme.accent;

  final _searchController = TextEditingController();
  final _scrollController = ScrollController();

  /// Keeps the header's state (search focus) when it moves between pinned
  /// and scrolling as the body height crosses [_minPinnedHeight].
  final _headerKey = GlobalKey();
  static const _minPinnedHeight = 420.0;
  bool _scanWatched = false;
  bool _headerPinned = false;

  /// Pinned header height, so the pull-to-refresh spinner starts below it.
  double _refreshEdge = 0;

  void _measureHeader() {
    if (!mounted) return;
    final box = _headerKey.currentContext?.findRenderObject() as RenderBox?;
    final edge = _headerPinned && box != null && box.hasSize ? box.size.height : 0.0;
    if (edge != _refreshEdge) setState(() => _refreshEdge = edge);
  }
  /// The width the list last had: the window without the rail or an open
  /// series.
  double _paneWidth = 0;

  bool get _look => ref.read(newLookProvider);

  SliverGridDelegate _gridDelegate(int columns) => _look
      ? lookLibraryGrid(context,
          columns: columns,
          density: ref.watch(gridDensityProvider),
          facts: _factLines)
      : SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          childAspectRatio: 0.55,
          crossAxisSpacing: columns == 3 ? 10 : 14,
          mainAxisSpacing: columns == 3 ? 10 : 14,
        );

  /// Look D: the most lines of metadata any series has under its cover, so
  /// covers in a row match. None at the smallest size, where a line is a few
  /// letters.
  int _factLines = 0;
  List<Series>? _counted;
  int _most = 0;

  void _countFacts(List<Series>? series) {
    if (!identical(series, _counted)) {
      _counted = series;
      _most = 0;
      for (final s in series ?? const <Series>[]) {
        _most = math.max(_most, lookSeriesFacts(s).length);
      }
    }
    _factLines = ref.watch(gridDensityProvider) < 4 ? _most : 0;
  }

  List<String> _factsOf(Series s) => _factLines == 0
      ? const []
      : lookSeriesFacts(s,
          publisher: ref.read(libraryModeProvider) != LibraryMode.publisher);

  /// The list's side margin, and the room under its end.
  double get _side => _look ? lookMargin(context) : 16;
  double get _end => _look ? 28 : 120;

  String? _selectedSeriesId;
  String get _viewMode => ref.watch(librarySmartFilterProvider);

  // Index rail (Task 5) state. Populated each time the sectioned grid is
  // built (`_buildSectionedGrid`, which runs before the rail in the Stack's
  // child order) so the rail — built afterward in the same frame — can read
  // the current sections without recomputing sort/filter/group itself.
  List<LibrarySection> _lastSections = const [];
  final Map<String, GlobalKey> _sectionKeys = {};
  int _lastColumns = 4;

  static const _indexKeys = [
    '#', 'A', 'B', 'C', 'D', 'E', 'F', 'G', 'H', 'I', 'J', 'K', 'L', 'M',
    'N', 'O', 'P', 'Q', 'R', 'S', 'T', 'U', 'V', 'W', 'X', 'Y', 'Z',
  ];

  /// A–Z headers + index rail. Both the grid branch and the rail read this one
  /// getter so they can never disagree. Sectioning is only correct on a
  /// name-ascending sort — see `_buildSectionedGrid`'s doc comment — so the
  /// mode alone isn't enough.
  /// The Mac window has neither: one run of shelves, in the chosen order.
  bool _isSectioned(LibraryFilter filter) =>
      !LayoutBreakpoint.isDesktop(context) &&
      ref.watch(libraryModeProvider) == LibraryMode.sectioned &&
      filter.sort == 'name' &&
      filter.order == 'asc';

  /// Publisher headers. Unlike A–Z these hold under any sort — the grouping is
  /// on a different field than the ordering.
  bool _isByPublisher() =>
      !LayoutBreakpoint.isDesktop(context) &&
      ref.watch(libraryModeProvider) == LibraryMode.publisher;

  @override
  void initState() {
    super.initState();
    // Provider is the single source of truth for the query; seed the bar from
    // it so a recreated screen (switch-based nav) re-shows an active search
    // instead of an empty bar over a live filter.
    _searchController.text = ref.read(libraryFilterProvider).query;
    // Offline, open on "On iPad" (when on All); back online, return to All —
    // unless the reader picked another view meanwhile.
    ref.listenManual<bool>(
        connectivityProvider, (_, online) => _onConnectivity(online));
    // The first value is applied after this frame: setting a provider while
    // the tree builds (initState) asserts.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _onConnectivity(ref.read(connectivityProvider));
    });
    // ⌘F with a desktop Series detail open: the search is under it.
    _searchFocus = ref.read(librarySearchFocusProvider)..addListener(_onSearchFocus);
    if (isMac) FocusManager.instance.addEarlyKeyEventHandler(_onKey);
  }

  late final FocusNode _searchFocus;

  /// The Mac's shelves on show, and where each was scrolled to.
  Object? _shelves;
  (String, int?, String)? _view;
  final _shelfOffsets = <Object, double>{};

  /// Where to scroll once what's listed reaches that far, and until when: a
  /// smart list comes from the server.
  double? _returnTo;
  DateTime _returnBy = DateTime(0);

  /// Every view of Series starts at its top; the arrows lead back to where it
  /// was left.
  void _onPlace(MacPlace place) {
    if (place.dest != NavDestination.library) return;
    final next = shelvesOf(place), last = _shelves;
    _shelves = next;
    final view = (place.filter.status, place.collection, place.smart), was = _view;
    _view = view;
    if (last == null || last == next) return;
    // What is selected stays while a search or a filter finds more to select.
    // Told after the frame: this can be in the middle of building one.
    if (view != was) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.read(seriesSelectionProvider.notifier).clear();
      });
    }
    if (!_scrollController.hasClients) return;
    final left = _scrollController.offset;
    _shelfOffsets[last] = _returnTo ?? left;
    final back =
        ref.read(macHistoryProvider.notifier).returnedTo == place;
    final to = back ? _shelfOffsets[next] ?? 0.0 : 0.0;
    _returnTo = to > 0 ? to : null;
    _returnBy = DateTime.now().add(const Duration(seconds: 5));
    // Before this frame is laid out, so the new shelves are never seen at the
    // old place. Told to those who listen after it.
    _scrollController.position.correctPixels(to);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      if (to != 0) return;
      // The same series in both views are not laid out again: say it moved, or
      // they stay where they were on screen.
      if (_scrollController.offset == 0) {
        _scrollController.position.correctPixels(left);
      }
      _scrollController.jumpTo(0);
    });
  }

  void _scrollBack() {
    final to = _returnTo;
    if (to == null || !mounted || !_scrollController.hasClients) return;
    final position = _scrollController.position;
    if (position.maxScrollExtent >= to) {
      _returnTo = null;
      if (position.pixels == to) position.correctPixels(0); // as in _onPlace
      _scrollController.jumpTo(to);
    } else if (DateTime.now().isAfter(_returnBy)) {
      _returnTo = null;
    }
  }

  final _shelfGrid = GlobalKey<ShelfGridState>();
  final _seriesList = GlobalKey<SeriesListState>();

  /// What was typed to jump to a series, forgotten after a second.
  String _typed = '';
  Timer? _typedTimer;

  /// Typing on the Mac's shelves goes to the first series that starts so, as in
  /// Finder, and ⇧ with an arrow selects on from the cover that has focus.
  KeyEventResult _onKey(KeyEvent event) {
    if (event is KeyUpEvent ||
        !mounted ||
        !LayoutBreakpoint.isDesktop(context) ||
        ref.read(navigationProvider) != NavDestination.library ||
        ref.read(desktopSeriesProvider) != null ||
        Navigator.of(context).canPop()) {
      return KeyEventResult.ignored;
    }
    final keys = HardwareKeyboard.instance;
    if (keys.isMetaPressed || keys.isControlPressed) {
      return KeyEventResult.ignored;
    }
    final on = FocusManager.instance.primaryFocus?.context;
    if (on != null &&
        (on.findAncestorStateOfType<EditableTextState>() != null ||
            on.findAncestorWidgetOfExactType<MenuItemButton>() != null)) {
      return KeyEventResult.ignored;
    }
    final columns = _shelfGrid.currentState?.columns ?? 1;
    final step = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowLeft => -1,
      LogicalKeyboardKey.arrowRight => 1,
      LogicalKeyboardKey.arrowUp => -columns,
      LogicalKeyboardKey.arrowDown => columns,
      _ => 0,
    };
    if (step != 0) {
      return keys.isShiftPressed ? _selectOn(step) : KeyEventResult.ignored;
    }
    final typed = event.character;
    if (event is! KeyDownEvent ||
        typed == null ||
        typed.isEmpty ||
        !_types(typed.runes.first) ||
        // Space opens the cover that has focus.
        typed == ' ' && _typed.isEmpty) {
      return KeyEventResult.ignored;
    }
    _typed += typed;
    _typedTimer?.cancel();
    _typedTimer = Timer(const Duration(seconds: 1), () => _typed = '');
    final shown = ref.read(shelfSeriesProvider) ?? const <Series>[];
    int? found;
    var how = 0;
    for (final (i, s) in shown.indexed) {
      final starts = startsAs(s.name, _typed);
      if (starts > how ||
          starts > 0 &&
              starts == how &&
              compareTitles(s.name, shown[found!].name) < 0) {
        (found, how) = (i, starts);
      }
    }
    if (found != null) _showCover(shown[found].id, found);
    return KeyEventResult.handled;
  }

  /// Not a control character, nor one of those macOS sends for its other keys.
  static bool _types(int rune) =>
      rune >= 0x20 && rune != 0x7f && !(rune >= 0xf700 && rune <= 0xf8ff);

  KeyEventResult _selectOn(int step) {
    final from =
        _coverFocus.entries.where((e) => e.value.hasFocus).firstOrNull?.key;
    if (from == null) return KeyEventResult.ignored;
    final shown = [
      for (final s in ref.read(shelfSeriesProvider) ?? const <Series>[]) s.id,
    ];
    final at = shown.indexOf(from), to = at + step;
    if (at >= 0 && to >= 0 && to < shown.length) {
      ref
          .read(seriesSelectionProvider.notifier)
          .extend(shown[to], shown, from: from);
      _showCover(shown[to], to);
    }
    return KeyEventResult.handled;
  }

  /// Brings the cover at [index] on screen and puts focus on it.
  void _showCover(String id, int index) {
    _returnTo = null;
    _shelfGrid.currentState?.reveal(index);
    _seriesList.currentState?.reveal(index);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final cover = mounted ? _coverFocus[id] : null;
      if (cover?.context != null) cover!.requestFocus();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _onSearchFocus() {
    if (_searchFocus.hasFocus && LayoutBreakpoint.isDesktop(context)) {
      ref.read(desktopSeriesProvider.notifier).close();
    }
  }

  void _onConnectivity(bool online) {
    if (isMac) return; // no downloads: that view would be empty
    final status = ref.read(libraryFilterProvider).status;
    final filters = ref.read(libraryFilterProvider.notifier);
    if (!online && status == 'all') {
      _autoOnDevice = true;
      filters.setStatus('on_device');
    } else if (online && _autoOnDevice) {
      _autoOnDevice = false;
      if (status == 'on_device') filters.setStatus('all');
    }
  }

  bool _autoOnDevice = false;

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_onKey);
    _typedTimer?.cancel();
    _searchFocus.removeListener(_onSearchFocus);
    _searchController.dispose();
    _scrollController.dispose();
    _shelvesFocus.dispose();
    for (final f in _coverFocus.values) {
      f.dispose();
    }
    super.dispose();
  }

  /// Row height for one grid row, derived from the grid's own layout
  /// constants (`childAspectRatio: 0.55`, spacing 10 at 3 columns else 14)
  /// rather than a hardcoded guess. `availableWidth` must match the sliver's
  /// actual cross-axis extent (screen width minus the grid's horizontal
  /// padding, including the +14 right margin reserved for this rail).
  double _rowHeight(double availableWidth, int columns) {
    if (_look) {
      return lookLibraryGrid(context,
              columns: columns,
              density: ref.read(gridDensityProvider),
              facts: _factLines)
          .rowExtent(availableWidth);
    }
    final spacing = columns == 3 ? 10.0 : 14.0;
    final tileWidth = (availableWidth - (columns - 1) * spacing) / columns;
    final tileHeight = tileWidth / 0.55; // childAspectRatio = width / height
    return tileHeight + spacing;
  }

  /// Scrolls to the section for [key]. If its header is already built (its
  /// GlobalKey has a live context), `ensureVisible` does the job exactly. A
  /// 300-series library won't have distant sections built, so in that case
  /// we jump to an estimated offset — summing prior sections' header height,
  /// row count, and section padding — then correct it with a post-frame
  /// `ensureVisible` once the target header has actually been laid out.
  void _scrollToSection(String key, int columns) {
    final targetContext = _sectionKeys[key]?.currentContext;
    if (targetContext != null) {
      Scrollable.ensureVisible(
        targetContext,
        alignment: 0.0,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
      );
      return;
    }

    final index = _lastSections.indexWhere((s) => s.key == key);
    if (index <= 0 || !_scrollController.hasClients) return;

    // Anchor the estimate on the first section's built position when
    // available (it's near the top of the list and almost always mounted),
    // so we're only estimating the distance *between* sections rather than
    // guessing the height of the header content above the grid too.
    // Measured against the scroll viewport, not the screen: the pinned
    // header above the scroll view would otherwise skew the estimate.
    final anchorRender = _sectionKeys[_lastSections.first.key]
        ?.currentContext
        ?.findRenderObject();
    final anchorOffset = anchorRender != null
        ? RenderAbstractViewport.of(anchorRender)
            .getOffsetToReveal(anchorRender, 0.0)
            .offset
        : _scrollController.offset;

    const headerHeight = 36.0; // LibrarySectionHeaderDelegate's fixed extent
    const sectionPadding = 24.0; // top(8) + bottom(16) SliverPadding around each grid
    final width = _look ? _paneWidth : MediaQuery.of(context).size.width;
    final rowHeight = _rowHeight(width - _side * 2 - 14, columns);

    var estimate = anchorOffset;
    for (var i = 0; i < index; i++) {
      final rows = (_lastSections[i].series.length / columns).ceil();
      estimate += headerHeight + rows * rowHeight + sectionPadding;
    }

    final max = _scrollController.position.maxScrollExtent;
    _scrollController.jumpTo(estimate.clamp(0, max));

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = _sectionKeys[key]?.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          alignment: 0.0,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  void _selectSeries(String seriesId) {
    setState(() => _selectedSeriesId = seriesId);
  }

  /// Each cover on the Mac's shelves, so leaving a series can go back to its
  /// own.
  final _coverFocus = <String, FocusNode>{};
  final _shelvesFocus = FocusNode(debugLabel: 'shelves', skipTraversal: true);

  FocusNode _coverFocusFor(String seriesId) => _coverFocus.putIfAbsent(
      seriesId, () => FocusNode(debugLabel: 'cover $seriesId'));

  /// Closes the series and puts focus on the cover it was opened from. When
  /// that isn't on a shelf (it scrolled away, or it's read now and this is
  /// Unread), the shelves take it rather than a row in the sidebar.
  void _backToShelves(String seriesId) {
    ref.read(desktopSeriesProvider.notifier).close();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final cover = _coverFocus[seriesId];
      (cover?.context == null ? _shelvesFocus : cover!).requestFocus();
    });
  }

  void _rescanLibrary() {
    HapticFeedback.selectionClick();
    ref.read(scanStatusProvider.notifier).startScan();
  }

  @override
  Widget build(BuildContext context) {
    // A new client (server URL or credentials changed, e.g. after onboarding)
    // gets its own first-scan check: the last one may have hit a 401.
    ref.listen(apiClientProvider, (_, _) {
      if (_scanWatched) setState(() => _scanWatched = false);
    });
    final isOnline = ref.watch(connectivityProvider);
    final isCustom = ref.watch(isCustomSourceProvider);
    final libraryAsync = ref.watch(libraryProvider);
    final serverUrl = ref.watch(activeSourceProvider).baseUrl;
    final filter = ref.watch(libraryFilterProvider);
    final viewMode = ref.watch(libraryViewModeProvider);
    final activeCollection = ref.watch(activeCollectionProvider);
    final collectionsAsync = ref.watch(shownCollectionsProvider);
    final tablet = LayoutBreakpoint.isTablet(context);
    final desktop = LayoutBreakpoint.isDesktop(context);
    // The sidebar and the Server page open and close series too.
    final desktopSeries = desktop ? ref.watch(desktopSeriesProvider) : null;
    final density = ref.watch(gridDensityProvider);
    final look = ref.watch(newLookProvider);
    // The desktop's shelves see to it themselves: asking for the window's size
    // here would build the page again for every point it is dragged.
    final columns = desktop
        ? 6 // the placeholders', while it loads
        : columnsForWidth(
            MediaQuery.of(context).size.width -
                (look && tablet ? LookRail.width : 0),
            density: density,
            tablet: tablet,
          );
    // Locked while its panel was open: the panel goes with it.
    ref.listen(hiddenSeriesProvider, (_, hidden) {
      if (hidden.ids.contains(_selectedSeriesId)) {
        setState(() => _selectedSeriesId = null);
      }
    });
    ref.listen(locksOpenProvider, (_, open) => _onLocks(open));
    if (isMac) {
      if (_shelves == null) {
        final p = ref.read(macPlaceProvider);
        if (p.dest == NavDestination.library) {
          _shelves = shelvesOf(p);
          _view = (p.filter.status, p.collection, p.smart);
        }
      }
      ref.listen(macPlaceProvider, (_, place) => _onPlace(place));
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollBack());
    }
    // The Mac's arrows and links change the search too.
    // A row is lower than a shelf: the same place would be another series.
    ref.listen(seriesAsListProvider, (_, _) {
      if (_scrollController.hasClients) _scrollController.jumpTo(0);
    });
    ref.listen(libraryFilterProvider.select((f) => f.query), (_, query) {
      if (_searchController.text != query) _searchController.text = query;
    });
    // Handoff: detail panel is 40% wide in landscape, 46% in portrait.
    final panelFraction =
        desktop ? 0.0 : LayoutBreakpoint.splitPanelFraction(context);

    return Scaffold(
      backgroundColor: context.scheme.bg,
      body: _underServerBanner(SafeArea(
        // Look D: the header leaves that room itself, so an open series'
        // cover reaches the top of the screen.
        top: !look,
        bottom: false,
        child: Stack(
          children: [
            tablet
                ? RefreshIndicator(
                    color: accent,
                    backgroundColor: context.scheme.s2,
                    edgeOffset: _refreshEdge,
                    onRefresh: () async {
                      await ref.read(connectivityProvider.notifier).check();
                      if (!ref.read(connectivityProvider)) {
                        HapticFeedback.mediumImpact();
                        ref.invalidate(downloadedLibraryProvider);
                      } else {
                        HapticFeedback.mediumImpact();
                        final engine = ref.read(syncEngineProvider);
                        if (engine != null) {
                          try {
                            await engine.sync(force: true);
                          } catch (_) {}
                        }
                        if (isCustom) _rescanLibrary();
                      }
                    },
                    child: desktop
                        // The detail fills the pane; the grid stays mounted
                        // underneath so Back returns to the same scroll spot.
                        ? Focus(focusNode: _shelvesFocus, child: Stack(children: [
                            Offstage(
                              offstage: desktopSeries != null,
                              // Hidden, it lets go of focus (the cover Return
                              // opened), so the series' autofocus and Esc work
                              // and Tab can't reach it.
                              child: ExcludeFocus(
                                excluding: desktopSeries != null,
                                child: _buildScrollView(tablet, columns, libraryAsync, serverUrl, filter, viewMode, activeCollection, collectionsAsync, isCustom, isOnline),
                              ),
                            ),
                            if (desktopSeries != null)
                              DesktopSeriesDetail(
                                key: ValueKey(desktopSeries),
                                seriesId: desktopSeries,
                                onBack: () => _backToShelves(desktopSeries),
                              ),
                          ]))
                        : _selectedSeriesId == null
                        ? _buildScrollView(tablet, columns, libraryAsync, serverUrl, filter, viewMode, activeCollection, collectionsAsync, isCustom, isOnline)
                        // Split view: grid keeps ~60%, panel takes 40%
                        // landscape / 46% portrait with a left ink border
                        // (handoff). Columns recompute against the grid's real
                        // width so 4 columns don't get crushed.
                        : LayoutBuilder(builder: (context, box) {
                            final panelWidth = box.maxWidth * panelFraction;
                            final gridWidth = box.maxWidth - panelWidth;
                            return Row(
                              children: [
                                SizedBox(
                                  width: gridWidth,
                                  child: _buildScrollView(
                                    tablet,
                                    columnsForWidth(gridWidth,
                                        density: density, tablet: tablet),
                                    libraryAsync, serverUrl, filter, viewMode,
                                    activeCollection, collectionsAsync,
                                    isCustom, isOnline),
                                ),
                                Container(
                                  width: panelWidth,
                                  decoration: BoxDecoration(
                                    border: Border(
                                      left: BorderSide(
                                          color: context.scheme.ink,
                                          width: look ? 3 : 1),
                                    ),
                                  ),
                                  child: LookEnter(
                                    key: ValueKey(_selectedSeriesId),
                                    play: look,
                                    from: const Offset(24, 0),
                                    child: SeriesDetailPanel(
                                      seriesId: _selectedSeriesId!,
                                      onClose: () => setState(
                                          () => _selectedSeriesId = null),
                                      accent: accent,
                                    ),
                                  ),
                                ),
                              ],
                            );
                          }),
                  )
              : RefreshIndicator(
                  color: accent,
                  backgroundColor: context.scheme.s2,
                  edgeOffset: _refreshEdge,
                  onRefresh: () async {
                    await ref.read(connectivityProvider.notifier).check();
                    if (!ref.read(connectivityProvider)) {
                      HapticFeedback.mediumImpact();
                      ref.invalidate(downloadedLibraryProvider);
                    } else {
                      HapticFeedback.mediumImpact();
                      final engine = ref.read(syncEngineProvider);
                      if (engine != null) {
                        try {
                          await engine.sync(force: true);
                        } catch (_) {}
                      }
                      if (isCustom) _rescanLibrary();
                    }
                  },
                  child: _buildScrollView(tablet, columns, libraryAsync, serverUrl, filter, viewMode, activeCollection, collectionsAsync, isCustom, isOnline),
                ),
            // Scan progress banner; the Mac's is on every page (AppShell).
            if (!isMac)
              const Positioned(
                left: 0,
                right: 0,
                bottom: 8,
                child: ScanBanner(),
              ),
            // A-Z index rail. Only meaningful when the grid is actually
            // sectioned (same condition as `_buildSectionedGrid`, read
            // through `_isSectioned` so the two can't disagree) — on any
            // other sort there are no section headers to scroll to.
            // Lives in the Stack, not as a sibling sliver: SliverMainAxisGroup
            // doesn't propagate its children's maxScrollObstructionExtent to
            // its own SliverGeometry, so a sliver placed after it can't see
            // the pinned headers and would mis-position (Task 4 review).
            if (_isSectioned(filter) &&
                !(look && (libraryAsync.value?.isEmpty ?? false)) &&
                !(tablet && _selectedSeriesId != null) &&
                !(viewMode == 'list' && !tablet && !look) &&
                !_viewMode.startsWith('smart:'))
              // Centred with Align rather than stretched top-to-bottom: a
              // full-height child would sit over the grid's right edge and
              // swallow scroll drags there (worst on iPad landscape).
              Positioned(
                right: 2,
                top: 0,
                bottom: 0,
                child: Align(
                  alignment: Alignment.centerRight,
                  // 27 letters need ~400pt; phone landscape / keyboard up is
                  // shorter, so shrink rather than overflow.
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: LibraryIndexRail(
                      allKeys: _indexKeys,
                      presentKeys: presentKeys(_lastSections).toSet(),
                      accent: look ? context.scheme.tx : accent,
                      onTap: (key) => _scrollToSection(key, _lastColumns),
                    ),
                  ),
                ),
              ),
          ],
        ),
      )),
    );
  }

  /// On the Mac, the stopped-server banner sits above the grid and an open
  /// series alike.
  Widget _underServerBanner(Widget body) => isMac
      ? Column(children: [
          const _ServerStoppedBanner(),
          // One card at a time.
          ref.watch(readyCardProvider) ? const _ReadyCard() : const _KeyCard(),
          Expanded(child: body),
        ])
      : body;

  Widget _buildScrollView(
    bool tablet,
    int columns,
    AsyncValue<List<Series>> libraryAsync,
    String serverUrl,
    LibraryFilter filter,
    String viewMode,
    int? activeCollection,
    AsyncValue<List<Collection>> collectionsAsync,
    bool isCustom,
    bool isOnline,
  ) {
    if (_look) _countFacts(libraryAsync.value);
    final locks = canLockSeries && ref.watch(lockedCountProvider) > 0;

    // Pinned header: title, mode/sort, search, offline banner and chip row
    // stay put while the grid (and its section headers) scrolls beneath.
    final header = ListenableBuilder(
      key: _headerKey,
      listenable: _scrollController,
      builder: (context, child) => DecoratedBox(
        decoration: BoxDecoration(
          color: context.scheme.bg,
          // Hairline only once content has scrolled under the header.
          border: Border(
            bottom: BorderSide(
              color: _scrollController.hasClients &&
                      _scrollController.offset > 0
                  ? (_look ? context.scheme.ink : context.scheme.hair)
                  : Colors.transparent,
              width: _look ? 2 : 0.5,
            ),
          ),
        ),
        child: child,
      ),
      child: LayoutBreakpoint.isDesktop(context)
          ? Column(mainAxisSize: MainAxisSize.min, children: [
              SeriesToolbar(
                  search: _searchController,
                  count: _shownCount(libraryAsync, activeCollection, collectionsAsync)),
              const SeriesFilterChips(),
              if (libraryAsync.value?.isNotEmpty ?? false)
                const Padding(
                  padding: EdgeInsets.fromLTRB(24, 0, 24, 10),
                  child: SyncIndicator.strip(),
                ),
              if (ref.watch(seriesAsListProvider) &&
                  (_shownCount(libraryAsync, activeCollection,
                              collectionsAsync) ??
                          0) >
                      0)
                const SeriesListHeader(),
            ])
          : _look
          ? LookLibraryHeader(
              controller: _searchController,
              count: _shownCount(
                  libraryAsync, activeCollection, collectionsAsync),
              narrow: _selectedSeriesId != null,
              // From a server too: it goes to this device's own comics.
              extra: ref.watch(isCloudSourceProvider)
                  ? LookIconButton(Icons.folder_open_rounded,
                      label: 'Folders',
                      onTap: () => CloudBrowsePage.open(context))
                  : isAndroid || isMac
                  ? null
                  : LocalImportButton(
                      compact: true,
                      named: tablet && _selectedSeriesId == null,
                      intoLocal: !ref.watch(isLocalSourceProvider)),
            )
          : Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
        // Header — minimal: title + count + sort
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
          child: Row(
            children: [
              const Text('Library', style: AppTheme.titleLarge),
              const SizedBox(width: 10),
              libraryAsync.when(
                data: (list) => Text(
                  '${list.length}',
                  style: context.monoLabel,
                ),
                loading: () => const SizedBox.shrink(),
                error: (_, _) => const SizedBox.shrink(),
              ),
              // Expanded + Align, not Flexible + Spacer: those split the free
              // space and left the mode pill and sort button mid-row.
              if (libraryAsync.value?.isNotEmpty ?? false) ...[
                const SizedBox(width: 10),
                const Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: SyncIndicator(),
                  ),
                ),
              ] else
                const Spacer(),
              if (ref.watch(isLocalSourceProvider) && !isAndroid && !isMac)
                const LocalImportButton(compact: true),
              if (ref.watch(isCloudSourceProvider))
                IconButton(
                    tooltip: 'Folders',
                    icon: Icon(Icons.folder_open_rounded,
                        color: context.scheme.t2),
                    onPressed: () => CloudBrowsePage.open(context)),
              LibraryModePill(compact: locks && !tablet),
              const SizedBox(width: 8),
              if (locks) ...[
                const LockedButton(),
                const SizedBox(width: 8),
              ],
              Semantics(
                button: true,
                label: 'Sort',
                child: GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  showModalBottomSheet(
                    context: context,
                    backgroundColor: Colors.transparent,
                    builder: (_) => const SortPickerSheet(),
                  );
                },
                child: Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: context.scheme.s1,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: context.scheme.borderFaint,
                      width: 0.5,
                    ),
                  ),
                  child: Center(
                    child: Icon(Icons.sort, size: 14, color: context.scheme.t2),
                  ),
                ),
              ),
              ),
            ],
          ),
        ),

        if (libraryAsync.value?.isNotEmpty ?? false)
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 10),
            child: SyncIndicator.strip(),
          ),

        // Search bar — always visible
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          child: LibrarySearchBar(
            controller: _searchController,
            focusNode: ref.watch(librarySearchFocusProvider),
            onChanged: (v) => ref.read(libraryFilterProvider.notifier).setQuery(v),
            onFilterTap: () {
              // A window too narrow for the toolbar.
              if (isMac) {
                showMacFilter(context);
                return;
              }
              showModalBottomSheet(
                context: context,
                isScrollControlled: true,
                backgroundColor: Colors.transparent,
                builder: (_) => const FacetPickerSheet(),
              );
            },
            activeFilterCount:
                isMac ? filter.chipCount : filter.activeFilterCount,
            accent: accent,
          ),
        ),

        // Views pill row (status + smart filters + collections)
        if (isCustom) ViewsPillRow(accent: accent),
        ],
      ),
    );

    Widget scrollView(bool pinned) => CustomScrollView(
      controller: _scrollController,
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      slivers: [
        if (!pinned) SliverToBoxAdapter(child: header),

        if (filter.query.trim().isNotEmpty)
          if (!isStore)
            SliverToBoxAdapter(child: CreatorSearchRows(query: filter.query)),

        if (isMac &&
            !_viewMode.startsWith('smart:') &&
            ref.watch(librarySearchProvider.select((m) => m?.close ?? false)))
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 4, 24, 12),
              child: Text(
                  'Nothing matches “${filter.query.trim()}”. These are close:',
                  style: TextStyle(fontSize: 13, color: context.scheme.t2)),
            ),
          ),

        // Content based on view mode
        if (_viewMode.startsWith('smart:'))
          _buildSmartFilterGrid(tablet, columns, serverUrl)
        else
          ..._buildLibraryContent(
            libraryAsync, serverUrl, filter, viewMode,
            activeCollection, collectionsAsync, tablet, columns,
          ),

        // Fill any remaining viewport so content covers full screen
        const SliverFillRemaining(
          hasScrollBody: false,
          child: SizedBox.shrink(),
        ),
      ],
    );

    // The Mac's window is never too short for it.
    if (LayoutBreakpoint.isDesktop(context)) {
      _headerPinned = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _measureHeader());
      return Column(children: [
        header,
        Expanded(
          // A click beside the covers.
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            excludeFromSemantics: true,
            onTap: () {
              ref.read(seriesSelectionProvider.notifier).clear();
              _shelvesFocus.requestFocus();
            },
            child: scrollView(true),
          ),
        ),
      ]);
    }

    // Pinned only when the body is tall enough: on phone landscape or with
    // the keyboard up, a fixed header would squeeze the grid to nothing.
    return LayoutBuilder(builder: (context, box) {
      _headerPinned = box.maxHeight >= _minPinnedHeight;
      _paneWidth = box.maxWidth;
      WidgetsBinding.instance.addPostFrameCallback((_) => _measureHeader());
      return _headerPinned
          ? Column(children: [header, Expanded(child: scrollView(true))])
          : scrollView(false);
    });
  }

  /// How many series the Mac's header says are listed; null while loading.
  int? _shownCount(AsyncValue<List<Series>> library, int? collection,
      AsyncValue<List<Collection>> collections) {
    if (_viewMode.startsWith('smart:')) {
      final id = int.tryParse(_viewMode.replaceFirst('smart:', ''));
      return id == null
          ? null
          : ref.watch(shownSmartFilterProvider(id)).value?.length;
    }
    final list = library.value;
    if (collection == null || list == null) return list?.length;
    final ids = collections.value
        ?.where((c) => c.id == collection)
        .firstOrNull
        ?.seriesIds
        .toSet();
    return ids == null ? null : list.where((s) => ids.contains(s.id)).length;
  }

  /// Builds the normal library content slivers (loading, error, or data).
  List<Widget> _buildLibraryContent(
    AsyncValue<List<Series>> libraryAsync,
    String serverUrl,
    LibraryFilter filter,
    String viewMode,
    int? activeCollection,
    AsyncValue<List<Collection>> collectionsAsync,
    bool tablet,
    int columns,
  ) {
    return [
      libraryAsync.when(
        // A first sync can start before the library's first read lands: show
        // its progress card, not bare placeholders that look stuck.
        loading: () => FirstSyncCard.shows(ref.watch(syncProgressProvider))
            ? const SliverFillRemaining(child: FirstSyncCard())
            : _buildShimmerGrid(tablet, columns),
        error: (err, _) => _buildErrorSliver(err),
        data: (seriesList) {
          var filteredList = seriesList;
          if (activeCollection != null) {
            final collections = collectionsAsync.value ?? [];
            final col = collections.where((c) => c.id == activeCollection).firstOrNull;
            if (col != null) {
              filteredList = inCollection(seriesList, col.seriesIds,
                  own: LayoutBreakpoint.isDesktop(context) &&
                      ref.watch(inOwnOrderProvider));
            }
          }

          return _underLocked(filteredList, tablet, columns, serverUrl,
              rest: (filteredList, {required onlyLocked}) {
            if (filteredList.isEmpty) {
              if (onlyLocked) return const SliverToBoxAdapter();
              // Kept sorted another way, the Mac's whole library is still whole.
              final unfiltered = activeCollection == null &&
                  (isMac
                      ? filter.status == 'all' && !filter.narrows
                      : filter.isDefault);
              if (unfiltered && ref.watch(lockedCountProvider) > 0) {
                return const SliverToBoxAdapter(
                    child: LookMessage(
                        title: 'All locked',
                        line: 'Every series here is locked. Tap Locked at the '
                            'top to see them.'));
              }
              if (unfiltered && ref.read(isCustomSourceProvider)) {
                if (!_scanWatched) {
                  _scanWatched = true;
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) {
                      ref.read(scanStatusProvider.notifier).watchIfBusy();
                    }
                  });
                }
                final scan = ref.watch(scanStatusProvider);
                if (FirstScanProgress.shows(scan)) {
                  return SliverFillRemaining(child: FirstScanProgress(scan: scan));
                }
              }
              if (_look &&
                  !(unfiltered &&
                      FirstSyncCard.shows(ref.watch(syncProgressProvider)))) {
                return _lookEmpty(filter, unfiltered: unfiltered);
              }
              if (ref.watch(macNoFoldersProvider)) {
                return const SliverFillRemaining(
                  hasScrollBody: false,
                  child: SeriesEmpty(
                      addFolder: true,
                      line: 'Choose the folder your comics are in. LCS lists '
                          'them here and leaves the files where they are.'),
                );
              }
              if (unfiltered && ref.watch(isLocalSourceProvider)) {
                return SliverFillRemaining(
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'No comics on this ${LayoutBreakpoint.deviceNoun} yet.\n'
                          'Import CBZ, CBR, PDF or ePUB files to read them here.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: context.scheme.t2),
                        ),
                        if (!isAndroid && !isMac) ...[
                          const SizedBox(height: 16),
                          const LocalImportButton(),
                          const SizedBox(height: 8),
                          const SampleComicButton(),
                          if (freeShelfAvailable)
                            TextButton(
                              onPressed: () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                      settings: const RouteSettings(
                                          name: '/free-classics'),
                                      builder: (_) => const FreeShelfScreen())),
                              child: const Text('Browse free classics'),
                            ),
                        ],
                      ],
                    ),
                  ),
                );
              }
              if (unfiltered &&
                  FirstSyncCard.shows(ref.watch(syncProgressProvider))) {
                return const SliverFillRemaining(child: FirstSyncCard());
              }
              if (isMac) {
                return SliverFillRemaining(
                  hasScrollBody: false,
                  child: unfiltered && ref.read(isCustomSourceProvider)
                      ? const NoComicsFound()
                      : const SeriesEmpty(
                          line: 'No series found.\nAdd comics and refresh.'),
                );
              }
              return SliverFillRemaining(
                child: Center(
                  child: Text(
                    unfiltered
                        ? (ref.read(isCustomSourceProvider)
                            ? 'No comics found in your library folder yet.'
                            : 'No series found.\nAdd comics and refresh.')
                        : 'No series match the current filters.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: context.scheme.t2),
                  ),
                ),
              );
            }

            if (viewMode == 'list' && !tablet && !_look) {
              return _buildSeriesList(filteredList, serverUrl);
            }

            // sectionize() requires name-ascending order (its own contiguity
            // precondition); any other sort fragments into duplicate/
            // out-of-order headers, so fall back to the flat grid.
            if (_isSectioned(filter)) {
              return SliverMainAxisGroup(
                slivers:
                    _buildSectionedGrid(filteredList, tablet, columns, serverUrl),
              );
            }
            if (_isByPublisher()) {
              return SliverMainAxisGroup(
                slivers: _buildSectionedGrid(
                  filteredList,
                  tablet,
                  columns,
                  serverUrl,
                  sections: sectionizeByPublisher(filteredList),
                  showRailPadding: false,
                ),
              );
            }
            return _buildSeriesGrid(filteredList, tablet, columns, serverUrl);
          });
        },
      ),
    ];
  }

  /// The Library while the locks are open: the locked series of [list] in a
  /// section of their own at the top, and [rest] under it. Just [rest] at any
  /// other time.
  Widget _underLocked(
      List<Series> list, bool tablet, int columns, String serverUrl,
      {required Widget Function(List<Series> rest, {required bool onlyLocked})
          rest}) {
    if (!canLockSeries ||
        !ref.watch(locksOpenProvider) ||
        ref.watch(lockedCountProvider) == 0) {
      return rest(list, onlyLocked: false);
    }
    final ids = ref.watch(lockedSeriesIdsProvider);
    final locked = [for (final s in list) if (ids.contains(s.id)) s];
    final others = [for (final s in list) if (!ids.contains(s.id)) s];
    final under = rest(others, onlyLocked: others.isEmpty && locked.isNotEmpty);
    final smart = _viewMode.startsWith('smart:');
    final filter = ref.watch(libraryFilterProvider);
    final lettered = !smart && _isSectioned(filter);
    return SliverMainAxisGroup(slivers: [
      SliverMainAxisGroup(key: _lockedKey, slivers: [
        SliverPersistentHeader(
          pinned: true,
          delegate: LibrarySectionHeaderDelegate(
              label: 'Locked', count: locked.length),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(_side, 2, _side, 8),
          sliver: SliverToBoxAdapter(child: LockedLine(none: locked.isEmpty)),
        ),
        if (locked.isNotEmpty)
          ref.watch(libraryViewModeProvider) == 'list' && !tablet && !_look
              ? _buildSeriesList(locked, serverUrl, end: 16)
              : _buildSeriesGrid(locked, tablet, columns, serverUrl,
                  end: 20,
                  // Clear of the A–Z rail, in line with the covers under it.
                  right: lettered && others.isNotEmpty ? 14 : 0),
      ]),
      // Letters and publishers head what comes next themselves.
      if (others.isNotEmpty && (smart || !lettered && !_isByPublisher()))
        SliverPersistentHeader(
          pinned: true,
          delegate: LibrarySectionHeaderDelegate(
              label: 'Everything else', count: others.length),
        ),
      under,
    ]);
  }

  final _lockedKey = GlobalKey();

  /// Opening shows the section, wherever the Library was scrolled to; closing
  /// keeps what was on screen where it is.
  void _onLocks(bool open) {
    if (!_scrollController.hasClients) return;
    if (!open) {
      final section = _lockedKey.currentContext?.findRenderObject();
      final height =
          section is RenderSliver ? section.geometry?.scrollExtent ?? 0 : 0.0;
      final at = _scrollController.offset;
      if (at > 0 && height > 0) {
        _scrollController.jumpTo(math.max(0, at - height));
      }
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final time = lookTime(context, const Duration(milliseconds: 350));
      time == Duration.zero
          ? _scrollController.jumpTo(0)
          : _scrollController.animateTo(0, duration: time, curve: lookCurve);
    });
  }

  /// Series grid sliver. [end] is the room under it, [right] more on its right.
  Widget _buildSeriesGrid(
      List<Series> seriesList, bool tablet, int columns, String serverUrl,
      {double? end, double right = 0}) {
    if (LayoutBreakpoint.isDesktop(context)) {
      if (ref.watch(seriesAsListProvider)) {
        return SeriesList(
            key: _seriesList,
            series: seriesList,
            focusNodeFor: _coverFocusFor);
      }
      return SeriesShelves(
          series: seriesList,
          focusNodeFor: _coverFocusFor,
          gridKey: _shelfGrid);
    }
    final coversDir = ref.watch(coversDirProvider);
    // Offline: how many of a series' issues are on the device (null online).
    final offline = !ref.watch(connectivityProvider);
    final perSeries = ref.watch(onDeviceProvider).perSeries;
    int? onDevice(String id) => offline ? (perSeries[id] ?? 0) : null;
    final showNewBadge = Series.newBadgesUseful(seriesList);
    return SliverPadding(
      padding: EdgeInsets.fromLTRB(
          _side, _look ? 4 : 0, _side + right, end ?? _end),
      sliver: SliverGrid(
        delegate: SliverChildBuilderDelegate(
          (context, index) {
            final series = seriesList[index];
            return SeriesGridTile(
                series: series,
                serverUrl: serverUrl,
                density: ref.watch(gridDensityProvider),
                localCoverPath:
                    coversDir == null ? null : p.join(coversDir, '${series.id}.jpg'),
                onDevice: onDevice(series.id),
                showNewBadge: showNewBadge,
                facts: _factsOf(series),
                factLines: _factLines,
                onTap: () {
                  if (tablet) {
                    _selectSeries(series.id);
                  } else {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        settings: const RouteSettings(name: '/series-detail'),
                        builder: (_) => SeriesDetailScreen(seriesId: series.id),
                      ),
                    );
                  }
                },
                onLongPress: () => _showSeriesActions(context, ref, series),
            );
          },
          childCount: seriesList.length,
        ),
        gridDelegate: _gridDelegate(columns),
      ),
    );
  }

  /// Series grid split into pinned A–Z section headers + per-section grids.
  ///
  /// Only the main library list is sectioned. Smart-filter results
  /// (`_buildSmartFilterGrid`) keep the flat `_buildSeriesGrid` — those lists
  /// are rule-filtered, not necessarily alphabetically contiguous, and
  /// `sectionize` requires already-sorted input to produce correct groups.
  /// Shared by A–Z and publisher grouping — same slivers, different keys.
  /// [sections] defaults to A–Z; publisher mode passes its own and turns off
  /// [showRailPadding], since the index rail is A–Z only.
  List<Widget> _buildSectionedGrid(
      List<Series> seriesList, bool tablet, int columns, String serverUrl,
      {List<LibrarySection>? sections, bool showRailPadding = true}) {
    final coversDir = ref.watch(coversDirProvider);
    // Offline: how many of a series' issues are on the device (null online).
    final offline = !ref.watch(connectivityProvider);
    final perSeries = ref.watch(onDeviceProvider).perSeries;
    int? onDevice(String id) => offline ? (perSeries[id] ?? 0) : null;
    final density = ref.watch(gridDensityProvider);
    final showNewBadge = Series.newBadgesUseful(seriesList);
    final groups = sections ?? sectionize(seriesList);
    _lastSections = groups;
    _lastColumns = columns;
    // Drop keys for section letters no longer present (filter/search
    // changed) so stale GlobalKeys don't linger.
    _sectionKeys.removeWhere((k, _) => !groups.any((s) => s.key == k));
    final out = <Widget>[];
    for (var i = 0; i < groups.length; i++) {
      final section = groups[i];
      final isLast = i == groups.length - 1;
      final headerKey = _sectionKeys.putIfAbsent(section.key, () => GlobalKey());
      // Each section is its own group so its header pins only while the
      // section is on screen, then the next one pushes it off. Siblings in
      // one group would all stay pinned and stack down the screen.
      out.add(SliverMainAxisGroup(slivers: [SliverPersistentHeader(
        pinned: true,
        delegate: LibrarySectionHeaderDelegate(
          label: section.key,
          count: section.series.length,
          headerKey: headerKey,
        ),
      ), SliverPadding(
        // Right padding clears the index rail (Task 5); bottom padding only
        // on the last section so the floating tab bar has room.
        padding: EdgeInsets.fromLTRB(
            _side, 8, showRailPadding ? _side + 14 : _side, isLast ? _end : 16),
        sliver: SliverGrid(
          delegate: SliverChildBuilderDelegate(
            (context, index) {
              final series = section.series[index];
              return SeriesGridTile(
                  series: series,
                  serverUrl: serverUrl,
                  density: density,
                  localCoverPath:
                      coversDir == null ? null : p.join(coversDir, '${series.id}.jpg'),
                  onDevice: onDevice(series.id),
                  showNewBadge: showNewBadge,
                  facts: _factsOf(series),
                factLines: _factLines,
                  onTap: () {
                    if (tablet) {
                      _selectSeries(series.id);
                    } else {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          settings: const RouteSettings(name: '/series-detail'),
                          builder: (_) => SeriesDetailScreen(seriesId: series.id),
                        ),
                      );
                    }
                  },
                  onLongPress: () => _showSeriesActions(context, ref, series),
              );
            },
            childCount: section.series.length,
          ),
          gridDelegate: _gridDelegate(columns),
        ),
      )]));
    }
    return out;
  }

  /// Series list sliver (phone only).
  Widget _buildSeriesList(List<Series> seriesList, String serverUrl,
      {double end = 120}) {
    final showNewBadge = Series.newBadgesUseful(seriesList);
    return SliverPadding(
      padding: EdgeInsets.only(bottom: end),
      sliver: SliverList(
        delegate: SliverChildBuilderDelegate(
          (context, index) {
            final series = seriesList[index];
            return SeriesListTile(
              series: series,
              serverUrl: serverUrl,
              showNewBadge: showNewBadge,
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    settings: const RouteSettings(name: '/series-detail'),
                    builder: (_) =>
                        SeriesDetailScreen(seriesId: series.id),
                  ),
                );
              },
              onLongPress: () => _showSeriesActions(context, ref, series),
            );
          },
          childCount: seriesList.length,
        ),
      ),
    );
  }

  /// Smart filter results grid.
  Widget _buildSmartFilterGrid(bool tablet, int columns, String serverUrl) {
    final filterId = int.tryParse(_viewMode.replaceFirst('smart:', ''));
    if (filterId == null) {
      return const SliverToBoxAdapter(child: SizedBox.shrink());
    }

    final async = ref.watch(shownSmartFilterProvider(filterId));
    return async.when(
      loading: () => _buildShimmerGrid(tablet, columns),
      error: (err, _) => _buildErrorSliver(err, smartList: filterId),
      data: (seriesList) => _underLocked(seriesList, tablet, columns, serverUrl,
          rest: (seriesList, {required onlyLocked}) {
            if (onlyLocked) return const SliverToBoxAdapter();
            if (seriesList.isEmpty && _look) {
              return const SliverToBoxAdapter(
                  child: LookMessage(
                      title: 'Nothing matches',
                      line: 'No series fits this filter yet.'));
            }
            if (seriesList.isEmpty && isMac) {
              return const SliverFillRemaining(
                  hasScrollBody: false, child: SeriesEmpty());
            }
            if (seriesList.isEmpty) {
              return SliverFillRemaining(
                child: Center(
                  child: Text(
                    'No series match this filter.',
                    style: TextStyle(color: context.scheme.t2),
                  ),
                ),
              );
            }
            return _buildSeriesGrid(seriesList, tablet, columns, serverUrl);
          }),
    );
  }

  /// Shimmer loading grid.
  Widget _buildShimmerGrid(bool tablet, int columns) {
    return SliverPadding(
      padding: EdgeInsets.fromLTRB(_side, _look ? 4 : 0, _side, _end),
      sliver: SliverGrid(
        delegate: SliverChildBuilderDelegate(
          (context, index) => _look ? const _LookPlaceholder() : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: ShimmerBox(radius: columns == 3 ? AppTheme.r12 : AppTheme.r16),
              ),
              const SizedBox(height: 6),
              const ShimmerBox(width: 80, height: 12),
              const SizedBox(height: 4),
              const ShimmerBox(width: 40, height: 10),
            ],
          ),
          childCount: columns * 5,
        ),
        gridDelegate: _gridDelegate(columns),
      ),
    );
  }

  /// Error sliver with retry button.
  Widget _buildErrorSliver(Object err, {int? smartList}) {
    void retry() {
      // libraryProvider streams from the mirror — a "not in mirror" error
      // only clears after a sync pull, so kick one off too.
      unawaited(ref
              .read(syncEngineProvider)
              ?.sync(force: true)
              .catchError((_) {}) ??
          Future.value());
      ref.invalidate(libraryProvider);
    }

    if (isMac) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: SeriesUnavailable(
            list: smartList != null,
            onRetry: smartList == null
                ? retry
                : () => ref.invalidate(smartFilterSeriesProvider(smartList))),
      );
    }
    if (_look) {
      return SliverToBoxAdapter(
        child: LookMessage(
          title: "Couldn't load your library",
          line: '$err',
          actions: [
            LookButton(
                label: 'Try again',
                colors: highlightStripe(ref),
                onTap: retry),
          ],
        ),
      );
    }
    return SliverFillRemaining(
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, size: 48, color: context.scheme.t3),
            const SizedBox(height: 16),
            Text('Failed to load: $err',
              textAlign: TextAlign.center,
              style: TextStyle(color: context.scheme.t2)),
            const SizedBox(height: 16),
            GestureDetector(
              onTap: retry,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Text('Retry', style: TextStyle(fontWeight: FontWeight.w600)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showSeriesActions(BuildContext context, WidgetRef ref, Series series) {
    HapticFeedback.mediumImpact();
    if (_look) {
      showLookSheet<void>(
        context,
        (_) => LookSeriesMenu(
          id: series.id,
          name: series.name,
          line: lookSeriesLine(series),
          read: series.isCompleted,
          unread: series.isUnread,
          onRead: (read) => _setSeriesRead(ref, series, read: read),
          page: context,
          pageRef: ref,
        ),
      );
      return;
    }
    final collectionsAsync = ref.read(shownCollectionsProvider);
    showModalBottomSheet(
      context: context,
      backgroundColor: context.scheme.s2,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(top: 12, bottom: 16),
              decoration: BoxDecoration(
                color: ctx.scheme.hairStrong,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Text(series.name,
                style: TextStyle(
                    color: ctx.scheme.tx,
                    fontSize: 16,
                    fontWeight: FontWeight.w600)),
            const SizedBox(height: 16),
            if (!series.isCompleted)
              ListTile(
                leading: const Icon(Icons.check_circle, color: AppTheme.green),
                title: Text('Mark as Read',
                    style: TextStyle(color: ctx.scheme.tx)),
                onTap: () {
                  Navigator.pop(ctx);
                  _markSeriesAsRead(ref, series);
                },
              ),
            if (!series.isUnread)
              ListTile(
                leading: Icon(Icons.remove_circle_outline,
                    color: ctx.scheme.t2),
                title: Text('Mark as Unread',
                    style: TextStyle(color: ctx.scheme.tx)),
                onTap: () {
                  Navigator.pop(ctx);
                  _markSeriesAsUnread(ref, series);
                },
              ),
            Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SeriesLockRow(
                    seriesId: series.id,
                    then: (act) {
                      Navigator.pop(ctx);
                      act();
                    },
                    page: context,
                    pageRef: ref)),
            Divider(color: ctx.scheme.s1),
            if (collectionsAsync.value != null)
              ...collectionsAsync.value!.map((col) {
                final inCollection = col.seriesIds.contains(series.id);
                return ListTile(
                  leading: Icon(
                    inCollection ? Icons.bookmark : Icons.bookmark_border,
                    color: inCollection ? accent : ctx.scheme.t2,
                  ),
                  title: Text(
                    inCollection ? 'Remove from ${col.name}' : 'Add to ${col.name}',
                    style: TextStyle(color: ctx.scheme.tx),
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    if (inCollection) {
                      ref.read(collectionsProvider.notifier).removeSeries(col.id, series.id);
                    } else {
                      ref.read(collectionsProvider.notifier).addSeries(col.id, series.id);
                    }
                  },
                );
              }),
            Divider(color: ctx.scheme.s1),
            Builder(builder: (_) {
              final queues = ref.read(queuesProvider).value ?? [];
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final q in queues)
                    ListTile(
                      leading: Icon(
                        q.seriesIds.contains(series.id)
                            ? Icons.playlist_add_check_rounded
                            : Icons.playlist_add_rounded,
                        color: q.seriesIds.contains(series.id)
                            ? accent
                            : ctx.scheme.t2,
                      ),
                      title: Text(
                        q.seriesIds.contains(series.id)
                            ? 'Remove from ${q.name}'
                            : 'Add to ${q.name}',
                        style: TextStyle(color: ctx.scheme.tx),
                      ),
                      onTap: () {
                        Navigator.pop(ctx);
                        final actions = ref.read(queueActionsProvider);
                        if (q.seriesIds.contains(series.id)) {
                          actions.removeSeries(q, series.id);
                        } else {
                          actions.addSeries(q, series.id);
                        }
                      },
                    ),
                ],
              );
            }),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  /// Look D's page for a list with nothing in it.
  Widget _lookEmpty(LibraryFilter filter, {required bool unfiltered}) {
    final Widget message;
    if (!unfiltered) {
      final offline = !ref.watch(connectivityProvider);
      final nothingHere = filter.status == 'on_device' &&
          filter.query.isEmpty &&
          filter.activeFilterCount == 0;
      message = LookMessage(
        title: nothingHere
            ? 'Nothing on this ${LayoutBreakpoint.deviceNoun}'
            : 'Nothing matches',
        line: nothingHere
            ? offline
                ? 'Comics you download can be read without a connection.'
                : 'Download comics to read them without a connection.'
            : filter.query.trim().isNotEmpty
                ? 'No series called “${filter.query.trim()}” here.'
                : 'No series fits what you picked.',
        actions: [
          Align(
            alignment: Alignment.centerLeft,
            child: LookPlainButton(
              nothingHere ? 'Show all series' : 'Clear search and filters',
              onTap: () {
                ref.read(activeCollectionProvider.notifier).select(null);
                ref.read(libraryFilterProvider.notifier)
                  ..clearMetadataFilters()
                  ..setStatus('all')
                  ..setQuery('');
              },
            ),
          ),
        ],
      );
    } else if (ref.watch(isLocalSourceProvider)) {
      message = LookMessage(
        title: 'Add your first comic',
        line: 'Import CBZ, CBR, PDF or ePUB files to read them on this '
            '${LayoutBreakpoint.deviceNoun}.',
        actions: [
          if (!isMac) ...[
            const LocalImportButton(),
            const SampleComicButton(),
            if (freeShelfAvailable)
              LookPlainButton('Browse free classics',
                  onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                          settings: const RouteSettings(name: '/free-classics'),
                          builder: (_) => const FreeShelfScreen()))),
          ],
        ],
      );
    } else {
      message = LookMessage(
        title: 'No comics yet',
        line: ref.read(isCustomSourceProvider)
            ? 'No comics found in your library folder yet. Add some there, '
                'then pull down to refresh.'
            : ref.read(isCloudSourceProvider)
                ? 'There are no CBZ, CBR, PDF or ePUB files in this folder. Add '
                    'some, then pull down to refresh, or choose another '
                    'folder in More, then Servers.'
                : 'Add comics to your server, then pull down to refresh.',
      );
    }
    return SliverToBoxAdapter(child: message);
  }

  Future<void> _markSeriesAsRead(WidgetRef ref, Series series) =>
      _setSeriesRead(ref, series, read: true);

  Future<void> _markSeriesAsUnread(WidgetRef ref, Series series) =>
      _setSeriesRead(ref, series, read: false);

  /// Issues come from the mirror, not the server: works offline and on
  /// sources with no series endpoint (local, OPDS).
  Future<void> _setSeriesRead(WidgetRef ref, Series series,
      {required bool read}) async {
    final detail =
        await ref.read(mirrorDbProvider).watchSeriesDetail(series.id).first;
    if (detail == null) return;
    HapticFeedback.mediumImpact();
    await setSeriesReadState(ref.read, detail, read: read);
  }

}

/// An empty frame where a cover will be.
class _LookPlaceholder extends StatelessWidget {
  const _LookPlaceholder();

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topCenter,
        child: AspectRatio(
          aspectRatio: 1 / lookCoverShape,
          child: DecoratedBox(
            decoration: BoxDecoration(
                color: context.scheme.s1,
                border: Border.all(color: context.scheme.hair)),
          ),
        ),
      );
}

/// The first scan is done: how the comics get onto the iPad, said once.
class _ReadyCard extends ConsumerWidget {
  const _ReadyCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final card = ref.read(readyCardProvider.notifier);
    // This screen is built, out of sight, before anyone opens it.
    if (ref.watch(navigationProvider) == NavDestination.library) {
      WidgetsBinding.instance.addPostFrameCallback((_) => card.seen());
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
      child: ShopCard(
        padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
        child: Row(children: [
          Icon(Icons.tablet_mac_rounded, size: 16, color: context.scheme.t2),
          const SizedBox(width: 8),
          Expanded(
            child: Text('Your comics are ready for your iPad and iPhone.',
                style: TextStyle(fontSize: 13, color: context.scheme.tx)),
          ),
          const SizedBox(width: 8),
          ShopButton('Show Scan Code…', primary: true, onPressed: () {
            card.close();
            showScanCode(context);
          }),
          ShopIconButton(Icons.close_rounded, 'Hide this',
              onPressed: (_) => card.close()),
        ]),
      ),
    );
  }
}

/// Why series have no writers and dates, for someone without a ComicVine key.
class _KeyCard extends ConsumerWidget {
  const _KeyCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(keyCardProvider) ||
        !ref.watch(macServerProvider.select((s) => s?.isUp ?? false)) ||
        // Known to be missing, not still being asked for.
        ref.watch(macHasKeyProvider).value != false ||
        ref.watch(macMatchingProvider) ||
        !ref.watch(allSeriesProvider.select(
            (all) => all.any((s) => (s.writer ?? '').isEmpty)))) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
      child: ShopCard(
        padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
        child: Row(children: [
          Expanded(
            child: Text(
                'No writers, dates or summaries? A free ComicVine key fills '
                'them in.',
                style: TextStyle(fontSize: 13, color: context.scheme.tx)),
          ),
          const SizedBox(width: 8),
          ShopButton('Add a Key…', onPressed: () => showMatchKeyPanel(context)),
          IconButton(
            tooltip: 'Hide this',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 28, height: 28),
            icon: Icon(Icons.close_rounded, size: 14, color: context.scheme.t2),
            onPressed: ref.read(keyCardProvider.notifier).close,
          ),
        ]),
      ),
    );
  }
}

/// On the Mac, Series still lists what's in the mirror while the server is
/// down; this says why nothing opens, and where to fix it.
class _ServerStoppedBanner extends ConsumerWidget {
  const _ServerStoppedBanner();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final down = ref.watch(macServerProvider
        .select((s) => s?.state == 'stopped' || s?.state == 'offline'));
    if (!down) return const SizedBox.shrink();
    // Not stopped by anyone: it waits for a comics folder.
    final waiting = ref.watch(macServerProvider.select((s) => s?.state == 'offline'));
    // One that couldn't start would only stop again: the Server page says why.
    final canStart = ref.watch(macServerProvider
        .select((s) => s?.state == 'stopped' && s?.problem == null));
    final away = [
      if (waiting)
        for (final f in ref.watch(macFoldersProvider))
          if (!f.online) f.path,
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
      child: ShopCard(
        padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
        child: Row(children: [
          const Icon(Icons.warning_amber_rounded, size: 16, color: AppTheme.amber),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
                away.isEmpty
                    ? 'The server is stopped.'
                    : '${offlineLine(away)} ${connectLine(away.length)}',
                style: TextStyle(fontSize: 13, color: context.scheme.tx)),
          ),
          if (canStart)
            ShopButton('Start Server',
                primary: true,
                onPressed: () => ref.read(macServerClientProvider).start())
          else
            ShopButton('Server',
                onPressed: () => ref
                    .read(navigationProvider.notifier)
                    .go(NavDestination.server)),
        ]),
      ),
    );
  }
}
