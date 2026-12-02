import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:cantonese_pronunciation/app.dart';
import 'package:cantonese_pronunciation/core/curriculum.dart';
import 'package:cantonese_pronunciation/core/lesson_spec.dart';
import 'package:cantonese_pronunciation/core/syllable_models.dart';
import 'package:cantonese_pronunciation/data/audio_bundle_repository.dart';
import 'package:cantonese_pronunciation/data/database_helper.dart';
import 'package:cantonese_pronunciation/data/progress_repository.dart';
import 'package:cantonese_pronunciation/data/stats_repository.dart';
import 'package:cantonese_pronunciation/data/syllable_repository.dart';
import 'package:cantonese_pronunciation/state/lesson_session_controller.dart';
import 'package:cantonese_pronunciation/ui/lesson_screen.dart';
import 'package:cantonese_pronunciation/ui/widgets/audio_error_banner.dart';
import 'package:cantonese_pronunciation/ui/widgets/feedback_colors.dart';
import 'package:cantonese_pronunciation/ui/widgets/feedback_tone_wheel_panel.dart';
import 'package:cantonese_pronunciation/ui/widgets/jyutping_segment_highlighter.dart';
import 'package:cantonese_pronunciation/ui/widgets/pitch_contour_painter.dart';
import 'package:cantonese_pronunciation/ui/widgets/wrong_answer_shake_wrapper.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'quiz_screen_widget_test.dart';

List<SyllableEntry> _lessonCatalog() {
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

  for (final i in const ['b', 'p', 'd', 's', 'ng', 'h', '']) {
    add(i, 'aa', '', [1, 2, 3, 4, 5, 6]);
  }
  add('h', 'aa', 'i', [1, 4]);
  add('h', 'aa', 'u', [1, 4]);
  add('', '', 'm', [4]);
  add('', '', 'ng', [4]);
  return list;
}

