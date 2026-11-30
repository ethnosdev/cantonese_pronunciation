import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../audio/audio_playback_service.dart';
import '../core/curriculum.dart';
import '../core/guided_constraint_engine.dart';
import '../core/lesson_session.dart';
import '../core/lesson_spec.dart';
import '../core/review_scheduler.dart';
import '../core/syllable_models.dart';
import '../data/audio_bundle_repository.dart';
import '../data/progress_repository.dart';
import '../data/stats_repository.dart';
import '../data/syllable_repository.dart';

/// Coordinates active lesson/Daily Review UI state, audio sequences, and commits.
class LessonSessionController extends ChangeNotifier {
  LessonSessionController({
    required SyllableRepository syllableRepository,
    required AudioBundleRepository bundleRepository,
    required StatsRepository statsRepository,
    required ProgressRepository progressRepository,
    required this.audioService,
    this.lessonSpec,
    Random? random,
    DateTime Function()? clock,
  }) : _syllableRepo = syllableRepository,
       _bundleRepo = bundleRepository,
       _statsRepo = statsRepository,
       _progressRepo = progressRepository,
       _random = random ?? Random(),
       _clock = clock ?? (() => DateTime.now().toUtc());

  final SyllableRepository _syllableRepo;
  final AudioBundleRepository _bundleRepo;
  final StatsRepository _statsRepo;
  final ProgressRepository _progressRepo;
  final AudioPlaybackService audioService;
  final LessonSpec? lessonSpec;
  final Random? _random;
  final DateTime Function()? _clock;

  LessonSession? _session;
  GuidedConstraintEngine _constraintEngine = GuidedConstraintEngine(const []);
  DraftInputState _draft = const DraftInputState();
  PracticeStep _activeStep = PracticeStep.initial;
  bool _isLoading = true;
  bool _hasPlayedCurrentPair = false;
  bool _heardClipA = false;
  bool _heardClipB = false;

  void _markClipsHeard({required bool a, required bool b}) {
    _heardClipA = _heardClipA || a;
    _heardClipB = _heardClipB || b;
    final unlocked = _heardClipA && _heardClipB;
    if (unlocked != _hasPlayedCurrentPair) {
      _hasPlayedCurrentPair = unlocked;
      notifyListeners();
    }
  }

  int? _activePairClipIndex;
  int? _activeIntroCardIndex;
  int? _activeFeedbackClipIndex;
  String? _activePlayingChoiceValue;
  String? _displayedFeedbackChoiceValue;
  int _playbackToken = 0;
  int _feedbackSequence = 0;
  bool _isAdvancing = false;
  String? _audioError;
  bool _disposed = false;

  bool get isLoading => _isLoading;
  bool get isDailyReview => lessonSpec == null;
  LessonSession? get session => _session;
  DraftInputState get draft => _draft;
  PracticeStep get activeStep => _activeStep;
  String? get selectedEnding =>
      ThreeStepAssemblyHelper.selectedEndingFor(_draft);
  Set<PracticeStep> get lockedSteps {
    final trial = currentTrial;
    if (trial == null || trial.format != ExerciseFormat.slotAssembly) {
      return const {};
    }
    final locked = trial.slotMask?.lockedComponents ?? const {};
    return {
      if (locked.contains(ComponentType.initial)) PracticeStep.initial,
      if (locked.contains(ComponentType.nucleus) ||
          locked.contains(ComponentType.coda))
        PracticeStep.syllableFinal,
      if (locked.contains(ComponentType.tone)) PracticeStep.tone,
    };
  }

  bool get hasPlayedCurrentPair => _hasPlayedCurrentPair;
  int? get activePairClipIndex => _activePairClipIndex;
  int? get activeIntroCardIndex => _activeIntroCardIndex;
  int? get activeFeedbackClipIndex => _activeFeedbackClipIndex;
  String? get activePlayingChoiceValue => _activePlayingChoiceValue;
  String? get displayedFeedbackChoiceValue => _displayedFeedbackChoiceValue;
  bool get isAdvancing => _isAdvancing;
  int get feedbackSequence => _feedbackSequence;
  String? get audioError => _audioError;

