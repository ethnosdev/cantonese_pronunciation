import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:cantonese_pronunciation/core/curriculum.dart';
import 'package:cantonese_pronunciation/core/lesson_spec.dart';
import 'package:cantonese_pronunciation/core/syllable_models.dart';
import 'package:cantonese_pronunciation/data/audio_bundle_repository.dart';
import 'package:cantonese_pronunciation/data/database_helper.dart';
import 'package:cantonese_pronunciation/data/progress_repository.dart';
import 'package:cantonese_pronunciation/data/stats_repository.dart';
import 'package:cantonese_pronunciation/data/syllable_repository.dart';
import 'package:cantonese_pronunciation/state/bundle_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

List<int> _buildTestZip({
  required List<Map<String, Object?>> syllables,
  List<ArchiveFile> extraFiles = const [],
}) {
  final archive = Archive();
  final catalogBytes = utf8.encode(
    jsonEncode({
      'version': 1,
      'speaker': 'kt',
      'format': 'opus',
      'syllables': syllables,
    }),
  );
  archive.addFile(
    ArchiveFile('syllables.json', catalogBytes.length, catalogBytes),
  );
  for (final s in syllables) {
    final path = s['path'] as String;
    final audio = utf8.encode('OggS-test-$path');
    archive.addFile(ArchiveFile(path, audio.length, audio));
  }
  for (final f in extraFiles) {
    archive.addFile(f);
  }
  return ZipEncoder().encode(archive);
}

