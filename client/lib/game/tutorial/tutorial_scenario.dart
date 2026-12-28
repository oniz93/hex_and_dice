import '../../models/enums.dart';
import '../../models/game_state.dart';
import '../../models/player_state.dart';
import '../../models/structure.dart';
import '../../models/troop.dart';
import '../data/balance.dart';
import '../hex/cube_coord.dart';

const String tutorialPlayerId = 'tutorial-player';
const String tutorialDummyPlayerId = 'tutorial-dummy';
const String tutorialMarineId = 'tutorial-marine';
const String tutorialEnemyId = 'tutorial-enemy';
const String tutorialStructureId = 'tutorial-structure';

const CubeCoord tutorialMarineStart = CubeCoord(0, 0, 0);
const CubeCoord tutorialMoveTarget = CubeCoord(1, -1, 0);
const CubeCoord tutorialEnemyHex = CubeCoord(2, -1, -1);
const CubeCoord tutorialStructureHex = CubeCoord(-2, 1, 1);

/// Builds the local, scripted tutorial scenario. No server is required; the
/// models match the authoritative server's JSON models.
GameState buildTutorialState() {
  final criticalHexes = <CubeCoord>{
    tutorialMarineStart,
    tutorialMoveTarget,
    tutorialEnemyHex,
    tutorialStructureHex,
  };

  final terrain = <CubeCoord, TerrainType>{};
  for (final coord in CubeCoord.origin.spiral(3)) {
    final nearStructure = coord.distance(tutorialStructureHex) <= 1;
    final nearPath = coord.distance(tutorialMarineStart) <= 2;
    var type = TerrainType.plains;
    if (criticalHexes.contains(coord) || nearStructure || nearPath) {
      type = TerrainType.plains;
    } else if (coord.length == 3 && (coord.q - coord.r) % 4 == 0) {
      type = TerrainType.mountains;
    } else if ((coord.q + 2 * coord.r) % 5 == 0) {
      type = TerrainType.forest;
    } else if ((coord.q - coord.r) % 7 == 0) {
      type = TerrainType.hills;
    }
    terrain[coord] = type;
  }

  final statsMarine = troopStats[TroopType.marine]!;
  final marine = Troop(
    id: tutorialMarineId,
    type: TroopType.marine,
    ownerId: tutorialPlayerId,
    hex: tutorialMarineStart,
    currentHp: statsMarine.hp,
    maxHp: statsMarine.hp,
    atk: statsMarine.atk,
    def: statsMarine.def,
    mobility: statsMarine.mobility,
    range: statsMarine.range,
    visionRange: statsMarine.visionRange,
    damage: statsMarine.damage,
    isReady: true,
    hasMoved: false,
    hasAttacked: false,
    wasInCombat: false,
    remainingMobility: statsMarine.mobility,
  );

  final dummyStats = troopStats[TroopType.marine]!;
  final dummy = Troop(
    id: tutorialEnemyId,
    type: TroopType.marine,
    ownerId: tutorialDummyPlayerId,
    hex: tutorialEnemyHex,
    currentHp: 4,
    maxHp: 4,
    atk: dummyStats.atk,
    def: dummyStats.def,
    mobility: dummyStats.mobility,
    range: dummyStats.range,
    visionRange: dummyStats.visionRange,
    damage: dummyStats.damage,
    isReady: true,
    hasMoved: false,
    hasAttacked: false,
    wasInCombat: false,
    remainingMobility: dummyStats.mobility,
  );

  final commandCenter = Structure(
    id: tutorialStructureId,
    type: StructureType.commandCenter,
    ownerId: tutorialPlayerId,
    hex: tutorialStructureHex,
    currentHp: 15,
    maxHp: 15,
    atk: 4,
    def: 15,
    range: 3,
    visionRange: 5,
    damage: '1D6+2',
    income: 50,
    canSpawn: true,
  );

  const p1 = PlayerState(
    id: tutorialPlayerId,
    nickname: 'Recruit',
    coins: 300,
    dominanceTurnCounter: 0,
    isDisconnected: false,
  );
  const p2 = PlayerState(
    id: tutorialDummyPlayerId,
    nickname: 'Training Dummy',
    coins: 0,
    dominanceTurnCounter: 0,
    isDisconnected: false,
  );

  const zeroStats = GameOverStats(
    turnsPlayed: 0,
    troopsKilled: 0,
    troopsLost: 0,
    structuresHeld: 0,
    totalDamageDealt: 0,
  );

  final timestamp = DateTime.utc(2026, 1, 1);
  return GameState(
    id: 'tutorial',
    phase: GamePhase.playerAction,
    mapSize: MapSize.small,
    turnMode: TurnMode.alternating,
    turnTimer: 90,
    turnNumber: 1,
    activePlayer: 0,
    players: const [p1, p2],
    troops: {
      marine.id: marine,
      dummy.id: dummy,
    },
    structures: {
      commandCenter.id: commandCenter,
    },
    terrain: terrain,
    fogEnabled: false,
    visibleHexes: const {},
    exploredHexes: const {},
    seed: 1,
    createdAt: timestamp,
    turnStartedAt: timestamp,
    suddenDeathActive: false,
    suddenDeathTurn: 0,
    safeZoneRadius: 7,
    stats: const [zeroStats, zeroStats],
    firstTurnRestriction: false,
  );
}