  SessionPhase get phase => _session?.phase ?? SessionPhase.trial;
  LessonTrial? get currentTrial => _session?.currentTrial;
  TrialFeedback? get currentFeedback => _session?.currentFeedback;
  SessionOutcome? get outcome => _session?.outcome;
  int get submittedCount => _session?.submittedCount ?? 0;
  double get progressFraction => _session?.progressFraction ?? 0.0;

  bool get canSubmitSameDifferent {
    final trial = currentTrial;
    if (trial == null ||
        trial.format != ExerciseFormat.sameDifferent ||
        phase != SessionPhase.warmup) {
      return false;
    }
    // Same/Different unlock once both clips have been heard (the auto-played
    // pair counts for both).
    return _hasPlayedCurrentPair;
  }

  bool get canSubmitAssembly {
    final trial = currentTrial;
    if (trial == null ||
        trial.format != ExerciseFormat.slotAssembly ||
        phase != SessionPhase.trial) {
      return false;
    }
    final mask = trial.slotMask ?? const SlotMask();
    return ThreeStepAssemblyHelper.canSubmitAssembly(
      draft: _draft,
      engine: _constraintEngine,
      filter: const AllFilter(),
      lockedSteps: lockedSteps,
      isGuided: mask.isGuided,
      preventToneLeaking: _preventToneLeaking(trial),
    );
  }

  Future<void> initialize() async {
    _isLoading = true;
    _audioError = null;
    notifyListeners();

    final catalog = await _syllableRepo.loadAll();
    final scheduler = ReviewScheduler(clock: _clock);

    if (lessonSpec != null) {
      final pool = Curriculum.filterPool(lessonSpec!, catalog);
      _constraintEngine = GuidedConstraintEngine(pool);
      final confusionStats = lessonSpec!.isCumulativeReview
          ? await _statsRepo.loadAllStats()
          : const <ConfusionStat>[];
      _session = LessonSession.startLesson(
        lessonSpec!,
        catalog: catalog,
        confusionStats: confusionStats,
        random: _random,
        scheduler: scheduler,
      );
    } else {
      final due = await _progressRepo.loadDueReviewItems(_clock?.call());
      final hideContours = await _progressRepo
          .shouldHideToneContoursInDailyReview();
      _session = LessonSession.startDailyReview(
        due,
        catalog: catalog,
        hideToneContours: hideContours,
        random: _random,
        scheduler: scheduler,
      );
    }

    _prepareCurrentTurnDraft();
    _isLoading = false;
    if (_disposed) return;
    notifyListeners();

    if ((phase == SessionPhase.warmup || phase == SessionPhase.trial)) {
      unawaited(playCurrentPrompt());
    }
  }

  /// Stops active audio, invalidates pending callbacks, and clears play highlights.
  Future<void> stopAudio() async {
    _playbackToken++;
    _activePairClipIndex = null;
    _activeFeedbackClipIndex = null;
    _activePlayingChoiceValue = null;
    _activeIntroCardIndex = null;
    if (!_disposed) {
      notifyListeners();
    }
    await audioService.stop();
  }

  Future<void> startPracticeFromIntro() async {
    final s = _session;
    if (s == null || s.phase != SessionPhase.hearAndCompare) return;
    _playbackToken++;
    await audioService.stop();
    _activeIntroCardIndex = null;
    s.completeHearAndCompare();
    _prepareCurrentTurnDraft();
    if (_disposed) return;
    notifyListeners();
    if ((s.phase == SessionPhase.warmup || s.phase == SessionPhase.trial)) {
      unawaited(playCurrentPrompt());
    }
  }

  Future<void> playHearAndCompareCard(int index, SyllableEntry entry) async {
    final myToken = ++_playbackToken;
    _audioError = null;
    _activeIntroCardIndex = index;
    notifyListeners();
    try {
      final path = await _bundleRepo.resolveAudioFilePath(entry.path);
      if (_disposed || myToken != _playbackToken) return;
      await audioService.playFile(path);
    } catch (_) {
      if (!_disposed && myToken == _playbackToken) {
        _setAudioError('Could not play audio. Tap card to try again.');
      }
    }
  }

