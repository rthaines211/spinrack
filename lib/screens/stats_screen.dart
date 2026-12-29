import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../config/app_theme.dart';
import '../config/scheme.dart';
import '../providers/new_look_provider.dart';
import '../providers/pro_provider.dart';
import '../providers/read_tab_provider.dart';
import '../providers/stats_provider.dart';
import '../widgets/pro_sheet.dart';
import '../widgets/stats_dashboard.dart';
import '../widgets/stats_history_list.dart';
import '../widgets/stats_share_card.dart';
import '../widgets/this_week_card.dart';
import '../providers/accent_provider.dart';

class StatsScreen extends ConsumerWidget {
  const StatsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accent = ref.watch(accentProvider).value ?? AppTheme.accent;
    if (!ref.watch(proProvider)) {
      // The iPad has no More screen: its week and streak show here instead.
      final week = ref.watch(newLookProvider)
          ? ref.watch(readTabProvider.select((d) => d.value?.stats))
          : null;
      return Scaffold(
        backgroundColor: context.scheme.bg,
        body: Stack(children: [
          Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.insights_outlined, size: 40, color: accent),
                const SizedBox(height: 12),
                if (week != null) ...[
                  Text(ThisWeekCard.weekLine(week),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontSize: 17, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                ],
                const Text('Reading stats are part of Pro.'),
                const SizedBox(height: 12),
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: accent),
                  onPressed: () => showProSheet(context),
                  child: const Text('See SpinRack Pro'),
                ),
              ],
            ),
          ),
        ),
          const SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, 4, 20, 0),
              child: _StatsBackButton(),
            ),
          ),
        ]),
      );
    }
    final summaryAsync = ref.watch(statsSummaryProvider);

    return Scaffold(
      backgroundColor: context.scheme.bg,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: accent,
          backgroundColor: context.scheme.s2,
          onRefresh: () async {
            HapticFeedback.mediumImpact();
            ref.invalidate(statsSummaryProvider);
            ref.read(statsHistoryProvider.notifier).refresh();
            await ref.read(statsSummaryProvider.future);
          },
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics(),
            ),
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                  child: Row(
                    children: [
                      const _StatsBackButton(),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Stats', style: AppTheme.titleLarge),
                            const SizedBox(height: 2),
                            Text('Your reading activity', style: context.monoLabel),
                          ],
                        ),
                      ),
                      // Hidden until there is something to show (and while loading).
                      if (summaryAsync.value case final summary? when !StatsShareCard.isEmpty(summary))
                        Builder(
                          builder: (context) => IconButton(
                            tooltip: 'Share your stats',
                            icon: Icon(Icons.ios_share, color: accent),
                            onPressed: () => shareStatsCard(context, summary, accent),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: summaryAsync.when(
                  loading: () => SizedBox(
                    height: 200,
                    child: Center(child: CircularProgressIndicator(color: accent)),
                  ),
                  error: (err, _) => Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text('Failed to load stats: $err',
                        style: TextStyle(color: context.scheme.t2)),
                  ),
                  data: (summary) => StatsDashboard(summary: summary, accent: accent),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 12),
                  child: Text('Reading History', style: AppTheme.titleMedium),
                ),
              ),
              const StatsHistoryList(),
              const SliverToBoxAdapter(child: SizedBox(height: 120)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Back from Stats when it was pushed (More on the phone). A rail tab has
/// nothing to go back to, so it draws nothing there. Same look as Downloads'.
class _StatsBackButton extends StatelessWidget {
  const _StatsBackButton();

  @override
  Widget build(BuildContext context) {
    if (!Navigator.canPop(context)) return const SizedBox.shrink();
    return IconButton(
      tooltip: 'Back',
      onPressed: () => Navigator.pop(context),
      padding: EdgeInsets.zero,
      alignment: Alignment.centerLeft,
      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
      icon: Icon(Icons.arrow_back_ios_rounded,
          size: 20, color: context.scheme.t2),
    );
  }
}
