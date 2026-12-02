import 'package:material_ui/material_ui.dart';

import '../core/syllable_models.dart';
import 'database_helper.dart';

/// Time window scope for statistics queries.
enum StatsWindow { recent, allTime }

/// Aggregated confusion summary for an unordered pair of values on one component.
class ConfusedPairSummary {
  const ConfusedPairSummary({
    required this.component,
    required this.first,
    required this.second,
    required this.forwardCount,
    required this.reverseCount,
    required this.totalExposures,
  });

  final ComponentType component;
  final String first;
  final String second;

  /// Times [first] was expected and [second] was guessed.
  final int forwardCount;

  /// Times [second] was expected and [first] was guessed.
  final int reverseCount;

  /// Total relevant exposures used as the denominator for [confusionRate].
  final int totalExposures;

  int get totalConfusions => forwardCount + reverseCount;
  bool get isBidirectional => forwardCount > 0 && reverseCount > 0;
  double get confusionRate =>
      totalExposures == 0 ? 0.0 : totalConfusions / totalExposures;

  /// Smoothed difficulty score balancing error rate with sample size.
  double get rankScore => totalConfusions / (totalExposures + 5.0);

  /// Expected token for the dominant direction (or [first] if tied).
  String get primaryExpected => forwardCount >= reverseCount ? first : second;

  /// Guessed token paired with [primaryExpected].
  String get primaryGuessed => forwardCount >= reverseCount ? second : first;

  /// Stable identifier for UI playback state tracking.
  String get pairId => '${component.name}:$first:$second';
}

/// Persisted user preferences loaded from and saved to app_settings.
class AppSettings {
  const AppSettings({
    this.tier = DatasetTier.pri0,
    this.constraintMode = ConstraintMode.test,
    this.focusFilter = const AllFilter(),
  });

  final DatasetTier tier;
  final ConstraintMode constraintMode;
  final FocusFilter focusFilter;

  AppSettings copyWith({
    DatasetTier? tier,
    ConstraintMode? constraintMode,
    FocusFilter? focusFilter,
  }) {
    return AppSettings(
      tier: tier ?? this.tier,
      constraintMode: constraintMode ?? this.constraintMode,
      focusFilter: focusFilter ?? this.focusFilter,
    );
  }
}

/// Persists confusion_stats, recent_attempts, and app_settings in SQLite.
class StatsRepository {
  StatsRepository(this._dbHelper);

  final DatabaseHelper _dbHelper;

  static const int maxStoredRecentRows = 1000;
  static const int defaultRecentLimit = 500;

  static const String _keyTier = 'dataset_tier';
  static const String _keyMode = 'constraint_mode';
  static const String _keyFilter = 'focus_filter';
  static const String _keyThemeMode = 'theme_mode';

  Future<void> recordAttempt(GradingResult result) async {
    await recordAttemptBatch([result]);
  }

  /// Persists all graded attempt outcomes from one completed session cleanly.
  Future<void> recordAttemptBatch(List<GradingResult> results) async {
    final hasAny = results.any((r) => r.statsComponents.isNotEmpty);
    if (!hasAny) return;
    final db = await _dbHelper.open();
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    await db.transaction((txn) async {
      for (final result in results) {
        for (final comp in result.statsComponents) {
          final grade = result.grades[comp];
          if (grade == null) continue;
          await txn.rawInsert(
            '''
            INSERT INTO confusion_stats (component, expected, guessed, count)
            VALUES (?, ?, ?, 1)
            ON CONFLICT (component, expected, guessed)
            DO UPDATE SET count = count + 1
            ''',
            [comp.name, grade.expected, grade.guessed],
          );
          await txn.insert('recent_attempts', {
            'component': comp.name,
            'expected': grade.expected,
            'guessed': grade.guessed,
            'created_at': nowMs,
          });
        }
      }
      await txn.rawDelete(
        '''
        DELETE FROM recent_attempts
        WHERE id <= (
          SELECT id FROM recent_attempts
          ORDER BY id DESC
          LIMIT 1 OFFSET ?
        )
        ''',
        [maxStoredRecentRows],
      );
    });
  }