void main() {
  sqfliteFfiInit();

  late Directory tempDir;
  late DatabaseHelper dbHelper;
  late SyllableRepository syllableRepo;
  late StatsRepository statsRepo;
  late ProgressRepository progressRepo;
  late AudioBundleRepository bundleRepo;
  late FakeAudioPlaybackService audio;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('lesson_screen_test_');
    dbHelper = DatabaseHelper(
      factory: databaseFactoryFfiNoIsolate,
      supportDirProvider: () async => tempDir,
    );
    syllableRepo = SyllableRepository(dbHelper);
    statsRepo = StatsRepository(dbHelper);
    progressRepo = ProgressRepository(dbHelper);
    final entries = _lessonCatalog();
    await syllableRepo.replaceAllFromEntries(entries);
    for (final e in entries) {
      final f = File('${tempDir.path}/audio_bundle/${e.path}');
      f.parent.createSync(recursive: true);
      f.writeAsBytesSync([1, 2, 3]);
    }
    bundleRepo = AudioBundleRepository(
      syllableRepository: syllableRepo,
      databaseHelper: dbHelper,
      supportDirProvider: () async => tempDir,
    );
    audio = FakeAudioPlaybackService();
  });

  tearDown(() async {
    await dbHelper.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<LessonSessionController> pumpLesson(
    WidgetTester tester,
    LessonSpec spec,
  ) async {
    final ctrl = LessonSessionController(
      syllableRepository: syllableRepo,
      bundleRepository: bundleRepo,
      statsRepository: statsRepo,
      progressRepository: progressRepo,
      audioService: audio,
      lessonSpec: spec,
      random: Random(1),
    );
    await tester.runAsync(() => ctrl.initialize());

    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      MaterialApp(
        home: LessonScreen(
          controller: ctrl,
          onRetryLesson: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    return ctrl;
  }

  testWidgets('1.1 Hear-and-Compare, Same/Diff auto-plays pair then enables answers, contour buttons, and close guard', (tester) async {
    final spec11 = Curriculum.lessonById('u1_l1_high_vs_low')!;
    final ctrl = await pumpLesson(tester, spec11);
    addTearDown(ctrl.dispose);

    // Intro visible with Tap-the-buttons prompt; no audio plays during the intro.
    expect(find.textContaining('Tap the buttons below to hear the difference'), findsOneWidget);
    expect(find.text('Tap to compare'), findsNothing);
    expect(find.text('Play All'), findsNothing);
    expect(find.text('Start Practice'), findsOneWidget);
    final introCardInkWell = tester.widget<InkWell>(
      find.ancestor(
        of: find.byIcon(Icons.volume_up_outlined).first,
        matching: find.byType(InkWell),
      ).first,
    );
    final introScheme = Theme.of(tester.element(find.text('Start Practice'))).colorScheme;
    expect(introCardInkWell.splashFactory, isNull);
    expect(introCardInkWell.splashColor, introScheme.primary.withValues(alpha: 0.14));
    expect(find.text('1 · High Level'), findsOneWidget);
    expect(find.byType(PitchContourBox), findsNWidgets(2));
    expect(audio.playedPaths, isEmpty);
    expect(tester.takeException(), isNull);

    // Advance to Warmup Same/Diff; no Play Pair button, pair auto-plays and enables Same/Different.
    await tester.ensureVisible(find.text('Start Practice'));
    await tester.tap(find.text('Start Practice'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pumpAndSettle();
    expect(find.text('Same tone?'), findsOneWidget);
    expect(find.text('Play Pair'), findsNothing);
    expect(audio.playedPaths.length, 2);
    expect(ctrl.canSubmitSameDifferent, isTrue);

    // Lesson notes sheet in 1.1 shows introSummary without intro-only button prompt.
    await tester.tap(find.byTooltip('Lesson notes'));
    await tester.pumpAndSettle();
    expect(find.text(spec11.introSummary), findsOneWidget);
    expect(
      find.textContaining('Tap the buttons below to hear the difference'),
      findsNothing,
    );
    await tester.tap(find.byTooltip('Close notes'));
    await tester.pumpAndSettle();

    // Complete both Same/Diff warmups cleanly; each new warmup auto-plays its pair.
    for (var i = 0; i < 2; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pumpAndSettle();
      expect(ctrl.canSubmitSameDifferent, isTrue);
      await tester.ensureVisible(find.text('Same'));
      await tester.tap(find.text('Same'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Next'));
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
    }

    // Core choice cards: curves visible, NO Chao digits '55'/'21'.
    expect(find.text('High Level'), findsOneWidget);
    expect(find.text('55'), findsNothing);
    expect(find.byType(PitchContourBox), findsNWidgets(2));

    // Close before submitting any graded item pops without dialog.
    await tester.tap(find.text('High Level'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pumpAndSettle();
    expect(ctrl.submittedCount, 1);

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Leave Lesson?'), findsOneWidget);
  });

  testWidgets('u3_l4 hides contours on 6 choices, fits 360x640, and shows curves in feedback', (tester) async {
    final spec34 = Curriculum.lessonById('u3_l4_six_tone_check')!;
    final ctrl = await pumpLesson(tester, spec34);
    addTearDown(ctrl.dispose);

    // 6 choices rendered with curves OFF on buttons and uniform button height.
    expect(find.text('High Level'), findsOneWidget);
    expect(find.text('Low Level'), findsOneWidget);
    expect(find.byType(PitchContourBox), findsNothing);
    expect(tester.takeException(), isNull);

    final choiceHeights = [
      for (final label in const [
        'High Level',
        'High Rising',
        'Mid Level',
        'Low Falling',
        'Low Rising',
        'Low Level',
      ])
        tester.getSize(find.ancestor(of: find.text(label), matching: find.byType(Material)).first).height,
    ];
    expect(choiceHeights.toSet().length, 1);

    // Feedback keeps all 6 choices at identical coordinates, reveals header PitchContourBox,
    // and supports retapping both the header syllable and any attested button.
    final beforeBoxes = {
      for (final label in const [
        'High Level',
        'High Rising',
        'Mid Level',
        'Low Falling',
        'Low Rising',
        'Low Level',
      ])
        label: (
          topLeft: tester.getTopLeft(
            find.ancestor(of: find.text(label), matching: find.byType(Container)).first,
          ),
          size: tester.getSize(
            find.ancestor(of: find.text(label), matching: find.byType(Container)).first,
          ),
        ),
    };

    final cardInkWell = tester.widget<InkWell>(
      find.ancestor(of: find.text('High Level'), matching: find.byType(InkWell)).first,
    );
    final cardScheme = Theme.of(tester.element(find.text('High Level'))).colorScheme;
    expect(
      find.ancestor(of: find.text('High Level'), matching: find.byType(AnimatedContainer)),
      findsNothing,
    );
    expect(cardInkWell.splashFactory, isNull);
    expect(cardInkWell.splashColor, cardScheme.primary.withValues(alpha: 0.14));

    await tester.tap(find.text('High Level'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pumpAndSettle();

    expect(find.text('Next'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Next')).onPressed, isNotNull);
    expect(find.byType(PitchContourBox), findsOneWidget);
    expect(tester.takeException(), isNull);

    for (final label in beforeBoxes.keys) {
      final cardFinder = find
          .ancestor(of: find.text(label), matching: find.byType(Container))
          .first;
      expect(tester.getTopLeft(cardFinder), beforeBoxes[label]!.topLeft);
      expect(tester.getSize(cardFinder), beforeBoxes[label]!.size);
    }

    // Tapping the revealed large syllable header replays the sound.
    final playsBeforeHeaderTap = audio.playedPaths.length;
    await tester.tap(find.byType(JyutpingSegmentHighlighter));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
    expect(audio.playedPaths.length, greaterThan(playsBeforeHeaderTap));

    // Spacebar in ChoiceCards feedback also replays the displayed sound.
    final playsBeforeSpace = audio.playedPaths.length;
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
    expect(audio.playedPaths.length, greaterThan(playsBeforeSpace));
  });

  testWidgets('Unit 7 u7_l1, u7_l2, and u7_l4 migrate to 3-step keyboard and 3-badge FeedbackToneWheelPanel', (tester) async {
    final spec71 = Curriculum.lessonById('u7_l1_start_plus_tone')!;
    final ctrl71 = await pumpLesson(tester, spec71);
    addTearDown(ctrl71.dispose);

    expect(find.text('Build the initial consonant and tone.'), findsOneWidget);
    expect(find.text('Initial consonant'), findsOneWidget);
    expect(find.text('None'), findsOneWidget);
    expect(find.text('Submit'), findsNothing);
    expect(tester.takeException(), isNull);

    // Tapping None renders '∅' on practice-slot-start and advances to Tone, remaining tappable.
    await tester.ensureVisible(find.text('None'));
    await tester.tap(find.text('None'));
    await tester.pumpAndSettle();
    expect(find.text('Tone'), findsOneWidget);
    expect(find.byKey(const ValueKey('practice-slot-start')), findsOneWidget);
    expect(find.text('∅'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('practice-slot-start')));
    await tester.pumpAndSettle();
    expect(find.text('Initial consonant'), findsOneWidget);

    await tester.tap(find.text('b').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('High Level'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pumpAndSettle();
    expect(find.byType(FeedbackToneWheelPanel), findsOneWidget);
    final targetBtn = tester.widget<OutlinedButton>(
      find.ancestor(of: find.text('Target'), matching: find.byType(OutlinedButton)).first,
    );
    final guessBtn = tester.widget<OutlinedButton>(
      find.ancestor(of: find.text('Guess'), matching: find.byType(OutlinedButton)).first,
    );
    final wheelScheme = Theme.of(tester.element(find.text('Target'))).colorScheme;
    final wheelColors = LessonFeedbackColors.of(tester.element(find.text('Target')));
    expect(targetBtn.style?.splashFactory, isNull);
    final targetPressed = targetBtn.style?.overlayColor?.resolve({WidgetState.pressed});
    expect(targetPressed, isNotNull);
    expect((targetPressed!.r, targetPressed.g, targetPressed.b), (
      wheelColors.success.r,
      wheelColors.success.g,
      wheelColors.success.b,
    ));
    expect(guessBtn.style?.splashFactory, isNull);
    final guessPressed = guessBtn.style?.overlayColor?.resolve({WidgetState.pressed});
    expect(guessPressed, isNotNull);
    expect((guessPressed!.r, guessPressed.g, guessPressed.b), (
      wheelScheme.error.r,
      wheelScheme.error.g,
      wheelScheme.error.b,
    ));
    expect(
      find.ancestor(of: find.text('Target'), matching: find.byType(AnimatedContainer)),
      findsNothing,
    );
    expect(
      find.ancestor(of: find.text('Target'), matching: find.byType(AnimatedOpacity)),
      findsNothing,
    );
    expect(find.textContaining('Initial:'), findsOneWidget);
    expect(find.textContaining('Final:'), findsOneWidget);
    expect(find.textContaining('Tone:'), findsOneWidget);
    expect(tester.takeException(), isNull);

    final spec72 = Curriculum.lessonById('u7_l2_vowel_ending_tone')!;
    final ctrl72 = await pumpLesson(tester, spec72);
    addTearDown(ctrl72.dispose);
    expect(find.text('Build the final and tone.'), findsOneWidget);
    expect(find.text('Final'), findsOneWidget);
    await tester.tap(find.text('aa'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('High Level'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pumpAndSettle();
    expect(find.byType(FeedbackToneWheelPanel), findsOneWidget);
    expect(tester.takeException(), isNull);

    final spec74 = Curriculum.lessonById('u7_l4_open_42_keys')!;
    final ctrl74 = await pumpLesson(tester, spec74);
    addTearDown(ctrl74.dispose);

    expect(find.text('Build the full syllable.'), findsOneWidget);
    await tester.ensureVisible(find.text('b'));
    await tester.tap(find.text('b'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('aa'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('High Level'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pumpAndSettle();

    expect(find.byType(FeedbackToneWheelPanel), findsOneWidget);
    expect(find.textContaining('Initial:'), findsOneWidget);
    expect(find.textContaining('Final:'), findsOneWidget);
    expect(find.textContaining('Tone:'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ChoiceCards syncs header, active borders (constant 1.5), and retap cancellation with audio', (tester) async {
    final ctrlAudio = _ControllableAudioService();
    final spec34 = Curriculum.lessonById('u3_l4_six_tone_check')!;
    final ctrl = LessonSessionController(
      syllableRepository: syllableRepo,
      bundleRepository: bundleRepo,
      statsRepository: statsRepo,
      progressRepository: progressRepo,
      audioService: ctrlAudio,
      lessonSpec: spec34,
      random: Random(1),
    );
    addTearDown(ctrl.dispose);

    await tester.runAsync(() => ctrl.initialize());
    await tester.pumpWidget(
      MaterialApp(
        home: LessonScreen(controller: ctrl, onRetryLesson: () {}),
      ),
    );
    await tester.pumpAndSettle();

    String labelForChoice(ChoiceOption c) =>
        c.tone != null ? Curriculum.tonePlainNames[c.tone!]! : c.label;

    final expectedVal = ctrl.currentTrial!.expectedChoiceValue;
    final expectedChoice = ctrl.currentTrial!.choices.firstWhere(
      (c) => c.value == expectedVal,
    );
    final wrongChoice = ctrl.currentTrial!.choices.firstWhere(
      (c) => c.value != expectedVal,
    );
    final thirdChoice = ctrl.currentTrial!.choices.firstWhere(
      (c) => c.value != expectedVal && c.value != wrongChoice.value,
    );

    BoxDecoration decorationFor(String label) {
      final finder = find.ancestor(
        of: find.text(label),
        matching: find.byType(Container),
      );
      return tester.widget<Container>(finder.first).decoration!
          as BoxDecoration;
    }

    final expectedLabel = labelForChoice(expectedChoice);
    final wrongLabel = labelForChoice(wrongChoice);
    final thirdLabel = labelForChoice(thirdChoice);

    await tester.tap(find.text(wrongLabel));
    await tester.pump();
    await tester.runAsync(() async {
      for (var i = 0; i < 50 && ctrlAudio.delayDone == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });
    await tester.pump();

    // During 300ms delay: border width stays 1.5, header already shows the wrong guess, no playing card yet.
    expect(ctrl.activePlayingChoiceValue, isNull);
    expect(ctrl.displayedFeedbackChoiceValue, wrongChoice.value);
    expect(decorationFor(expectedLabel).border!.top.width, 1.5);
    expect(decorationFor(wrongLabel).border!.top.width, 1.5);

    // Complete delay -> Clip 0 (wrong guess) playing.
    ctrlAudio.clipDone = null;
    ctrlAudio.delayDone!.complete();
    await tester.runAsync(() async {
      for (var i = 0; i < 50 && ctrlAudio.clipDone == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });
    await tester.pumpAndSettle();
    expect(ctrl.activePlayingChoiceValue, wrongChoice.value);
    expect(ctrl.displayedFeedbackChoiceValue, wrongChoice.value);
    expect(decorationFor(wrongLabel).border!.top.width, 1.5);
    final wrongCardInkWell = tester.widget<InkWell>(
      find.ancestor(of: find.text(wrongLabel), matching: find.byType(InkWell)).first,
    );
    final wrongScheme = Theme.of(tester.element(find.text(wrongLabel))).colorScheme;
    final expectedColors = LessonFeedbackColors.of(tester.element(find.text(expectedLabel)));
    final expectedCardInkWell = tester.widget<InkWell>(
      find.ancestor(of: find.text(expectedLabel), matching: find.byType(InkWell)).first,
    );
    expect(wrongCardInkWell.splashColor, wrongScheme.error.withValues(alpha: 0.14));
    expect(expectedCardInkWell.splashColor, expectedColors.success.withValues(alpha: 0.14));

    // End Clip 0 -> 450ms pause clears active playing while header keeps the guess.
    ctrlAudio.gapDone = null;
    ctrlAudio.clipDone!.complete();
    await tester.runAsync(() async {
      for (var i = 0; i < 50 && ctrlAudio.gapDone == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });
    await tester.pumpAndSettle();
    expect(ctrl.activePlayingChoiceValue, isNull);
    expect(ctrl.displayedFeedbackChoiceValue, wrongChoice.value);

    // End pause -> Clip 1 (correct answer) playing -> header switches to the answer.
    ctrlAudio.clipDone = null;
    ctrlAudio.gapDone!.complete();
    await tester.runAsync(() async {
      for (var i = 0; i < 50 && ctrlAudio.clipDone == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });
    await tester.pumpAndSettle();
    expect(ctrl.activePlayingChoiceValue, expectedVal);
    expect(ctrl.displayedFeedbackChoiceValue, expectedVal);

    // End Clip 1 -> settles on Target.
    ctrlAudio.clipDone!.complete();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pumpAndSettle();
    expect(ctrl.activePlayingChoiceValue, isNull);
    expect(ctrl.displayedFeedbackChoiceValue, expectedVal);

    // Retapping 3rd choice updates header to 3rd choice and highlights it while playing.
    ctrlAudio.clipDone = null;
    await tester.ensureVisible(find.text(thirdLabel));
    await tester.tap(find.text(thirdLabel));
    await tester.pump();
    await tester.runAsync(() async {
      for (var i = 0; i < 50 && ctrlAudio.clipDone == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });
    await tester.pumpAndSettle();
    expect(ctrl.activePlayingChoiceValue, thirdChoice.value);
    expect(ctrl.displayedFeedbackChoiceValue, thirdChoice.value);
    expect(decorationFor(thirdLabel).border!.top.width, 1.5);

    ctrlAudio.clipDone!.complete();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pumpAndSettle();
    expect(ctrl.activePlayingChoiceValue, isNull);
    expect(ctrl.displayedFeedbackChoiceValue, thirdChoice.value);
  });

  testWidgets('Phonetics starts collapsed, expands on tap with sticky Start Practice, and Lesson notes opens mid-lesson', (tester) async {
    final spec21 = Curriculum.lessonById('u2_l1_b_vs_p')!;
    final ctrl = await pumpLesson(tester, spec21);
    addTearDown(ctrl.dispose);

    // HearAndCompareView: standard AppBar without progress strip; sticky CTA visible immediately at 360x640 (1.3x).
    expect(find.byType(AppBar), findsOneWidget);
    expect(find.text('Lesson 2.1'), findsOneWidget);
    expect(find.byTooltip('Close'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.text('Tap to compare'), findsNothing);
    expect(find.text('Tap each sound to compare'), findsNothing);
    expect(find.text('Play All'), findsNothing);
    expect(find.byIcon(Icons.playlist_play), findsNothing);
    expect(find.text('Phonetics'), findsOneWidget);
    expect(find.textContaining('IPA [pʰ]'), findsNothing);
    expect(find.text('Start Practice'), findsOneWidget);
    final introCardInkWell = tester.widget<InkWell>(
      find.ancestor(
        of: find.byIcon(Icons.volume_up_outlined).first,
        matching: find.byType(InkWell),
      ).first,
    );
    final introScheme = Theme.of(tester.element(find.text('Start Practice'))).colorScheme;
    expect(introCardInkWell.splashFactory, isNull);
    expect(introCardInkWell.splashColor, introScheme.primary.withValues(alpha: 0.14));
    expect(
      tester.getBottomRight(find.text('Start Practice')).dy,
      lessThanOrEqualTo(640),
    );
    expect(find.byTooltip('Lesson notes'), findsNothing);
    expect(tester.takeException(), isNull);

    // Expanding Phonetics keeps the Phonetics label and reveals tagged IPA at introSummary font size.
    await tester.tap(find.text('Phonetics'));
    await tester.pumpAndSettle();
    expect(find.text('Phonetics'), findsOneWidget);
    expect(find.textContaining('IPA [pʰ]'), findsOneWidget);
    final introStyle = tester.widget<Text>(find.text(spec21.introSummary)).style;
    final noteStyle = tester.widget<Text>(find.text(spec21.phoneticsNote!)).style;
    expect(noteStyle?.fontSize, introStyle?.fontSize);
    expect(
      tester.getBottomRight(find.text('Start Practice')).dy,
      lessThanOrEqualTo(640),
    );
    expect(tester.takeException(), isNull);

    // Advance to Warmup -> full-width progress bar renders below AppBar without step numbers; info_outline in AppBar actions stops audio and opens modal sheet.
    await tester.tap(find.text('Start Practice'));
    await tester.pumpAndSettle();
    expect(ctrl.phase, SessionPhase.warmup);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.text('Warmup 1/2'), findsNothing);
    expect(find.text('1/2'), findsNothing);
    expect(
      tester.getSize(find.byType(LinearProgressIndicator)).width,
      greaterThanOrEqualTo(330),
    );
    expect(
      tester.getTopLeft(find.byType(LinearProgressIndicator)).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(find.byType(AppBar)).dy),
    );
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byTooltip('Lesson notes'),
      ),
      findsOneWidget,
    );

    final stopsBeforeSheet = audio.stopCalls;
    await tester.tap(find.byTooltip('Lesson notes'));
    await tester.pumpAndSettle();
    expect(audio.stopCalls, greaterThan(stopsBeforeSheet));
    expect(find.text('Lesson 2.1 · b vs. p'), findsOneWidget);
    expect(find.text('Phonetics'), findsOneWidget);
    expect(find.text(spec21.introSummary), findsOneWidget);
    expect(find.textContaining('IPA [pʰ]'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byTooltip('Close notes'));
    await tester.pumpAndSettle();
    expect(ctrl.phase, SessionPhase.warmup);
    expect(find.text('Same initial consonant?'), findsOneWidget);
  });

  testWidgets('SameDifferent locks coordinates across Clip A/B replay and submit, omits Play Pair, and shows blue pair header', (tester) async {
    final spec11 = Curriculum.lessonById('u1_l1_high_vs_low')!;
    final ctrl = await pumpLesson(tester, spec11);
    addTearDown(ctrl.dispose);

    await tester.tap(find.text('Start Practice'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pumpAndSettle();
    expect(ctrl.phase, SessionPhase.warmup);
    expect(find.text('Play Pair'), findsNothing);
    expect(find.textContaining('Tap Play Pair first'), findsNothing);

    final sameFinder = find.ancestor(of: find.text('Same'), matching: find.byType(AnimatedContainer)).first;
    final diffFinder = find.ancestor(of: find.text('Different'), matching: find.byType(AnimatedContainer)).first;
    final clipAFinder = find.ancestor(of: find.text('Clip A'), matching: find.byType(Container)).first;
    final clipBFinder = find.ancestor(of: find.text('Clip B'), matching: find.byType(Container)).first;
    final clipAInkWell = tester.widget<InkWell>(
      find.ancestor(of: find.text('Clip A'), matching: find.byType(InkWell)).first,
    );
    final clipBInkWell = tester.widget<InkWell>(
      find.ancestor(of: find.text('Clip B'), matching: find.byType(InkWell)).first,
    );
    expect(
      find.ancestor(of: find.text('Clip A'), matching: find.byType(AnimatedContainer)),
      findsNothing,
    );
    expect(
      find.ancestor(of: find.text('Clip B'), matching: find.byType(AnimatedContainer)),
      findsNothing,
    );
    final clipScheme = Theme.of(tester.element(find.text('Clip A'))).colorScheme;
    expect(clipAInkWell.splashFactory, isNull);
    expect(clipAInkWell.splashColor, clipScheme.primary.withValues(alpha: 0.14));
    expect(clipBInkWell.splashFactory, isNull);
    expect(clipBInkWell.splashColor, clipScheme.primary.withValues(alpha: 0.14));

    expect(tester.getSize(clipAFinder).height, greaterThanOrEqualTo(48));
    expect(tester.getSize(clipBFinder).height, greaterThanOrEqualTo(48));

    final initialSamePos = tester.getTopLeft(sameFinder);
    final initialDiffPos = tester.getTopLeft(diffFinder);
    final initialClipAPos = tester.getTopLeft(clipAFinder);

    // Clip A and Clip B are already tappable BEFORE answering without shifting layout.
    final playsBeforePreTap = audio.playedPaths.length;
    await tester.tap(find.text('Clip A'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clip B'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pumpAndSettle();
    expect(audio.playedPaths.length, playsBeforePreTap + 2);
    expect(tester.getTopLeft(sameFinder), initialSamePos);
    expect(tester.getTopLeft(diffFinder), initialDiffPos);
    expect(tester.getTopLeft(clipAFinder), initialClipAPos);

    // Submit right answer -> Same/Different and Clip A/B stay in place, only chosen button colored, pair header uses blue accent without prefix.
    final isSame = ctrl.currentTrial!.isSamePair!;
    await tester.tap(find.text(isSame ? 'Same' : 'Different'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pumpAndSettle();

    expect(tester.getTopLeft(sameFinder), initialSamePos);
    expect(tester.getTopLeft(diffFinder), initialDiffPos);
    expect(tester.getTopLeft(clipAFinder), initialClipAPos);
    final questionVisibility = tester.widget<Visibility>(
      find.ancestor(
        of: find.textContaining('Same tone'),
        matching: find.byType(Visibility),
      ).first,
    );
    expect(questionVisibility.visible, isFalse);
    expect(find.textContaining('Same tone').hitTestable(), findsNothing);

    final targetSyl = ctrl.currentTrial!.target.syllable;
    final pairSyl = ctrl.currentTrial!.pairTarget!.syllable;
    final pairFinder = find.text('$targetSyl vs. $pairSyl', findRichText: true);
    expect(pairFinder, findsOneWidget);
    final pairRichText = tester.widget<RichText>(pairFinder);
    final colors = LessonFeedbackColors.of(tester.element(pairFinder));
    final highlightedSpans = <TextSpan>[];
    pairRichText.text.visitChildren((span) {
      if (span is TextSpan && span.style?.color == colors.compareAccent) {
        highlightedSpans.add(span);
      }
      return true;
    });
    expect(highlightedSpans.length, 2);
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    expect(find.byIcon(Icons.cancel), findsNothing);

    // Clip A and Clip B are individually tappable after answering.
    final playsBeforeClips = audio.playedPaths.length;
    await tester.tap(find.text('Clip A'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
    expect(audio.playedPaths.length, playsBeforeClips + 1);

    await tester.tap(find.text('Clip B'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
    expect(audio.playedPaths.length, playsBeforeClips + 2);
  });

  testWidgets('Clip A and Clip B show primaryContainer color only while actively playing', (tester) async {
    final controllableAudio = _ControllableAudioService();
    final spec11 = Curriculum.lessonById('u1_l1_high_vs_low')!;
    final ctrl = LessonSessionController(
      syllableRepository: syllableRepo,
      bundleRepository: bundleRepo,
      statsRepository: statsRepo,
      progressRepository: progressRepo,
      audioService: controllableAudio,
      lessonSpec: spec11,
      random: Random(42),
    );
    addTearDown(ctrl.dispose);
    await tester.runAsync(() => ctrl.initialize());

    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(home: LessonScreen(controller: ctrl, onRetryLesson: () {})),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Start Practice'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();

    Color? clipFill(String label) {
      final container = tester.widget<Container>(
        find.ancestor(of: find.text(label), matching: find.byType(Container)).first,
      );
      return (container.decoration! as BoxDecoration).color;
    }

    Color? clipBorder(String label) {
      final container = tester.widget<Container>(
        find.ancestor(of: find.text(label), matching: find.byType(Container)).first,
      );
      return (container.decoration! as BoxDecoration).border?.top.color;
    }

    final scheme = Theme.of(tester.element(find.text('Clip A'))).colorScheme;

    // While auto-play is on Clip A.
    expect(ctrl.activePairClipIndex, 0);
    expect(clipFill('Clip A'), scheme.primaryContainer);
    expect(clipBorder('Clip A'), scheme.primary);
    expect(clipFill('Clip B'), scheme.surface);
    expect(clipBorder('Clip B'), scheme.outline);

    // Finish Clip A -> gap -> both idle.
    controllableAudio.clipDone!.complete();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
    expect(ctrl.activePairClipIndex, isNull);
    expect(clipFill('Clip A'), scheme.surface);
    expect(clipFill('Clip B'), scheme.surface);

    // Gap finishes -> Clip B active.
    controllableAudio.gapDone!.complete();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
    expect(ctrl.activePairClipIndex, 1);
    expect(clipFill('Clip A'), scheme.surface);
    expect(clipFill('Clip B'), scheme.primaryContainer);
    expect(clipBorder('Clip B'), scheme.primary);

    // Finish Clip B -> both idle again.
    controllableAudio.clipDone!.complete();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
    expect(ctrl.activePairClipIndex, isNull);
    expect(clipFill('Clip A'), scheme.surface);
    expect(clipFill('Clip B'), scheme.surface);
  });

  testWidgets('Wrong card only shakes horizontally without moving Target/other cards', (tester) async {
    final spec34 = Curriculum.lessonById('u3_l4_six_tone_check')!;
    final ctrl = await pumpLesson(tester, spec34);
    addTearDown(ctrl.dispose);

    final expectedVal = ctrl.currentTrial!.expectedChoiceValue;
    final expectedChoice = ctrl.currentTrial!.choices.firstWhere((c) => c.value == expectedVal);
    final wrongChoice = ctrl.currentTrial!.choices.firstWhere((c) => c.value != expectedVal);
    final expectedLabel = Curriculum.tonePlainNames[expectedChoice.tone!]!;
    final wrongLabel = Curriculum.tonePlainNames[wrongChoice.tone!]!;

    await tester.tap(find.text(wrongLabel));
    await tester.pump();
    // Mid-way through the 180 ms shake (avoid settling so dx is non-zero).
    await tester.pump(const Duration(milliseconds: 22));

    double translationDxFor(String label) {
      final tFinder = find.ancestor(
        of: find.text(label),
        matching: find.byType(Transform),
      );
      return tester.widget<Transform>(tFinder.first).transform.getTranslation().x;
    }

    expect(translationDxFor(wrongLabel).abs(), greaterThan(0.1));
    expect(translationDxFor(expectedLabel), 0.0);

    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pumpAndSettle();
    expect(translationDxFor(wrongLabel), 0.0);
  });

  testWidgets('u4_l5, u5_l2, and u6_l4 omit card subtitles, avoid empty-symbol glyphs, and handle unattested options', (tester) async {
    // 1) u4_l5 (ng vs. None): no 'ngaa'/'aa' subtitles pre- or post-answer, zero ∅ in header.
    final spec45 = Curriculum.lessonById('u4_l5_ng_vs_none')!;
    final ctrl45 = await pumpLesson(tester, spec45);
    addTearDown(ctrl45.dispose);
    await tester.tap(find.text('Start Practice'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pumpAndSettle();
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.text('Same'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Next'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pumpAndSettle();
    }
    expect(ctrl45.phase, SessionPhase.trial);
    // Card subtitles like 'ngaa1' / 'aa1' must NOT appear on choice buttons (pre- or post-answer).
    for (final c in ctrl45.currentTrial!.choices) {
      expect(
        find.descendant(
          of: find.byType(WrongAnswerShakeWrapper),
          matching: find.text(c.syllableEntry!.syllable, findRichText: true),
        ),
        findsNothing,
      );
    }
    final noneCardFinder = find.ancestor(of: find.text('None'), matching: find.byType(Container)).first;
    final nonePosBefore = tester.getTopLeft(noneCardFinder);
    final noneSizeBefore = tester.getSize(noneCardFinder);
    await tester.tap(find.text('None'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pumpAndSettle();
    for (final c in ctrl45.currentTrial!.choices) {
      expect(
        find.descendant(
          of: find.byType(WrongAnswerShakeWrapper),
          matching: find.text(c.syllableEntry!.syllable, findRichText: true),
        ),
        findsNothing,
      );
    }
    expect(tester.getTopLeft(noneCardFinder), nonePosBefore);
    expect(tester.getSize(noneCardFinder), noneSizeBefore);
    expect(find.textContaining('∅'), findsNothing);

    // 2) u6_l4 (Syllabic Nasals): no speaker badges on cards, unattested taps ignored, 24px check/X badges.
    final spec64 = Curriculum.lessonById('u6_l4_syllabic_nasals')!;
    final ctrl64 = await pumpLesson(tester, spec64);
    addTearDown(ctrl64.dispose);
    await tester.tap(find.text('Start Practice'));
    await tester.pumpAndSettle();
    expect(ctrl64.phase, SessionPhase.trial);
    expect(
      find.descendant(
        of: find.byType(WrongAnswerShakeWrapper),
        matching: find.byIcon(Icons.volume_off),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byType(WrongAnswerShakeWrapper),
        matching: find.byIcon(Icons.volume_up),
      ),
      findsNothing,
    );

    // Tap unattested 'hm' as wrong guess -> stays red with 24px corner badges and no speaker icons.
    await tester.tap(find.text('hm'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(WrongAnswerShakeWrapper),
        matching: find.byIcon(Icons.volume_off),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byType(WrongAnswerShakeWrapper),
        matching: find.byIcon(Icons.volume_up),
      ),
      findsNothing,
    );
    expect(find.byIcon(Icons.cancel), findsOneWidget);
    expect(find.byIcon(Icons.check_circle), findsOneWidget); // card badge only; header has no icon
    expect(tester.widget<Icon>(find.byIcon(Icons.cancel)).size, 24);
    expect(tester.widget<Icon>(find.byIcon(Icons.check_circle)).size, 24);

    final playsBeforeDeadTap = audio.playedPaths.length;
    await tester.tap(find.text('hm'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
    expect(audio.playedPaths.length, playsBeforeDeadTap);
  });

  testWidgets('u3_l4 fits 360x640 at 2.0x text scale with zero overflow and AudioErrorBanner keeps cards aligned', (tester) async {
    final spec34 = Curriculum.lessonById('u3_l4_six_tone_check')!;
    final ctrlAudio = _ControllableAudioService()..throwOnNextPlaySequence = true;
    final ctrl = LessonSessionController(
      syllableRepository: syllableRepo,
      bundleRepository: bundleRepo,
      statsRepository: statsRepo,
      progressRepository: progressRepo,
      audioService: ctrlAudio,
      lessonSpec: spec34,
      random: Random(1),
    );
    addTearDown(ctrl.dispose);
    await tester.runAsync(() => ctrl.initialize());

    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      MaterialApp(home: LessonScreen(controller: ctrl, onRetryLesson: () {})),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    final firstCard = find.ancestor(of: find.text('High Level'), matching: find.byType(Container)).first;
    final topBeforeError = tester.getTopLeft(firstCard);

    final wrongChoice = ctrl.currentTrial!.choices.firstWhere(
      (c) => c.value != ctrl.currentTrial!.expectedChoiceValue,
    );
    final wrongLabel = Curriculum.tonePlainNames[wrongChoice.tone!]!;
    await tester.tap(find.text(wrongLabel));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pumpAndSettle();

    expect(find.byType(AudioErrorBanner), findsOneWidget);
    expect(tester.getTopLeft(firstCard), topBeforeError);
    expect(tester.takeException(), isNull);
  });

  test('JyutpingSegmentHighlighter highlights empty initial/coda via nucleus without empty glyph and highlights syllabic base', () {
    const highlight = Color(0xFF15803D);
    const baseStyle = TextStyle(color: Color(0xFF111827));

    List<String> highlightedTexts(SyllableKey key, ComponentType? comp) {
      return JyutpingSegmentHighlighter.buildSpans(
        syllableKey: key,
        component: comp,
        baseStyle: baseStyle,
        highlightColor: highlight,
      )
          .whereType<TextSpan>()
          .where((s) => s.style?.color == highlight)
          .map((s) => s.text!)
          .toList();
    }

    // Non-highlighted segments are muted at 56% alpha for high segment separation.
    final spans = JyutpingSegmentHighlighter.buildSpans(
      syllableKey: const SyllableKey(initial: 'b', nucleus: 'aa', coda: '', tone: 1),
      component: ComponentType.initial,
      baseStyle: baseStyle,
      highlightColor: highlight,
    ).whereType<TextSpan>().toList();
    expect(spans[0].style?.color, highlight);
    expect(spans[1].style?.color, baseStyle.color!.withValues(alpha: 0.56));
    expect(spans[2].style?.color, baseStyle.color!.withValues(alpha: 0.56));

    // Tone -> digit.
    expect(
      highlightedTexts(
        const SyllableKey(initial: 'l', nucleus: 'i', coda: '', tone: 3),
        ComponentType.tone,
      ),
      ['3'],
    );
    // Zero initial (aa4, u4_l5) -> vowel 'aa'.
    expect(
      highlightedTexts(
        const SyllableKey(initial: '', nucleus: 'aa', coda: '', tone: 4),
        ComponentType.initial,
      ),
      ['aa'],
    );
    // Non-empty initial (ngaa4) -> 'ng'.
    expect(
      highlightedTexts(
        const SyllableKey(initial: 'ng', nucleus: 'aa', coda: '', tone: 4),
        ComponentType.initial,
      ),
      ['ng'],
    );
    // Zero coda (haa1, u5_l2) -> vowel 'aa'.
    expect(
      highlightedTexts(
        const SyllableKey(initial: 'h', nucleus: 'aa', coda: '', tone: 1),
        ComponentType.coda,
      ),
      ['aa'],
    );
    // Glide coda (haai1, u5_l2) -> 'i'.
    expect(
      highlightedTexts(
        const SyllableKey(initial: 'h', nucleus: 'aa', coda: 'i', tone: 1),
        ComponentType.coda,
      ),
      ['i'],
    );
    // Syllabic nasal (m4 / hm4, u6_l4, component == null) -> whole nasal base.
    expect(
      highlightedTexts(
        const SyllableKey(initial: '', nucleus: '', coda: 'm', tone: 4),
        null,
      ),
      ['m'],
    );
    expect(
      highlightedTexts(
        const SyllableKey(initial: 'h', nucleus: '', coda: 'm', tone: 4),
        null,
      ),
      ['h', 'm'],
    );
  });

  testWidgets('buildAppTheme and LessonFeedbackColors provide tuned light and dark semantic palettes', (tester) async {
    late LessonFeedbackColors lightColors;
    late ColorScheme lightScheme;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Builder(
          builder: (ctx) {
            lightColors = LessonFeedbackColors.of(ctx);
            lightScheme = Theme.of(ctx).colorScheme;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    expect(lightScheme.error, const Color(0xFFC62828));
    expect(lightScheme.errorContainer, const Color(0xFFFEE2E2));
    expect(lightColors.success, const Color(0xFF15803D));
    expect(lightColors.compareAccent, const Color(0xFF0284C7));

    late LessonFeedbackColors darkColors;
    late ColorScheme darkScheme;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        darkTheme: buildAppTheme(Brightness.dark),
        themeMode: ThemeMode.dark,
        home: Builder(
          builder: (ctx) {
            darkColors = LessonFeedbackColors.of(ctx);
            darkScheme = Theme.of(ctx).colorScheme;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(darkScheme.error, const Color(0xFFF87171));
    expect(darkScheme.errorContainer, const Color(0xFF4C1D24));
    expect(darkColors.success, const Color(0xFF34D399));
    expect(darkColors.compareAccent, const Color(0xFF38BDF8));
  });
}

class _ControllableAudioService extends FakeAudioPlaybackService {
  Completer<void>? delayDone;
  Completer<void>? clipDone;
  Completer<void>? gapDone;
  bool throwOnNextPlaySequence = false;
  int _seqToken = 0;

  @override
  Future<void> stop() async {
    _seqToken++;
    if (delayDone != null && !delayDone!.isCompleted) delayDone!.complete();
    if (clipDone != null && !clipDone!.isCompleted) clipDone!.complete();
    if (gapDone != null && !gapDone!.isCompleted) gapDone!.complete();
    await super.stop();
  }

  @override
  Future<void> playSequence(
    List<String> paths, {
    Duration initialDelay = Duration.zero,
    Duration gap = const Duration(milliseconds: 450),
    void Function(int index)? onClipStart,
    void Function(int index)? onClipEnd,
  }) async {
    if (throwOnNextPlaySequence) {
      throwOnNextPlaySequence = false;
      throw StateError('Simulated playback failure');
    }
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
