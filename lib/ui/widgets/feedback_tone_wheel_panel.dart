import 'package:material_ui/material_ui.dart';

import '../../core/syllable_models.dart';
import 'feedback_colors.dart';
import 'wrong_answer_shake_wrapper.dart';

/// Post-submit results view for Practice and Unit 7 slot assembly.
class FeedbackToneWheelPanel extends StatelessWidget {
  const FeedbackToneWheelPanel({
    super.key,
    required this.result,
    this.activeClipIndex,
    this.isAdvancing = false,
    required this.onPlayTarget,
    required this.onPlayGuess,
    required this.onNext,
  });

  final GradingResult result;
  final int? activeClipIndex;
  final bool isAdvancing;
  final VoidCallback onPlayTarget;
  final VoidCallback onPlayGuess;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final colors = LessonFeedbackColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final scale = MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 2.0);
    final buttonMinHeight = 64.0 * scale;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(top: 4, bottom: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!result.isAllCorrect) ...[
                  WrongAnswerShakeWrapper(
                    key: ValueKey(
                      'shake_guess_${result.target.syllable}_${result.guessedKey.syllable}',
                    ),
                    isWrong: true,
                    child: _ResultSyllableButton(
                      syllable: result.guessedKey.syllable,
                      minHeight: buttonMinHeight,
                      isCorrect: false,
                      isPlaying: activeClipIndex == 1,
                      colors: colors,
                      scheme: scheme,
                      onTap: result.isGuessPlayable ? onPlayGuess : null,
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                _ResultSyllableButton(
                  syllable: result.target.syllable,
                  minHeight: buttonMinHeight,
                  isCorrect: true,
                  isPlaying: activeClipIndex == 0,
                  colors: colors,
                  scheme: scheme,
                  onTap: onPlayTarget,
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 46),
            child: FilledButton(
              onPressed: !isAdvancing ? onNext : null,
              child: const Text('Next'),
            ),
          ),
        ),
      ],
    );
  }
}

class _ResultSyllableButton extends StatelessWidget {
  const _ResultSyllableButton({
    required this.syllable,
    required this.minHeight,
    required this.isCorrect,
    required this.isPlaying,
    required this.colors,
    required this.scheme,
    required this.onTap,
  });

  final String syllable;
  final double minHeight;
  final bool isCorrect;
  final bool isPlaying;
  final LessonFeedbackColors colors;
  final ColorScheme scheme;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final Color cardFill = isCorrect
        ? (isPlaying ? colors.successPlayingFill : colors.successFill)
        : (isPlaying ? colors.errorPlayingFill : colors.errorFill);
    final Color accent = isCorrect ? colors.success : colors.error;

    return Stack(
      fit: StackFit.passthrough,
      children: [
        Container(
          constraints: BoxConstraints(minHeight: minHeight),
          decoration: BoxDecoration(
            color: cardFill,
            border: Border.all(color: accent, width: 1.5),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Material(
            type: MaterialType.transparency,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(12),
              splashColor: accent.withValues(alpha: 0.14),
              highlightColor: accent.withValues(alpha: 0.08),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(34, 10, 34, 10),
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      syllable,
                      maxLines: 1,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          top: 6,
          right: 6,
          child: IgnorePointer(
            child: Icon(
              isCorrect ? Icons.check_circle : Icons.cancel,
              size: 24,
              color: accent,
            ),
          ),
        ),
      ],
    );
  }
}