  Future<List<ConfusionStat>> loadAllStats() async {
    final db = await _dbHelper.open();
    final rows = await db.query('confusion_stats');
    return rows
        .map(
          (r) => ConfusionStat(
            component: ComponentType.fromName(r['component'] as String),
            expected: r['expected'] as String,
            guessed: r['guessed'] as String,
            count: (r['count'] as num).toInt(),
          ),
        )
        .toList();
  }

  Future<bool> hasRecentStats() async {
    final db = await _dbHelper.open();
    final rows = await db.rawQuery('SELECT 1 FROM recent_attempts LIMIT 1');
    return rows.isNotEmpty;
  }

  /// Aggregates the most recent [limit] component checks into [ConfusionStat]s.
  Future<List<ConfusionStat>> loadRecentStats({
    int limit = defaultRecentLimit,
  }) async {
    final db = await _dbHelper.open();
    final rows = await db.rawQuery(
      '''
      SELECT component, expected, guessed, COUNT(*) AS count
      FROM (
        SELECT component, expected, guessed
        FROM recent_attempts
        ORDER BY id DESC
        LIMIT ?
      )
      GROUP BY component, expected, guessed
      ''',
      [limit],
    );
    return rows
        .map(
          (r) => ConfusionStat(
            component: ComponentType.fromName(r['component'] as String),
            expected: r['expected'] as String,
            guessed: r['guessed'] as String,
            count: (r['count'] as num).toInt(),
          ),
        )
        .toList();
  }

  /// Loads recent stats when available, falling back to all-time legacy rows.
  Future<List<ConfusionStat>> loadRecentOrAllStats({
    int limit = defaultRecentLimit,
  }) async {
    final recent = await loadRecentStats(limit: limit);
    if (recent.isNotEmpty) return recent;
    return loadAllStats();
  }

  Future<List<ComponentAccuracy>> loadComponentAccuracies({
    StatsWindow window = StatsWindow.allTime,
    int recentLimit = defaultRecentLimit,
  }) async {
    final stats = window == StatsWindow.recent
        ? await loadRecentStats(limit: recentLimit)
        : await loadAllStats();
    final totals = <ComponentType, int>{};
    final corrects = <ComponentType, int>{};
    for (final s in stats) {
      totals[s.component] = (totals[s.component] ?? 0) + s.count;
      if (s.expected == s.guessed) {
        corrects[s.component] = (corrects[s.component] ?? 0) + s.count;
      }
    }
    return ComponentType.values
        .map(
          (c) => ComponentAccuracy(
            component: c,
            correct: corrects[c] ?? 0,
            total: totals[c] ?? 0,
          ),
        )
        .toList();
  }

  /// Loads directed confusion rows ordered deterministically by count.
  Future<List<ConfusionStat>> loadTopConfusions({int limit = 10}) async {
    final db = await _dbHelper.open();
    final rows = await db.rawQuery(
      '''
      SELECT component, expected, guessed, count
      FROM confusion_stats
      WHERE expected != guessed
      ORDER BY count DESC, component ASC, expected ASC, guessed ASC
      LIMIT ?
      ''',
      [limit],
    );
    return rows
        .map(
          (r) => ConfusionStat(
            component: ComponentType.fromName(r['component'] as String),
            expected: r['expected'] as String,
            guessed: r['guessed'] as String,
            count: (r['count'] as num).toInt(),
          ),
        )
        .toList();
  }

