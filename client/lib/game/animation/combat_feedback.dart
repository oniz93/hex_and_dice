import 'package:flutter/material.dart';
import '../../models/enums.dart';

/// How a projectile/attack effect is rendered, based on the attacker.
enum ProjectileStyle { bullet, beam, plasma, shell, emplacement }

ProjectileStyle projectileStyleForTroop(TroopType type) {
  switch (type) {
    case TroopType.marine:
      return ProjectileStyle.bullet;
    case TroopType.sniper:
      return ProjectileStyle.beam;
    case TroopType.hoverbike:
      return ProjectileStyle.plasma;
    case TroopType.mech:
      return ProjectileStyle.shell;
  }
}

/// Floating combat text for hit, miss, crit, fumble and capture outcomes.
String combatFeedbackText({
  required bool hit,
  required int damage,
  bool crit = false,
  bool fumble = false,
  bool captured = false,
}) {
  if (captured) return 'CAPTURED!';
  if (fumble) return 'FUMBLE!';
  if (!hit) return 'MISS';
  if (crit) return 'CRIT! -$damage';
  return '-$damage';
}

Color combatFeedbackColor({
  required bool hit,
  bool crit = false,
  bool fumble = false,
  bool captured = false,
}) {
  if (captured) return const Color(0xFFFFD54F);
  if (fumble) return const Color(0xFFBA68C8);
  if (crit) return const Color(0xFFFFD54F);
  if (!hit) return const Color(0xFFB0BEC5);
  return const Color(0xFFFF5252);
}