  Future<void> playCurrentPrompt() async {
    if (phase == SessionPhase.feedback) {
      final trial = currentTrial;
      if (trial == null) return;
      switch (trial.format) {
        case ExerciseFormat.choiceCards:
          await replayDisplayedChoice();
        case ExerciseFormat.sameDifferent:
          await playPair();
        case ExerciseFormat.slotAssembly:
          final fb = currentFeedback;
          if (fb != null) {
            await playComparisonClip(fb.target, 0);
          }
        case ExerciseFormat.hearAndCompare:
          break;
      }
      return;
    }
    final trial = currentTrial;
    if (trial == null) return;
    if (trial.format == ExerciseFormat.sameDifferent) {
      await playPair();
      return;
    }
    final myToken = ++_playbackToken;
    _audioError = null;
    notifyListeners();
    try {
      final path = await _bundleRepo.resolveAudioFilePath(trial.target.path);
      if (_disposed || myToken != _playbackToken) return;
      await audioService.playFile(path);
    } catch (_) {
      if (!_disposed && myToken == _playbackToken) {
        _setAudioError('Could not play audio. Tap Replay to try again.');
      }
    }
  }

  Future<void> playPair() async {
    final trial = currentTrial;
    if (trial == null || trial.pairTarget == null) return;
    final myToken = ++_playbackToken;
    _audioError = null;
    _activePairClipIndex = null;
    notifyListeners();
    try {
      await audioService.stop();
      if (_disposed || myToken != _playbackToken) return;
      final pathA = await _bundleRepo.resolveAudioFilePath(trial.target.path);
      final pathB = await _bundleRepo.resolveAudioFilePath(
        trial.pairTarget!.path,
      );
      if (_disposed || myToken != _playbackToken) return;
      await audioService.playSequence(
        [pathA, pathB],
        gap: const Duration(milliseconds: 450),
        onClipStart: (idx) {
          if (_disposed || myToken != _playbackToken) return;
          _activePairClipIndex = idx;
          notifyListeners();
        },
        onClipEnd: (idx) {
          if (_disposed || myToken != _playbackToken) return;
          _activePairClipIndex = null;
          _markClipsHeard(a: idx == 0, b: idx == 1);
          notifyListeners();
        },
      );
      if (!_disposed && myToken == _playbackToken) {
        _markClipsHeard(a: true, b: true);
      }
    } catch (_) {
      if (!_disposed && myToken == _playbackToken) {
        // Do not leave the user stuck behind disabled answer buttons.
        _markClipsHeard(a: true, b: true);
        _setAudioError(
          'Could not play pair audio. Tap Clip A or Clip B to try again.',
        );
      }
    } finally {
      if (!_disposed &&
          myToken == _playbackToken &&
          _activePairClipIndex != null) {
        _activePairClipIndex = null;
        notifyListeners();
      }
    }
  }

  /// Plays one individual warmup clip (`0` = Clip A, `1` = Clip B).
  Future<void> playWarmupClip(int clipIndex) async {
    final trial = currentTrial;
    if (trial == null ||
        trial.pairTarget == null ||
        (clipIndex != 0 && clipIndex != 1)) {
      return;
    }
    final entry = clipIndex == 0 ? trial.target : trial.pairTarget!;
    final myToken = ++_playbackToken;
    _audioError = null;
    _activePairClipIndex = null;
    notifyListeners();
    try {
      await audioService.stop();
      if (_disposed || myToken != _playbackToken) return;
      final path = await _bundleRepo.resolveAudioFilePath(entry.path);
      if (_disposed || myToken != _playbackToken) return;
      await audioService.playSequence(
        [path],
        onClipStart: (_) {
          if (_disposed || myToken != _playbackToken) return;
          _activePairClipIndex = clipIndex;
          notifyListeners();
        },
        onClipEnd: (_) {
          if (_disposed || myToken != _playbackToken) return;
          _activePairClipIndex = null;
          notifyListeners();
        },
      );
      if (!_disposed && myToken == _playbackToken) {
        _markClipsHeard(a: clipIndex == 0, b: clipIndex == 1);
      }
    } catch (_) {
      if (!_disposed && myToken == _playbackToken) {
        _setAudioError('Could not play audio clip.');
      }
    } finally {
      if (!_disposed &&
          myToken == _playbackToken &&
          _activePairClipIndex != null) {
        _activePairClipIndex = null;
        notifyListeners();
      }
    }
  }

  /// Retaps an attested ChoiceCards option after answering to compare its audio.
  Future<void> retapChoice(ChoiceOption option) async {
    final entry = option.syllableEntry;
    if (entry == null) return;
    await _playChoiceEntry(value: option.value, entry: entry);
  }