  /// Merges symmetric confusion pairs and ranks them by smoothed error rate.
  Future<List<ConfusedPairSummary>> loadTopConfusedPairs({
    StatsWindow window = StatsWindow.allTime,
    int limit = 12,
    int recentLimit = defaultRecentLimit,
  }) async {
    final stats = window == StatsWindow.recent
        ? await loadRecentStats(limit: recentLimit)
        : await loadAllStats();

    final expectedTotals = <(ComponentType, String), int>{};
    final pairCounts = <(ComponentType, String, String), (int, int)>{};

    for (final s in stats) {
      final expKey = (s.component, s.expected);
      expectedTotals[expKey] = (expectedTotals[expKey] ?? 0) + s.count;

      if (s.expected == s.guessed) continue;
      final canonicalOrder = s.expected.compareTo(s.guessed) <= 0;
      final first = canonicalOrder ? s.expected : s.guessed;
      final second = canonicalOrder ? s.guessed : s.expected;
      final pairKey = (s.component, first, second);
      final prev = pairCounts[pairKey] ?? (0, 0);
      pairCounts[pairKey] = canonicalOrder
          ? (prev.$1 + s.count, prev.$2)
          : (prev.$1, prev.$2 + s.count);
    }

    final summaries = <ConfusedPairSummary>[];
    for (final entry in pairCounts.entries) {
      final (comp, first, second) = entry.key;
      final (forward, reverse) = entry.value;
      final exposures = (forward > 0 && reverse > 0)
          ? (expectedTotals[(comp, first)] ?? 0) +
                (expectedTotals[(comp, second)] ?? 0)
          : (forward >= reverse
                ? (expectedTotals[(comp, first)] ?? 0)
                : (expectedTotals[(comp, second)] ?? 0));
      summaries.add(
        ConfusedPairSummary(
          component: comp,
          first: first,
          second: second,
          forwardCount: forward,
          reverseCount: reverse,
          totalExposures: exposures,
        ),
      );
    }

    summaries.sort((a, b) {
      final scoreCmp = b.rankScore.compareTo(a.rankScore);
      if (scoreCmp != 0) return scoreCmp;
      final countCmp = b.totalConfusions.compareTo(a.totalConfusions);
      if (countCmp != 0) return countCmp;
      final compCmp = a.component.index.compareTo(b.component.index);
      if (compCmp != 0) return compCmp;
      final firstCmp = a.first.compareTo(b.first);
      if (firstCmp != 0) return firstCmp;
      return a.second.compareTo(b.second);
    });

    if (summaries.length <= limit) return summaries;
    return summaries.sublist(0, limit);
  }

  Future<void> resetStats() async {
    final db = await _dbHelper.open();
    await db.transaction((txn) async {
      await txn.delete('confusion_stats');
      await txn.delete('recent_attempts');
    });
  }

  Future<AppSettings> loadSettings() async {
    final db = await _dbHelper.open();
    final rows = await db.query('app_settings');
    final map = <String, String>{
      for (final r in rows) r['key'] as String: r['value'] as String,
    };
    return AppSettings(
      tier: DatasetTier.fromId(map[_keyTier]),
      constraintMode: ConstraintMode.fromId(map[_keyMode]),
      focusFilter: FocusFilter.fromId(map[_keyFilter]),
    );
  }

  Future<void> saveSettings(AppSettings settings) async {
    final db = await _dbHelper.open();
    await db.transaction((txn) async {
      final pairs = {
        _keyTier: settings.tier.id,
        _keyMode: settings.constraintMode.id,
        _keyFilter: settings.focusFilter.id,
      };
      for (final entry in pairs.entries) {
        await txn.rawInsert(
          '''
          INSERT INTO app_settings (key, value)
          VALUES (?, ?)
          ON CONFLICT (key) DO UPDATE SET value = excluded.value
          ''',
          [entry.key, entry.value],
        );
      }
    });
  }

  Future<ThemeMode> loadThemeMode() async {
    final db = await _dbHelper.open();
    final rows = await db.query(
      'app_settings',
      where: 'key = ?',
      whereArgs: [_keyThemeMode],
      limit: 1,
    );
    if (rows.isEmpty) return ThemeMode.system;
    switch (rows.first['value'] as String?) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }

  Future<void> saveThemeMode(ThemeMode mode) async {
    await _saveSingleSetting(_keyThemeMode, mode.name);
  }

  Future<void> _saveSingleSetting(String key, String value) async {
    final db = await _dbHelper.open();
    await db.rawInsert(
      '''
      INSERT INTO app_settings (key, value)
      VALUES (?, ?)
      ON CONFLICT (key) DO UPDATE SET value = excluded.value
      ''',
      [key, value],
    );
  }
}
