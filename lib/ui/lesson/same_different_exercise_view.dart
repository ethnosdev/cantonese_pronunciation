import 'package:material_ui/material_ui.dart';

import '../../core/lesson_spec.dart';
import '../../core/syllable_models.dart';
import '../widgets/audio_error_banner.dart';
import '../widgets/feedback_colors.dart';
import '../widgets/jyutping_segment_highlighter.dart';
import '../widgets/wrong_answer_shake_wrapper.dart';

/// Stationary Same/Different warmup view with tappable post-answer Clip A/B chips.
class SameDifferentExerciseView extends StatelessWidget {
  const SameDifferentExerciseView({
    super.key,
    required this.trial,
    required this.feedback,
    required this.activePairClipIndex,
    required this.canSubmit,
    required this.isAdvancing,
    required this.audioError,
    required this.onPlayPair,
    required this.onPlayClip,
    required this.onSubmit,
    required this.onNext,
  });

  final LessonTrial trial;
  final TrialFeedback? feedback;
  final int? activePairClipIndex;
  final bool canSubmit;
  final bool isAdvancing;
  final String? audioError;
  final VoidCallback onPlayPair;
  final void Function(int clipIndex) onPlayClip;
  final void Function(bool pickedSame) onSubmit;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final isAnswered = feedback != null;
    final colors = LessonFeedbackColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final bool? isSameAnswer = trial.isSamePair;
    final bool? pickedSame = feedback?.userPickedSame;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _SameDifferentHeader(
                  trial: trial,
                  isAnswered: isAnswered,
                  colors: colors,
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _ClipBadge(
                      label: 'Clip A',
                      active: activePairClipIndex == 0,
                      onTap: () => onPlayClip(0),
                    ),
                    const SizedBox(width: 12),
                    _ClipBadge(
                      label: 'Clip B',
                      active: activePairClipIndex == 1,
                      onTap: () => onPlayClip(1),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                _buildOptionButton(
                  buttonIsSame: true,
                  label: 'Same',
                  isAnswered: isAnswered,
                  isSameAnswer: isSameAnswer,
                  pickedSame: pickedSame,
                  colors: colors,
                  scheme: scheme,
                ),
                const SizedBox(height: 10),
                _buildOptionButton(
                  buttonIsSame: false,
                  label: 'Different',
                  isAnswered: isAnswered,
                  isSameAnswer: isSameAnswer,
                  pickedSame: pickedSame,
                  colors: colors,
                  scheme: scheme,
                ),
              ],
            ),
          ),
        ),
        if (audioError != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: AudioErrorBanner(
              message: audioError!,
              onRetry: onPlayPair,
            ),
          ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 46),
              child: FilledButton(
                onPressed: isAnswered && !isAdvancing ? onNext : null,
                child: const Text('Next'),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildOptionButton({
    required bool buttonIsSame,
    required String label,
    required bool isAnswered,
    required bool? isSameAnswer,
    required bool? pickedSame,
    required LessonFeedbackColors colors,
    required ColorScheme scheme,
  }) {
    final isPicked = isAnswered && pickedSame == buttonIsSame;
    final isRightAnswer = isAnswered && isSameAnswer == buttonIsSame;
    final isWrongPicked = isPicked && !isRightAnswer;
    // Show green on the right answer (always on misses, or when picked right);
    // keep the unpicked opposite button neutral when answered right.
    final showGreen = isRightAnswer;
    final showRed = isWrongPicked;

    return WrongAnswerShakeWrapper(
      key: ValueKey('shake_${trial.trialId}_$buttonIsSame'),
      isWrong: isWrongPicked,
      child: _TactileChoiceButton(
        label: label,
        canSubmit: !isAnswered && canSubmit,
        isAnswered: isAnswered,
        showGreen: showGreen,
        showRed: showRed,
        colors: colors,
        scheme: scheme,
        onTap: !isAnswered && canSubmit ? () => onSubmit(buttonIsSame) : null,
      ),
    );
  }
}

class _SameDifferentHeader extends StatelessWidget {
  const _SameDifferentHeader({
    required this.trial,
    required this.isAnswered,
    required this.colors,
  });

  final LessonTrial trial;
  final bool isAnswered;
  final LessonFeedbackColors colors;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final titleStyle = theme.textTheme.titleLarge?.copyWith(
      fontWeight: FontWeight.bold,
      color: scheme.onSurface,
    );
    final comparedComponent = trial.differentProperty ?? ComponentType.tone;
    final pairEntry = trial.pairTarget;