  /// Replays the currently displayed ChoiceCards syllable (or target fallback).
  Future<void> replayDisplayedChoice() async {
    final trial = currentTrial;
    if (trial == null) return;
    ChoiceOption? match;
    if (_displayedFeedbackChoiceValue != null) {
      for (final c in trial.choices) {
        if (c.value == _displayedFeedbackChoiceValue) {
          match = c;
          break;
        }
      }
    }
    if (match?.syllableEntry != null) {
      await _playChoiceEntry(value: match!.value, entry: match.syllableEntry!);
      return;
    }
    final fallbackVal =
        currentFeedback?.expectedChoice?.value ?? trial.expectedChoiceValue;
    await _playChoiceEntry(value: fallbackVal, entry: trial.target);
  }

  Future<void> _playChoiceEntry({
    required String value,
    required SyllableEntry entry,
  }) async {
    final myToken = ++_playbackToken;
    _audioError = null;
    _displayedFeedbackChoiceValue = value;
    _activePlayingChoiceValue = null;
    notifyListeners();
    try {
      await audioService.stop();
      if (_disposed || myToken != _playbackToken) return;
      final path = await _bundleRepo.resolveAudioFilePath(entry.path);
      if (_disposed || myToken != _playbackToken) return;
      await audioService.playSequence(
        [path],
        onClipStart: (_) {
          if (_disposed || myToken != _playbackToken) return;
          _activePlayingChoiceValue = value;
          notifyListeners();
        },
        onClipEnd: (_) {
          if (_disposed || myToken != _playbackToken) return;
          _activePlayingChoiceValue = null;
          notifyListeners();
        },
      );
    } catch (_) {
      if (!_disposed && myToken == _playbackToken) {
        _setAudioError('Could not play audio clip.');
      }
    } finally {
      if (!_disposed &&
          myToken == _playbackToken &&
          _activePlayingChoiceValue != null) {
        _activePlayingChoiceValue = null;
        notifyListeners();
      }
    }
  }

  Future<void> playEntry(SyllableEntry entry) async {
    final myToken = ++_playbackToken;
    _audioError = null;
    if (_activeFeedbackClipIndex != null) {
      _activeFeedbackClipIndex = null;
      notifyListeners();
    }
    try {
      final path = await _bundleRepo.resolveAudioFilePath(entry.path);
      if (_disposed || myToken != _playbackToken) return;
      await audioService.playFile(path);
    } catch (_) {
      if (!_disposed && myToken == _playbackToken) {
        _setAudioError('Could not play audio clip.');
      }
    }
  }

  /// Plays one feedback comparison entry (`0` Target, `1` Your Guess) with highlight state.
  Future<void> playComparisonClip(SyllableEntry entry, int clipIndex) async {
    _audioError = null;
    final myToken = ++_playbackToken;
    try {
      final path = await _bundleRepo.resolveAudioFilePath(entry.path);
      if (_disposed || myToken != _playbackToken) return;
      await audioService.playSequence(
        [path],
        onClipStart: (_) {
          if (_disposed || myToken != _playbackToken) return;
          _activeFeedbackClipIndex = clipIndex;
          notifyListeners();
        },
        onClipEnd: (_) {
          if (_disposed || myToken != _playbackToken) return;
          _activeFeedbackClipIndex = null;
          notifyListeners();
        },
      );
    } catch (_) {
      if (!_disposed && myToken == _playbackToken) {
        _setAudioError('Could not play audio clip.');
      }
    } finally {
      if (!_disposed &&
          myToken == _playbackToken &&
          _activeFeedbackClipIndex != null) {
        _activeFeedbackClipIndex = null;
        notifyListeners();
      }
    }
  }

  Future<void> submitSameDifferent({required bool pickedSame}) async {
    final s = _session;
    if (s == null || s.phase != SessionPhase.warmup) return;
    final myToken = ++_playbackToken;
    _audioError = null;
    _activePairClipIndex = null;
    final fb = s.submitSameDifferent(pickedSame: pickedSame);
    _feedbackSequence++;
    notifyListeners();
    await _playFeedbackAudio(fb, myToken);
  }

