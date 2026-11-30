import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/audio_bundle_repository.dart';

/// Lifecycle states for the bundled audio preparation gate.
enum BundleStatus {
  checking,
  missing,
  corrupted,
  loadingAsset,
  extracting,
  importing,
  ready,
  error,
}

/// Manages bundled audio verification, first-run extraction, and auto-repair.
class BundleController extends ChangeNotifier {
  BundleController(this._repository);

  final AudioBundleRepository _repository;

  BundleStatus _status = BundleStatus.checking;
  double? _progress;
  String? _errorMessage;
  bool _hasUsableBundle = false;
  Future<void>? _activeInstall;

  BundleStatus get status => _status;
  double? get progress => _progress;
  String? get errorMessage => _errorMessage;
  bool get hasUsableBundle => _hasUsableBundle;

  AudioBundleRepository get repository => _repository;

  /// Verifies extracted audio state and extracts from app assets if needed.
  Future<void> checkInitialStatus({bool autoInstall = true}) async {
    _status = BundleStatus.checking;
    _errorMessage = null;
    notifyListeners();

    try {
      await _repository.cleanupOrphanedArtifacts();
      final ready = await _repository.isBundleReady();
      if (ready) {
        _hasUsableBundle = true;
        _status = BundleStatus.ready;
        notifyListeners();
        return;
      }
      _hasUsableBundle = false;
      if (!autoInstall) {
        _status = BundleStatus.missing;
        notifyListeners();
        return;
      }
    } catch (e) {
      _hasUsableBundle = false;
      _status = BundleStatus.error;
      _errorMessage = e.toString();
      notifyListeners();
      return;
    }

    await installOrRepair();
  }

  /// Extracts and imports audio metadata from the bundled asset archive.
  Future<void> installOrRepair() {
    final inFlight = _activeInstall;
    if (inFlight != null) return inFlight;

    final future = _performInstallOrRepair().whenComplete(() {
      _activeInstall = null;
    });
    _activeInstall = future;
    return future;
  }

  Future<void> _performInstallOrRepair() async {
    _errorMessage = null;
    _progress = null;
    _status = BundleStatus.loadingAsset;
    notifyListeners();

    try {
      await _repository.installOrRepair(
        onProgress: (stage, progress) {
          _status = _mapStage(stage);
          _progress = progress;
          notifyListeners();
        },
      );
      _hasUsableBundle = true;
      _status = BundleStatus.ready;
      _progress = 1.0;
    } catch (e) {
      _hasUsableBundle = false;
      _status = BundleStatus.error;
      _errorMessage = e.toString();
    }
    notifyListeners();
  }

  /// Marks the bundle corrupted when a runtime audio file fails to open and
  /// triggers re-extraction from the bundled asset archive.
  void markCorrupted(String reason) {
    _hasUsableBundle = false;
    _status = BundleStatus.corrupted;
    _errorMessage = reason;
    notifyListeners();
    unawaited(installOrRepair());
  }

  BundleStatus _mapStage(BundleInstallStage stage) {
    switch (stage) {
      case BundleInstallStage.loadingAsset:
        return BundleStatus.loadingAsset;
      case BundleInstallStage.extracting:
        return BundleStatus.extracting;
      case BundleInstallStage.importing:
        return BundleStatus.importing;
    }
  }
}
