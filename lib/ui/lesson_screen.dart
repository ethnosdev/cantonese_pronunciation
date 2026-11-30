import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/curriculum.dart';
import '../core/lesson_spec.dart';
import '../state/lesson_session_controller.dart';
import 'lesson/choice_cards_exercise_view.dart';
import 'lesson/same_different_exercise_view.dart';
import 'widgets/audio_error_banner.dart';
import 'widgets/feedback_tone_wheel_panel.dart';
import 'widgets/pitch_contour_painter.dart';
import 'widgets/practice_slots_bar.dart';
import 'widgets/practice_step_keyboard.dart';

/// Distraction-free runner for standard lessons and standalone Daily Review.
class LessonScreen extends StatefulWidget {
  const LessonScreen({
    super.key,
    required this.controller,
    required this.onRetryLesson,
    this.onOpenNextLesson,
    this.onReviewMore,
  });

  final LessonSessionController controller;
  final VoidCallback onRetryLesson;
  final void Function(LessonSpec nextLesson)? onOpenNextLesson;
  final VoidCallback? onReviewMore;

  @override
  State<LessonScreen> createState() => _LessonScreenState();
}

class _LessonScreenState extends State<LessonScreen> {
  int _lastFeedbackSeq = 0;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void didUpdateWidget(covariant LessonScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      _lastFeedbackSeq = widget.controller.feedbackSequence;
      widget.controller.addListener(_onControllerChanged);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  void _onControllerChanged() {
    final seq = widget.controller.feedbackSequence;
    if (seq != _lastFeedbackSeq) {
      _lastFeedbackSeq = seq;
      final fb = widget.controller.currentFeedback;
      if (fb != null) {
        if (fb.isCorrect) {
          HapticFeedback.lightImpact();
        } else {
          HapticFeedback.heavyImpact();
        }
      }
    }
  }

  Future<void> _handleCloseRequested() async {
    final ctrl = widget.controller;
    if (ctrl.phase == SessionPhase.summary || ctrl.submittedCount == 0) {
      if (mounted) Navigator.of(context).pop();
      return;
    }
    final shouldLeave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Leave Lesson?'),
        content: const Text(
          'Your progress in this unfinished session will not be saved.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep Going'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Leave'),
          ),
        ],
      ),
    );
    if (shouldLeave == true && mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isCurrent = ModalRoute.of(context)?.isCurrent ?? true;
    final ctrl = widget.controller;

    final shortcuts = isCurrent
        ? <ShortcutActivator, VoidCallback>{
            const SingleActivator(LogicalKeyboardKey.space): () =>
                ctrl.playCurrentPrompt(),
            const SingleActivator(LogicalKeyboardKey.enter): () =>
                ctrl.handleEnterKey(),
            const SingleActivator(LogicalKeyboardKey.numpadEnter): () =>
                ctrl.handleEnterKey(),
            const SingleActivator(LogicalKeyboardKey.escape): () =>
                _handleCloseRequested(),
          }
        : const <ShortcutActivator, VoidCallback>{};

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _handleCloseRequested();
        }
      },
      child: CallbackShortcuts(
        bindings: shortcuts,
        child: Focus(
          autofocus: true,
          child: ListenableBuilder(
            listenable: ctrl,
            builder: (context, _) {
              final spec = ctrl.lessonSpec;
              final titleText = ctrl.isDailyReview
                  ? DailyReviewSpec.title
                  : (spec?.isCumulativeReview == true
                        ? spec!.title
                        : 'Lesson ${spec?.numberLabel ?? ''}');
              final showNotesButton =
                  !ctrl.isLoading &&
                  spec != null &&
                  spec.introSummary.isNotEmpty &&
                  (ctrl.phase == SessionPhase.warmup ||
                      ctrl.phase == SessionPhase.trial ||
                      ctrl.phase == SessionPhase.feedback);

              return Scaffold(
                appBar: AppBar(
                  automaticallyImplyLeading: false,
                  leading: IconButton(
                    tooltip: 'Close',
                    onPressed: _handleCloseRequested,
                    icon: const Icon(Icons.close),
                  ),
                  title: Text(
                    titleText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  actions: [
                    if (showNotesButton)
                      IconButton(
                        tooltip: 'Lesson notes',
                        onPressed: () =>
                            _showLessonNotesSheet(context, ctrl, spec),
                        icon: const Icon(Icons.info_outline),
                      ),
                  ],
                ),
                body: SafeArea(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 540),
                      child: ctrl.isLoading
                          ? const Center(child: CircularProgressIndicator())
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (ctrl.phase == SessionPhase.warmup ||
                                    ctrl.phase == SessionPhase.trial ||
                                    ctrl.phase == SessionPhase.feedback)
                                  _LessonProgressStrip(controller: ctrl),
                                Expanded(
                                  child: _buildMainBody(context, ctrl),
                                ),
                              ],
                            ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Future<void> _showLessonNotesSheet(
    BuildContext context,
    LessonSessionController controller,
    LessonSpec spec,
  ) async {
    await controller.stopAudio();
    if (!context.mounted) return;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.75;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetCtx) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      spec.isCumulativeReview
                          ? spec.title
                          : 'Lesson ${spec.numberLabel} · ${spec.title}',
                      style: Theme.of(sheetCtx).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close notes',
                    onPressed: () => Navigator.of(sheetCtx).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                spec.introSummary,
                style: Theme.of(sheetCtx).textTheme.bodyMedium,
              ),
              if (spec.phoneticsNote != null) ...[
                const SizedBox(height: 12),
                Text(
                  'Phonetics',
                  style: Theme.of(sheetCtx).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  spec.phoneticsNote!,
                  style: Theme.of(sheetCtx).textTheme.bodyMedium,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMainBody(
    BuildContext context,
    LessonSessionController ctrl,
  ) {
    switch (ctrl.phase) {
      case SessionPhase.hearAndCompare:
        return _HearAndCompareView(controller: ctrl);
      case SessionPhase.summary:
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 16),
          child: _SummaryView(
            controller: ctrl,
            onRetryLesson: widget.onRetryLesson,
            onOpenNextLesson: widget.onOpenNextLesson,
            onReviewMore: widget.onReviewMore,
            onBackToPath: () => Navigator.of(context).pop(),
          ),
        );
      case SessionPhase.warmup:
      case SessionPhase.trial:
      case SessionPhase.feedback:
        final trial = ctrl.currentTrial;
        if (trial == null) return const SizedBox.shrink();
        final fb = ctrl.phase == SessionPhase.feedback
            ? ctrl.currentFeedback
            : null;
        switch (trial.format) {
          case ExerciseFormat.choiceCards:
            return ChoiceCardsExerciseView(
              key: ValueKey(trial.trialId),
              trial: trial,
              feedback: fb,
              displayedChoiceValue: ctrl.displayedFeedbackChoiceValue,
              activePlayingChoiceValue: ctrl.activePlayingChoiceValue,
              isAdvancing: ctrl.isAdvancing,
              audioError: ctrl.audioError,
              onReplayPrompt: ctrl.playCurrentPrompt,
              onReplayDisplayed: ctrl.replayDisplayedChoice,
              onSelectChoice: ctrl.submitChoice,
              onRetapChoice: ctrl.retapChoice,
              onNext: ctrl.advanceAfterFeedback,
            );
          case ExerciseFormat.sameDifferent:
            return SameDifferentExerciseView(
              key: ValueKey(trial.trialId),
              trial: trial,
              feedback: fb,
              activePairClipIndex: ctrl.activePairClipIndex,
              canSubmit: ctrl.canSubmitSameDifferent,
              isAdvancing: ctrl.isAdvancing,
              audioError: ctrl.audioError,
              onPlayPair: ctrl.playPair,
              onPlayClip: ctrl.playWarmupClip,
              onSubmit: (pickedSame) =>
                  ctrl.submitSameDifferent(pickedSame: pickedSame),
              onNext: ctrl.advanceAfterFeedback,
            );
          case ExerciseFormat.slotAssembly:
            if (ctrl.phase == SessionPhase.feedback &&
                fb?.gradingResult != null) {
              return SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    PracticeSlotsBar(
                      draft: ctrl.draft,
                      activeStep: null,
                      result: fb!.gradingResult,
                      lockedSteps: ctrl.lockedSteps,
                      onSelectStep: (_) {},
                    ),
                    const SizedBox(height: 8),
                    _FeedbackMotionWrapper(
                      sequence: ctrl.feedbackSequence,
                      isCorrect: fb.isCorrect,
                      child: FeedbackToneWheelPanel(
                        result: fb.gradingResult!,
                        activeClipIndex: ctrl.activeFeedbackClipIndex,
                        onPlayTarget: () =>
                            ctrl.playComparisonClip(fb.target, 0),
                        onPlayGuess: () {
                          if (fb.guessedEntry != null) {
                            ctrl.playComparisonClip(fb.guessedEntry!, 1);
                          }
                        },
                        onPlayToneEntry: ctrl.playEntry,
                        onNext: ctrl.advanceAfterFeedback,
                      ),
                    ),
                  ],
                ),
              );
            }
            return Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
              child: _SlotAssemblyTrial(controller: ctrl, trial: trial),
            );
          case ExerciseFormat.hearAndCompare:
            return _HearAndCompareView(controller: ctrl);
        }
    }
  }
}

