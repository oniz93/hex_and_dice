import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:client/game/hex/cube_coord.dart';
import 'package:client/models/enums.dart';
import 'package:client/models/game_state.dart';
import 'package:client/models/messages.dart';
import 'package:client/models/player_state.dart';
import 'package:client/models/structure.dart';
import 'package:client/models/troop.dart';
import 'package:client/providers/core_providers.dart';
import 'package:client/providers/game_state_provider.dart';
import 'package:client/services/audio_service.dart';
import 'package:client/services/ws_service.dart';

class _FakeWsService extends WsService {
  _FakeWsService() : super(baseUrl: 'http://localhost');

  final _controller = StreamController<ServerMessage>.broadcast(sync: true);

  @override
  Stream<ServerMessage> get messages => _controller.stream;

  void emit(String type, Map<String, dynamic> data) {
    _controller.add(
      ServerMessage(type: type, data: jsonDecode(jsonEncode(data))),
    );
  }

  Future<void> close() => _controller.close();
}

class _SilentAudioService extends AudioService {
  @override
  void playAttackHit() {}
  @override
  void playAttackMiss() {}
  @override
  void playTroopMove() {}
  @override
  void playTroopDeath() {}
  @override
  void playTurnStart() {}
  @override
  void playStructureCapture() {}
  @override
  void playPurchase() {}
}

Troop _troop(String id, String owner, CubeCoord hex, int hp) => Troop(
      id: id,
      type: TroopType.marine,
      ownerId: owner,
      hex: hex,
      currentHp: hp,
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

void main() {
  group('GameStateNotifier combat ordering', () {
    late _FakeWsService ws;
    late ProviderContainer container;

    GameState baseState() => GameState(
          id: 'g1',
          phase: GamePhase.playerAction,
          mapSize: MapSize.small,
          turnMode: TurnMode.alternating,
          turnTimer: 60,
          turnNumber: 1,
          activePlayer: 0,
          players: const [
            PlayerState(
              id: 'p1',
              nickname: 'Red',
              coins: 100,
              dominanceTurnCounter: 0,
              isDisconnected: false,
            ),
            PlayerState(
              id: 'p2',
              nickname: 'Blue',
              coins: 100,
              dominanceTurnCounter: 0,
              isDisconnected: false,
            ),
          ],
          troops: {
            'attacker': _troop('attacker', 'p1', const CubeCoord(0, 0, 0), 10),
            'defender': _troop('defender', 'p2', const CubeCoord(1, -1, 0), 10),
          },
          structures: {
            's1': const Structure(
              id: 's1',
              type: StructureType.commandCenter,
              ownerId: 'p2',
              hex: CubeCoord(2, -2, 0),
              currentHp: 20,
              maxHp: 20,
              atk: 3,
              def: 12,
              range: 2,
              damage: '1D6',
              income: 50,
              canSpawn: true,
            ),
          },
          terrain: {const CubeCoord(0, 0, 0): TerrainType.plains},
          seed: 1,
          createdAt: DateTime.utc(2026, 1, 1),
          turnStartedAt: DateTime.utc(2026, 1, 1),
          suddenDeathActive: false,
          suddenDeathTurn: 0,
          safeZoneRadius: 0,
          stats: const [],
          firstTurnRestriction: false,
        );

    setUp(() {
      ws = _FakeWsService();
      container = ProviderContainer(overrides: [
        wsServiceProvider.overrideWithValue(ws),
        audioServiceProvider.overrideWithValue(_SilentAudioService()),
      ]);
      addTearDown(() async {
        container.dispose();
        await ws.close();
      });
      container.read(gameStateProvider.notifier);
      ws.emit('game_state', baseState().toJson());
    });

    test('attack arrow callback fires before defender HP is updated', () {
      var callbackSawDefenderHp = -1;
      var callbackSawStructureOwner = '';
      var callbackCount = 0;

      container.read(gameStateProvider.notifier).setAttackArrowCallback((event) {
        callbackCount++;
        final current = container.read(gameStateProvider)!;
        if (event.targetId == 'defender') {
          callbackSawDefenderHp = current.troops['defender']!.currentHp;
        }
        if (event.targetId == 's1') {
          callbackSawStructureOwner = current.structures['s1']!.ownerId;
        }
      });

      ws.emit(
        'combat_result',
        CombatResultData(
          attackerId: 'attacker',
          defenderId: 'defender',
          hitRoll: 15,
          naturalRoll: 15,
          hit: true,
          damageRoll: 4,
          damage: 4,
          defenderHp: 6,
          killed: false,
          crit: false,
          fumble: false,
          hasCounter: false,
          attackerHp: 10,
          attackerKilled: false,
        ).toJson(),
      );

      expect(callbackCount, 1);
      expect(callbackSawDefenderHp, 10,
          reason: 'arrow feedback must fire before state mutation');
      expect(container.read(gameStateProvider)!.troops['defender']!.currentHp,
          6);

      ws.emit(
        'structure_attacked',
        StructureAttackedData(
          structureId: 's1',
          attackerId: 'attacker',
          hitRoll: 18,
          damage: 0,
          structureHp: 20,
          captured: true,
          newOwner: 'p1',
        ).toJson(),
      );

      expect(callbackSawStructureOwner, 'p2',
          reason: 'structure color must not flip before arrow feedback');
      expect(container.read(gameStateProvider)!.structures['s1']!.ownerId,
          'p1');
    });
  });
}
