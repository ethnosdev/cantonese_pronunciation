import 'dart:io';

import 'package:cantonese_pronunciation/app.dart';
import 'package:cantonese_pronunciation/core/syllable_models.dart';
import 'package:cantonese_pronunciation/data/audio_bundle_repository.dart';
import 'package:cantonese_pronunciation/data/database_helper.dart';
import 'package:cantonese_pronunciation/data/progress_repository.dart';
import 'package:cantonese_pronunciation/data/stats_repository.dart';
import 'package:cantonese_pronunciation/data/syllable_repository.dart';
import 'package:cantonese_pronunciation/state/bundle_controller.dart';
import 'package:cantonese_pronunciation/ui/app_settings_screen.dart';
import 'package:cantonese_pronunciation/ui/soundboard_screen.dart';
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
    'SoundboardScreen plays syllables with explicit initialTier',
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

      expect(find.textContaining('∅'), findsNothing);
      expect(find.textContaining('Tap any syllable'), findsNothing);
      expect(find.text('-'), findsOneWidget);
      expect(find.bySemanticsLabel('No initial'), findsOneWidget);
      await tester.tap(find.text('1'));
      await tester.pump();
      expect(audio.playedPaths.last, endsWith('aa/1/aa1.opus'));
      expect(find.text('aa1'), findsOneWidget);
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

  testWidgets(
    'SoundboardScreen defaults to allRecorded, swaps pool in app bar, selects finals, and supports comparison chip play/reorder/vertical dismiss',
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
      const baau2 = SyllableEntry(
        syllable: 'baau2',
        path: 'aau/2/baau2.opus',
        initial: 'b',
        nucleus: 'aa',
        coda: 'u',
        tone: 2,
        initialGroup: 1,
        priority: 2,
      );
      const bak6 = SyllableEntry(
        syllable: 'bak6',
        path: 'ak/6/bak6.opus',
        initial: 'b',
        nucleus: 'a',
        coda: 'k',
        tone: 6,
        initialGroup: 1,
        priority: 1,
      );
      for (final rel in [aa1.path, baau2.path, bak6.path]) {
        final f = File('${tempDir.path}/audio_bundle/$rel');
        f.parent.createSync(recursive: true);
        f.writeAsBytesSync([1, 2, 3]);
      }
      await tester.runAsync(
        () => syllableRepo.replaceAllFromEntries(const [aa1, baau2, bak6]),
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
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();

      // SafeArea is present, no description text, full width without 520dp cap, and '-' replaces '∅'.
      expect(find.byType(SafeArea), findsAtLeastNWidgets(1));
      expect(tester.getSize(find.byType(ListView).last).width, 800.0);
      expect(find.textContaining('∅'), findsNothing);
      expect(find.textContaining('Tap any syllable'), findsNothing);
      expect(find.text('-'), findsOneWidget);

      // Default pool is All Recorded, so finals from pri0, pri1, and pri2 are present
      // and ordered by vowel family (aa, aau, ak — not alphabetical aa, ak, aau).
      final aaFinder = find.text('aa');
      final aauFinder = find.text('aau');
      final akFinder = find.text('ak');
      expect(aaFinder, findsOneWidget);
      expect(aauFinder, findsOneWidget);
      expect(akFinder, findsOneWidget);
      expect(
        tester.getTopLeft(aauFinder).dx,
        lessThan(tester.getTopLeft(akFinder).dx),
      );

      // Comparison bar is hidden before any sound is tapped.
      expect(find.byType(ReorderableListView), findsNothing);

      // Tap tone 1 for aa1: plays audio and adds aa1 chip.
      await tester.tap(find.text('1'));
      await tester.pumpAndSettle();
      expect(audio.playedPaths.last, endsWith('aa/1/aa1.opus'));
      expect(find.byType(ReorderableListView), findsOneWidget);
      expect(find.text('aa1'), findsOneWidget);

      // Tapping aa1 tone again does not duplicate the chip.
      await tester.tap(find.text('1'));
      await tester.pumpAndSettle();
      expect(find.text('aa1'), findsOneWidget);
      expect(audio.playedPaths.length, 2);

      // Select 'aau' final and tap tone 2 for baau2.
      await tester.tap(aauFinder);
      await tester.pumpAndSettle();
      await tester.tap(find.text('2'));
      await tester.pumpAndSettle();
      expect(audio.playedPaths.last, endsWith('aau/2/baau2.opus'));
      expect(find.text('aa1'), findsOneWidget);
      expect(find.text('baau2'), findsOneWidget);

      // Tapping an existing comparison chip plays its audio.
      await tester.tap(find.text('aa1'));
      await tester.pumpAndSettle();
      expect(audio.playedPaths.last, endsWith('aa/1/aa1.opus'));

      // Initially aa1 is to the left of baau2.
      expect(
        tester.getTopLeft(find.text('aa1')).dx,
        lessThan(tester.getTopLeft(find.text('baau2')).dx),
      );

      // Long-press drag baau2 left to reorder before aa1.
      final dragStart = tester.getCenter(find.text('baau2'));
      final aa1TopLeft = tester.getTopLeft(find.text('aa1'));
      final dragGesture = await tester.startGesture(dragStart);
      await tester.pump(const Duration(milliseconds: 600));
      for (var step = 1; step <= 6; step++) {
        final targetX =
            dragStart.dx + (aa1TopLeft.dx - 10 - dragStart.dx) * (step / 6);
        await dragGesture.moveTo(Offset(targetX, dragStart.dy));
        await tester.pump(const Duration(milliseconds: 20));
      }
      await dragGesture.up();
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.text('baau2')).dx,
        lessThan(tester.getTopLeft(find.text('aa1')).dx),
      );

      // Open AppBar pool settings: only Standard and All Recorded are shown.
      await tester.tap(find.byIcon(Icons.settings_outlined));
      await tester.pumpAndSettle();
      expect(find.text('Standard (2,520)'), findsOneWidget);
      expect(find.text('All Recorded (5,358)'), findsOneWidget);
      expect(find.textContaining('All Tones'), findsNothing);

      // Switch to Standard: pri1/pri2 finals disappear, comparison chips stay.
      await tester.tap(
        find.ancestor(
          of: find.text('Standard (2,520)'),
          matching: find.byType(CheckedPopupMenuItem<DatasetTier>),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      expect(find.text('aa'), findsOneWidget);
      expect(find.text('aau'), findsNothing);
      expect(find.text('ak'), findsNothing);
      expect(find.text('baau2'), findsOneWidget);
      expect(find.text('aa1'), findsOneWidget);

      // Vertically flicking a chip dismisses it.
      await tester.fling(find.text('baau2'), const Offset(0, -300), 1000);
      await tester.pumpAndSettle();
      expect(find.text('baau2'), findsNothing);
      expect(find.text('aa1'), findsOneWidget);

      // Dismissing the last chip hides the comparison bar again.
      await tester.fling(find.text('aa1'), const Offset(0, 300), 1000);
      await tester.pumpAndSettle();
      expect(find.text('aa1'), findsNothing);
      expect(find.byType(ReorderableListView), findsNothing);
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