void main() {
  sqfliteFfiInit();

  late Directory rootDir;
  late Directory supportDir;
  late DatabaseHelper dbHelper;
  late SyllableRepository syllableRepo;
  late StatsRepository statsRepo;
  final excludedPaths = <String>[];

  final sampleEntries = [
    {
      'syllable': 'aa1',
      'path': 'aa/1/aa1.opus',
      'initial': '',
      'nucleus': 'aa',
      'coda': '',
      'tone': 1,
      'initialGroup': 0,
      'priority': 0,
    },
    {
      'syllable': 'm4',
      'path': 'm/4/m4.opus',
      'initial': '',
      'nucleus': '',
      'coda': 'm',
      'tone': 4,
      'initialGroup': 0,
      'priority': 0,
    },
  ];

  setUp(() async {
    rootDir = await Directory.systemTemp.createTemp('cantonese_test_');
    supportDir = Directory(p.join(rootDir.path, 'support'))..createSync();
    excludedPaths.clear();
    dbHelper = DatabaseHelper(
      factory: databaseFactoryFfi,
      supportDirProvider: () async => supportDir,
    );
    syllableRepo = SyllableRepository(dbHelper);
    statsRepo = StatsRepository(dbHelper);
  });

  tearDown(() async {
    await dbHelper.close();
    if (rootDir.existsSync()) {
      await rootDir.delete(recursive: true);
    }
  });

  test('installs valid bundled zip, verifies offline with zero reloads, and preserves stats on repair', () async {
    final zipBytes = Uint8List.fromList(_buildTestZip(syllables: sampleEntries));

    var assetLoads = 0;
    final repo = AudioBundleRepository(
      syllableRepository: syllableRepo,
      databaseHelper: dbHelper,
      assetZipLoader: () async {
        assetLoads++;
        return zipBytes;
      },
      supportDirProvider: () async => supportDir,
      excludeFromBackup: (path) async => excludedPaths.add(path),
      freeSpaceProvider: (_) async => 200 * 1024 * 1024,
      expectedFileCount: 2,
    );

    expect(await repo.isBundleReady(), isFalse);
    await repo.installOrRepair(onProgress: (_, _) {});
    expect(assetLoads, 1);
    expect(await repo.isBundleReady(), isTrue);
    expect(excludedPaths.length, 2);

    // Offline readiness check makes zero extra asset loads.
    expect(await repo.isBundleReady(), isTrue);
    expect(assetLoads, 1);

    // Record stats + settings, then repair and verify stats remain intact.
    await statsRepo.recordAttempt(
      GradingResult(
        target: SyllableEntry.fromDbRow({
          'syllable': 'aa1',
          'path': 'aa/1/aa1.opus',
          'initial': '',
          'nucleus': 'aa',
          'coda': '',
          'tone': 1,
          'initial_group': 0,
          'priority': 0,
        }),
        guessedKey: const SyllableKey(
          initial: '',
          nucleus: 'aa',
          coda: '',
          tone: 3,
        ),
        guessedEntry: null,
        grades: const {
          ComponentType.tone: ComponentGrade(
            component: ComponentType.tone,
            expected: '1',
            guessed: '3',
            isCorrect: false,
          ),
        },
        statsComponents: const [ComponentType.tone],
        autoNormalizedSyllabicNasal: false,
        toneFamily: const [],
      ),
    );
    await statsRepo.saveSettings(
      const AppSettings(constraintMode: ConstraintMode.guided),
    );

    await repo.installOrRepair(onProgress: (_, _) {});
    expect(assetLoads, 2);
    expect((await statsRepo.loadTopConfusions()).first.count, 1);
    expect(
      (await statsRepo.loadSettings()).constraintMode,
      ConstraintMode.guided,
    );
  });

  test('auto-extracts on checkInitialStatus, triggers re-extract on version bump, and rejects Zip-Slip', () async {
    final goodZip = Uint8List.fromList(_buildTestZip(syllables: sampleEntries));

    var failLoad = false;
    final repo = AudioBundleRepository(
      syllableRepository: syllableRepo,
      databaseHelper: dbHelper,
      assetZipLoader: () async {
        if (failLoad) throw StateError('Asset load error');
        return goodZip;
      },
      supportDirProvider: () async => supportDir,
      excludeFromBackup: (_) async {},
      freeSpaceProvider: (_) async => 200 * 1024 * 1024,
      expectedFileCount: 2,
    );

    final controller = BundleController(repo);
    await controller.checkInitialStatus();
    expect(controller.hasUsableBundle, isTrue);
    expect(controller.status, BundleStatus.ready);

    // Bumping expectedBundleVersion marks the existing installation stale.
    final v2Repo = AudioBundleRepository(
      syllableRepository: syllableRepo,
      databaseHelper: dbHelper,
      assetZipLoader: () async => goodZip,
      supportDirProvider: () async => supportDir,
      excludeFromBackup: (_) async {},
      freeSpaceProvider: (_) async => 200 * 1024 * 1024,
      expectedBundleVersion: 2,
      expectedFileCount: 2,
    );
    expect(await v2Repo.isBundleReady(), isFalse);

    // Failure on forced re-extract enters error state cleanly.
    failLoad = true;
    await controller.installOrRepair();
    expect(controller.hasUsableBundle, isFalse);
    expect(controller.status, BundleStatus.error);
    expect(controller.errorMessage, isNotNull);

    // Zip-Slip path traversal rejection.
    final evilEntry = ArchiveFile('../evil.txt', 4, utf8.encode('pwn!'));
    final evilZip = Uint8List.fromList(
      _buildTestZip(
        syllables: sampleEntries,
        extraFiles: [evilEntry],
      ),
    );
    final evilRepo = AudioBundleRepository(
      syllableRepository: syllableRepo,
      databaseHelper: dbHelper,
      assetZipLoader: () async => evilZip,
      supportDirProvider: () async => supportDir,
      excludeFromBackup: (_) async {},
      freeSpaceProvider: (_) async => 200 * 1024 * 1024,
      expectedFileCount: 2,
    );

    await expectLater(
      () => evilRepo.installOrRepair(onProgress: (_, _) {}),
      throwsA(isA<FormatException>()),
    );
  });

  test('installs bundled assets/audio/kt_audio_opus_v1.zip end-to-end and includes CC BY 4.0 license asset', () async {
    final licenseFile = File('assets/audio/LICENSE.txt');
    expect(licenseFile.existsSync(), isTrue);
    final licenseText = await licenseFile.readAsString();
    expect(licenseText, contains('CC BY 4.0'));
    expect(licenseText, contains('jyut.net'));

    final realZip = File('assets/audio/kt_audio_opus_v1.zip');
    expect(realZip.existsSync(), isTrue);
    final bytes = await realZip.readAsBytes();
    final repo = AudioBundleRepository(
      syllableRepository: syllableRepo,
      databaseHelper: dbHelper,
      assetZipLoader: () async => bytes,
      supportDirProvider: () async => supportDir,
      excludeFromBackup: (_) async {},
      freeSpaceProvider: (_) async => 200 * 1024 * 1024,
    );

    await repo.installOrRepair(onProgress: (_, _) {});
    expect(await repo.isBundleReady(), isTrue);
    expect(await syllableRepo.countSyllables(), 5358);
  });

  test('schema v1 creates progress/review tables and isolates ThemeMode from AppSettings', () async {
    final fixedNow = DateTime.utc(2026, 11, 25, 12);
    final progressRepo = ProgressRepository(dbHelper, clock: () => fixedNow);

    await progressRepo.ensureLesson1Unlocked();
    final progress = await progressRepo.loadAllLessonProgress();
    expect(progress['u1_l1_high_vs_low']?.status, LessonStatus.unlocked);
    expect(progress['u1_l1_high_vs_low']?.updatedAt, fixedNow);

    // Save dark theme, then save Sandbox AppSettings without clobbering theme.
    await statsRepo.saveThemeMode(ThemeMode.dark);
    await statsRepo.saveSettings(
      const AppSettings(
        tier: DatasetTier.pri0And1,
        constraintMode: ConstraintMode.guided,
        focusFilter: TonesOnlyFilter(),
        autoPlay: false,
      ),
    );
    expect(await statsRepo.loadThemeMode(), ThemeMode.dark);
    expect(await statsRepo.loadAutoPlay(), isFalse);

    // Reset clears review items and re-unlocks Lesson 1.1 cleanly.
    await progressRepo.completeLessonAttempt(
      lessonId: 'u1_l1_high_vs_low',
      accuracy: 1.0,
      passed: true,
      nextLessonId: 'u1_l2_rising_2',
      skillsToSeed: Curriculum.lessonById('u1_l1_high_vs_low')!.seedSkills,
      completedAt: fixedNow,
    );
    expect(await progressRepo.countCompletedLessons(), 1);
    await progressRepo.resetLearningProgress(fixedNow.add(const Duration(hours: 1)));
    expect(await progressRepo.countCompletedLessons(), 0);
    expect(
      (await progressRepo.loadAllLessonProgress())['u1_l1_high_vs_low']?.status,
      LessonStatus.unlocked,
    );
  });
}
