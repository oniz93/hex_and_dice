import '../../models/enums.dart';
import '../../models/game_state.dart';
import '../../models/troop.dart';
import '../data/balance.dart';
import '../hex/cube_coord.dart';
import 'tutorial_scenario.dart';

enum TutorialStep { move, attack, purchase, complete }

/// Pure-Dart state machine for the scripted move -> attack -> purchase
/// tutorial. UI layers observe the state and forward taps/actions.
class TutorialController {
  TutorialController({GameState? initialState})
      : _initialState = initialState ?? buildTutorialState() {
    state = _initialState;
    _updateHighlights();
  }

  final GameState _initialState;
  late GameState state;
  TutorialStep step = TutorialStep.move;

  String? selectedUnitId;
  String? selectedStructureId;
  CubeCoord? selectedHex;

  /// Contextual guidance shown after a rejected tap; cleared on a valid tap.
  String? hint;

  Set<CubeCoord> highlightedMoves = const {};
  Set<CubeCoord> highlightedAttacks = const {};

  bool get isComplete => step == TutorialStep.complete;
  bool get canBuy => step == TutorialStep.purchase &&
      selectedStructureId == tutorialStructureId;

  int get stepNumber {
    switch (step) {
      case TutorialStep.move:
        return 1;
      case TutorialStep.attack:
        return 2;
      case TutorialStep.purchase:
        return 3;
      case TutorialStep.complete:
        return 3;
    }
  }

  String get stepTitle {
    switch (step) {
      case TutorialStep.move:
        return 'Move';
      case TutorialStep.attack:
        return 'Attack';
      case TutorialStep.purchase:
        return 'Purchase';
      case TutorialStep.complete:
        return 'Complete';
    }
  }

  String get instruction {
    switch (step) {
      case TutorialStep.move:
        if (selectedUnitId == tutorialMarineId) {
          return 'Now tap the highlighted hex to move your Marine.';
        }
        return 'Tap your Marine, then move it to the highlighted hex.';
      case TutorialStep.attack:
        if (selectedUnitId == tutorialMarineId) {
          return 'Tap the highlighted enemy to attack it.';
        }
        return 'Tap your Marine, then attack the adjacent enemy dummy.';
      case TutorialStep.purchase:
        if (selectedStructureId == tutorialStructureId) {
          return 'Tap BUY MARINE to deploy a new troop.';
        }
        return 'Tap the highlighted Command Center to open the shop.';
      case TutorialStep.complete:
        return 'You moved, attacked, and purchased a troop. You are ready for battle!';
    }
  }

  void restart() {
    state = _initialState;
    step = TutorialStep.move;
    selectedUnitId = null;
    selectedStructureId = null;
    selectedHex = null;
    hint = null;
    _updateHighlights();
  }

  /// Handles a map tap. Returns true when the tutorial state changed.
  bool handleHexTap(CubeCoord hex) {
    switch (step) {
      case TutorialStep.move:
        return _handleMoveTap(hex);
      case TutorialStep.attack:
        return _handleAttackTap(hex);
      case TutorialStep.purchase:
        return _handlePurchaseTap(hex);
      case TutorialStep.complete:
        return false;
    }
  }

  bool _handleMoveTap(CubeCoord hex) {
    final marine = state.troops[tutorialMarineId];
    if (marine == null) return false;

    if (selectedUnitId != tutorialMarineId) {
      if (hex == marine.hex) {
        selectedUnitId = tutorialMarineId;
        selectedHex = hex;
        hint = null;
        _updateHighlights();
        return true;
      }
      hint = 'Tap your Marine first.';
      return false;
    }

    if (hex != tutorialMoveTarget || !highlightedMoves.contains(hex)) {
      hint = 'Tap the blue highlighted hex to move.';
      return false;
    }

    final terrain = state.terrain[hex] ?? TerrainType.plains;
    final cost = _movementCost(terrain);
    final remaining = (marine.remainingMobility - cost)
        .clamp(0, marine.mobility)
        .toInt();
    final moved = marine.copyWith(
      hex: hex,
      hasMoved: true,
      remainingMobility: remaining,
    );
    final troops = Map<String, Troop>.from(state.troops);
    troops[moved.id] = moved;
    state = state.copyWith(troops: troops);

    selectedUnitId = null;
    selectedHex = null;
    hint = null;
    step = TutorialStep.attack;
    _updateHighlights();
    return true;
  }