class _LessonProgressStrip extends StatelessWidget {
  const _LessonProgressStrip({required this.controller});

  final LessonSessionController controller;

  @override
  Widget build(BuildContext context) {
    final session = controller.session;
    if (session == null) return const SizedBox.shrink();

    final String stepText;
    final fb = controller.currentFeedback;
    if (controller.phase == SessionPhase.warmup ||
        (fb != null && fb.isWarmup)) {
      stepText = 'Warmup ${session.warmupIndex + 1}/${session.warmupTotal}';
    } else {
      stepText = '${session.gradedIndex + 1}/${session.gradedTotal}';
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
      child: Row(
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                minHeight: 6,
                value: controller.progressFraction,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Text(
            stepText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _HearAndCompareView extends StatelessWidget {
  const _HearAndCompareView({required this.controller});

  final LessonSessionController controller;

  @override
  Widget build(BuildContext context) {
    final spec = controller.lessonSpec;
    final cards = controller.session?.hearAndCompareCards ?? const [];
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
                if (spec != null) ...[
                  Card(
                    color: scheme.surfaceContainerLow,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            spec.hearAndCompareIntro ?? spec.introSummary,
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                          if (spec.phoneticsNote != null) ...[
                            const SizedBox(height: 4),
                            ExpansionTile(
                              title: Text(
                                'Phonetics',
                                style: Theme.of(context)
                                    .textTheme
                                    .bodyMedium
                                    ?.copyWith(
                                      fontWeight: FontWeight.w600,
                                      color: scheme.onSurfaceVariant,
                                    ),
                              ),
                              initiallyExpanded: false,
                              dense: true,
                              tilePadding: EdgeInsets.zero,
                              childrenPadding: const EdgeInsets.only(bottom: 8),
                              shape: const Border(),
                              collapsedShape: const Border(),
                              children: [
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    spec.phoneticsNote!,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium,
                                  ),
                                ),
                              ],
                            ),
                          ] else
                            const SizedBox(height: 6),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                if (controller.audioError != null && cards.isNotEmpty) ...[
                  AudioErrorBanner(
                    message: controller.audioError!,
                    onRetry: () {
                      final idx =
                          (controller.activeIntroCardIndex ?? 0).clamp(
                            0,
                            cards.length - 1,
                          );
                      controller.playHearAndCompareCard(
                        idx,
                        cards[idx].entry,
                      );
                    },
                  ),
                  const SizedBox(height: 8),
                ],
                for (var i = 0; i < cards.length; i++) ...[
                  if (i > 0) const SizedBox(height: 8),
                  _HearCompareTile(
                    card: cards[i],
                    active: controller.activeIntroCardIndex == i,
                    onTap: () =>
                        controller.playHearAndCompareCard(i, cards[i].entry),
                  ),
                ],
              ],
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 46),
              child: FilledButton(
                onPressed: controller.startPracticeFromIntro,
                child: const Text('Start Practice'),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _HearCompareTile extends StatelessWidget {
  const _HearCompareTile({
    required this.card,
    required this.active,
    required this.onTap,
  });

  final ResolvedHearAndCompareCard card;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final item = card.item;
    return Material(
      color: active
          ? scheme.primaryContainer.withValues(alpha: 0.5)
          : scheme.surface,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            border: Border.all(
              color: active ? scheme.primary : scheme.outlineVariant,
              width: active ? 1.8 : 1.2,
            ),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Icon(Icons.volume_up_outlined, color: scheme.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.label,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${item.hint}  (${card.entry.syllable})',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (item.tone != null) ...[
                const SizedBox(width: 8),
                PitchContourBox(
                  tone: item.tone!,
                  isCheckedTone: item.isCheckedTone,
                  width: 44,
                  height: 26,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SlotAssemblyTrial extends StatelessWidget {
  const _SlotAssemblyTrial({required this.controller, required this.trial});

  final LessonSessionController controller;
  final LessonTrial trial;

  @override
  Widget build(BuildContext context) {
    final mask = trial.slotMask ?? const SlotMask();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (controller.audioError != null) ...[
          AudioErrorBanner(
            message: controller.audioError!,
            onRetry: controller.playCurrentPrompt,
          ),
          const SizedBox(height: 6),
        ],
        Text(
          trial.promptText,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 6),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: FilledButton.tonalIcon(
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                ),
                onPressed: controller.playCurrentPrompt,
                icon: const Icon(Icons.volume_up, size: 18),
                label: const Text('Replay'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: PracticeSlotsBar(
                draft: controller.draft,
                activeStep: controller.activeStep,
                result: null,
                lockedSteps: controller.lockedSteps,
                onSelectStep: controller.setActiveStep,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Expanded(
          child: PracticeStepKeyboard(
            activeStep: controller.activeStep,
            draft: controller.draft,
            selectedEnding: controller.selectedEnding,
            isGuided: mask.isGuided,
            allowedStarts: controller.allowedStarts(),
            allowedEndings: controller.allowedEndings(),
            allowedTones: controller.allowedTones(),
            onSelectStart: controller.selectStart,
            onSelectEnding: controller.selectEnding,
            onSelectTone: controller.selectToneAndSubmit,
          ),
        ),
      ],
    );
  }
}

class _FeedbackMotionWrapper extends StatelessWidget {
  const _FeedbackMotionWrapper({
    required this.sequence,
    required this.isCorrect,
    required this.child,
  });

  final int sequence;
  final bool isCorrect;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      key: ValueKey('fb_${sequence}_$isCorrect'),
      tween: Tween(begin: 0.0, end: 1.0),
      duration: Duration(milliseconds: isCorrect ? 160 : 180),
      builder: (context, t, body) {
        if (isCorrect) {
          final scale = 0.97 + (0.03 * t);
          return Transform.scale(scale: scale, child: body);
        }
        // +/-4 px horizontal shake on miss.
        final dx = math.sin(t * math.pi * 4) * 4.0 * (1.0 - t);
        return Transform.translate(offset: Offset(dx, 0), child: body);
      },
      child: child,
    );
  }
}

class _SummaryView extends StatelessWidget {
  const _SummaryView({
    required this.controller,
    required this.onRetryLesson,
    required this.onOpenNextLesson,
    required this.onReviewMore,
    required this.onBackToPath,
  });

  final LessonSessionController controller;
  final VoidCallback onRetryLesson;
  final void Function(LessonSpec nextLesson)? onOpenNextLesson;
  final VoidCallback? onReviewMore;
  final VoidCallback onBackToPath;

  @override
  Widget build(BuildContext context) {
    final outcome = controller.outcome;
    if (outcome == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;

    if (outcome.isDailyReview) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(Icons.task_alt, size: 44, color: scheme.primary),
              const SizedBox(height: 10),
              Text(
                'Daily Review Complete',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Reviewed ${outcome.reviewedCount} skills  •  '
                '${outcome.advancedSkillCount} advanced, '
                '${outcome.resetSkillCount} scheduled for tomorrow',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              if (outcome.reviewUpdates.isNotEmpty) ...[
                const SizedBox(height: 14),
                for (final u in outcome.reviewUpdates)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(child: Text(u.displayLabel)),
                        Text(
                          u.lapsed
                              ? 'Reset → 1d'
                              : 'Next in ${u.newIntervalDays}d',
                          style: TextStyle(
                            color: u.lapsed ? scheme.error : scheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
              const SizedBox(height: 18),
              if (onReviewMore != null) ...[
                OutlinedButton(
                  onPressed: onReviewMore,
                  child: const Text('Review More'),
                ),
                const SizedBox(height: 8),
              ],
              FilledButton(
                onPressed: onBackToPath,
                child: const Text('Back to Path'),
              ),
            ],
          ),
        ),
      );
    }

    final pct = (outcome.accuracy * 100).round();
    final isReview = controller.lessonSpec?.isCumulativeReview ?? false;
    final nextLesson = outcome.unlockedNextLessonId != null
        ? Curriculum.lessonById(outcome.unlockedNextLessonId!)
        : null;
    final nextTitle = nextLesson == null
        ? null
        : (nextLesson.isCumulativeReview
              ? nextLesson.title
              : '${nextLesson.numberLabel} ${nextLesson.title}');
    final nextButtonLabel = nextLesson == null
        ? null
        : (nextLesson.isCumulativeReview
              ? 'Next: ${nextLesson.title}'
              : 'Next: Lesson ${nextLesson.numberLabel}');

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Icon(
              outcome.passed ? Icons.check_circle : Icons.refresh,
              size: 44,
              color: outcome.passed ? scheme.primary : scheme.secondary,
            ),
            const SizedBox(height: 10),
            Text(
              outcome.passed
                  ? (isReview ? 'Review Complete' : 'Lesson Complete')
                  : 'Almost There',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'First-attempt accuracy: $pct% '
              '(${outcome.coreCorrect}/${outcome.coreTotal})',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              outcome.passed
                  ? (nextTitle != null
                        ? 'Next unlocked: $nextTitle'
                        : 'You completed the entire 7-unit course.')
                  : 'Reach 80% on first attempts to unlock the next lesson.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 18),
            if (nextButtonLabel != null && onOpenNextLesson != null) ...[
              FilledButton(
                onPressed: () => onOpenNextLesson!(nextLesson!),
                child: Text(nextButtonLabel),
              ),
              const SizedBox(height: 8),
            ] else if (!outcome.passed) ...[
              FilledButton(
                onPressed: onRetryLesson,
                child: Text(isReview ? 'Retry Review' : 'Retry Lesson'),
              ),
              const SizedBox(height: 8),
            ],
            if (outcome.passed) ...[
              OutlinedButton(
                onPressed: onRetryLesson,
                child: Text(isReview ? 'Retry Review' : 'Retry Lesson'),
              ),
              const SizedBox(height: 8),
            ],
            TextButton(
              onPressed: onBackToPath,
              child: const Text('Back to Path'),
            ),
          ],
        ),
      ),
    );
  }
}
