import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:client/game/animation/unit_animation.dart';
import 'package:client/game/components/structure_component.dart';
import 'package:client/game/components/troop_component.dart';
import 'package:client/game/hex/cube_coord.dart';
import 'package:client/game/hex/hex_layout.dart';
import 'package:client/models/enums.dart';
import 'package:client/models/structure.dart';
import 'package:client/models/troop.dart';

void main() {
  const layout = HexLayout(32.0);

  test('TroopComponent walks to the new hex then returns to idle', () {
    final troop = Troop(
      id: 't1',
      type: TroopType.marine,
      ownerId: 'p1',
      hex: const CubeCoord(0, 0, 0),
      currentHp: 10,
      maxHp: 10,
      atk: 3,
      def: 14,
      mobility: 3,
      range: 1,
      damage: '1D6+1',
      isReady: true,
      hasMoved: false,
      hasAttacked: false,
      wasInCombat: false,
      remainingMobility: 3,
    );
    final component = TroopComponent(
      troop: troop,
      layout: layout,
      teamColor: Colors.red,
    );

    const target = CubeCoord(1, -1, 0);
    component.updateTroop(troop.copyWith(hex: target), Colors.red);
    expect(component.animState, UnitAnimState.walk);
    expect(component.isMoving, isTrue);

    component.update(0.15);
    final mid = layout.hexToPixel(target);
    expect(component.position.x, closeTo(mid.dx / 2, 1e-6));
    expect(component.position.y, closeTo(mid.dy / 2, 1e-6));

    component.update(0.20);
    expect(component.isMoving, isFalse);
    expect(component.animState, UnitAnimState.idle);
    expect(component.position.x, closeTo(mid.dx, 1e-6));
    expect(component.position.y, closeTo(mid.dy, 1e-6));
  });

  test('TroopComponent death callback fires once', () {
    final troop = Troop(
      id: 't1',
      type: TroopType.marine,
      ownerId: 'p1',
      hex: const CubeCoord(0, 0, 0),
      currentHp: 1,
      maxHp: 10,
      atk: 3,
      def: 14,
      mobility: 3,
      range: 1,
      damage: '1D6+1',
      isReady: true,
      hasMoved: false,
      hasAttacked: false,
      wasInCombat: false,
      remainingMobility: 3,
    );
    final component = TroopComponent(
      troop: troop,
      layout: layout,
      teamColor: Colors.red,
    );
    var deaths = 0;
    component.startDeath(() => deaths++);
    expect(component.animState, UnitAnimState.death);
    component.update(0.75);
    expect(deaths, 1);
    expect(component.isDying, isTrue);
    component.update(1.0);
    expect(deaths, 1);
  });

  test('StructureComponent attack and hit states transition', () {
    const structure = Structure(
      id: 's1',
      type: StructureType.hq,
      ownerId: 'p1',
      hex: CubeCoord(0, 0, 0),
      currentHp: 20,
      maxHp: 20,
      atk: 3,
      def: 12,
      range: 2,
      damage: '1D6',
      income: 50,
      canSpawn: true,
    );
    final component = StructureComponent(
      structure: structure,
      layout: layout,
      teamColor: Colors.blue,
    );
    component.playAttack();
    expect(component.animState, UnitAnimState.attack);
    component.update(0.45);
    expect(component.animState, UnitAnimState.idle);

    var flashDone = false;
    component.startFlash(() => flashDone = true);
    expect(component.animState, UnitAnimState.hit);
    expect(component.isFlashing, isTrue);
    component.update(0.5);
    expect(component.isFlashing, isFalse);
    expect(flashDone, isTrue);
  });
}
