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
              onTap: () => showLookSheet<void>(
                  context, (_) => _YearShareSheet(year)),
            ),
            if (year.topSeries.isNotEmpty) ...[
              const _Heading('Most read'),
              _MostRead(year.topSeries,
                  onOpen: (id) => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                          settings: const RouteSettings(name: '/series-detail'),
                          builder: (_) => SeriesDetailScreen(seriesId: id)))),
            ],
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

/// The panels' words in one go, for VoiceOver.
String yearWords(ComicYear y) => [
      if (y.finished > 0)
        '${_grouped(y.finished)} ${y.finished == 1 ? 'comic' : 'comics'} finished',
      '${_grouped(y.pages)} ${y.pages == 1 ? 'page' : 'pages'}',
      'best month ${_monthOf(y)}',
      '${formatReadFor(y.seconds)} reading',
      if (y.streak > 1) '${y.streak} days in a row',
    ].join(', ');

class _YearPanels extends StatelessWidget {
  final ComicYear year;
  final double height;
  const _YearPanels(this.year, {required this.height});

  @override
  Widget build(BuildContext context) {
    final y = year;
    final month = _monthOf(y);
    final facts = <(String label, String short, String number, Widget art)>[
      for (final (i, (label, short, number)) in [
        if (y.finished > 0)
          (
            y.finished == 1 ? 'Comic finished' : 'Comics finished',
            'Finished',
            _grouped(y.finished)
          ),
        (y.pages == 1 ? 'Page' : 'Pages', 'Pages', _grouped(y.pages)),
        ('Time reading', 'Reading', _yearTime(y.seconds)),
        if (y.streak > 1) ('Days in a row', 'In a row', '${y.streak}'),
      ].indexed)
        (label, short, number, ColoredBox(color: _yearColors[i])),
    ];
    // The months take a row of their own, see [panelRows].
    facts.insert(switch (facts.length) { 4 => 2, 3 => 0, _ => 2 },
        ('Best month: $month', month, '', _MonthBars(y.months)));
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

const _yearColors = [
  Color(0xFFC8401F), Color(0xFF17443A), Color(0xFF2B5C8A), Color(0xFFE9B44C), //
];

/// Pages by month, under the panel's caption.
class _MonthBars extends StatelessWidget {
  final List<int> months;
  const _MonthBars(this.months);

  @override
  Widget build(BuildContext context) {
    final most = math.max(1, months.reduce(math.max));
    return ColoredBox(
      color: const Color(0xFFF4EFE2),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 33, 24, 6),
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

/// The picture to share. Drawn from numbers in flat colors: never a cover,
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
      foot: const Text('Comic reader for\niPhone and iPad',
          textAlign: TextAlign.end,
          style: TextStyle(
              fontSize: 12.5,
              height: 1.25,
              fontWeight: FontWeight.w600,
              color: Color(0xFF55555A))),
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

class _YearShareSheet extends ConsumerStatefulWidget {
  final ComicYear year;
  const _YearShareSheet(this.year);

  @override
  ConsumerState<_YearShareSheet> createState() => _YearShareSheetState();
}

class _YearShareSheetState extends ConsumerState<_YearShareSheet> {
  bool _names = false;

  @override
  Widget build(BuildContext context) {
    final year = widget.year;
    final card = YearShareCard(year, names: _names);
    return LookSheet(
      title: 'Share your ${year.year}',
      subtitle: _names
          ? 'It names the series you read most.'
          : 'Numbers only. It never shows what you read.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 400),
              child: Semantics(
                image: true,
                label: 'A picture of your year: ${yearWords(year)}',
                excludeSemantics: true,
                child: FittedBox(child: InkFrame(child: card)),
              ),
            ),
          ),
          if (year.topSeries.isNotEmpty)
            LookSwitchRow('Name my top series',
                value: _names, onChanged: (on) => setState(() => _names = on)),
          const SizedBox(height: 16),
          Builder(
            builder: (button) => LookButton(
              label: 'Share',
              colors: highlightStripe(ref),
              onTap: () => shareCard(button, card),
            ),
          ),
        ],
      ),
    );
  }
}
