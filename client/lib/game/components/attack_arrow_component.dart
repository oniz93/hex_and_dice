import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flame/components.dart';
import '../animation/combat_feedback.dart';

/// Animated projectile effect that travels from attacker to defender.
/// The visual style depends on the attacker (bullet, sniper beam, plasma,
/// mech shell, structure emplacement). Includes a muzzle flash at the origin
/// and a coloured impact burst at the destination.
class AttackArrowComponent extends PositionComponent {
  final Vector2 from;
  final Vector2 to;
  final double duration; // seconds for the projectile to travel
  final ProjectileStyle style;
  final bool hit;
  final VoidCallback? onComplete;
  final VoidCallback? onImpact;

  double _elapsed = 0;
  bool _done = false;
  bool _impactFired = false;
  bool _completeFired = false;

  // Trail history: list of recent positions for the tail effect
  final List<Vector2> _trail = [];
  static const int _maxTrailLength = 10;
  static const double _impactHold = 0.16;
  static const double _muzzleDuration = 0.12;

  AttackArrowComponent({
    required this.from,
    required this.to,
    this.duration = 0.35,
    this.style = ProjectileStyle.bullet,
    this.hit = true,
    this.onComplete,
    this.onImpact,
  }) {
    priority = 100; // Draw above everything
  }

  double get elapsed => _elapsed;
  bool get isDone => _done;
  bool get impactFired => _impactFired;

  Color get _styleColor {
    switch (style) {
      case ProjectileStyle.bullet:
        return const Color(0xFFFFEB3B);
      case ProjectileStyle.beam:
        return const Color(0xFF80D8FF);
      case ProjectileStyle.plasma:
        return const Color(0xFFE040FB);
      case ProjectileStyle.shell:
        return const Color(0xFFFF9800);
      case ProjectileStyle.emplacement:
        return const Color(0xFFFF5252);
    }
  }

  @override
  void update(double dt) {
    super.update(dt);
    _elapsed += dt;

    if (_done) {
      if (!_completeFired && _elapsed >= duration + _impactHold) {
        _completeFired = true;
        onComplete?.call();
        removeFromParent();
      }
      return;
    }

    final t = (_elapsed / duration).clamp(0.0, 1.0);
    final current = Vector2(
      from.x + (to.x - from.x) * t,
      from.y + (to.y - from.y) * t,
    );
    if (t > 0) {
      _trail.add(current.clone());
      if (_trail.length > _maxTrailLength) {
        _trail.removeAt(0);
      }
    }

    if (t >= 1.0) {
      _done = true;
      if (!_impactFired) {
        _impactFired = true;
        onImpact?.call();
      }
    }
  }

  @override
  void render(Canvas canvas) {
    super.render(canvas);

    final t = (_elapsed / duration).clamp(0.0, 1.0);
    final current = Vector2(
      from.x + (to.x - from.x) * t,
      from.y + (to.y - from.y) * t,
    );
    final color = _styleColor;

    // Muzzle flash at the attacker for the first moments of flight.
    if (_elapsed < _muzzleDuration) {
      _renderMuzzleFlash(canvas, color);
    }

    if (!_done) {
      // Style-specific trail.
      if (style == ProjectileStyle.beam) {
        // Long straight beam from origin to the tip.
        _renderBeam(canvas, current, color);
      } else if (_trail.length >= 2) {
        for (int i = 1; i < _trail.length; i++) {
          final frac = i / _trail.length;
          final trailPaint = Paint()
            ..color = color.withValues(alpha: frac * 0.65)
            ..strokeWidth = _trailWidth * (0.4 + frac)
            ..strokeCap = StrokeCap.round
            ..style = PaintingStyle.stroke;
          canvas.drawLine(
            Offset(_trail[i - 1].x, _trail[i - 1].y),
            Offset(_trail[i].x, _trail[i].y),
            trailPaint,
          );
        }
      }

      _renderProjectile(canvas, current, color, t);
    } else {
      // Impact burst at destination.
      _renderImpact(canvas, color);
    }
  }

  double get _trailWidth {
    switch (style) {
      case ProjectileStyle.bullet:
        return 2.2;
      case ProjectileStyle.beam:
        return 3.0;
      case ProjectileStyle.plasma:
        return 4.0;
      case ProjectileStyle.shell:
        return 5.0;
      case ProjectileStyle.emplacement:
        return 3.5;
    }
  }

