import 'package:flutter_test/flutter_test.dart';
import 'package:client/game/animation/unit_animation.dart';
import 'package:client/game/hex/cube_coord.dart';
import 'package:client/game/hex_game.dart';
import 'package:client/models/game_state.dart';

Map<String, dynamic> _troopJson(
  String id,
  String owner,
  String hex,
) =>
    {
      'id': id,
      'type': 'marine',
      'owner_id': owner,
      'hex': hex,
      'current_hp': 10,
      'max_hp': 10,
      'atk': 3,
      'def': 14,
      'mobility': 3,
      'range': 1,
      'vision_range': 4,
      'damage': '1D6+1',
      'is_ready': true,
      'has_moved': false,
      'has_attacked': false,
      'was_in_combat': false,
      'remaining_mobility': 3,
    };

Map<String, dynamic> _structureJson(
  String id,
  String type,
  String owner,
  String hex,
) =>
    {
      'id': id,
      'type': type,
      'owner_id': owner,
      'hex': hex,
      'current_hp': 20,
      'max_hp': 20,
      'atk': 3,
      'def': 16,
      'range': 2,
      'vision_range': 5,
      'damage': '1D6',
      'income': 0,
      'can_spawn': true,
    };

Map<String, dynamic> _stateJson({
  bool fogEnabled = true,
  List<String> visibleHexes = const ['0,0,0'],
  List<String> exploredHexes = const ['0,0,0'],
  Map<String, dynamic> troops = const {},
  Map<String, dynamic> structures = const {},
}) =>
    {
      'id': 'g1',
      'phase': 'player_action',
      'map_size': 'small',
      'turn_mode': 'alternating',
      'turn_timer': 90,
      'turn_number': 1,
      'active_player': 0,
      'players': [
        {
          'id': 'p1',
          'nickname': 'Player1',
          'coins': 1000,
          'dominance_turn_counter': 0,
          'is_disconnected': false,
        },
        {
          'id': 'p2',
          'nickname': 'Player2',
          'coins': 1000,
          'dominance_turn_counter': 0,
          'is_disconnected': false,
        },
      ],
      'troops': troops,
      'structures': structures,
      'terrain': {'0,0,0': 'plains'},
      'fog_enabled': fogEnabled,
      'visible_hexes': visibleHexes,
      'explored_hexes': exploredHexes,
      'seed': 42,
      'created_at': '2026-12-27T00:00:00.000Z',
      'turn_started_at': '2026-12-27T00:00:00.000Z',
      'sudden_death_active': false,
      'sudden_death_turn': 0,
      'safe_zone_radius': 7,
      'stats': [
        {
          'turns_played': 0,
          'troops_killed': 0,
          'troops_lost': 0,
          'structures_held': 0,
          'total_damage_dealt': 0,
        },
        {
          'turns_played': 0,
          'troops_killed': 0,
          'troops_lost': 0,
          'structures_held': 0,
          'total_damage_dealt': 0,
        },
      ],
      'first_turn_restriction': false,
    };

void main() {
  test(
      'HexGame silently removes a troop that vanishes from fog, but animates explicitly destroyed troops',
      () {
    final game = HexGame();
    game.debugPrepareForTest();

    const enemyHex = '1,-1,0';
    final initial = GameState.fromJson(_stateJson(
      visibleHexes: const ['0,0,0', enemyHex],
      exploredHexes: const ['0,0,0', enemyHex],
      troops: {
        'e1': _troopJson('e1', 'p2', enemyHex),
        'e2': _troopJson('e2', 'p2', enemyHex),
      },
    ));
    game.updateGameState(initial);

    final e1 = game.debugTroopComponent('e1')!;
    final e2 = game.debugTroopComponent('e2')!;
    expect(e1.animState, UnitAnimState.idle);
    expect(e2.animState, UnitAnimState.idle);

    // Both enemies disappear from the new snapshot. The hex is STILL visible
    // (the server suppresses move deltas / omits enemies that slipped into
    // fog), so e1 must disappear silently, not collapse as if it died.
    // e2 was explicitly reported destroyed and must play the death animation.
    game.markTroopDestroyed('e2');
    final next = GameState.fromJson(_stateJson(
      visibleHexes: const ['0,0,0', enemyHex],
      exploredHexes: const ['0,0,0', enemyHex],
      troops: const {},
    ));
    game.updateGameState(next);

    expect(game.debugTroopComponent('e1'), isNull);
    expect(e1.isDying, isFalse);
    expect(e1.animState, isNot(UnitAnimState.death));

    expect(game.debugTroopComponent('e2'), same(e2));
    expect(e2.isDying, isTrue);
    expect(e2.animState, UnitAnimState.death);
  });

  test('HexGame centers camera on own HQ when fog first loads', () {
    final game = HexGame();
    game.debugPrepareForTest();
    const hqHex = CubeCoord(2, -2, 0);
    final state = GameState.fromJson(_stateJson(
      visibleHexes: const ['0,0,0'],
      exploredHexes: const ['0,0,0'],
      structures: {
        's1': _structureJson('s1', 'hq', 'p1', '2,-2,0'),
      },
    ));
    game.updateGameState(state);

    final expected = game.layout.hexToPixel(hqHex);
    expect(game.camera.viewfinder.position.x, closeTo(expected.dx, 1e-6));
    expect(game.camera.viewfinder.position.y, closeTo(expected.dy, 1e-6));
  });

  test('HexGame centers camera on visible-hex centroid without an HQ', () {
    final game = HexGame();
    game.debugPrepareForTest();
    const a = CubeCoord(1, 0, -1);
    const b = CubeCoord(0, 1, -1);
    final state = GameState.fromJson(_stateJson(
      visibleHexes: const ['1,0,-1', '0,1,-1'],
      exploredHexes: const ['1,0,-1', '0,1,-1'],
    ));
    game.updateGameState(state);

    final pa = game.layout.hexToPixel(a);
    final pb = game.layout.hexToPixel(b);
    expect(
      game.camera.viewfinder.position.x,
      closeTo((pa.dx + pb.dx) / 2, 1e-4),
    );
    expect(
      game.camera.viewfinder.position.y,
      closeTo((pa.dy + pb.dy) / 2, 1e-4),
    );
  });
}