  bool _handleAttackTap(CubeCoord hex) {
    final marine = state.troops[tutorialMarineId];
    if (marine == null) return false;

    if (selectedUnitId != tutorialMarineId) {
      if (hex == marine.hex) {
        selectedUnitId = tutorialMarineId;
        selectedHex = hex;
        hint = null;
        _updateHighlights();
        return true;
      }
      hint = 'Tap your Marine first.';
      return false;
    }

    if (hex != tutorialEnemyHex || !highlightedAttacks.contains(hex)) {
      hint = 'Tap the red highlighted enemy to attack.';
      return false;
    }
    if (!state.troops.containsKey(tutorialEnemyId)) return false;

    final troops = Map<String, Troop>.from(state.troops);
    troops.remove(tutorialEnemyId);
    troops[marine.id] = marine.copyWith(
      hasAttacked: true,
      hasMoved: true,
      remainingMobility: 0,
      wasInCombat: true,
    );
    state = state.copyWith(troops: troops);

    selectedUnitId = null;
    selectedHex = null;
    hint = null;
    step = TutorialStep.purchase;
    _updateHighlights();
    return true;
  }

  bool _handlePurchaseTap(CubeCoord hex) {
    final structure = state.structures[tutorialStructureId];
    if (structure == null ||
        structure.ownerId != tutorialPlayerId ||
        hex != structure.hex) {
      hint = 'Tap your highlighted Command Center.';
      return false;
    }
    selectedStructureId = tutorialStructureId;
    selectedHex = hex;
    hint = null;
    _updateHighlights();
    return true;
  }

  /// Purchases a troop from the selected owned structure. Returns true when
  /// the purchase succeeded and the tutorial completed.
  bool purchaseTroop(TroopType type) {
    if (step != TutorialStep.purchase ||
        selectedStructureId != tutorialStructureId) {
      return false;
    }
    final stats = troopStats[type];
    final structure = state.structures[tutorialStructureId];
    if (stats == null || structure == null || !structure.canSpawn) {
      return false;
    }

    final playerIndex =
        state.players.indexWhere((p) => p.id == tutorialPlayerId);
    if (playerIndex < 0) return false;
    final player = state.players[playerIndex];
    if (player.coins < stats.cost) return false;

    final spawnHex = _findSpawnHex(structure.hex);
    if (spawnHex == null) return false;

    final recruit = Troop(
      id: 'tutorial-recruit',
      type: type,
      ownerId: tutorialPlayerId,
      hex: spawnHex,
      currentHp: stats.hp,
      maxHp: stats.hp,
      atk: stats.atk,
      def: stats.def,
      mobility: stats.mobility,
      range: stats.range,
      visionRange: stats.visionRange,
      damage: stats.damage,
      isReady: false,
      hasMoved: false,
      hasAttacked: false,
      wasInCombat: false,
      remainingMobility: 0,
    );

    final troops = Map<String, Troop>.from(state.troops);
    troops[recruit.id] = recruit;
    final players = List.of(state.players);
    players[playerIndex] = player.copyWith(coins: player.coins - stats.cost);

    state = state.copyWith(troops: troops, players: players);
    selectedStructureId = null;
    selectedHex = null;
    hint = null;
    step = TutorialStep.complete;
    _updateHighlights();
    return true;
  }

  CubeCoord? _findSpawnHex(CubeCoord structureHex) {
    for (final hex in structureHex.ring(1)) {
      if (!state.terrain.containsKey(hex)) continue;
      if (!_isPassable(state.terrain[hex]!)) continue;
      if (state.troopAt(hex) != null) continue;
      if (state.structureAt(hex) != null) continue;
      return hex;
    }
    return null;
  }

  void _updateHighlights() {
    var moves = <CubeCoord>{};
    var attacks = <CubeCoord>{};
    switch (step) {
      case TutorialStep.move:
        if (selectedUnitId == tutorialMarineId) {
          moves = {tutorialMoveTarget};
        }
        break;
      case TutorialStep.attack:
        if (selectedUnitId == tutorialMarineId &&
            state.troops.containsKey(tutorialEnemyId)) {
          attacks = {tutorialEnemyHex};
        }
        break;
      case TutorialStep.purchase:
        moves = {tutorialStructureHex};
        break;
      case TutorialStep.complete:
        break;
    }
    highlightedMoves = moves;
    highlightedAttacks = attacks;
  }

  static bool _isPassable(TerrainType t) =>
      t != TerrainType.water && t != TerrainType.mountains;

  static int _movementCost(TerrainType t) {
    switch (t) {
      case TerrainType.plains:
        return 1;
      case TerrainType.forest:
      case TerrainType.hills:
        return 2;
      case TerrainType.water:
      case TerrainType.mountains:
        return 0;
    }
  }
}