  Future<void> submitChoice(ChoiceOption option) async {
    final s = _session;
    if (s == null || s.phase != SessionPhase.trial) return;
    final myToken = ++_playbackToken;
    _audioError = null;
    final fb = s.submitChoice(option);
    _feedbackSequence++;
    if (fb.gradingResult == null) {
      // A wrong guess shows first (red) and is replaced by the correct answer
      // once its clip starts; a correct guess shows the answer directly.
      _displayedFeedbackChoiceValue = fb.isCorrect
          ? (fb.expectedChoice?.value ?? currentTrial?.expectedChoiceValue)
          : (fb.selectedChoice?.value ??
                fb.expectedChoice?.value ??
                currentTrial?.expectedChoiceValue);
      _activePlayingChoiceValue = null;
    }
    notifyListeners();
    await _playFeedbackAudio(fb, myToken);
  }

  Future<void> submitAssembly() async {
    final s = _session;
    if (s == null || !canSubmitAssembly) return;
    final myToken = ++_playbackToken;
    _audioError = null;
    final fb = s.submitAssembly(_draft);
    _feedbackSequence++;
    notifyListeners();
    await _playFeedbackAudio(fb, myToken);
  }

  Future<void> advanceAfterFeedback() async {
    final s = _session;
    if (s == null || s.phase != SessionPhase.feedback || _isAdvancing) return;
    _isAdvancing = true;
    final myToken = ++_playbackToken;
    _audioError = null;
    _activePairClipIndex = null;
    _activeFeedbackClipIndex = null;
    _activePlayingChoiceValue = null;
    _displayedFeedbackChoiceValue = null;
    notifyListeners();

    try {
      await audioService.stop();
      await audioService.clearTurnSources();
      if (_disposed || myToken != _playbackToken) return;

      s.advanceAfterFeedback();
      if (s.phase == SessionPhase.summary) {
        await _commitCompletion(s);
      } else {
        _prepareCurrentTurnDraft();
      }
    } finally {
      _isAdvancing = false;
    }

    if (_disposed || myToken != _playbackToken) return;
    notifyListeners();

    if ((s.phase == SessionPhase.warmup || s.phase == SessionPhase.trial)) {
      unawaited(playCurrentPrompt());
    }
  }

  Future<void> handleEnterKey() async {
    switch (phase) {
      case SessionPhase.hearAndCompare:
        await startPracticeFromIntro();
      case SessionPhase.trial:
        if (canSubmitAssembly) {
          await submitAssembly();
        }
      case SessionPhase.feedback:
        await advanceAfterFeedback();
      case SessionPhase.warmup:
      case SessionPhase.summary:
        break;
    }
  }

  // ---------------- Unit 7 3-Step Slot Assembly Input ----------------

  Set<String> allowedStarts() {
    final trial = currentTrial;
    if (trial == null ||
        trial.format != ExerciseFormat.slotAssembly ||
        !(trial.slotMask?.isGuided ?? true)) {
      return const {};
    }
    return _constraintEngine.allowedStarts(
      lockedEnding: lockedSteps.contains(PracticeStep.syllableFinal)
          ? selectedEnding
          : null,
    );
  }

  Set<String> allowedEndings() {
    final trial = currentTrial;
    if (trial == null ||
        trial.format != ExerciseFormat.slotAssembly ||
        !(trial.slotMask?.isGuided ?? true)) {
      return const {};
    }
    return _constraintEngine.allowedEndings(
      lockedSteps.contains(PracticeStep.initial) || _draft.initial != null
          ? _draft.initial
          : null,
    );
  }

  Set<int> allowedTones() {
    final trial = currentTrial;
    if (trial == null ||
        trial.format != ExerciseFormat.slotAssembly ||
        !(trial.slotMask?.isGuided ?? true)) {
      return const {1, 2, 3, 4, 5, 6};
    }
    return _constraintEngine.allowedTones(
      _draft,
      const AllFilter(),
      preventToneLeaking: _preventToneLeaking(trial),
    );
  }

  void setActiveStep(PracticeStep step) {
    if (phase != SessionPhase.trial ||
        currentTrial?.format != ExerciseFormat.slotAssembly ||
        lockedSteps.contains(step)) {
      return;
    }
    _activeStep = step;
    notifyListeners();
  }

