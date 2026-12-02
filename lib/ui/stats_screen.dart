import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../audio/audio_playback_service.dart';
import '../core/curriculum.dart';
import '../core/jyutping_constants.dart';
import '../core/syllable_models.dart';
import '../data/audio_bundle_repository.dart';
import '../data/progress_repository.dart';
import '../data/stats_repository.dart';
import '../data/syllable_repository.dart';
import 'widgets/pitch_contour_painter.dart';

/// Displays accuracy, top confused pairs with audio compare & practice jumps, and reset.
class StatsScreen extends StatefulWidget {
  const StatsScreen({
    super.key,
    required this.statsRepository,
    this.syllableRepository,
    this.bundleRepository,
    this.audioService,
    this.progressRepository,
    this.onStatsReset,
    this.onPracticeFilter,
  });

  final StatsRepository statsRepository;
  final SyllableRepository? syllableRepository;
  final AudioBundleRepository? bundleRepository;
  final AudioPlaybackService? audioService;
  final ProgressRepository? progressRepository;
  final VoidCallback? onStatsReset;
  final Future<void> Function(FocusFilter filter)? onPracticeFilter;

  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  StatsWindow _window = StatsWindow.recent;
  bool _windowInitialized = false;
  bool _hasRecentData = false;
  bool _hasAllTimeData = false;
  List<ComponentAccuracy> _accuracies = const [];
  List<ConfusedPairSummary> _confusions = const [];
  int? _completedLessons;
  List<SyllableEntry> _catalog = const [];
  final Map<String, (SyllableEntry, SyllableEntry)?> _pairExampleCache = {};

  bool _loading = true;
  String? _playingPairId;
  String? _playingExampleLabel;
  int _playbackToken = 0;

  bool get _canPlayExamples =>
      widget.syllableRepository != null &&
      widget.bundleRepository != null &&
      widget.audioService != null;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _playbackToken++;
    if (widget.audioService != null) {
      unawaited(widget.audioService!.stop());
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);

    final hasRecent = await widget.statsRepository.hasRecentStats();
    final allTimeAcc = await widget.statsRepository.loadComponentAccuracies(
      window: StatsWindow.allTime,
    );
    final hasAllTime = allTimeAcc.any((a) => a.total > 0);

    var targetWindow = _window;
    if (!_windowInitialized) {
      _windowInitialized = true;
      targetWindow = hasRecent
          ? StatsWindow.recent
          : (hasAllTime ? StatsWindow.allTime : StatsWindow.recent);
    }

    final accFuture = targetWindow == StatsWindow.allTime
        ? Future.value(allTimeAcc)
        : widget.statsRepository.loadComponentAccuracies(
            window: StatsWindow.recent,
          );
    final confFuture = widget.statsRepository.loadTopConfusedPairs(
      window: targetWindow,
      limit: 12,
    );
    final completedFuture = widget.progressRepository?.countCompletedLessons();
    final catalogFuture = (_canPlayExamples && _catalog.isEmpty)
        ? widget.syllableRepository!.loadAll()
        : null;

    final acc = await accFuture;
    final conf = await confFuture;
    final completed = completedFuture != null ? await completedFuture : null;
    final loadedCatalog = catalogFuture != null ? await catalogFuture : null;

