import '../game/hex/cube_coord.dart';

/// Visual/audio description of one projectile attack, emitted by the state
/// provider for the Flame game to render.
class AttackEvent {
  final CubeCoord fromHex;
  final CubeCoord toHex;
  final String? attackerId;
  final bool attackerIsStructure;
  final String targetId;
  final bool targetIsStructure;
  final bool hit;
  final bool killed;
  final bool captured;
  final String? newOwner;
  final int damage;
  final bool crit;
  final bool fumble;
  final bool isCounter;

  const AttackEvent({
    required this.fromHex,
    required this.toHex,
    this.attackerId,
    this.attackerIsStructure = false,
    required this.targetId,
    this.targetIsStructure = false,
    required this.hit,
    required this.killed,
    required this.captured,
    this.newOwner,
    this.damage = 0,
    this.crit = false,
    this.fumble = false,
    this.isCounter = false,
  });
}
