import 'package:flame/components.dart';
import 'package:flutter/material.dart';

/// Floating damage/miss/crit/fumble/capture label that drifts upward and fades.
class FloatingTextComponent extends PositionComponent {
  final String text;
  final Color color;
  final double fontSize;
  final double riseDistance;
  final double duration;

  double _elapsed = 0;

  FloatingTextComponent({
    required Vector2 position,
    required this.text,
    required this.color,
    this.fontSize = 14,
    this.riseDistance = 28,
    this.duration = 0.9,
  }) {
    this.position = position.clone();
    priority = 300;
  }

  double get elapsed => _elapsed;
  bool get isDone => _elapsed >= duration;

  @override
  void update(double dt) {
    super.update(dt);
    _elapsed += dt;
    if (_elapsed >= duration) {
      removeFromParent();
    }
  }

  @override
  void render(Canvas canvas) {
    final t = (_elapsed / duration).clamp(0.0, 1.0);
    final opacity = t < 0.65 ? 1.0 : (1.0 - (t - 0.65) / 0.35).clamp(0.0, 1.0);
    final dy = -riseDistance * t;

    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color.withValues(alpha: opacity),
          fontSize: fontSize,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.5,
          shadows: const [
            Shadow(color: Colors.black, blurRadius: 3, offset: Offset(1, 1)),
          ],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    canvas.save();
    canvas.translate(-painter.width / 2, -painter.height / 2 + dy);
    painter.paint(canvas, Offset.zero);
    canvas.restore();
  }
}
