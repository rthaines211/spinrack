part of 'look_stats.dart';

/// A year of reading as a page of flat panels, with a picture of it to share.
class LookYearPage extends ConsumerStatefulWidget {
  const LookYearPage({super.key});

  @override
  ConsumerState<LookYearPage> createState() => _LookYearPageState();
}

class _LookYearPageState extends ConsumerState<LookYearPage> {
  /// Null until one is picked.
  int? _year;
  int _what = 0;
  YearFilm? _filmed;

  YearFilm _film(ComicYear year) {
    if (_filmed?.year != year) {
      _filmed?.dispose();
      _filmed = YearFilm(year);
    }
    return _filmed!;
  }

  @override
  void dispose() {
    _filmed?.dispose();
    super.dispose();
  }

  Future<void> _share(BuildContext context, ComicYear year) =>
      showLookSheet<void>(context, (_) => _YearShareSheet(year));

  @override
  Widget build(BuildContext context) {
    final got = ref.watch(comicYearsProvider);
    final years = got.value;
    final side = EdgeInsets.symmetric(horizontal: lookMargin(context));
    if (got.hasError || years == null || years.isEmpty) {
      return _around([
        const LookPageHead('Your year in comics'),
        if (got.hasError)
          LookMessage(
            title: "Couldn't load your year",
            line: 'Check the connection to your server, then try again.',
            actions: [
              LookButton(
                  label: 'Try again',
                  colors: highlightStripe(ref),
                  onTap: () => ref.invalidate(comicYearsProvider)),
            ],
          )
        else if (years == null)
          Padding(
              padding: side,
              child: const LookPulse(child: LookBlank.page(height: 420)))
        else
          const LookMessage(
            title: 'Your year is blank',
            line: 'Read a few pages and it starts to fill.',
            actions: [],
          ),
      ]);
    }
    final year = years.where((y) => y.year == _year).firstOrNull ??
        yearToShow(years, clock.now());
    return _around([
      LookPageHead('Your ${year.year} in comics'),
      if (years.length > 1)
        Padding(
          padding: side.copyWith(bottom: 12),
          child: LookSegments(
            options: [for (final y in years) (y.year, '${y.year}')],
            value: year.year,
            onChanged: (y) => setState(() => _year = y),
          ),
        ),
      Padding(
        padding: side,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _FilmPoster(
              _film(year),
              key: ValueKey(year.year),
              onTap: () => Navigator.of(context, rootNavigator: true).push(
                  MaterialPageRoute<void>(
                      fullscreenDialog: true,
                      builder: (_) => LookYearFilmPage(YearFilm(year),
                          onShare: (context) => _share(context, year)))),
            ),
            const SizedBox(height: 14),
            Semantics(
              container: true,
              label: yearWords(year),
              excludeSemantics: true,
              child: _YearPanels(year, height: 440),
            ),
            const SizedBox(height: 18),
            LookButton(
              label: 'Share your ${year.year}',
              colors: highlightStripe(ref),
              onTap: () => _share(context, year),
            ),
            ..._whatYouRead(year),
            if (year.topSeries.isNotEmpty) ...[
              const _Heading('Most read'),
              _MostRead(year.topSeries,
                  onOpen: (id) => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                          settings: const RouteSettings(name: '/series-detail'),
                          builder: (_) => SeriesDetailScreen(seriesId: id)))),
            ],
            const _Heading('When you read'),
            Text(yearTimeWords(year),
                style: TextStyle(
                    fontSize: 15.5, height: 1.35, color: context.scheme.t2)),
            const SizedBox(height: 10),
            // The panels already show the months when there is nothing else.
            if (year.genres.isNotEmpty)
              ExcludeSemantics(
                child: InkFrame(
                    child: SizedBox(
                        height: 120, child: _MonthBars(year.months, top: 12))),
              ),
            const SizedBox(height: 22),
            Text(
                canLockSeries
                    ? 'Locked series and private reading are left out.'
                    : 'Private reading is left out.',
                style: TextStyle(
                    fontSize: 15, height: 1.35, color: context.scheme.t2)),
          ],
        ),
      ),
    ]);
  }

  List<Widget> _whatYouRead(ComicYear year) {
    final what = [
      for (final w in [
        ('Writers', year.writers),
        ('Publishers', year.publishers),
        ('Genres', year.genres),
        ('Artists', year.artists),
      ])
        if (w.$2.isNotEmpty) w,
    ];
    if (what.isEmpty) return const [];
    final at = _what.clamp(0, what.length - 1);
    return [
      const _Heading('What you read'),
      if (what.length > 1)
        LookSegments(
          options: [for (final (i, w) in what.indexed) (i, w.$1)],
          value: at,
          onChanged: (i) => setState(() => _what = i),
        ),
      const SizedBox(height: 10),
      _Bars(what[at].$2.take(5).toList(), none: ''),
    ];
  }

  Widget _around(List<Widget> children) => Scaffold(
        backgroundColor: context.scheme.bg,
        body: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: EdgeInsets.only(
                  bottom: MediaQuery.paddingOf(context).bottom + 28),
              children: children,
            ),
          ),
        ),
      );
}

