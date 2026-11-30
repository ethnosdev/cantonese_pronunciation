import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:cantonese_pronunciation/audio/audio_playback_service.dart';
import 'package:cantonese_pronunciation/core/curriculum.dart';
import 'package:cantonese_pronunciation/core/lesson_spec.dart';
import 'package:cantonese_pronunciation/core/syllable_models.dart';
import 'package:cantonese_pronunciation/data/audio_bundle_repository.dart';
import 'package:cantonese_pronunciation/data/database_helper.dart';
import 'package:cantonese_pronunciation/data/progress_repository.dart';
import 'package:cantonese_pronunciation/data/stats_repository.dart';
import 'package:cantonese_pronunciation/data/syllable_repository.dart';
import 'package:cantonese_pronunciation/state/lesson_session_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _ControlledAudioService implements AudioPlaybackService {
  @override
  void Function(String path, Object error)? onPlaybackError;

  final List<String> playedPaths = [];
  int stopCalls = 0;
  int clearCalls = 0;

  Completer<void>? stopGate;
  Completer<void>? delayDone;
  Completer<void>? clipDone;
  Completer<void>? gapDone;

  int _seqToken = 0;

  @override
  Future<void> init() async {}

  @override
  Future<void> dispose() async {}

  @override
  Future<void> stop() async {
    stopCalls++;
    _seqToken++;
    if (delayDone != null && !delayDone!.isCompleted) delayDone!.complete();
    if (clipDone != null && !clipDone!.isCompleted) clipDone!.complete();
    if (gapDone != null && !gapDone!.isCompleted) gapDone!.complete();
    if (stopGate != null) {
      await stopGate!.future;
    }
  }

  @override
  Future<void> clearTurnSources() async {
    clearCalls++;
  }

  @override
  Future<void> playFile(String absolutePath) async {
    playedPaths.add(absolutePath);
  }

  @override
  Future<void> playSequence(
    List<String> paths, {
    Duration initialDelay = Duration.zero,
    Duration gap = const Duration(milliseconds: 450),
    void Function(int index)? onClipStart,
    void Function(int index)? onClipEnd,
  }) async {
    final mySeq = ++_seqToken;
    if (initialDelay > Duration.zero) {
      final c = Completer<void>();
      delayDone = c;
      await c.future;
      if (mySeq != _seqToken) return;
    }
    for (var i = 0; i < paths.length; i++) {
      if (mySeq != _seqToken) return;
      onClipStart?.call(i);
      playedPaths.add(paths[i]);
      final c = Completer<void>();
      clipDone = c;
      await c.future;
      if (mySeq != _seqToken) return;
      onClipEnd?.call(i);
      if (i + 1 < paths.length && gap > Duration.zero) {
        final g = Completer<void>();
        gapDone = g;
        await g.future;
        if (mySeq != _seqToken) return;
      }
    }
  }
}

class _DelayedBundleRepo extends AudioBundleRepository {
  _DelayedBundleRepo({
    required super.syllableRepository,
    required super.databaseHelper,
    required Directory rootDir,
  }) : _rootDir = rootDir,
       super(supportDirProvider: () async => rootDir);

  final Directory _rootDir;
  Completer<void>? nextResolveGate;

  @override
  Future<String> resolveAudioFilePath(String relativePath) async {
    if (nextResolveGate != null) {
      final gate = nextResolveGate!;
      nextResolveGate = null;
      await gate.future;
    }
    final file = File('${_rootDir.path}/audio_bundle/$relativePath');
    if (!file.existsSync()) {
      file.parent.createSync(recursive: true);
      file.writeAsBytesSync(const [0]);
    }
    return file.path;
  }
}