  void _renderMuzzleFlash(Canvas canvas, Color color) {
    final t = (_elapsed / _muzzleDuration).clamp(0.0, 1.0);
    final opacity = 1.0 - t;
    final radius = 7.0 + t * 9.0;
    final center = Offset(from.x, from.y);

    canvas.drawCircle(
      center,
      radius * 0.55,
      Paint()
        ..color = color.withValues(alpha: 0.75 * opacity)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    final rayPaint = Paint()
      ..color = Colors.white.withValues(alpha: opacity)
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;
    for (int i = 0; i < 8; i++) {
      final angle = i * pi / 4 + t * 0.6;
      final inner = 2.5 + t * 2;
      final outer = (i.isEven ? radius : radius * 0.65);
      canvas.drawLine(
        center + Offset(cos(angle) * inner, sin(angle) * inner),
        center + Offset(cos(angle) * outer, sin(angle) * outer),
        rayPaint,
      );
    }
  }

  void _renderBeam(Canvas canvas, Vector2 current, Color color) {
    final origin = Offset(from.x, from.y);
    final tip = Offset(current.x, current.y);
    canvas.drawLine(
      origin,
      tip,
      Paint()
        ..color = color.withValues(alpha: 0.55)
        ..strokeWidth = 6
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    canvas.drawLine(
      origin,
      tip,
      Paint()
        ..color = color
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawLine(
      origin,
      tip,
      Paint()
        ..color = Colors.white
        ..strokeWidth = 1.0
        ..strokeCap = StrokeCap.round,
    );
  }

  void _renderProjectile(Canvas canvas, Vector2 current, Color color, double t) {
    final center = Offset(current.x, current.y);
    final angle = atan2(to.y - from.y, to.x - from.x);

    switch (style) {
      case ProjectileStyle.bullet:
        canvas.drawCircle(
          center,
          6,
          Paint()
            ..color = color.withValues(alpha: 0.45)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
        );
        canvas.drawCircle(center, 3.2, Paint()..color = color);
        canvas.drawCircle(center, 1.4, Paint()..color = Colors.white);
        _drawArrowhead(canvas, center, angle, color, length: 8, spread: 0.5);
        break;
      case ProjectileStyle.beam:
        final tip = Offset(current.x, current.y);
        canvas.drawCircle(
          tip,
          5,
          Paint()
            ..color = color.withValues(alpha: 0.5)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
        );
        canvas.drawCircle(tip, 2.8, Paint()..color = Colors.white);
        break;
      case ProjectileStyle.plasma:
        final pulse = 4.0 + sin(_elapsed * 48) * 1.2;
        canvas.drawCircle(
          center,
          pulse + 4,
          Paint()
            ..color = color.withValues(alpha: 0.45)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
        );
        canvas.drawCircle(center, pulse, Paint()..color = color);
        canvas.drawCircle(center, pulse * 0.5, Paint()..color = Colors.white);
        break;
      case ProjectileStyle.shell:
        // Rocket body aligned with travel direction.
        canvas.save();
        canvas.translate(center.dx, center.dy);
        canvas.rotate(angle);
        canvas.drawOval(
          const Rect.fromLTWH(-7, -3.2, 14, 6.4),
          Paint()..color = color,
        );
        canvas.drawOval(
          const Rect.fromLTWH(-7, -3.2, 14, 6.4),
          Paint()
            ..color = Colors.white.withValues(alpha: 0.8)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1,
        );
        // Exhaust flame behind the rocket.
        final flame = Path()
          ..moveTo(-7, -2.5)
          ..lineTo(-14 - sin(_elapsed * 70) * 2, 0)
          ..lineTo(-7, 2.5)
          ..close();
        canvas.drawPath(flame, Paint()..color = const Color(0xFFFFEB3B));
        canvas.restore();
        break;
      case ProjectileStyle.emplacement:
        canvas.save();
        canvas.translate(center.dx, center.dy);
        canvas.rotate(angle + _elapsed * 20);
        final diamond = Path()
          ..moveTo(0, -5)
          ..lineTo(5, 0)
          ..lineTo(0, 5)
          ..lineTo(-5, 0)
          ..close();
        canvas.drawPath(diamond, Paint()..color = color);
        canvas.drawPath(
          diamond,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2,
        );
        canvas.restore();
        break;
    }
  }

  void _drawArrowhead(Canvas canvas, Offset tip, double angle, Color color,
      {double length = 8, double spread = 0.5}) {
    final left = tip - Offset(cos(angle - spread) * length, sin(angle - spread) * length);
    final right = tip - Offset(cos(angle + spread) * length, sin(angle + spread) * length);
    final path = Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo(left.dx, left.dy)
      ..lineTo(right.dx, right.dy)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  void _renderImpact(Canvas canvas, Color color) {
    final progress = ((_elapsed - duration) / _impactHold).clamp(0.0, 1.0);
    final fade = 1.0 - progress;
    final center = Offset(to.x, to.y);
    final burstColor = hit ? color : const Color(0xFFB0BEC5);
    final radius = 8.0 + progress * 14.0;

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = burstColor.withValues(alpha: 0.55 * fade)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
    canvas.drawCircle(
      center,
      radius * 0.5,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.65 * fade)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );

    if (!hit) {
      // Small grey cross for a miss.
      final crossPaint = Paint()
        ..color = Colors.white.withValues(alpha: fade)
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(center + const Offset(-4, -4), center + const Offset(4, 4), crossPaint);
      canvas.drawLine(center + const Offset(4, -4), center + const Offset(-4, 4), crossPaint);
    }
  }
}