  void selectStart(String initial) {
    final trial = currentTrial;
    if (phase != SessionPhase.trial ||
        trial == null ||
        trial.format != ExerciseFormat.slotAssembly ||
        lockedSteps.contains(PracticeStep.initial)) {
      return;
    }
    final transition = ThreeStepAssemblyHelper.selectStart(
      draft: _draft,
      currentStep: _activeStep,
      initial: initial,
      engine: _constraintEngine,
      lockedSteps: lockedSteps,
      isGuided: trial.slotMask?.isGuided ?? true,
    );
    _draft = transition.draft;
    _activeStep = transition.nextStep;
    notifyListeners();
  }

  void selectEnding(String finalStr) {
    final trial = currentTrial;
    if (phase != SessionPhase.trial ||
        trial == null ||
        trial.format != ExerciseFormat.slotAssembly ||
        lockedSteps.contains(PracticeStep.syllableFinal)) {
      return;
    }
    final transition = ThreeStepAssemblyHelper.selectEnding(
      draft: _draft,
      currentStep: _activeStep,
      finalStr: finalStr,
      lockedSteps: lockedSteps,
    );
    _draft = transition.draft;
    _activeStep = transition.nextStep;
    notifyListeners();
  }

  Future<void> selectToneAndSubmit(int tone) async {
    final trial = currentTrial;
    if (phase != SessionPhase.trial ||
        trial == null ||
        trial.format != ExerciseFormat.slotAssembly) {
      return;
    }
    final transition = ThreeStepAssemblyHelper.selectToneAndSubmit(
      draft: _draft,
      currentStep: _activeStep,
      tone: tone,
      engine: _constraintEngine,
      filter: const AllFilter(),
      lockedSteps: lockedSteps,
      isGuided: trial.slotMask?.isGuided ?? true,
      preventToneLeaking: _preventToneLeaking(trial),
    );
    _draft = transition.draft;
    _activeStep = transition.nextStep;
    if (transition.shouldSubmit) {
      await submitAssembly();
    } else {
      notifyListeners();
    }
  }

  Future<void> _playFeedbackAudio(TrialFeedback fb, int myToken) async {
    if (fb.isCorrect) {
      await audioService.stop();
      return;
    }
    final expectedVal =
        fb.expectedChoice?.value ?? currentTrial?.expectedChoiceValue;
    try {
      const delay = Duration(milliseconds: 300);
      const gap = Duration(milliseconds: 450);
      if (fb.isWarmup && fb.pairEntry != null) {
        final pathA = await _bundleRepo.resolveAudioFilePath(fb.target.path);
        final pathB = await _bundleRepo.resolveAudioFilePath(
          fb.pairEntry!.path,
        );
        if (_disposed || myToken != _playbackToken) return;
        await audioService.playSequence(
          [pathA, pathB],
          initialDelay: delay,
          gap: gap,
          onClipStart: (idx) {
            if (_disposed || myToken != _playbackToken) return;
            _activePairClipIndex = idx;
            notifyListeners();
          },
          onClipEnd: (_) {
            if (_disposed || myToken != _playbackToken) return;
            _activePairClipIndex = null;
            notifyListeners();
          },
        );
      } else {
        if (fb.gradingResult == null) {
          // Wrong guess: play the guess first (when it has a recording), then
          // the correct answer.
          final selectedVal = fb.selectedChoice?.value;
          final guessEntry = fb.guessedEntry;
          final hasGuessClip =
              guessEntry != null &&
              selectedVal != null &&
              selectedVal != expectedVal &&
              guessEntry.path != fb.target.path;
          final choicePaths = <String>[
            if (hasGuessClip)
              await _bundleRepo.resolveAudioFilePath(guessEntry.path),
            await _bundleRepo.resolveAudioFilePath(fb.target.path),
          ];
          if (_disposed || myToken != _playbackToken) return;
          await audioService.playSequence(
            choicePaths,
            initialDelay: delay,
            gap: gap,
            onClipStart: (idx) {
              if (_disposed || myToken != _playbackToken) return;
              final value = (hasGuessClip && idx == 0)
                  ? selectedVal
                  : expectedVal;
              _displayedFeedbackChoiceValue = value;
              _activePlayingChoiceValue = value;
              notifyListeners();
            },
            onClipEnd: (_) {
              if (_disposed || myToken != _playbackToken) return;
              _activePlayingChoiceValue = null;
              notifyListeners();
            },
          );
        } else {
          final paths = await _resolveComparisonPaths(fb);
          if (_disposed || myToken != _playbackToken) return;
          await audioService.playSequence(
            paths,
            initialDelay: delay,
            gap: gap,
            onClipStart: (idx) {
              if (_disposed || myToken != _playbackToken) return;
              _activeFeedbackClipIndex = idx;
              notifyListeners();
            },
            onClipEnd: (_) {
              if (_disposed || myToken != _playbackToken) return;
              _activeFeedbackClipIndex = null;
              notifyListeners();
            },
          );
        }
      }
    } catch (_) {
      if (!_disposed && myToken == _playbackToken) {
        if (fb.gradingResult == null && !fb.isWarmup) {
          _displayedFeedbackChoiceValue = expectedVal;
          _activePlayingChoiceValue = null;
        }
        _setAudioError('Could not play comparison audio.');
      }
    } finally {
      if (!_disposed && myToken == _playbackToken) {
        var changed = false;
        if (_activePairClipIndex != null) {
          _activePairClipIndex = null;
          changed = true;
        }
        if (_activeFeedbackClipIndex != null) {
          _activeFeedbackClipIndex = null;
          changed = true;
        }
        if (fb.gradingResult == null && !fb.isWarmup) {
          if (_activePlayingChoiceValue != null) {
            _activePlayingChoiceValue = null;
            changed = true;
          }
          if (_displayedFeedbackChoiceValue != expectedVal) {
            _displayedFeedbackChoiceValue = expectedVal;
            changed = true;
          }
        }
        if (changed) {
          notifyListeners();
        }
      }
    }
  }

