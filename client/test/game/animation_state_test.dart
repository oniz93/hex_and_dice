import 'package:flutter_test/flutter_test.dart';
import 'package:client/game/animation/unit_animation.dart';

void main() {
  group('UnitAnimController', () {
    test('starts idle and loops idle frames', () {
      final c = UnitAnimController();
      expect(c.state, UnitAnimState.idle);
      expect(c.currentFrame, 0);
      expect(c.atlasRow, 0);

      c.update(0.4);
      expect(c.currentFrame, 1);

      c.update(0.8);
      expect(c.currentFrame, 3);

      c.update(0.4);
      expect(c.currentFrame, 0, reason: 'idle clip loops');
    });

    test('walk plays while moving and returns to idle', () {
      final c = UnitAnimController();
      c.playWalk();
      expect(c.state, UnitAnimState.walk);
      expect(c.atlasRow, 1);

      c.update(0.15);
      expect(c.currentFrame, 1);

      c.playIdle();
      expect(c.state, UnitAnimState.idle);
      expect(c.currentFrame, 0);
    });

    test('attack one-shot returns to idle and notifies once', () {
      final c = UnitAnimController();
      final events = <UnitAnimState>[];
      c.onOneShotComplete = events.add;

      c.playAttack();
      expect(c.state, UnitAnimState.attack);
      expect(c.atlasRow, 2);

      c.update(0.11);
      expect(c.currentFrame, 1);
      c.update(0.30);
      expect(c.state, UnitAnimState.idle);
      expect(events, [UnitAnimState.attack]);

      c.update(1.0);
      expect(events, [UnitAnimState.attack], reason: 'callback must not repeat');
    });

    test('attack cannot be interrupted by idle or walk', () {
      final c = UnitAnimController()..playAttack();
      c.playIdle();
      expect(c.state, UnitAnimState.attack);
      c.playWalk();
      expect(c.state, UnitAnimState.attack);
    });

    test('hit one-shot returns to idle', () {
      final c = UnitAnimController()..playHit();
      expect(c.state, UnitAnimState.hit);
      expect(c.atlasRow, 0, reason: 'hit uses idle frames plus runtime flash');

      c.update(0.3);
      expect(c.state, UnitAnimState.idle);
    });

    test('death is terminal and holds the final frame', () {
      final c = UnitAnimController();
      final events = <UnitAnimState>[];
      c.onOneShotComplete = events.add;

      c.playDeath();
      expect(c.state, UnitAnimState.death);
      expect(c.atlasRow, 3);

      c.update(0.18);
      expect(c.currentFrame, 1);
      c.update(0.54);
      expect(c.isDead, isTrue);
      expect(c.currentFrame, 3);
      expect(events, [UnitAnimState.death]);

      c.playIdle();
      c.playWalk();
      c.playAttack();
      c.playHit();
      expect(c.state, UnitAnimState.death);

      c.update(5.0);
      expect(c.currentFrame, 3);
      expect(events, [UnitAnimState.death], reason: 'death callback fires once');
    });

    test('hit can interrupt attack, attack can follow hit', () {
      final c = UnitAnimController()..playAttack();
      c.playHit();
      expect(c.state, UnitAnimState.hit);
      c.playAttack();
      expect(c.state, UnitAnimState.attack);
    });
  });

  group('easeInOutCubic', () {
    test('clamps and is symmetric', () {
      expect(easeInOutCubic(-1), 0);
      expect(easeInOutCubic(0), 0);
      expect(easeInOutCubic(0.5), closeTo(0.5, 1e-9));
      expect(easeInOutCubic(1), 1);
      expect(easeInOutCubic(2), 1);
      expect(easeInOutCubic(0.25), closeTo(0.0625, 1e-9));
      expect(easeInOutCubic(0.75), closeTo(0.9375, 1e-9));
    });
  });

  group('MoveTween', () {
    test('interpolates with easing and completes', () {
      final tween = MoveTween(
        fromX: 0,
        fromY: 0,
        toX: 100,
        toY: 50,
        duration: 0.3,
      );
      expect(tween.isComplete, false);
      expect(tween.x, 0);
      expect(tween.y, 0);

      tween.update(0.15);
      expect(tween.x, closeTo(50, 1e-9));
      expect(tween.y, closeTo(25, 1e-9));
      expect(tween.isComplete, false);

      tween.update(0.15);
      expect(tween.isComplete, true);
      expect(tween.x, closeTo(100, 1e-9));
      expect(tween.y, closeTo(50, 1e-9));
    });

    test('retarget starts from current position', () {
      final tween = MoveTween(fromX: 0, fromY: 0, toX: 10, toY: 0, duration: 0.2);
      tween.update(0.1);
      final midX = tween.x;
      tween.retarget(toX: 30, toY: 10);
      expect(tween.x, closeTo(midX, 1e-9));
      expect(tween.isComplete, false);
      tween.update(0.2);
      expect(tween.x, closeTo(30, 1e-9));
      expect(tween.y, closeTo(10, 1e-9));
    });
  });
}
