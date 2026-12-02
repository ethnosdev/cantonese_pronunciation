import 'dart:io';

import 'package:cantonese_pronunciation/app.dart';
import 'package:cantonese_pronunciation/core/syllable_models.dart';
import 'package:cantonese_pronunciation/data/audio_bundle_repository.dart';
import 'package:cantonese_pronunciation/data/database_helper.dart';
import 'package:cantonese_pronunciation/data/progress_repository.dart';
import 'package:cantonese_pronunciation/data/stats_repository.dart';
import 'package:cantonese_pronunciation/data/syllable_repository.dart';
import 'package:cantonese_pronunciation/state/bundle_controller.dart';
import 'package:cantonese_pronunciation/ui/about_credits_screen.dart';
import 'package:cantonese_pronunciation/ui/app_settings_screen.dart';
import 'package:cantonese_pronunciation/ui/soundboard_screen.dart';
import 'package:cantonese_pronunciation/ui/stats_screen.dart';
import 'package:cantonese_pronunciation/ui/widgets/app_logo.dart';
import 'package:cantonese_pronunciation/ui/widgets/bundle_preparing_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'quiz_screen_widget_test.dart';

void main() {
  sqfliteFfiInit();

  late Directory tempDir;
  late DatabaseHelper dbHelper;
  late SyllableRepository syllableRepo;
  late StatsRepository statsRepo;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('screens_test_');
    dbHelper = DatabaseHelper(
      factory: databaseFactoryFfiNoIsolate,
      supportDirProvider: () async => tempDir,
    );
    syllableRepo = SyllableRepository(dbHelper);
    statsRepo = StatsRepository(dbHelper);
  });

  tearDown(() async {
    await dbHelper.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets(
    'AboutCreditsScreen renders attribution and opens external links',
    (tester) async {
      final launchedUrls = <String>[];

      await tester.pumpWidget(
        MaterialApp(
          home: AboutCreditsScreen(
            launchUrlFn: (uri) async {
              launchedUrls.add(uri.toString());
              return true;
            },
          ),
        ),
      );

      expect(find.textContaining('粵音資料集叢'), findsOneWidget);
      expect(find.textContaining('CC0 1.0'), findsOneWidget);
      expect(find.text('Offline Bundle Status'), findsNothing);

      await tester.tap(find.text('CC BY 4.0'));
      await tester.pump();
      expect(
        launchedUrls,
        contains('https://creativecommons.org/licenses/by/4.0/'),
      );

      await tester.tap(find.text('jyut.net'));
      await tester.pump();
      expect(launchedUrls, contains('https://jyut.net/'));
    },
  );

  testWidgets(
    'AppSettingsScreen persists ThemeMode, omits Auto-play toggle, and resets progress',
    (tester) async {
      final progressRepo = ProgressRepository(dbHelper);
      await tester.runAsync(() => progressRepo.ensureLesson1Unlocked());
      final themeNotifier = ValueNotifier<ThemeMode>(ThemeMode.system);
      var resetCalled = false;

      await tester.pumpWidget(
        MaterialApp(
          home: AppSettingsScreen(
            statsRepository: statsRepo,
            themeNotifier: themeNotifier,
            progressRepository: progressRepo,
            onProgressReset: () => resetCalled = true,
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Auto-play syllable audio'), findsNothing);

      await tester.tap(find.text('Dark'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();

      expect(themeNotifier.value, ThemeMode.dark);
      final savedTheme = await tester.runAsync(() => statsRepo.loadThemeMode());
      expect(savedTheme, ThemeMode.dark);

      await tester.tap(find.text('Reset Learning Progress'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reset'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      expect(resetCalled, isTrue);
    },
  );

  testWidgets(
    'SoundboardScreen plays syllables and StatsScreen resets counts',
    (tester) async {
      const aa1 = SyllableEntry(
        syllable: 'aa1',
        path: 'aa/1/aa1.opus',
        initial: '',
        nucleus: 'aa',
        coda: '',
        tone: 1,
        initialGroup: 0,
        priority: 0,
      );
      final bundleDir = Directory('${tempDir.path}/audio_bundle/aa/1')
        ..createSync(recursive: true);
      File('${bundleDir.path}/aa1.opus').writeAsBytesSync([1, 2, 3]);
      await tester.runAsync(
        () => syllableRepo.replaceAllFromEntries(const [aa1]),
      );

      final bundleRepo = AudioBundleRepository(
        syllableRepository: syllableRepo,
        databaseHelper: dbHelper,
        supportDirProvider: () async => tempDir,
      );
      final audio = FakeAudioPlaybackService();

      await tester.pumpWidget(
        MaterialApp(
          home: SoundboardScreen(
            syllableRepository: syllableRepo,
            bundleRepository: bundleRepo,
            audioService: audio,
            initialTier: DatasetTier.pri0,
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();

      expect(find.textContaining('∅ = no initial.'), findsOneWidget);
      expect(find.bySemanticsLabel('No initial'), findsOneWidget);
      await tester.tap(find.text('1'));
      await tester.pump();
      expect(audio.playedPaths.last, endsWith('aa/1/aa1.opus'));

      await tester.runAsync(() async {
        final db = await dbHelper.open();
        await db.insert('confusion_stats', {
          'component': ComponentType.initial.name,
          'expected': '',
          'guessed': '',
          'count': 1234,
        });
        await statsRepo.recordAttempt(
          const GradingResult(
            target: aa1,
            guessedKey: SyllableKey(
              initial: 'ng',
              nucleus: 'aa',
              coda: '',
              tone: 3,
            ),
            guessedEntry: null,
            grades: {
              ComponentType.initial: ComponentGrade(
                component: ComponentType.initial,
                expected: '',
                guessed: 'ng',
                isCorrect: false,
              ),
              ComponentType.tone: ComponentGrade(
                component: ComponentType.tone,
                expected: '1',
                guessed: '3',
                isCorrect: false,
              ),
            },
            statsComponents: [ComponentType.initial, ComponentType.tone],
            autoNormalizedSyllabicNasal: false,
            toneFamily: [aa1],
          ),
        );
      });

      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await tester.pumpWidget(
        MaterialApp(home: StatsScreen(statsRepository: statsRepo)),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();

      expect(find.text('Accuracy'), findsOneWidget);
      expect(find.text('Initial consonant'), findsOneWidget);
      expect(find.text('Vowel'), findsOneWidget);
      expect(find.text('Coda'), findsOneWidget);
      expect(find.text('Tone'), findsOneWidget);
      expect(find.text('Start'), findsNothing);
      expect(find.text('Ending'), findsNothing);
      expect(find.text('∅'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(find.text('Tone: 1 ↔ 3'), 120);
      expect(find.text('Initial: None ↔ ng'), findsOneWidget);
      expect(find.text('Tone: 1 ↔ 3'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Reset Stats'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reset'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      expect(find.text('No confusions recorded yet.'), findsOneWidget);
    },
  );

  testWidgets(
    'BundlePreparingScreen renders animated logo, app name, equalizer wave, and Retry error view without overflow',
    (tester) async {
      final repo = _FakeBundleRepo(
        syllableRepository: syllableRepo,
        databaseHelper: dbHelper,
        supportDirProvider: () async => tempDir,
      );
      final controller = BundleController(repo);
      addTearDown(controller.dispose);

      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(Brightness.light),
          darkTheme: buildAppTheme(Brightness.dark),
          themeMode: ThemeMode.dark,
          home: ListenableBuilder(
            listenable: controller,
            builder: (context, _) =>
                BundlePreparingScreen(bundleController: controller),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.byType(AppLogo), findsOneWidget);
      expect(find.text('Cantonese Pronunciation'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(find.bySemanticsLabel('Preparing audio animation'), findsOneWidget);
      expect(find.text('Checking audio library…'), findsOneWidget);
      expect(tester.takeException(), isNull);

      repo.failNext = true;
      await controller.installOrRepair();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(AppLogo), findsOneWidget);
      expect(find.text('Cantonese Pronunciation'), findsOneWidget);
      expect(find.text('Unable to Prepare Audio'), findsOneWidget);
      expect(find.textContaining('Simulated failure'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

class _FakeBundleRepo extends AudioBundleRepository {
  _FakeBundleRepo({
    required super.syllableRepository,
    required super.databaseHelper,
    required super.supportDirProvider,
  });

  bool failNext = false;

  @override
  Future<void> installOrRepair({
    required void Function(BundleInstallStage stage, double? progress)
        onProgress,
  }) async {
    onProgress(BundleInstallStage.loadingAsset, null);
    if (failNext) {
      failNext = false;
      throw StateError('Simulated failure');
    }
    onProgress(BundleInstallStage.extracting, null);
    onProgress(BundleInstallStage.importing, null);
  }
}