  Future<List<String>> _resolveComparisonPaths(TrialFeedback fb) async {
    final targetPath = await _bundleRepo.resolveAudioFilePath(fb.target.path);
    final guessEntry = fb.guessedEntry;
    return [
      targetPath,
      if (guessEntry != null && guessEntry.path != fb.target.path)
        await _bundleRepo.resolveAudioFilePath(guessEntry.path),
    ];
  }

  Future<void> _commitCompletion(LessonSession s) async {
    await _statsRepo.recordAttemptBatch(s.pendingStats);
    final now = _clock?.call();
    if (s.isDailyReview) {
      await _progressRepo.applyReviewOutcomes(
        s.buildUpdatedReviewItems(reviewedAt: now),
      );
      return;
    }
    final spec = lessonSpec;
    final res = s.outcome;
    if (spec != null && res != null) {
      await _progressRepo.completeLessonAttempt(
        lessonId: spec.id,
        accuracy: res.accuracy,
        passed: res.passed,
        nextLessonId: res.unlockedNextLessonId,
        skillsToSeed: spec.seedSkills,
        completedAt: now,
      );
    }
  }

  void _prepareCurrentTurnDraft() {
    _hasPlayedCurrentPair = false;
    _heardClipA = false;
    _heardClipB = false;
    _activePairClipIndex = null;
    _activeFeedbackClipIndex = null;
    _activePlayingChoiceValue = null;
    _displayedFeedbackChoiceValue = null;
    final trial = currentTrial;
    if (trial == null || trial.format != ExerciseFormat.slotAssembly) {
      _draft = const DraftInputState();
      _activeStep = PracticeStep.initial;
      return;
    }
    final mask = trial.slotMask ?? const SlotMask();
    _draft = DraftInputState(
      initial: mask.lockedComponents.contains(ComponentType.initial)
          ? trial.target.initial
          : null,
      nucleus: mask.lockedComponents.contains(ComponentType.nucleus)
          ? trial.target.nucleus
          : null,
      coda: mask.lockedComponents.contains(ComponentType.coda)
          ? trial.target.coda
          : null,
      tone: mask.lockedComponents.contains(ComponentType.tone)
          ? trial.target.tone
          : null,
    );
    _activeStep = ThreeStepAssemblyHelper.firstUnlockedStep(lockedSteps);
  }

  bool _preventToneLeaking(LessonTrial trial) {
    // Keep all 6 tones enabled in Guided assembly `u7_l1..l3`.
    return trial.sourceLessonId != 'u7_l4_open_42_keys';
  }

  void _setAudioError(String message) {
    if (_disposed) return;
    _audioError = message;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(audioService.stop());
    unawaited(audioService.clearTurnSources());
    super.dispose();
  }
}
