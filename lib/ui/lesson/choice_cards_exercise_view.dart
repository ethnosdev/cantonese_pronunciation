import 'package:material_ui/material_ui.dart';

import '../../core/curriculum.dart';
import '../../core/lesson_spec.dart';
import '../../core/syllable_models.dart';
import '../widgets/audio_error_banner.dart';
import '../widgets/feedback_colors.dart';
import '../widgets/jyutping_segment_highlighter.dart';
import '../widgets/pitch_contour_painter.dart';
import '../widgets/uniform_two_column_grid.dart';
import '../widgets/wrong_answer_shake_wrapper.dart';

/// Stationary ChoiceCards exercise view keeping button coordinates fixed across states.
class ChoiceCardsExerciseView extends StatelessWidget {
  const ChoiceCardsExerciseView({
    super.key,
    required this.trial,
    required this.feedback,
    required this.displayedChoiceValue,
    required this.activePlayingChoiceValue,
    required this.isAdvancing,
    required this.audioError,
    required this.onReplayPrompt,
    required this.onReplayDisplayed,
    required this.onSelectChoice,
    required this.onRetapChoice,
    required this.onNext,
  });

  final LessonTrial trial;
  final TrialFeedback? feedback;
  final String? displayedChoiceValue;
  final String? activePlayingChoiceValue;
  final bool isAdvancing;
  final String? audioError;
  final VoidCallback onReplayPrompt;
  final VoidCallback onReplayDisplayed;
  final void Function(ChoiceOption option) onSelectChoice;
  final void Function(ChoiceOption option) onRetapChoice;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final isAnswered = feedback != null;
    final useTwoColumns = trial.choices.length >= 4;
    final scale = MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 2.0);
    final gridTileMinHeight = 82.0 * scale;
    final colors = LessonFeedbackColors.of(context);
    final scheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _ChoiceCardsHeader(
                  trial: trial,
                  feedback: feedback,
                  displayedChoiceValue: displayedChoiceValue,
                  colors: colors,
                  scheme: scheme,
                  onReplayPrompt: onReplayPrompt,
                  onReplayDisplayed: onReplayDisplayed,
                ),
                const SizedBox(height: 12),
                if (!useTwoColumns)
                  for (var i = 0; i < trial.choices.length; i++) ...[
                    if (i > 0) const SizedBox(height: 10),
                    _buildTile(
                      option: trial.choices[i],
                      isAnswered: isAnswered,
                      isGridTile: false,
                      scale: scale,
                      colors: colors,
                      scheme: scheme,
                    ),
                  ]
                else
                  UniformTwoColumnGrid(
                    spacing: 8,
                    runSpacing: 8,
                    minTileHeight: gridTileMinHeight,
                    children: [
                      for (final option in trial.choices)
                        _buildTile(
                          option: option,
                          isAnswered: isAnswered,
                          isGridTile: true,
                          scale: scale,
                          colors: colors,
                          scheme: scheme,
                        ),
                    ],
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
              onRetry: isAnswered ? onReplayDisplayed : onReplayPrompt,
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

  Widget _buildTile({
    required ChoiceOption option,
    required bool isAnswered,
    required bool isGridTile,
    required double scale,
    required LessonFeedbackColors colors,
    required ColorScheme scheme,
  }) {
    final isTarget = isAnswered && option.value == trial.expectedChoiceValue;
    final isWrongGuess =
        isAnswered &&
        feedback?.isCorrect == false &&
        feedback?.selectedChoice?.value == option.value;
    final isPlaying = isAnswered && activePlayingChoiceValue == option.value;

    return WrongAnswerShakeWrapper(
      key: ValueKey('shake_${trial.trialId}_${option.value}'),
      isWrong: isWrongGuess,
      child: _ChoiceCardTile(
        option: option,
        showContour: trial.showContoursOnButtons,
        isGridTile: isGridTile,
        minHeight: (isGridTile ? 82.0 : 64.0) * scale,
        isAnswered: isAnswered,
        isTarget: isTarget,
        isWrongGuess: isWrongGuess,
        isPlaying: isPlaying,
        colors: colors,
        scheme: scheme,
        onTap: !isAnswered
            ? () => onSelectChoice(option)
            : (option.syllableEntry != null
                  ? () => onRetapChoice(option)
                  : null),
      ),
    );
  }
}

