import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../state/bundle_controller.dart';
import 'app_logo.dart';

/// First-launch and audio-repair preparation screen with animated logo,
/// equalizer wave, stage progress bar, and retry UI on failure.
class BundlePreparingScreen extends StatelessWidget {
  const BundlePreparingScreen({super.key, required this.bundleController});

  final BundleController bundleController;

  @override
  Widget build(BuildContext context) {
    final status = bundleController.status;
    final isError = status == BundleStatus.error;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: isError
                  ? _ErrorStateView(
                      bundleController: bundleController,
                      scheme: scheme,
                      theme: theme,
                    )
                  : _PreparingStateView(
                      status: status,
                      explicitProgress: bundleController.progress,
                      disableAnimations: disableAnimations,
                      scheme: scheme,
                      theme: theme,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PreparingStateView extends StatelessWidget {
  const _PreparingStateView({
    required this.status,
    required this.explicitProgress,
    required this.disableAnimations,
    required this.scheme,
    required this.theme,
  });

  final BundleStatus status;
  final double? explicitProgress;
  final bool disableAnimations;
  final ColorScheme scheme;
  final ThemeData theme;

  double _targetProgress() {
    if (explicitProgress != null) {
      return explicitProgress!.clamp(0.0, 1.0);
    }
    switch (status) {
      case BundleStatus.checking:
      case BundleStatus.missing:
        return 0.12;
      case BundleStatus.corrupted:
        return 0.18;
      case BundleStatus.loadingAsset:
        return 0.34;
      case BundleStatus.extracting:
        return 0.68;
      case BundleStatus.importing:
        return 0.90;
      case BundleStatus.ready:
        return 1.0;
      case BundleStatus.error:
        return 0.0;
    }
  }

  String _stageLabel() {
    switch (status) {
      case BundleStatus.checking:
        return 'Checking audio library…';
      case BundleStatus.loadingAsset:
        return 'Loading audio pack…';
      case BundleStatus.extracting:
        return 'Extracting Cantonese syllables…';
      case BundleStatus.importing:
        return 'Indexing syllable catalog…';
      case BundleStatus.corrupted:
        return 'Repairing audio library…';
      case BundleStatus.missing:
      case BundleStatus.ready:
      case BundleStatus.error:
        return 'Preparing audio…';
    }
  }

  @override
  Widget build(BuildContext context) {
    final targetProgress = _targetProgress();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _AnimatedLogoHalo(disableAnimations: disableAnimations),
        const SizedBox(height: 16),
        Text(
          'Cantonese Pronunciation',
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.bold,
            color: scheme.onSurface,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 28),
        _AudioWaveIndicator(disableAnimations: disableAnimations),
        const SizedBox(height: 20),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 260),
          child: TweenAnimationBuilder<double>(
            tween: Tween<double>(end: targetProgress),
            duration: disableAnimations
                ? Duration.zero
                : const Duration(milliseconds: 380),
            curve: Curves.easeOutCubic,
            builder: (context, value, _) {
              return ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  minHeight: 6,
                  value: value,
                  backgroundColor: scheme.surfaceContainerHighest,
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 12),
        Text(
          _stageLabel(),
          style: theme.textTheme.bodyMedium?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

class _ErrorStateView extends StatelessWidget {
  const _ErrorStateView({
    required this.bundleController,
    required this.scheme,
    required this.theme,
  });

  final BundleController bundleController;
  final ColorScheme scheme;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const AppLogo(size: 80),
        const SizedBox(height: 14),
        Text(
          'Cantonese Pronunciation',
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.bold,
            color: scheme.onSurface,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 24),
        Text(
          'Unable to Prepare Audio',
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w600,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 10),
        if (bundleController.errorMessage != null)
          Text(
            bundleController.errorMessage!,
            style: TextStyle(color: scheme.error),
            textAlign: TextAlign.center,
          ),
        const SizedBox(height: 18),
        FilledButton(
          onPressed: bundleController.installOrRepair,
          child: const Text('Retry'),
        ),
      ],
    );
  }
}

class _AnimatedLogoHalo extends StatefulWidget {
  const _AnimatedLogoHalo({required this.disableAnimations});

  final bool disableAnimations;

  @override
  State<_AnimatedLogoHalo> createState() => _AnimatedLogoHaloState();
}

class _AnimatedLogoHaloState extends State<_AnimatedLogoHalo>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    );
    if (!widget.disableAnimations) {
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant _AnimatedLogoHalo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.disableAnimations && _controller.isAnimating) {
      _controller.stop();
      _controller.value = 0.0;
    } else if (!widget.disableAnimations && !_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 164,
      height: 164,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          final t = widget.disableAnimations ? 0.0 : _controller.value;
          final scale = widget.disableAnimations
              ? 1.0
              : 0.97 + 0.05 * (0.5 - 0.5 * math.cos(2 * math.pi * t));
          return Stack(
            alignment: Alignment.center,
            children: [
              if (!widget.disableAnimations)
                CustomPaint(
                  size: const Size.square(164),
                  painter: _RippleHaloPainter(
                    progress: t,
                    color: scheme.primary,
                  ),
                ),
              Transform.scale(scale: scale, child: child),
            ],
          );
        },
        child: const AppLogo(size: 96),
      ),
    );
  }
}

