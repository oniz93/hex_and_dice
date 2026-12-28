import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:client/game/animation/combat_feedback.dart';
import 'package:client/models/enums.dart';

void main() {
  group('combatFeedbackText', () {
    test('hit, crit, miss, fumble wording', () {
      expect(
        combatFeedbackText(hit: true, damage: 4),
        '-4',
      );
      expect(
        combatFeedbackText(hit: true, damage: 9, crit: true),
        'CRIT! -9',
      );
      expect(
        combatFeedbackText(hit: false, damage: 0),
        'MISS',
      );
      expect(
        combatFeedbackText(hit: false, damage: 0, fumble: true),
        'FUMBLE!',
      );
      expect(
        combatFeedbackText(hit: true, damage: 0, captured: true),
        'CAPTURED!',
      );
    });

    test('combatFeedbackColor highlights outcome', () {
      expect(combatFeedbackColor(hit: true, crit: true), const Color(0xFFFFD54F));
      expect(combatFeedbackColor(hit: false, fumble: true), const Color(0xFFBA68C8));
      expect(combatFeedbackColor(hit: false), const Color(0xFFB0BEC5));
      expect(combatFeedbackColor(hit: true), const Color(0xFFFF5252));
    });
  });

  group('projectileStyleForTroop', () {
    test('maps each troop to a distinct projectile style', () {
      expect(projectileStyleForTroop(TroopType.marine), ProjectileStyle.bullet);
      expect(projectileStyleForTroop(TroopType.sniper), ProjectileStyle.beam);
      expect(projectileStyleForTroop(TroopType.hoverbike), ProjectileStyle.plasma);
      expect(projectileStyleForTroop(TroopType.mech), ProjectileStyle.shell);
    });
  });
}