/// "72h" once there are ten: minutes stop mattering.
String _yearTime(int seconds) =>
    seconds < 36000 ? formatReadFor(seconds) : '${_grouped(seconds ~/ 3600)}h';

String _monthOf(ComicYear y) => monthName(DateTime(y.year, y.bestMonth));

/// Whether [y] can say what was read, not only how much.
bool _hasTaste(ComicYear y) =>
    y.writers.isNotEmpty || y.publishers.isNotEmpty || y.genres.isNotEmpty;

String yearTimeWords(ComicYear y) => [
      'Most in ${_monthOf(y)}',
      '${_yearTime(y.seconds)} in all',
      if (y.streak > 1) '${y.streak} days in a row at best',
    ].join(', ');

/// The panels' words in one go, for VoiceOver.
String yearWords(ComicYear y) => [
      if (y.writers.isNotEmpty) 'top writer ${y.writers.first.name}',
      if (y.publishers.isNotEmpty) 'top publisher ${y.publishers.first.name}',
      if (y.genres.isNotEmpty)
        'top ${y.genres.length == 1 ? 'genre' : 'genres'} '
            '${y.genres.take(3).map((g) => g.name).join(', ')}',
      if (y.finished > 0)
        '${_grouped(y.finished)} ${y.finished == 1 ? 'comic' : 'comics'} finished',
      '${_grouped(y.pages)} ${y.pages == 1 ? 'page' : 'pages'}',
      if (y.genres.isEmpty) 'best month ${_monthOf(y)}',
    ].join(', ');

/// Who and what was read first, then how much. A library whose comics carry no
/// details has the months and the time instead.
class _YearPanels extends StatelessWidget {
  final ComicYear year;
  final double height;
  const _YearPanels(this.year, {required this.height});

  @override
  Widget build(BuildContext context) {
    final y = year;
    final month = _monthOf(y);
    // A name fills its panel; a number goes in the box.
    final small = <(String label, String short, String? name, String number)>[
      if (y.writers.isNotEmpty)
        ('Top writer', 'Writer', y.writers.first.name, ''),
      if (y.publishers.isNotEmpty)
        ('Top publisher', 'Publisher', y.publishers.first.name, ''),
      if (y.finished > 0)
        (
          y.finished == 1 ? 'Comic finished' : 'Comics finished',
          'Finished',
          null,
          _grouped(y.finished)
        )
      else if (y.artists.isNotEmpty)
        ('Top artist', 'Artist', y.artists.first.name, ''),
      (y.pages == 1 ? 'Page' : 'Pages', 'Pages', null, _grouped(y.pages)),
      ('Time reading', 'Reading', null, _yearTime(y.seconds)),
      if (y.streak > 1) ('Days in a row', 'In a row', null, '${y.streak}'),
    ].take(4);
    final facts = [
      for (final (i, (label, short, name, number)) in small.indexed)
        (
          label,
          short,
          number,
          name == null
              ? ColoredBox(color: _yearColors[i])
              : _NamePanel(name, color: _yearColors[i])
        ),
    ];
    // This one takes a row of its own, see [panelRows].
    facts.insert(facts.length == 3 ? 0 : 2, switch (y.genres) {
      [] => ('Best month: $month', month, '', _MonthBars(y.months)),
      [final one] => (
          'Top genre',
          'Genre',
          '',
          _NamePanel(one.name, color: _paper)
        ),
      final all => ('Top genres', 'Genres', '', _GenreBars(all.take(3).toList())),
    });
    return _PanelRows(
      // Every panel the same weight: these aren't parts of one number.
      pages: [for (final _ in facts) 1],
      height: height,
      builder: (i, left, right) {
        final (label, short, number, art) = facts[i];
        return _Panel(
          label: label,
          short: short,
          semantics: '',
          pages: 0,
          number: number,
          left: left,
          right: right,
          big: false,
          art: art,
        );
      },
    );
  }
}