class _RippleHaloPainter extends CustomPainter {
  const _RippleHaloPainter({
    required this.progress,
    required this.color,
  });

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height * 0.44);
    final minRadius = size.width * 0.30;
    final maxRadius = size.width * 0.49;

    for (final offset in const [0.0, 0.5]) {
      final phase = (progress + offset) % 1.0;
      final eased = Curves.easeOut.transform(phase);
      final radius = minRadius + (maxRadius - minRadius) * eased;
      final alpha = (1.0 - phase) * 0.26;
      final paint = Paint()
        ..color = color.withValues(alpha: alpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0;
      canvas.drawCircle(center, radius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _RippleHaloPainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.color != color;
  }
}

class _AudioWaveIndicator extends StatefulWidget {
  const _AudioWaveIndicator({required this.disableAnimations});

  final bool disableAnimations;

  @override
  State<_AudioWaveIndicator> createState() => _AudioWaveIndicatorState();
}

class _AudioWaveIndicatorState extends State<_AudioWaveIndicator>
    with SingleTickerProviderStateMixin {
  static const List<double> _envelope = [
    0.55,
    0.80,
    0.95,
    1.00,
    0.95,
    0.80,
    0.55,
  ];

  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
    if (!widget.disableAnimations) {
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant _AudioWaveIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.disableAnimations && _controller.isAnimating) {
      _controller.stop();
      _controller.value = 0.0;
    } else if (!widget.disableAnimations && !_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final accentColor = isDark
        ? const Color(0xFF4FD8C8)
        : const Color(0xFF14B0A2);
    const maxHeight = 40.0;
    const minHeight = 10.0;

    return Semantics(
      label: 'Preparing audio animation',
      child: SizedBox(
        height: maxHeight,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final t = widget.disableAnimations ? 0.25 : _controller.value;
            return Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                for (var i = 0; i < _envelope.length; i++) ...[
                  if (i > 0) const SizedBox(width: 6),
                  Builder(
                    builder: (context) {
                      final wave = widget.disableAnimations
                          ? 0.7
                          : 0.5 +
                                0.5 *
                                    math.sin(2 * math.pi * t - i * 0.75);
                      final barHeight =
                          minHeight +
                          (maxHeight - minHeight) * wave * _envelope[i];
                      return Container(
                        width: 5,
                        height: barHeight,
                        decoration: BoxDecoration(
                          color: i.isEven ? scheme.primary : accentColor,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      );
                    },
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}
