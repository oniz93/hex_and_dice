import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flame/components.dart';
import '../../models/structure.dart';
import '../../models/enums.dart';
import '../animation/unit_animation.dart';
import '../hex/hex_layout.dart';

class StructureComponent extends PositionComponent {
  Structure structure;
  final HexLayout layout;

  /// Single base sprite (fallback when the atlas is not available).
  final Sprite? sprite;

  /// 16 atlas frames: rows idle / active / attack / death, 4 columns each.
  final List<Sprite>? frames;

  final UnitAnimController anim = UnitAnimController();
  Color teamColor;

  // Flash/shake animation state
  bool _isFlashing = false;
  double _flashTimer = 0;
  VoidCallback? _onFlashComplete;
  static const double _flashDuration = 0.5;
  static const double _flashHalfCycle = 0.125;

  // Death state
  VoidCallback? _onDeathComplete;
  bool _deathNotified = false;

  StructureComponent({
    required this.structure,
    required this.layout,
    required this.teamColor,
    this.sprite,
    this.frames,
  }) {
    _updatePosition();
    anchor = Anchor.center;
    // Native sprite size (32x32) keeps the pixel art crisp.
    size = Vector2(32, 32);
    priority = 4;
    anim.onOneShotComplete = _handleOneShotComplete;
  }

  void _updatePosition() {
    final pos = layout.hexToPixel(structure.hex);
    position = Vector2(pos.dx, pos.dy);
  }

  UnitAnimState get animState => anim.state;
  bool get isDying => anim.state == UnitAnimState.death;

  void updateStructure(Structure newStructure, Color newColor) {
    structure = newStructure;
    teamColor = newColor;
    if (!isDying) {
      _updatePosition();
      position = position.clone() + _shakeOffset;
    }
  }

  /// Plays the one-shot attack/fire animation.
  void playAttack() {
    if (isDying) return;
    anim.playAttack();
  }

  /// Starts the hit animation and red flash. Calls [onComplete] when done.
  void startFlash(VoidCallback? onComplete) {
    if (isDying) return;
    _isFlashing = true;
    _flashTimer = 0;
    _onFlashComplete = onComplete;
    anim.playHit();
  }

  /// Starts the collapse/death animation. Calls [onComplete] once when done.
  void startDeath(VoidCallback? onComplete) {
    _isFlashing = false;
    _flashTimer = 0;
    _onFlashComplete = null;
    _deathNotified = false;
    _onDeathComplete = onComplete;
    anim.playDeath();
    _updatePosition();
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

    _updatePosition();
    position = position.clone() + _shakeOffset;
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
      final tint = isRed ? Colors.red : teamColor;
      currentSprite.render(
        canvas,
        size: size,
        overridePaint: Paint()
          ..filterQuality = FilterQuality.none
          ..colorFilter = ColorFilter.mode(tint, BlendMode.modulate),
      );
    } else {
      // Fallback rendering for when a sprite is missing: colored rect and a
      // structure letter.
      canvas.drawRect(
        Rect.fromLTWH(0, 0, size.x, size.y),
        Paint()
          ..color = isRed ? const Color(0xFFFF0000) : const Color(0xFFEEEEEE)
          ..style = PaintingStyle.fill,
      );
      canvas.drawRect(
        Rect.fromLTWH(0, 0, size.x, size.y),
        Paint()
          ..color = const Color(0xFF000000)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );

      String letter = '';
      switch (structure.type) {
        case StructureType.hq:
          letter = 'Q';
          break;
        case StructureType.outpost:
          letter = 'O';
          break;
        case StructureType.commandCenter:
          letter = 'C';
          break;
      }

      final textPainter = TextPainter(
        text: TextSpan(
          text: letter,
          style: TextStyle(
            color: isRed ? Colors.white : teamColor,
            fontSize: 20,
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

    // Render HP bar (hidden once the structure is collapsing).
    if (!isDying && structure.maxHp > 0) {
      final hpPct =
          (structure.currentHp / structure.maxHp).clamp(0.0, 1.0).toDouble();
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
