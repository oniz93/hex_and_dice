import 'package:flutter_test/flutter_test.dart';
import 'package:client/game/hex/cube_coord.dart';
import 'package:client/game/tutorial/tutorial_controller.dart';
import 'package:client/game/tutorial/tutorial_scenario.dart';
import 'package:client/models/enums.dart';

void _completeMove(TutorialController controller) {
  expect(controller.handleHexTap(tutorialMarineStart), isTrue);
  expect(controller.selectedUnitId, tutorialMarineId);
  expect(controller.highlightedMoves, {tutorialMoveTarget});
  expect(controller.handleHexTap(tutorialMoveTarget), isTrue);
  expect(controller.step, TutorialStep.attack);
}

void _completeAttack(TutorialController controller) {
  final marine = controller.state.troops[tutorialMarineId]!;
  expect(controller.handleHexTap(marine.hex), isTrue);
  expect(controller.selectedUnitId, tutorialMarineId);
  expect(controller.highlightedAttacks, {tutorialEnemyHex});
  expect(controller.handleHexTap(tutorialEnemyHex), isTrue);
  expect(controller.step, TutorialStep.purchase);
}

void main() {
  test('Tutorial scenario starts with marine, dummy and owned structure', () {
    final state = buildTutorialState();
    expect(state.troops[tutorialMarineId]!.hex, tutorialMarineStart);
    expect(state.troops[tutorialEnemyId]!.hex, tutorialEnemyHex);
    expect(state.terrain[tutorialMoveTarget], TerrainType.plains);
    expect(state.terrain[tutorialEnemyHex], TerrainType.plains);
    expect(state.structures[tutorialStructureId]!.ownerId, tutorialPlayerId);
    expect(state.players[0].coins, 300);
    expect(state.fogEnabled, isFalse);
  });

  test('wrong taps are rejected without advancing or changing state', () {
    final controller = TutorialController();
    final original = controller.state;

    expect(controller.handleHexTap(tutorialEnemyHex), isFalse);
    expect(controller.hint, 'Tap your Marine first.');
    expect(controller.handleHexTap(tutorialStructureHex), isFalse);
    expect(controller.hint, 'Tap your Marine first.');
    expect(controller.step, TutorialStep.move);
    expect(controller.selectedUnitId, isNull);
    expect(identical(controller.state, original), isTrue);

    // Selecting the marine clears the hint; a wrong move tap shows the next.
    expect(controller.handleHexTap(tutorialMarineStart), isTrue);
    expect(controller.hint, isNull);
    expect(controller.handleHexTap(const CubeCoord(3, -3, 0)), isFalse);
    expect(controller.hint, 'Tap the blue highlighted hex to move.');
    expect(controller.step, TutorialStep.move);
    expect(controller.state.troops[tutorialMarineId]!.hex,
        tutorialMarineStart);
  });

  test('wrong taps at attack and purchase stages show step-specific hints',
      () {
    final controller = TutorialController();
    _completeMove(controller);
    expect(controller.hint, isNull);

    // Attack step: selecting marine clears hint, wrong tap gives attack hint.
    expect(controller.handleHexTap(tutorialEnemyHex), isFalse);
    expect(controller.hint, 'Tap your Marine first.');
    final marine = controller.state.troops[tutorialMarineId]!;
    expect(controller.handleHexTap(marine.hex), isTrue);
    expect(controller.hint, isNull);
    expect(controller.handleHexTap(const CubeCoord(3, -3, 0)), isFalse);
    expect(controller.hint, 'Tap the red highlighted enemy to attack.');
    expect(controller.handleHexTap(tutorialEnemyHex), isTrue);
    expect(controller.hint, isNull);
    expect(controller.step, TutorialStep.purchase);

    // Purchase step: wrong tap points at the Command Center.
    expect(controller.handleHexTap(tutorialMarineStart), isFalse);
    expect(controller.hint, 'Tap your highlighted Command Center.');
    expect(controller.handleHexTap(tutorialStructureHex), isTrue);
    expect(controller.hint, isNull);

    // Successful purchase clears any hint and completes.
    expect(controller.purchaseTroop(TroopType.marine), isTrue);
    expect(controller.hint, isNull);
  });

  test('move step selects marine and moves to highlighted hex', () {
    final controller = TutorialController();
    _completeMove(controller);
    final marine = controller.state.troops[tutorialMarineId]!;
    expect(marine.hex, tutorialMoveTarget);
    expect(marine.hasMoved, isTrue);
    expect(controller.highlightedMoves, isEmpty);
    expect(controller.highlightedAttacks, isEmpty);
  });

  test('attack step requires selecting marine then tapping enemy', () {
    final controller = TutorialController();
    _completeMove(controller);

    // Tapping the enemy before selecting the marine is rejected.
    expect(controller.handleHexTap(tutorialEnemyHex), isFalse);
    expect(controller.hint, 'Tap your Marine first.');
    expect(controller.step, TutorialStep.attack);

    _completeAttack(controller);
    expect(controller.state.troops.containsKey(tutorialEnemyId), isFalse);
    expect(controller.state.troops[tutorialMarineId]!.hasAttacked, isTrue);
    expect(controller.highlightedMoves, {tutorialStructureHex});
  });

  test('purchase step selects structure and buys an affordable troop', () {
    final controller = TutorialController();
    _completeMove(controller);
    _completeAttack(controller);

    // Cannot buy before selecting the structure.
    expect(controller.purchaseTroop(TroopType.marine), isFalse);
    expect(controller.step, TutorialStep.purchase);

    expect(controller.handleHexTap(tutorialStructureHex), isTrue);
    expect(controller.canBuy, isTrue);
    // Too expensive for 300 coins.
    expect(controller.purchaseTroop(TroopType.mech), isFalse);
    expect(controller.step, TutorialStep.purchase);

    expect(controller.purchaseTroop(TroopType.marine), isTrue);
    expect(controller.step, TutorialStep.complete);
    expect(controller.isComplete, isTrue);
    expect(controller.state.players[0].coins, 200);

    final recruit = controller.state.troops['tutorial-recruit'];
    expect(recruit, isNotNull);
    expect(recruit!.ownerId, tutorialPlayerId);
    expect(recruit.type, TroopType.marine);
    expect(recruit.isReady, isFalse);
    expect(recruit.hex, isNot(tutorialStructureHex));
    expect(controller.state.structureAt(recruit.hex), isNull);

    // Further taps/actions after completion do nothing.
    expect(controller.handleHexTap(tutorialMarineStart), isFalse);
    expect(controller.purchaseTroop(TroopType.marine), isFalse);
  });

  test('restart resets state, step and selection for another run', () {
    final controller = TutorialController();
    _completeMove(controller);
    _completeAttack(controller);
    expect(controller.handleHexTap(tutorialStructureHex), isTrue);
    expect(controller.purchaseTroop(TroopType.marine), isTrue);
    expect(controller.isComplete, isTrue);

    controller.restart();
    expect(controller.step, TutorialStep.move);
    expect(controller.isComplete, isFalse);
    expect(controller.selectedUnitId, isNull);
    expect(controller.selectedStructureId, isNull);
    expect(controller.state.troops[tutorialMarineId]!.hex,
        tutorialMarineStart);
    expect(controller.state.troops.containsKey(tutorialEnemyId), isTrue);
    expect(controller.state.players[0].coins, 300);
    expect(controller.highlightedMoves, isEmpty);
    expect(controller.hint, isNull);
  });
}
