import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flame/components.dart';
import '../../models/troop.dart';
import '../../models/enums.dart';
import '../animation/unit_animation.dart';
import '../hex/cube_coord.dart';
import '../hex/hex_layout.dart';

class TroopComponent extends PositionComponent {
  Troop troop;
  final HexLayout layout;

  /// Single base sprite (fallback when the atlas is not available).
  final Sprite? sprite;

  /// 16 atlas frames: rows idle / walk / attack / death, 4 columns each.
  final List<Sprite>? frames;

  final UnitAnimController anim = UnitAnimController();
  Color teamColor;

  // Flash/shake animation state
  bool _isFlashing = false;
  double _flashTimer = 0;
  VoidCallback? _onFlashComplete;
  static const double _flashDuration = 0.5;
  static const double _flashHalfCycle = 0.125;

  // Movement tween between hexes
  MoveTween? _moveTween;
  static const double moveDuration = 0.3;

  // Death state
  VoidCallback? _onDeathComplete;
  bool _deathNotified = false;

  Vector2 _basePosition = Vector2.zero();

  TroopComponent({
    required this.troop,
    required this.layout,
    required this.teamColor,
    this.sprite,
    this.frames,
  }) {
    anchor = Anchor.center;
    // Native sprite size (32x32) keeps the pixel art crisp.
    size = Vector2(32, 32);
    priority = 5;
    _basePosition = _hexPixel(troop.hex);
    position = _basePosition.clone();
    anim.onOneShotComplete = _handleOneShotComplete;
  }

  Vector2 _hexPixel(CubeCoord hex) {
    final pos = layout.hexToPixel(hex);
    return Vector2(pos.dx, pos.dy);
  }

  UnitAnimState get animState => anim.state;
  bool get isMoving => _moveTween != null;
  bool get isDying => anim.state == UnitAnimState.death;

  void updateTroop(Troop newTroop, Color newColor) {
    final oldHex = troop.hex;
    troop = newTroop;
    teamColor = newColor;

    // Only start a walk when the state actually moved the unit. Other state
    // refreshes (turn start, HP changes, etc.) must not interrupt a tween.
    if (oldHex != newTroop.hex && anim.state != UnitAnimState.death) {
      final target = _hexPixel(newTroop.hex);
      if (_moveTween == null) {
        _moveTween = MoveTween(
          fromX: _basePosition.x,
          fromY: _basePosition.y,
          toX: target.x,
          toY: target.y,
          duration: moveDuration,
        );
      } else {
        _moveTween!.retarget(toX: target.x, toY: target.y);
      }
      anim.playWalk();
    } else if (_moveTween == null && anim.state != UnitAnimState.death) {
      _basePosition = _hexPixel(newTroop.hex);
      position = _basePosition.clone() + _shakeOffset;
    }
  }

  /// Plays the one-shot attack animation.
  void playAttack() {
    if (anim.state == UnitAnimState.death) return;
    anim.playAttack();
  }

  /// Starts the hit animation and red flash. Calls [onComplete] when done.
  void startFlash(VoidCallback? onComplete) {
    if (anim.state == UnitAnimState.death) return;
    _isFlashing = true;
    _flashTimer = 0;
    _onFlashComplete = onComplete;
    anim.playHit();
  }

  /// Starts the collapse/death animation. Calls [onComplete] once when done.
  void startDeath(VoidCallback? onComplete) {
    _moveTween = null;
    _isFlashing = false;
    _flashTimer = 0;
    _onFlashComplete = null;
    _deathNotified = false;
    _onDeathComplete = onComplete;
    anim.playDeath();
    position = _basePosition.clone();
  }

  bool get isFlashing => _isFlashing;

  void _handleOneShotComplete(UnitAnimState completed) {
    if (completed == UnitAnimState.death && !_deathNotified) {
      _deathNotified = true;
      final cb = _onDeathComplete;
      _onDeathComplete = null;
      cb?.call();
    }
  }