    return Stack(
      alignment: Alignment.center,
      children: [
        Visibility(
          visible: !isAnswered,
          maintainSize: true,
          maintainAnimation: true,
          maintainState: true,
          child: ExcludeSemantics(
            excluding: isAnswered,
            child: Text(
              trial.promptText,
              textAlign: TextAlign.center,
              style: titleStyle,
            ),
          ),
        ),
        Visibility(
          visible: isAnswered,
          maintainSize: true,
          maintainAnimation: true,
          maintainState: true,
          child: ExcludeSemantics(
            excluding: !isAnswered,
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: pairEntry != null
                    ? Text.rich(
                        TextSpan(
                          style: titleStyle,
                          children: [
                            ...JyutpingSegmentHighlighter.buildSpans(
                              syllableKey: trial.target.key,
                              component: comparedComponent,
                              baseStyle: titleStyle,
                              highlightColor: colors.compareAccent,
                            ),
                            TextSpan(
                              text: ' vs. ',
                              style: titleStyle?.copyWith(
                                color: scheme.onSurface.withValues(alpha: 0.56),
                              ),
                            ),
                            ...JyutpingSegmentHighlighter.buildSpans(
                              syllableKey: pairEntry.key,
                              component: comparedComponent,
                              baseStyle: titleStyle,
                              highlightColor: colors.compareAccent,
                            ),
                          ],
                        ),
                        maxLines: 1,
                      )
                    : Text(trial.target.syllable, style: titleStyle),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ClipBadge extends StatelessWidget {
  const _ClipBadge({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fillColor = active ? scheme.primaryContainer : scheme.surface;
    final borderColor = active ? scheme.primary : scheme.outline;
    final iconColor = active ? scheme.onPrimaryContainer : scheme.primary;
    final textColor = active ? scheme.onPrimaryContainer : scheme.onSurface;

    return Semantics(
      button: onTap != null,
      child: Container(
        decoration: BoxDecoration(
          color: fillColor,
          border: Border.all(color: borderColor, width: 1.3),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Material(
          type: MaterialType.transparency,
          borderRadius: BorderRadius.circular(20),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(20),
            splashColor: scheme.primary.withValues(alpha: 0.14),
            highlightColor: scheme.primary.withValues(alpha: 0.08),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.volume_up, size: 16, color: iconColor),
                    const SizedBox(width: 6),
                    Text(
                      label,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: textColor,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TactileChoiceButton extends StatelessWidget {
  const _TactileChoiceButton({
    required this.label,
    required this.canSubmit,
    required this.isAnswered,
    required this.showGreen,
    required this.showRed,
    required this.colors,
    required this.scheme,
    required this.onTap,
  });

  final String label;
  final bool canSubmit;
  final bool isAnswered;
  final bool showGreen;
  final bool showRed;
  final LessonFeedbackColors colors;
  final ColorScheme scheme;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final Color fillColor;
    final Color borderColor;
    final Widget trailing;

    if (!isAnswered) {
      fillColor = canSubmit ? scheme.surface : scheme.surfaceContainerLow;
      borderColor = canSubmit
          ? scheme.outline
          : scheme.outlineVariant.withValues(alpha: 0.5);
      trailing = Icon(
        Icons.chevron_right,
        size: 24,
        color: canSubmit ? scheme.primary : scheme.outline,
      );
    } else if (showGreen) {
      fillColor = colors.successFill;
      borderColor = colors.success;
      trailing = Icon(Icons.check_circle, size: 24, color: colors.success);
    } else if (showRed) {
      fillColor = colors.errorFill;
      borderColor = colors.error;
      trailing = Icon(Icons.cancel, size: 24, color: colors.error);
    } else {
      fillColor = scheme.surface;
      borderColor = scheme.outlineVariant;
      trailing = const SizedBox(width: 24, height: 24);
    }

    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      constraints: const BoxConstraints(minHeight: 60),
      decoration: BoxDecoration(
        color: fillColor,
        border: Border.all(color: borderColor, width: 1.5),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: (!isAnswered && !canSubmit)
                          ? scheme.onSurfaceVariant
                          : scheme.onSurface,
                    ),
                  ),
                ),
                trailing,
              ],
            ),
          ),
        ),
      ),
    );
  }
}
