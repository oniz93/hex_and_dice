import 'dart:math' as math;

/// Animation states shared by troop and structure components.
enum UnitAnimState { idle, walk, attack, hit, death }

/// Timing and looping metadata for one animation row of a 4x4 atlas.
class UnitAnimationClip {
  final int frameCount;
  final double frameDuration;
  final bool loop;
  final bool holdLastFrame;
  final UnitAnimState? next;

  const UnitAnimationClip({
    required this.frameCount,
    required this.frameDuration,
    this.loop = false,
    this.holdLastFrame = false,
    this.next,
  });

  double get duration => frameCount * frameDuration;
}

const Map<UnitAnimState, UnitAnimationClip> unitAnimClips = {
  UnitAnimState.idle: UnitAnimationClip(
    frameCount: 4,
    frameDuration: 0.4,
    loop: true,
  ),
  UnitAnimState.walk: UnitAnimationClip(
    frameCount: 4,
    frameDuration: 0.15,
    loop: true,
  ),
  UnitAnimState.attack: UnitAnimationClip(
    frameCount: 4,
    frameDuration: 0.1,
    next: UnitAnimState.idle,
  ),
  UnitAnimState.hit: UnitAnimationClip(
    frameCount: 4,
    frameDuration: 0.075,
    next: UnitAnimState.idle,
  ),
  UnitAnimState.death: UnitAnimationClip(
    frameCount: 4,
    frameDuration: 0.18,
    holdLastFrame: true,
  ),
};

/// Pure-Dart animation state machine for a unit.
///
/// Atlas rows are: 0 idle, 1 walk/active, 2 attack, 3 death. Hit reuses the
/// idle row because the flash/shake is applied at render time.
class UnitAnimController {
  UnitAnimState _state = UnitAnimState.idle;
  double _elapsed = 0;

  /// Called once whenever a non-looping clip (attack, hit, death) completes.
  void Function(UnitAnimState completedState)? onOneShotComplete;

  UnitAnimState get state => _state;
  double get elapsed => _elapsed;

  UnitAnimationClip get clip => unitAnimClips[_state]!;

  bool get isFinished {
    final c = clip;
    return !c.loop && _elapsed >= c.duration;
  }

  bool get isDead => _state == UnitAnimState.death && isFinished;

  int get currentFrame {
    final c = clip;
    final raw = (_elapsed / c.frameDuration).floor();
    return raw.clamp(0, c.frameCount - 1);
  }

  int get atlasRow {
    switch (_state) {
      case UnitAnimState.idle:
      case UnitAnimState.hit:
        return 0;
      case UnitAnimState.walk:
        return 1;
      case UnitAnimState.attack:
        return 2;
      case UnitAnimState.death:
        return 3;
    }
  }

  void _start(UnitAnimState next) {
    _state = next;
    _elapsed = 0;
  }

  /// Returns to idle when a movement ends. Does not interrupt one-shots.
  void playIdle() {
    if (_state == UnitAnimState.idle) return;
    if (_state == UnitAnimState.walk) {
      _start(UnitAnimState.idle);
    }
  }

  /// Starts the walking loop from idle (or restarts it while already walking).
  void playWalk() {
    if (_state == UnitAnimState.idle || _state == UnitAnimState.walk) {
      _start(UnitAnimState.walk);
    }
  }

  void playAttack() {
    if (_state == UnitAnimState.death) return;
    _start(UnitAnimState.attack);
  }

  void playHit() {
    if (_state == UnitAnimState.death) return;
    _start(UnitAnimState.hit);
  }

  void playDeath() {
    _start(UnitAnimState.death);
  }

  void update(double dt) {
    if (dt <= 0) return;
    final c = clip;
    final atEnd = !c.loop && _elapsed >= c.duration;
    if (atEnd) return; // already completed; callback fired once

    _elapsed += dt;
    if (c.loop) {
      final total = c.duration;
      if (_elapsed >= total) {
        _elapsed %= total;
      }
      return;
    }

    if (_elapsed >= c.duration) {
      final finished = _state;
      if (c.holdLastFrame) {
        _elapsed = c.duration;
      } else {
        _state = c.next ?? UnitAnimState.idle;
        _elapsed = 0;
      }
      onOneShotComplete?.call(finished);
    }
  }
}

/// Smooth ease-in-out curve for troop movement.
double easeInOutCubic(double t) {
  final x = t.clamp(0.0, 1.0);
  if (x < 0.5) return 4 * x * x * x;
  return 1 - math.pow(-2 * x + 2, 3) / 2;
}

/// Linear move interpolation driven by the eased curve.
class MoveTween {
  double _fromX;
  double _fromY;
  double _toX;
  double _toY;
  final double duration;
  double _elapsed = 0;

  MoveTween({
    required double fromX,
    required double fromY,
    required double toX,
    required double toY,
    this.duration = 0.3,
  })  : _fromX = fromX,
        _fromY = fromY,
        _toX = toX,
        _toY = toY;

  double get elapsed => _elapsed;
  bool get isComplete => _elapsed >= duration;
  double get progress => easeInOutCubic(_elapsed / duration);
  double get x => _fromX + (_toX - _fromX) * progress;
  double get y => _fromY + (_toY - _fromY) * progress;

  void update(double dt) {
    if (_elapsed < duration) {
      _elapsed = math.min(duration, _elapsed + dt);
    }
  }

  /// Starts a new segment from the current interpolated position.
  void retarget({required double toX, required double toY}) {
    final curX = x;
    final curY = y;
    _fromX = curX;
    _fromY = curY;
    _toX = toX;
    _toY = toY;
    _elapsed = 0;
  }
}