    if (!mounted) return;
    setState(() {
      _window = targetWindow;
      _hasRecentData = hasRecent;
      _hasAllTimeData = hasAllTime;
      _accuracies = acc;
      _confusions = conf;
      _completedLessons = completed;
      if (loadedCatalog != null) {
        _catalog = loadedCatalog;
        _pairExampleCache.clear();
      }
      _loading = false;
    });
  }

  Future<void> _setWindow(StatsWindow next) async {
    if (next == _window) return;
    _playbackToken++;
    await widget.audioService?.stop();
    if (!mounted) return;
    setState(() {
      _window = next;
      _playingPairId = null;
      _playingExampleLabel = null;
    });
    await _load();
  }

  Future<void> _confirmReset() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reset Statistics?'),
        content: const Text(
          'This clears all locally recorded accuracy and confusion '
          'counts on this device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Reset'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    _playbackToken++;
    await widget.audioService?.stop();
    await widget.statsRepository.resetStats();
    widget.onStatsReset?.call();
    if (!mounted) return;
    _windowInitialized = false;
    _playingPairId = null;
    _playingExampleLabel = null;
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Statistics reset.')));
  }

  Future<void> _playPair(ConfusedPairSummary pair) async {
    if (!_canPlayExamples) return;
    final example = _examplePairFor(pair);
    if (example == null) return;

    final myToken = ++_playbackToken;
    setState(() {
      _playingPairId = pair.pairId;
      _playingExampleLabel = '${example.$1.syllable} · ${example.$2.syllable}';
    });

    try {
      await widget.audioService!.stop();
      if (!mounted || myToken != _playbackToken) return;
      final pathA = await widget.bundleRepository!.resolveAudioFilePath(
        example.$1.path,
      );
      final pathB = await widget.bundleRepository!.resolveAudioFilePath(
        example.$2.path,
      );
      if (!mounted || myToken != _playbackToken) return;
      await widget.audioService!.playSequence([
        pathA,
        pathB,
      ], gap: const Duration(milliseconds: 450));
    } catch (_) {
      if (!mounted || myToken != _playbackToken) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Could not play ${example.$1.syllable} / ${example.$2.syllable}.',
          ),
        ),
      );
    } finally {
      if (mounted && myToken == _playbackToken) {
        setState(() {
          _playingPairId = null;
          _playingExampleLabel = null;
        });
      }
    }
  }

  Future<void> _openPracticeFor(FocusFilter filter) async {
    final cb = widget.onPracticeFilter;
    if (cb == null) return;
    _playbackToken++;
    await widget.audioService?.stop();
    if (!mounted) return;
    setState(() {
      _playingPairId = null;
      _playingExampleLabel = null;
    });
    await cb(filter);
    if (!mounted) return;
    await _load();
  }

  (SyllableEntry, SyllableEntry)? _examplePairFor(ConfusedPairSummary pair) {
    if (_catalog.isEmpty) return null;
    return _pairExampleCache.putIfAbsent(
      pair.pairId,
      () => _findMinimalPair(
        _catalog,
        pair.component,
        pair.primaryExpected,
        pair.primaryGuessed,
      ),
    );
  }

  static (SyllableEntry, SyllableEntry)? _findMinimalPair(
    List<SyllableEntry> catalog,
    ComponentType component,
    String tokenA,
    String tokenB,
  ) {
    final byCarrierA = <String, SyllableEntry>{};
    final byCarrierB = <String, SyllableEntry>{};
    SyllableEntry? fallbackA;
    SyllableEntry? fallbackB;

    final preferUnchecked =
        component == ComponentType.tone &&
        (!const {'1', '3', '6'}.contains(tokenA) ||
            !const {'1', '3', '6'}.contains(tokenB));

    int rankEntry(SyllableEntry e) {
      var rank = e.priority < 0 ? 10 : e.priority;
      if (preferUnchecked && const {'p', 't', 'k'}.contains(e.coda)) {
        rank += 5;
      }
      return rank;
    }

    for (final e in catalog) {
      final val = _componentValue(e, component);
      if (val != tokenA && val != tokenB) continue;
      final carrier = _carrierKey(e, component);
      if (val == tokenA) {
        if (fallbackA == null || rankEntry(e) < rankEntry(fallbackA)) {
          fallbackA = e;
        }
        final existing = byCarrierA[carrier];
        if (existing == null || rankEntry(e) < rankEntry(existing)) {
          byCarrierA[carrier] = e;
        }
      } else {
        if (fallbackB == null || rankEntry(e) < rankEntry(fallbackB)) {
          fallbackB = e;
        }
        final existing = byCarrierB[carrier];
        if (existing == null || rankEntry(e) < rankEntry(existing)) {
          byCarrierB[carrier] = e;
        }
      }
    }

    (SyllableEntry, SyllableEntry)? bestPair;
    var bestScore = 1 << 30;
    for (final entry in byCarrierA.entries) {
      final b = byCarrierB[entry.key];
      if (b == null) continue;
      final a = entry.value;
      final score =
          math.max(rankEntry(a), rankEntry(b)) * 10 +
          (a.initial.isEmpty ? 1 : 0);
      if (score < bestScore) {
        bestScore = score;
        bestPair = (a, b);
      }
    }

    if (bestPair != null) return bestPair;
    if (fallbackA != null && fallbackB != null) return (fallbackA, fallbackB);
    return null;
  }

  static String _componentValue(SyllableEntry e, ComponentType c) {
    switch (c) {
      case ComponentType.initial:
        return e.initial;
      case ComponentType.nucleus:
        return e.nucleus;
      case ComponentType.coda:
        return e.coda;
      case ComponentType.tone:
        return e.tone.toString();
    }
  }

  static String _carrierKey(SyllableEntry e, ComponentType c) {
    switch (c) {
      case ComponentType.tone:
        return '${e.initial}|${e.nucleus}|${e.coda}';
      case ComponentType.initial:
        return '${e.nucleus}|${e.coda}|${e.tone}';
      case ComponentType.nucleus:
        return '${e.initial}|${e.coda}|${e.tone}';
      case ComponentType.coda:
        return '${e.initial}|${e.nucleus}|${e.tone}';
    }
  }

  static FocusFilter? _focusFilterForPair(ConfusedPairSummary pair) {
    final tokens = {pair.first, pair.second};
    switch (pair.component) {
      case ComponentType.tone:
        return const TonesOnlyFilter();
      case ComponentType.initial:
        for (final group in ConfusableInitialGroup.values) {
          if (group.initials.containsAll(tokens)) {
            return InitialContrastFilter(group);
          }
        }
        return null;
      case ComponentType.nucleus:
        if (const {'aa', 'a'}.containsAll(tokens)) {
          return const FinalContrastFilter(ConfusableFinalGroup.aaA);
        }
        if (const {'oe', 'eo', 'yu'}.containsAll(tokens)) {
          return const FinalContrastFilter(ConfusableFinalGroup.oeEoYu);
        }
        return null;
      case ComponentType.coda:
        if (const {'n', 'ng'}.containsAll(tokens)) {
          return const FinalContrastFilter(ConfusableFinalGroup.nNg);
        }
        if (const {'m', 'n', 'ng'}.containsAll(tokens)) {
          return const FinalContrastFilter(ConfusableFinalGroup.mNNg);
        }
        if (const {'p', 't', 'k'}.containsAll(tokens)) {
          return const FinalContrastFilter(ConfusableFinalGroup.ptk);
        }
        return null;
    }
  }

  String _formatToken(ComponentType component, String raw) {
    if (raw.isEmpty) return ComponentType.noneLabel;
    if (component == ComponentType.coda) return '-$raw';
    return raw;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final totalChecks = _accuracies.fold<int>(0, (s, a) => s + a.total);
    final totalCorrect = _accuracies.fold<int>(0, (s, a) => s + a.correct);
    final hasAnyRecorded = _hasAllTimeData || _hasRecentData;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Statistics'),
        actions: [
          IconButton(
            tooltip: 'Reset Stats',
            onPressed: !_loading && hasAnyRecorded ? _confirmReset : null,
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                    children: [
                      if (!hasAnyRecorded)
                        _EmptyStatsCard(completedLessons: _completedLessons)
                      else ...[
                        if (_hasRecentData && _hasAllTimeData) ...[
                          SegmentedButton<StatsWindow>(
                            segments: const [
                              ButtonSegment(
                                value: StatsWindow.recent,
                                label: Text('Recent'),
                              ),
                              ButtonSegment(
                                value: StatsWindow.allTime,
                                label: Text('All Time'),
                              ),
                            ],
                            selected: {_window},
                            onSelectionChanged: (sel) => _setWindow(sel.first),
                          ),
                          const SizedBox(height: 14),
                        ],
                        _OverviewCard(
                          totalCorrect: totalCorrect,
                          totalChecks: totalChecks,
                          completedLessons: _completedLessons,
                        ),
                        const SizedBox(height: 14),
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  'Accuracy',
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                for (
                                  var i = 0;
                                  i < _accuracies.length;
                                  i++
                                ) ...[
                                  if (i > 0) const SizedBox(height: 12),
                                  _AccuracyRow(item: _accuracies[i]),
                                ],
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  'Top Confused Pairs',
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                if (_confusions.isNotEmpty &&
                                    _canPlayExamples) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    'Tap a pair to compare sounds.',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 10),
                                if (_confusions.isEmpty)
                                  Text(
                                    'No confusions recorded yet.',
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  )
                                else
                                  for (
                                    var i = 0;
                                    i < _confusions.length;
                                    i++
                                  ) ...[
                                    if (i > 0) const Divider(height: 1),
                                    _ConfusedPairTile(
                                      pair: _confusions[i],
                                      formatToken: _formatToken,
                                      canPlay:
                                          _canPlayExamples &&
                                          _examplePairFor(_confusions[i]) !=
                                              null,
                                      isPlaying:
                                          _playingPairId ==
                                          _confusions[i].pairId,
                                      playingLabel:
                                          _playingPairId ==
                                              _confusions[i].pairId
                                          ? _playingExampleLabel
                                          : null,
                                      practiceFilter:
                                          widget.onPracticeFilter != null
                                          ? _focusFilterForPair(_confusions[i])
                                          : null,
                                      onPlay: () => _playPair(_confusions[i]),
                                      onPractice: _openPracticeFor,
                                    ),
                                  ],
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class _EmptyStatsCard extends StatelessWidget {
  const _EmptyStatsCard({required this.completedLessons});

  final int? completedLessons;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.bar_chart_rounded, size: 44, color: scheme.primary),
            const SizedBox(height: 12),
            Text(
              'No Statistics Yet',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Complete a lesson or try Practice to track your accuracy and '
              'most confused sounds.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            if (completedLessons != null && completedLessons! > 0) ...[
              const SizedBox(height: 12),
              Text(
                'Lessons completed: $completedLessons / ${Curriculum.lessons.length}',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _OverviewCard extends StatelessWidget {
  const _OverviewCard({
    required this.totalCorrect,
    required this.totalChecks,
    required this.completedLessons,
  });

  final int totalCorrect;
  final int totalChecks;
  final int? completedLessons;

  @override
  Widget build(BuildContext context) {
    final pct = totalChecks == 0
        ? '—'
        : '${((totalCorrect / totalChecks) * 100).round()}%';

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        child: Row(
          children: [
            Expanded(
              child: _StatMetric(label: 'Overall', value: pct),
            ),
            Expanded(
              child: _StatMetric(label: 'Graded', value: '$totalChecks'),
            ),
            if (completedLessons != null)
              Expanded(
                child: _StatMetric(
                  label: 'Lessons',
                  value: '$completedLessons/${Curriculum.lessons.length}',
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _StatMetric extends StatelessWidget {
  const _StatMetric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.bold,
            color: scheme.primary,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _AccuracyRow extends StatelessWidget {
  const _AccuracyRow({required this.item});

  final ComponentAccuracy item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                item.component.fullLabel,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              item.total == 0
                  ? 'No data'
                  : '${(item.rate * 100).round()}% (${item.correct}/${item.total})',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            minHeight: 6,
            value: item.total == 0 ? 0 : item.rate,
            backgroundColor: scheme.surfaceContainerHighest,
          ),
        ),
      ],
    );
  }
}

class _ConfusedPairTile extends StatelessWidget {
  const _ConfusedPairTile({
    required this.pair,
    required this.formatToken,
    required this.canPlay,
    required this.isPlaying,
    required this.playingLabel,
    required this.practiceFilter,
    required this.onPlay,
    required this.onPractice,
  });

  final ConfusedPairSummary pair;
  final String Function(ComponentType component, String raw) formatToken;
  final bool canPlay;
  final bool isPlaying;
  final String? playingLabel;
  final FocusFilter? practiceFilter;
  final VoidCallback onPlay;
  final Future<void> Function(FocusFilter filter) onPractice;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final leftRaw = pair.isBidirectional ? pair.first : pair.primaryExpected;
    final rightRaw = pair.isBidirectional ? pair.second : pair.primaryGuessed;
    final leftTok = formatToken(pair.component, leftRaw);
    final rightTok = formatToken(pair.component, rightRaw);
    final arrow = pair.isBidirectional ? '↔' : '→';

    final ratePct = (pair.confusionRate * 100).round();
    final String detailText;
    if (playingLabel != null) {
      detailText = 'Playing $playingLabel';
    } else if (pair.isBidirectional) {
      detailText =
          '$ratePct% error · ${pair.totalConfusions}× '
          '($leftTok→$rightTok: ${pair.forwardCount}, '
          '$rightTok→$leftTok: ${pair.reverseCount})';
    } else {
      detailText =
          '$ratePct% error · ${pair.totalConfusions}× '
          '(heard $leftTok, picked $rightTok)';
    }

    final int? toneA = pair.component == ComponentType.tone
        ? int.tryParse(leftRaw)
        : null;
    final int? toneB = pair.component == ComponentType.tone
        ? int.tryParse(rightRaw)
        : null;

    return InkWell(
      onTap: canPlay ? onPlay : null,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
        child: Row(
          children: [
            if (canPlay) ...[
              Icon(
                isPlaying ? Icons.volume_up : Icons.volume_up_outlined,
                size: 20,
                color: isPlaying ? scheme.primary : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          '${pair.component.shortLabel}: '
                          '$leftTok $arrow $rightTok',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: isPlaying ? scheme.primary : null,
                          ),
                        ),
                      ),
                      if (toneA != null && toneB != null) ...[
                        const SizedBox(width: 8),
                        PitchContourBox(
                          tone: toneA,
                          width: 22,
                          height: 14,
                          showGuides: false,
                        ),
                        const SizedBox(width: 4),
                        PitchContourBox(
                          tone: toneB,
                          width: 22,
                          height: 14,
                          showGuides: false,
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    detailText,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: isPlaying
                          ? scheme.primary
                          : scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (practiceFilter != null)
              IconButton(
                tooltip: 'Practice ${practiceFilter!.label}',
                onPressed: () => onPractice(practiceFilter!),
                icon: const Icon(Icons.keyboard_alt_outlined, size: 20),
              ),
          ],
        ),
      ),
    );
  }
}