const _paper = Color(0xFFF4EFE2);

/// A name as big as its panel takes, under the caption.
class _NamePanel extends StatelessWidget {
  final String name;
  final Color color;
  const _NamePanel(this.name, {required this.color});

  @override
  Widget build(BuildContext context) {
    final light = color.computeLuminance() > .4;
    return ColoredBox(
      color: color,
      child: Padding(
        // Clear of the sides, which lean.
        padding: const EdgeInsets.fromLTRB(22, 32, 22, 6),
        child: Theme(
          data: Theme.of(context).copyWith(
              extensions: [light ? Scheme.whitePaper : Scheme.nightPage]),
          child: MediaQuery.withNoTextScaling(
            child: LayoutBuilder(
              builder: (context, box) => Align(
                alignment: Alignment.centerLeft,
                child: FitHeading(name,
                    width: box.maxWidth,
                    height: box.maxHeight,
                    sizes: const [40, 36, 32, 28, 25, 22, 19, 16, 14]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The top genres, longest bar first.
class _GenreBars extends StatelessWidget {
  final List<NameCount> genres;
  const _GenreBars(this.genres);

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: _paper,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 33, 16, 7),
          child: Column(
            children: [
              for (final (i, g) in genres.indexed)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(children: [
                      Expanded(
                        flex: 2,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(g.name,
                              textScaler: TextScaler.noScaling,
                              style: lookDisplayStyle(g.name,
                                  fontSize: 21, color: lookInk)),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 3,
                        child: FractionallySizedBox(
                          alignment: Alignment.centerLeft,
                          widthFactor: g.count / math.max(1, genres.first.count),
                          heightFactor: .8,
                          child: ColoredBox(
                              color: i == 0 ? _yearColors[0] : lookInk),
                        ),
                      ),
                    ]),
                  ),
                ),
            ],
          ),
        ),
      );
}

const _yearColors = [
  Color(0xFFC8401F), Color(0xFF17443A), Color(0xFF2B5C8A), Color(0xFFE9B44C), //
];

/// Pages by month, under the panel's caption.
class _MonthBars extends StatelessWidget {
  final List<int> months;
  final double top;
  const _MonthBars(this.months, {this.top = 33});

  @override
  Widget build(BuildContext context) {
    final most = math.max(1, months.reduce(math.max));
    return ColoredBox(
      color: _paper,
      child: Padding(
        padding: EdgeInsets.fromLTRB(24, top, 24, 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, n) in months.indexed) ...[
              if (i > 0) const SizedBox(width: 4),
              Expanded(
                child: Column(children: [
                  Expanded(
                    child: FractionallySizedBox(
                      alignment: Alignment.bottomCenter,
                      heightFactor: n == 0 ? .04 : math.max(.1, n / most),
                      widthFactor: 1,
                      child: ColoredBox(
                          color: n == most ? _yearColors[0] : lookInk),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text('JFMAMJJASOND'[i],
                      textScaler: TextScaler.noScaling,
                      style: const TextStyle(
                          fontSize: 10,
                          height: 1.2,
                          fontWeight: FontWeight.w700,
                          color: lookInk)),
                ]),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The picture to share. Drawn in flat colors: never a cover,
/// which belongs to its publisher. It names series only with [names], which
/// the reader turns on.
class YearShareCard extends StatelessWidget {
  final ComicYear year;
  final bool names;
  const YearShareCard(this.year, {super.key, this.names = false});

  @override
  Widget build(BuildContext context) {
    final title = 'My ${year.year} in comics';
    final top = names ? year.topSeries.take(3).toList() : const <SeriesPages>[];
    return _ShareFrame(
      title: title,
      back: const _YearBack(),
      foot: const Text('Comic reader for\niPhone and iPad',
          textAlign: TextAlign.end,
          style: TextStyle(
              fontSize: 12.5,
              height: 1.25,
              fontWeight: FontWeight.w600,
              color: lookInk)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: LayoutBuilder(
                builder: (context, box) =>
                    _YearPanels(year, height: box.maxHeight)),
          ),
          if (top.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (final (i, s) in top.indexed)
              Text('${i + 1}. ${s.name}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 14,
                      height: 1.35,
                      fontWeight: FontWeight.w700,
                      color: lookInk)),
          ],
        ],
      ),
    );
  }
}

/// The film's sunbeams, behind the picture.
class _YearBack extends StatelessWidget {
  const _YearBack();

  @override
  Widget build(BuildContext context) =>
      const CustomPaint(painter: _YearBackPainter());
}

class _YearBackPainter extends CustomPainter {
  const _YearBackPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    YearFilm._fill(canvas, YearFilm._yellow);
    YearFilm._rays(
        canvas, size.center(Offset.zero), 0, const Color(0xFFF3CB76));
  }

  @override
  bool shouldRepaint(_YearBackPainter old) => false;
}

class _YearShareSheet extends ConsumerStatefulWidget {
  final ComicYear year;
  const _YearShareSheet(this.year);

  @override
  ConsumerState<_YearShareSheet> createState() => _YearShareSheetState();
}

class _YearShareSheetState extends ConsumerState<_YearShareSheet> {
  bool _names = false;
  bool _video = canMakeFilm;

  /// How far along the video is; null when none is being made.
  double? _made;
  late YearFilm _film = YearFilm(widget.year);

  @override
  void dispose() {
    _film.dispose();
    super.dispose();
  }

  void _name(bool on) => setState(() {
        _names = on;
        _film.dispose();
        _film = YearFilm(widget.year, names: on);
      });

  Future<void> _shareVideo(BuildContext button) async {
    // Its own: the one on screen can be let go while this is drawn.
    final film = YearFilm(widget.year, names: _names);
    final writer = ref.read(filmWriterProvider);
    setState(() => _made = 0);
    await shareFile(button, () async {
      final path =
          '${(await getTemporaryDirectory()).path}/my-${film.year.year}-in-comics.mp4';
      final whole = await makeFilm(writer,
          path: path,
          length: film.length,
          paint: film.paint,
          poster: film.lengthOf(0) - .1,
          stop: () => !mounted,
          onProgress: (done) => mounted ? setState(() => _made = done) : null);
      return whole && mounted ? path : null;
    }, mimeType: 'video/mp4');
    film.dispose();
    if (mounted) setState(() => _made = null);
  }

  @override
  Widget build(BuildContext context) {
    final year = widget.year;
    final card = YearShareCard(year, names: _names);
    final making = _made;
    return LookSheet(
      title: 'Share your ${year.year}',
      subtitle: switch ((_names, _hasTaste(year))) {
        (true, _) => 'It names the series you read most.',
        (_, true) => 'It shows what you like. It names none of your comics.',
        _ => 'Numbers only. It never shows what you read.',
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (canMakeFilm)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: LookSegments(
                options: const [(true, 'Video'), (false, 'Picture')],
                value: _video,
                onChanged: (v) =>
                    making == null ? setState(() => _video = v) : null,
              ),
            ),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 400),
              child: Semantics(
                image: true,
                label: _video
                    ? 'A video of your year: ${_film.words.join('. ')}'
                    : 'A picture of your year: ${yearWords(year)}',
                excludeSemantics: true,
                child: FittedBox(
                    child: InkFrame(
                        child: _video
                            ? SizedBox.fromSize(
                                size: YearFilm.size, child: _FilmLoop(_film))
                            : card)),
              ),
            ),
          ),
          if (year.topSeries.isNotEmpty)
            IgnorePointer(
              ignoring: making != null,
              child: LookSwitchRow('Name my top series',
                  value: _names, onChanged: _name),
            ),
          const SizedBox(height: 16),
          Builder(
            builder: (button) => LookButton(
              label: making == null
                  ? 'Share'
                  : 'Making it: ${(making * 100).floor()}%',
              busy: making != null,
              colors: highlightStripe(ref),
              onTap: () =>
                  _video ? _shareVideo(button) : shareCard(button, card),
            ),
          ),
        ],
      ),
    );
  }
}
