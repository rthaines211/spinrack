import 'package:comic_reader_app/models/reading_session.dart';
import 'package:comic_reader_app/models/stats_summary.dart';
import 'package:comic_reader_app/providers/pro_provider.dart';
import 'package:comic_reader_app/services/widgets/widget_store.dart';

/// The iOS side, kept in memory.
class FakeBridge extends WidgetBridge {
  FakeBridge(this._folder, {this.waiting});
  final String? _folder;
  String? waiting;
  int reloads = 0;
  void Function(String url)? tap;

  @override
  Future<String?> folder() async => _folder;
  @override
  Future<void> reload() async => reloads++;
  @override
  Future<void> start(void Function(String url) onTap) async {
    tap = onTap;
    if (waiting case final url?) onTap(url);
  }
}

/// Pro that a test can buy.
class TestPro extends ProNotifier {
  TestPro([this.on = true]);
  final bool on;
  @override
  bool build() => on;
  void set(bool pro) => state = pro;
}

StatsSummary statsWith({int streak = 0, int best = 0}) =>
    StatsSummary.fromJson({
      for (final part in ['all_time', 'this_week', 'this_month'])
        part: <String, dynamic>{},
      'streak': {'current': streak, 'longest': best},
    });

ReadingSession sessionOf(String series, DateTime at, int pages) =>
    ReadingSession(
        id: 0,
        comicId: '$series-1',
        seriesId: series,
        seriesName: series,
        comicName: '$series-1',
        coverUrl: '',
        startedAt: at,
        pagesRead: pages,
        durationS: 600);