  @override
  void update(double dt) {
    super.update(dt);
    anim.update(dt);

    if (_isFlashing) {
      _flashTimer += dt;
      if (_flashTimer >= _flashDuration) {
        _isFlashing = false;
        _flashTimer = 0;
        final cb = _onFlashComplete;
        _onFlashComplete = null;
        cb?.call();
      }
    }

    if (_moveTween != null) {
      _moveTween!.update(dt);
      final tween = _moveTween!;
      _basePosition = Vector2(tween.x, tween.y);
      position = _basePosition.clone() + _shakeOffset;
      if (tween.isComplete) {
        _moveTween = null;
        anim.playIdle();
      }
    } else {
      position = _basePosition.clone() + _shakeOffset;
    }
  }

  Vector2 get _shakeOffset {
    if (!_isFlashing) return Vector2.zero();
    final strength = math.max(0.0, 1.0 - _flashTimer / 0.28);
    final dx = math.sin(_flashTimer * 95.0) * 2.5 * strength;
    final dy = math.cos(_flashTimer * 60.0) * 1.2 * strength;
    return Vector2(dx, dy);
  }

  /// Returns true if the component should render with a red tint right now.
  bool get _showRedFlash {
    if (!_isFlashing) return false;
    final halfCycleIndex = (_flashTimer / _flashHalfCycle).floor();
    return halfCycleIndex % 2 == 0;
  }

  Sprite? get _currentSprite {
    if (frames != null && frames!.length >= 16) {
      final idx = anim.atlasRow * 4 + anim.currentFrame;
      return frames![idx];
    }
    return sprite;
  }

  @override
  void render(Canvas canvas) {
    super.render(canvas);

    final isRed = _showRedFlash;
    final currentSprite = _currentSprite;

    if (currentSprite != null) {
      // Grayscale sprite tinted with the team color (or red while flashing).
      final tint = isRed ? Colors.red : teamColor;
      currentSprite.render(
        canvas,
        size: size,
        overridePaint: Paint()
          ..filterQuality = FilterQuality.none
          ..colorFilter = ColorFilter.mode(tint, BlendMode.modulate),
      );
    } else {
      // Fallback rendering for when a sprite is missing: colored circle and
      // a unit letter.
      canvas.drawCircle(
        Offset(size.x / 2, size.y / 2),
        size.x / 2,
        Paint()
          ..color = isRed ? const Color(0xFFFF0000) : const Color(0xFFFFFFFF)
          ..style = PaintingStyle.fill,
      );
      canvas.drawCircle(
        Offset(size.x / 2, size.y / 2),
        size.x / 2,
        Paint()
          ..color = const Color(0xFF000000)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );

      String letter = '';
      switch (troop.type) {
        case TroopType.marine:
          letter = 'M';
          break;
        case TroopType.sniper:
          letter = 'S';
          break;
        case TroopType.hoverbike:
          letter = 'H';
          break;
        case TroopType.mech:
          letter = 'R';
          break;
      }

      final textPainter = TextPainter(
        text: TextSpan(
          text: letter,
          style: TextStyle(
            color: isRed ? Colors.white : teamColor,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
        textDirection: TextDirection.ltr,
      );
      textPainter.layout();
      textPainter.paint(
        canvas,
        Offset(
          (size.x - textPainter.width) / 2,
          (size.y - textPainter.height) / 2,
        ),
      );
    }

    // Render HP bar (hidden once the unit is collapsing).
    if (!isDying && troop.maxHp > 0) {
      final hpPct =
          (troop.currentHp / troop.maxHp).clamp(0.0, 1.0).toDouble();
      final paint = Paint()..color = const Color(0xFF00FF00);
      if (hpPct < 0.5) paint.color = const Color(0xFFFFFF00);
      if (hpPct < 0.25) paint.color = const Color(0xFFFF0000);

      canvas.drawRect(Rect.fromLTWH(0, size.y + 2, size.x * hpPct, 4), paint);
      canvas.drawRect(
        Rect.fromLTWH(0, size.y + 2, size.x, 4),
        Paint()
          ..color = const Color(0xFF000000)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
    }
  }
}