class _ChoiceCardsHeader extends StatelessWidget {
  const _ChoiceCardsHeader({
    required this.trial,
    required this.feedback,
    required this.displayedChoiceValue,
    required this.colors,
    required this.scheme,
    required this.onReplayPrompt,
    required this.onReplayDisplayed,
  });

  final LessonTrial trial;
  final TrialFeedback? feedback;
  final String? displayedChoiceValue;
  final LessonFeedbackColors colors;
  final ColorScheme scheme;
  final VoidCallback onReplayPrompt;
  final VoidCallback onReplayDisplayed;

  ChoiceOption? _resolveDisplayedOption() {
    if (displayedChoiceValue != null) {
      for (final c in trial.choices) {
        if (c.value == displayedChoiceValue) return c;
      }
    }
    return feedback?.expectedChoice;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isAnswered = feedback != null;
    final displayedOption = isAnswered ? _resolveDisplayedOption() : null;
    final activeKey =
        displayedOption?.syllableEntry?.key ?? trial.target.key;
    final activeTone =
        displayedOption?.syllableEntry?.tone ??
        displayedOption?.tone ??
        trial.target.tone;
    final activeIsChecked = displayedOption?.syllableEntry != null
        ? const {'p', 't', 'k'}.contains(displayedOption!.syllableEntry!.coda)
        : const {'p', 't', 'k'}.contains(trial.target.coda);

    final isTargetShown =
        isAnswered &&
        (displayedChoiceValue == null ||
            displayedChoiceValue == trial.expectedChoiceValue);
    final isWrongGuessShown =
        isAnswered &&
        !isTargetShown &&
        feedback?.isCorrect == false &&
        displayedChoiceValue == feedback?.selectedChoice?.value;

    final Color highlightColor = isTargetShown
        ? colors.success
        : (isWrongGuessShown ? scheme.error : scheme.primary);

    final bool canReplayHeader =
        isAnswered &&
        (displayedOption?.syllableEntry != null || displayedOption == null);

    // Empty spacer mirroring [contourSlot] so the label stays centered; the
    // label color alone signals right/wrong.
    const Widget statusSlot = SizedBox(width: 44);

    final showContourInHeader =
        trial.targetComponent == ComponentType.tone &&
        !trial.showContoursOnButtons;

    final Widget contourSlot = SizedBox(
      width: 44,
      height: 20,
      child: (isAnswered && showContourInHeader)
          ? PitchContourBox(
              tone: activeTone,
              isCheckedTone: activeIsChecked,
              width: 44,
              height: 20,
              color: highlightColor,
            )
          : null,
    );

    final baseStyle = theme.textTheme.headlineMedium?.copyWith(
      fontWeight: FontWeight.bold,
      color: scheme.onSurface,
    );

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
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: FilledButton.tonalIcon(
                    onPressed: onReplayPrompt,
                    icon: const Icon(Icons.volume_up),
                    label: const Text('Replay'),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  trial.promptText,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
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
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                statusSlot,
                const SizedBox(width: 8),
                Flexible(
                  child: Semantics(
                    button: canReplayHeader,
                    label: canReplayHeader
                        ? 'Replay ${activeKey.syllable}'
                        : activeKey.syllable,
                    child: Material(
                      type: MaterialType.transparency,
                      child: InkWell(
                        onTap: canReplayHeader ? onReplayDisplayed : null,
                        borderRadius: BorderRadius.circular(10),
                        splashColor: highlightColor.withValues(alpha: 0.14),
                        highlightColor: highlightColor.withValues(alpha: 0.08),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 48),
                          child: Center(
                            widthFactor: 1.0,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 6),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: JyutpingSegmentHighlighter(
                                  syllableKey: activeKey,
                                  component: trial.targetComponent,
                                  baseStyle: baseStyle,
                                  highlightColor: highlightColor,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                contourSlot,
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _ChoiceCardTile extends StatelessWidget {
  const _ChoiceCardTile({
    required this.option,
    required this.showContour,
    required this.isGridTile,
    required this.minHeight,
    required this.isAnswered,
    required this.isTarget,
    required this.isWrongGuess,
    required this.isPlaying,
    required this.colors,
    required this.scheme,
    required this.onTap,
  });

  final ChoiceOption option;
  final bool showContour;
  final bool isGridTile;
  final double minHeight;
  final bool isAnswered;
  final bool isTarget;
  final bool isWrongGuess;
  final bool isPlaying;
  final LessonFeedbackColors colors;
  final ColorScheme scheme;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final errorFill = scheme.error.withValues(alpha: isDark ? 0.18 : 0.12);
    // Right answer stays green and wrong guess stays red, even while playing
    // (only the tint deepens); other cards use a neutral playing fill.
    final Color cardFill = isTarget
        ? (isPlaying
              ? colors.success.withValues(alpha: 0.28)
              : colors.successFill)
        : (isWrongGuess
              ? (isPlaying
                    ? scheme.error.withValues(alpha: 0.28)
                    : errorFill)
              : (isPlaying ? colors.activeFill : scheme.surface));
    final Color borderColor = isTarget
        ? colors.success
        : (isWrongGuess
              ? scheme.error
              : (isPlaying ? colors.activeBorder : scheme.outlineVariant));
    final Color splashAccent = isTarget
        ? colors.success
        : (isWrongGuess
              ? scheme.error
              : (isAnswered ? colors.activeBorder : scheme.primary));
    final showStatusBadge = isTarget || isWrongGuess;
    final hasAudio = option.syllableEntry != null;
    final double rightInset = isGridTile ? 22 : 28;
    final double leftInset = isGridTile ? 22 : 28;

    return Stack(
      fit: StackFit.passthrough,
      children: [
        Container(
          constraints: BoxConstraints(minHeight: minHeight),
          decoration: BoxDecoration(
            color: cardFill,
            border: Border.all(color: borderColor, width: 1.5),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Material(
            type: MaterialType.transparency,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(12),
              splashColor: splashAccent.withValues(alpha: 0.14),
              highlightColor: splashAccent.withValues(alpha: 0.08),
              child: Padding(
                padding: EdgeInsets.fromLTRB(leftInset, 10, rightInset, 10),
                child: option.tone != null
                    ? _buildToneContent(context)
                    : _buildSoundContent(context),
              ),
            ),
          ),
        ),
        Positioned(
          top: 6,
          right: 6,
          child: IgnorePointer(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 160),
              child: showStatusBadge
                  ? Icon(
                      isTarget ? Icons.check_circle : Icons.cancel,
                      key: ValueKey('status_$isTarget'),
                      size: 16,
                      color: isTarget ? colors.success : scheme.error,
                    )
                  : const SizedBox.shrink(),
            ),
          ),
        ),
        Positioned(
          bottom: 6,
          right: 6,
          child: IgnorePointer(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 160),
              child: isAnswered
                  ? Icon(
                      hasAudio ? Icons.volume_up : Icons.volume_off,
                      key: ValueKey('audio_${hasAudio}_$isPlaying'),
                      size: 16,
                      color: isPlaying
                          ? colors.activeBorder
                          : scheme.onSurfaceVariant,
                    )
                  : const SizedBox.shrink(),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildToneContent(BuildContext context) {
    final tone = option.tone!;
    final name = Curriculum.tonePlainNames[tone] ?? option.label;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$tone',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            name,
            maxLines: 1,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
        if (showContour) ...[
          const SizedBox(height: 6),
          PitchContourBox(
            tone: tone,
            isCheckedTone: option.isCheckedTone,
            width: 44,
            height: 20,
          ),
        ],
      ],
    );
  }

  Widget _buildSoundContent(BuildContext context) {
    return Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          option.label,
          maxLines: 1,
          textAlign: TextAlign.center,
          style: Theme.of(
            context,
          ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
        ),
      ),
    );
  }
}
