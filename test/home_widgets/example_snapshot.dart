import 'package:comic_reader_app/models/reading_session.dart';
import 'package:comic_reader_app/services/widgets/widget_snapshot.dart';

/// Invented comics: what the widgets show in Apple's gallery and to a reader
/// without Pro (`ios/SpinRackWidgets/Example/`). Made by the same code as the
/// real thing, so that it can't fall behind.
Map<String, Object?> exampleSnapshot() {
  final now = DateTime(2026, 12, 30, 9);
  const yellow = (fill: 'E9B44C', on: '2A2005');
  const week = [
    ('half-moon-motel-1', 61),
    ('captain-thursday-5', 54),
    ('ghost-tram-1', 22),
    ('zephyr-kid-1', 56),
    ('tidewall-1', 28),
    ('moth-season-4', 14),
  ];
  return {
    ...widgetSnapshot(
      source: '',
      accent: (fill: 'E9B44C', on: '111111'),
      hasComics: true,
      reading: WidgetReading(
          title: 'Moth Season #4',
          page: 13,
          pages: 28,
          left: '8 min left',
          cover: 'moth-season-4.png',
          light: yellow,
          dark: yellow,
          display: true,
          url: widgetLink('read'),
          comicId: '',
          seriesId: ''),
      added: [
        for (final (name, file) in const [
          ('Tidewall', 'tidewall-1'),
          ('Easy Gravity', 'easy-gravity-4'),
          ('Ghost Tram', 'ghost-tram-8'),
          ('Brass Orchard', 'brass-orchard-15'),
          ('Low Orbit Laundromat', 'low-orbit-laundromat-1'),
          ('Velvet Comet', 'velvet-comet-6'),
          ('Gravel & Honey', 'gravel-honey-12'),
          ('Salt Cathedral', 'salt-cathedral-5'),
          ('Clockhouse Lane', 'clockhouse-lane-7'),
          ('Hollow Radio', 'hollow-radio-5'),
          ('Long Lantern', 'long-lantern-1'),
          ('Juniper Vale', 'juniper-vale-1'),
          ('Dust & Dahlia', 'dust-dahlia-5'),
          ('Red Kettle Row', 'red-kettle-row-1'),
          ('Cinder Parade', 'cinder-parade-6'),
          ('Paper Falcon', 'paper-falcon-9'),
        ])
          (id: '', name: name, cover: '$file.png', url: widgetLink('library')),
      ],
      days: widgetDays(
          sessions: [
            for (final (i, (comic, pages)) in week.indexed)
              ReadingSession(
                  id: i,
                  comicId: comic,
                  seriesId: '',
                  seriesName: '',
                  comicName: '',
                  coverUrl: '',
                  startedAt: DateTime(2026, 12, 25 + i, 8),
                  pagesRead: pages,
                  durationS: pages * 30),
          ],
          streak: 6,
          best: 19,
          now: now,
          cover: (s) => '${s.comicId}.png'),
    ),
    // An example isn't anyone's.
    'pro': false,
  };
}
