import 'package:material_ui/material_ui.dart';

/// Brightness-aware semantic feedback colors harmonized with the teal theme.
class LessonFeedbackColors {
  const LessonFeedbackColors({
    required this.success,
    required this.successFill,
    required this.successPlayingFill,
    required this.error,
    required this.errorFill,
    required this.errorPlayingFill,
    required this.compareAccent,
    required this.activeFill,
    required this.activeBorder,
  });

  final Color success;
  final Color successFill;
  final Color successPlayingFill;
  final Color error;
  final Color errorFill;
  final Color errorPlayingFill;
  final Color compareAccent;
  final Color activeFill;
  final Color activeBorder;

  static LessonFeedbackColors of(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final success = isDark ? const Color(0xFF34D399) : const Color(0xFF15803D);
    final successBase = isDark ? const Color(0xFF10B981) : success;
    final errorBase = isDark ? const Color(0xFFEF4444) : scheme.error;
    final compareAccent = isDark
        ? const Color(0xFF38BDF8)
        : const Color(0xFF0284C7);
    return LessonFeedbackColors(
      success: success,
      successFill: successBase.withValues(alpha: isDark ? 0.16 : 0.10),
      successPlayingFill: successBase.withValues(alpha: isDark ? 0.28 : 0.22),
      error: scheme.error,
      errorFill: errorBase.withValues(alpha: isDark ? 0.16 : 0.10),
      errorPlayingFill: errorBase.withValues(alpha: isDark ? 0.28 : 0.22),
      compareAccent: compareAccent,
      activeFill: scheme.onSurface.withValues(alpha: 0.08),
      activeBorder: scheme.onSurface,
    );
  }
}