Future<void> _pumpUntil(bool Function() condition) async {
  for (var i = 0; i < 60 && !condition(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
}

List<SyllableEntry> _catalog() {
  final list = <SyllableEntry>[];
  void add(String i, String n, String c, List<int> tones) {
    for (final t in tones) {
      final syl = '$i$n$c$t';
      list.add(
        SyllableEntry(
          syllable: syl,
          path: '$n/$t/$syl.opus',
          initial: i,
          nucleus: n,
          coda: c,
          tone: t,
          initialGroup: 0,
          priority: 0,
        ),
      );
    }
  }

  for (final base in const ['baa', 'daa', 'saa']) {
    add(base[0], base.substring(1), '', [1, 2, 3, 4, 5, 6]);
  }
  add('b', 'aa', 'k', [1, 3, 6]);
  add('', '', 'm', [4]);
  add('', '', 'ng', [4]);
  return list;
}

void main() {
  sqfliteFfiInit();

  late Directory tempDir;
  late DatabaseHelper dbHelper;
  late SyllableRepository syllableRepo;
  late _DelayedBundleRepo bundleRepo;
  late StatsRepository statsRepo;
  late ProgressRepository progressRepo;
  late _ControlledAudioService audio;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('ctrl_test_');
    dbHelper = DatabaseHelper(
      factory: databaseFactoryFfiNoIsolate,
      supportDirProvider: () async => tempDir,
    );
    syllableRepo = SyllableRepository(dbHelper);
    await syllableRepo.replaceAllFromEntries(_catalog());
    bundleRepo = _DelayedBundleRepo(
      syllableRepository: syllableRepo,
      databaseHelper: dbHelper,
      rootDir: tempDir,
    );
    statsRepo = StatsRepository(dbHelper);
    progressRepo = ProgressRepository(dbHelper);
    await progressRepo.ensureLesson1Unlocked();
    audio = _ControlledAudioService();
  });

  tearDown(() async {
    await dbHelper.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  LessonSessionController makeController(String lessonId) {
    return LessonSessionController(
      syllableRepository: syllableRepo,
      bundleRepository: bundleRepo,
      statsRepository: statsRepo,
      progressRepository: progressRepo,
      audioService: audio,
      lessonSpec: Curriculum.lessonById(lessonId)!,
      random: Random(1),
    );
  }

  Future<void> advanceToTrial(LessonSessionController ctrl) async {
    if (ctrl.phase == SessionPhase.hearAndCompare) {
      await ctrl.startPracticeFromIntro();
    }
    while (ctrl.phase == SessionPhase.warmup) {
      await _pumpUntil(() => audio.clipDone != null);
      audio.clipDone!.complete();
      await _pumpUntil(() => audio.gapDone != null);
      audio.clipDone = null;
      audio.gapDone!.complete();
      await _pumpUntil(() => audio.clipDone != null);
      audio.clipDone!.complete();
      await _pumpUntil(() => ctrl.canSubmitSameDifferent);
      await ctrl.submitSameDifferent(pickedSame: ctrl.currentTrial!.isSamePair!);
      await ctrl.advanceAfterFeedback();
    }
  }

  test('ChoiceCards wrong answer syncs Target -> Guess -> Target and retap cancels mid-delay', () async {
    final ctrl = makeController('u1_l4_four_tone_check');
    addTearDown(ctrl.dispose);
    await ctrl.initialize();
    expect(ctrl.phase, SessionPhase.trial);

    final trial = ctrl.currentTrial!;
    final expectedVal = trial.expectedChoiceValue;
    final wrongChoice = trial.choices.firstWhere((c) => c.value != expectedVal);
    final thirdChoice = trial.choices.firstWhere(
      (c) => c.value != expectedVal && c.value != wrongChoice.value,
    );

    final submitFuture = ctrl.submitChoice(wrongChoice);
    await _pumpUntil(() => audio.delayDone != null);
    expect(ctrl.phase, SessionPhase.feedback);
    expect(ctrl.displayedFeedbackChoiceValue, wrongChoice.value);
    expect(ctrl.activePlayingChoiceValue, isNull);

    // Complete 300ms delay -> clip 0 (wrong guess) active.
    audio.clipDone = null;
    audio.delayDone!.complete();
    await _pumpUntil(() => audio.clipDone != null);
    expect(ctrl.displayedFeedbackChoiceValue, wrongChoice.value);
    expect(ctrl.activePlayingChoiceValue, wrongChoice.value);
    expect(ctrl.activeFeedbackClipIndex, isNull);

    // End clip 0 -> 450ms gap clears active playing while header remains stable.
    audio.gapDone = null;
    audio.clipDone!.complete();
    await _pumpUntil(() => audio.gapDone != null);
    expect(ctrl.activePlayingChoiceValue, isNull);
    expect(ctrl.displayedFeedbackChoiceValue, wrongChoice.value);

    // End gap -> clip 1 (correct answer) active.
    audio.clipDone = null;
    audio.gapDone!.complete();
    await _pumpUntil(() => audio.clipDone != null);
    expect(ctrl.displayedFeedbackChoiceValue, expectedVal);
    expect(ctrl.activePlayingChoiceValue, expectedVal);

    // End clip 1 -> auto-play settles back to expected target.
    audio.clipDone!.complete();
    await submitFuture;
    expect(ctrl.displayedFeedbackChoiceValue, expectedVal);
    expect(ctrl.activePlayingChoiceValue, isNull);

    // Retap 3rd choice -> header updates and stays on 3rd choice after finish.
    audio.clipDone = null;
    final retapFuture = ctrl.retapChoice(thirdChoice);
    await _pumpUntil(() => audio.clipDone != null);
    expect(ctrl.displayedFeedbackChoiceValue, thirdChoice.value);
    expect(ctrl.activePlayingChoiceValue, thirdChoice.value);
    audio.clipDone!.complete();
    await retapFuture;
    expect(ctrl.displayedFeedbackChoiceValue, thirdChoice.value);
    expect(ctrl.activePlayingChoiceValue, isNull);

    // Space / playCurrentPrompt in ChoiceCards feedback replays displayed choice.
    final playsBefore = audio.playedPaths.length;
    audio.clipDone = null;
    final replayFuture = ctrl.playCurrentPrompt();
    await _pumpUntil(() => audio.clipDone != null);
    expect(ctrl.activePlayingChoiceValue, thirdChoice.value);
    audio.clipDone!.complete();
    await replayFuture;
    expect(audio.playedPaths.length, playsBefore + 1);
  });

  test('in-flight prompt resolution is cancelled by correct submitChoice and stopAudio', () async {
    final ctrl = makeController('u1_l4_four_tone_check');
    addTearDown(ctrl.dispose);
    await ctrl.initialize();

    final gate = Completer<void>();
    bundleRepo.nextResolveGate = gate;
    final promptFuture = ctrl.playCurrentPrompt();
    await Future<void>.delayed(Duration.zero);
    final playsBefore = audio.playedPaths.length;

    // Submit correct answer while path resolution is still pending.
    final correctChoice = ctrl.currentTrial!.choices.firstWhere(
      (c) => c.value == ctrl.currentTrial!.expectedChoiceValue,
    );
    await ctrl.submitChoice(correctChoice);
    gate.complete();
    await promptFuture;

    expect(audio.playedPaths.length, playsBefore);
    expect(ctrl.displayedFeedbackChoiceValue, correctChoice.value);

    // Retap fails/aborts during slow resolution -> superseded error ignored after stopAudio.
    final gate2 = Completer<void>();
    bundleRepo.nextResolveGate = gate2;
    final wrongChoice = ctrl.currentTrial!.choices.firstWhere(
      (c) => c.value != ctrl.currentTrial!.expectedChoiceValue,
    );
    final retapFuture = ctrl.retapChoice(wrongChoice);
    await Future<void>.delayed(Duration.zero);
    await ctrl.stopAudio();
    gate2.complete();
    await retapFuture;
    expect(ctrl.activePlayingChoiceValue, isNull);
    expect(ctrl.audioError, isNull);
  });

  test('SameDifferent auto-plays pair, unlocks answers on Clip B completion or manual clips, and supports playWarmupClip', () async {
    final ctrl = makeController('u1_l1_high_vs_low');
    addTearDown(ctrl.dispose);
    await ctrl.initialize();
    audio.clipDone = null;
    audio.gapDone = null;
    await ctrl.startPracticeFromIntro();
    expect(ctrl.phase, SessionPhase.warmup);
    expect(ctrl.canSubmitSameDifferent, isFalse);

    // Auto-played pair keeps Same/Different disabled during Clip A, gap, and Clip B,
    // unlocking as soon as Clip B finishes.
    await _pumpUntil(() => audio.clipDone != null);
    expect(ctrl.activePairClipIndex, 0);
    expect(ctrl.canSubmitSameDifferent, isFalse);
    audio.clipDone!.complete();
    await _pumpUntil(() => audio.gapDone != null);
    expect(ctrl.canSubmitSameDifferent, isFalse);
    audio.clipDone = null;
    audio.gapDone!.complete();
    await _pumpUntil(() => audio.clipDone != null);
    expect(ctrl.activePairClipIndex, 1);
    expect(ctrl.canSubmitSameDifferent, isFalse);
    audio.clipDone!.complete();
    await _pumpUntil(() => ctrl.canSubmitSameDifferent);
    expect(ctrl.activePairClipIndex, isNull);
    expect(ctrl.canSubmitSameDifferent, isTrue);

    // Submit wrong -> triggers warmup feedback Clip A -> Clip B; interrupting with Clip B cancels.
    final isSame = ctrl.currentTrial!.isSamePair!;
    audio.delayDone = null;
    final wrongWarmupFuture = ctrl.submitSameDifferent(pickedSame: !isSame);
    await _pumpUntil(() => audio.delayDone != null);
    expect(ctrl.phase, SessionPhase.feedback);
    expect(ctrl.canSubmitSameDifferent, isFalse);

    audio.clipDone = null;
    final clipBFuture = ctrl.playWarmupClip(1);
    await _pumpUntil(() => audio.clipDone != null);
    expect(ctrl.activePairClipIndex, 1);
    audio.clipDone!.complete();
    await clipBFuture;
    await wrongWarmupFuture;
    expect(ctrl.activePairClipIndex, isNull);

    // Advancing to next warmup allows unlocking via individual Clip A & Clip B taps too.
    audio.clipDone = null;
    audio.gapDone = null;
    await ctrl.advanceAfterFeedback();
    await _pumpUntil(() => audio.clipDone != null);
    expect(ctrl.phase, SessionPhase.warmup);
    expect(ctrl.canSubmitSameDifferent, isFalse);

    audio.clipDone = null;
    final clipAFuture = ctrl.playWarmupClip(0);
    await _pumpUntil(() => audio.clipDone != null);
    audio.clipDone!.complete();
    await clipAFuture;
    expect(ctrl.canSubmitSameDifferent, isFalse);

    audio.clipDone = null;
    final clipB2Future = ctrl.playWarmupClip(1);
    await _pumpUntil(() => audio.clipDone != null);
    audio.clipDone!.complete();
    await clipB2Future;
    expect(ctrl.canSubmitSameDifferent, isTrue);
  });

  test('u6_l4 unattested distractor ignores retap and keeps header on attested target', () async {
    final ctrl = makeController('u6_l4_syllabic_nasals');
    addTearDown(ctrl.dispose);
    await ctrl.initialize();
    await advanceToTrial(ctrl);
    expect(ctrl.phase, SessionPhase.trial);

    final unattested = ctrl.currentTrial!.choices.firstWhere(
      (c) => c.syllableEntry == null,
    );
    final expectedVal = ctrl.currentTrial!.expectedChoiceValue;
    audio.delayDone = null;
    final submitFuture = ctrl.submitChoice(unattested);
    await _pumpUntil(() => audio.delayDone != null);
    // Unattested guess has no clip: header shows it (red) during the delay,
    // then switches to the attested target once its clip starts.
    expect(ctrl.displayedFeedbackChoiceValue, unattested.value);
    audio.clipDone = null;
    audio.delayDone!.complete();
    await _pumpUntil(() => audio.clipDone != null);
    expect(ctrl.displayedFeedbackChoiceValue, expectedVal);
    audio.clipDone!.complete();
    await submitFuture;
    expect(ctrl.displayedFeedbackChoiceValue, expectedVal);

    final playsBefore = audio.playedPaths.length;
    await ctrl.retapChoice(unattested);
    expect(audio.playedPaths.length, playsBefore);
    expect(ctrl.displayedFeedbackChoiceValue, expectedVal);
  });

  test('advanceAfterFeedback ignores re-entrant calls while stop/clear are awaiting', () async {
    final ctrl = makeController('u1_l4_four_tone_check');
    addTearDown(ctrl.dispose);
    await ctrl.initialize();

    final firstVal = ctrl.currentTrial!.expectedChoiceValue;
    final correctChoice = ctrl.currentTrial!.choices.firstWhere(
      (c) => c.value == firstVal,
    );
    await ctrl.submitChoice(correctChoice);
    expect(ctrl.phase, SessionPhase.feedback);

    final stopGate = Completer<void>();
    audio.stopGate = stopGate;
    final f1 = ctrl.advanceAfterFeedback();
    final f2 = ctrl.advanceAfterFeedback();
    expect(ctrl.isAdvancing, isTrue);
    expect(ctrl.submittedCount, 1);
    stopGate.complete();
    audio.stopGate = null;
    await Future.wait([f1, f2]);

    expect(ctrl.isAdvancing, isFalse);
    expect(ctrl.phase, SessionPhase.trial);
    expect(ctrl.session!.gradedIndex, 1);
  });
}
