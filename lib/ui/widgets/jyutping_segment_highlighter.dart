import 'package:material_ui/material_ui.dart';

import '../../core/syllable_models.dart';

/// Renders a Jyutping syllable with the tested phonological component highlighted.
class JyutpingSegmentHighlighter extends StatelessWidget {
  const JyutpingSegmentHighlighter({
    super.key,
    required this.syllableKey,
    required this.component,
    this.baseStyle,
    required this.highlightColor,
  });

  final SyllableKey syllableKey;
  final ComponentType? component;
  final TextStyle? baseStyle;
  final Color highlightColor;

  /// Emits all non-empty components of [syllableKey] in Jyutping order.
  static List<InlineSpan> buildSpans({
    required SyllableKey syllableKey,
    required ComponentType? component,
    required TextStyle? baseStyle,
    required Color highlightColor,
  }) {
    final segments = <String>[
      syllableKey.initial,
      syllableKey.nucleus,
      syllableKey.coda,
      '${syllableKey.tone}',
    ];
    final highlightIndices = _highlightedSegmentIndices(
      syllableKey: syllableKey,
      component: component,
    );
    final highlightStyle = (baseStyle ?? const TextStyle()).copyWith(
      color: highlightColor,
      fontWeight: FontWeight.w700,
    );
    final mutedStyle = baseStyle?.color != null
        ? baseStyle!.copyWith(color: baseStyle.color!.withValues(alpha: 0.56))
        : baseStyle;

    return [
      for (var i = 0; i < segments.length; i++)
        if (segments[i].isNotEmpty)
          TextSpan(
            text: segments[i],
            style: highlightIndices.contains(i) ? highlightStyle : mutedStyle,
          ),
    ];
  }

  static Set<int> _highlightedSegmentIndices({
    required SyllableKey syllableKey,
    required ComponentType? component,
  }) {
    switch (component) {
      case ComponentType.tone:
        return const {3};
      case ComponentType.initial:
        // Highlight initial if present, otherwise highlight the following vowel.
        return {syllableKey.initial.isNotEmpty ? 0 : 1};
      case ComponentType.nucleus:
        return const {1};
      case ComponentType.coda:
        // Highlight coda if present, otherwise highlight the open vowel nucleus.
        return {syllableKey.coda.isNotEmpty ? 2 : 1};
      case null:
        // Whole-syllable contrast (syllabic nasals `m`, `hm`, `ng`, `hng`).
        return const {0, 1, 2};
    }
  }

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        style: baseStyle,
        children: buildSpans(
          syllableKey: syllableKey,
          component: component,
          baseStyle: baseStyle,
          highlightColor: highlightColor,
        ),
      ),
      maxLines: 1,
    );
  }
}
