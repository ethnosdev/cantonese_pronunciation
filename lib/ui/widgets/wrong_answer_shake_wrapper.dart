import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Applies a one-shot ±4 px horizontal shake when [isWrong] transitions true.
class WrongAnswerShakeWrapper extends StatefulWidget {
  const WrongAnswerShakeWrapper({
    super.key,
    required this.isWrong,
    required this.child,
  });

  final bool isWrong;
  final Widget child;

  @override
  State<WrongAnswerShakeWrapper> createState() =>
      _WrongAnswerShakeWrapperState();
}

class _WrongAnswerShakeWrapperState extends State<WrongAnswerShakeWrapper>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
  );

  @override
  void initState() {
    super.initState();
    if (widget.isWrong) {
      _controller.forward(from: 0.0);
    }
  }

  @override
  void didUpdateWidget(covariant WrongAnswerShakeWrapper oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isWrong && widget.isWrong) {
      _controller.forward(from: 0.0);
    } else if (oldWidget.isWrong && !widget.isWrong) {
      _controller.reset();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = _controller.value;
        final dx = _controller.isAnimating
            ? math.sin(t * math.pi * 4) * 4.0 * (1.0 - t)
            : 0.0;
        return Transform.translate(offset: Offset(dx, 0), child: child);
      },
      child: widget.child,
    );
  }
}
