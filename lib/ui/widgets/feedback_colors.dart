import 'package:material_ui/material_ui.dart';

/// Brightness-aware semantic feedback colors distinct from the app teal seed.
class LessonFeedbackColors {
  const LessonFeedbackColors({
    required this.success,
    required this.successFill,
    required this.compareAccent,
    required this.activeFill,
    required this.activeBorder,
  });

  final Color success;
  final Color successFill;
  final Color compareAccent;
  final Color activeFill;
  final Color activeBorder;

  static LessonFeedbackColors of(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final success = isDark ? const Color(0xFF4ADE80) : const Color(0xFF15803D);
    final compareAccent = isDark
        ? const Color(0xFF93C5FD)
        : const Color(0xFF1D4ED8);
    return LessonFeedbackColors(
      success: success,
      successFill: success.withValues(alpha: isDark ? 0.18 : 0.12),
      compareAccent: compareAccent,
      activeFill: scheme.onSurface.withValues(alpha: 0.08),
      activeBorder: scheme.onSurface,
    );
  }
}
