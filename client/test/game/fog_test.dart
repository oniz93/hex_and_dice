import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:client/game/components/hex_map_component.dart';
import 'package:client/game/components/hex_tile_component.dart';
import 'package:client/game/hex/cube_coord.dart';
import 'package:client/game/hex/hex_layout.dart';
import 'package:client/game/hex/pathfinding.dart';
import 'package:client/models/game_state.dart';
import 'package:client/models/enums.dart';

Map<String, dynamic> _baseJson({
  bool fogEnabled = false,
  List<Map<String, int>> visibleHexes = const [],
  List<Map<String, int>> exploredHexes = const [],
  Map<String, dynamic>? terrain,
}) {
  final json = <String, dynamic>{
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
    'troops': <String, dynamic>{},
    'structures': <String, dynamic>{},
    'terrain': terrain ??
        {
          '0,0,0': 'plains',
          '1,0,-1': 'plains',
          '0,-1,1': 'forest',
        },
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
  if (fogEnabled) {
    json['fog_enabled'] = true;
    json['visible_hexes'] = visibleHexes;
    json['explored_hexes'] = exploredHexes;
  }
  return json;
}

void main() {
  const origin = CubeCoord(0, 0, 0);
  const neighborA = CubeCoord(1, 0, -1);
  const neighborB = CubeCoord(0, -1, 1);

  test('GameState parses fog fields and defaults without fog', () {
    final noFog = GameState.fromJson(_baseJson());
    expect(noFog.fogEnabled, isFalse);
    expect(noFog.visibleHexes, isEmpty);
    expect(noFog.exploredHexes, isEmpty);
    expect(noFog.isHexVisible(neighborB), isTrue);
    expect(noFog.isHexExplored(neighborB), isTrue);

    final withFog = GameState.fromJson(_baseJson(
      fogEnabled: true,
      visibleHexes: [
        {'q': 0, 'r': 0, 's': 0},
      ],
      exploredHexes: [
        {'q': 0, 'r': 0, 's': 0},
        {'q': 1, 'r': 0, 's': -1},
      ],
    ));
    expect(withFog.fogEnabled, isTrue);
    expect(withFog.visibleHexes, contains(origin));
    expect(withFog.exploredHexes, containsAll([origin, neighborA]));
    expect(withFog.isHexVisible(origin), isTrue);
    expect(withFog.isHexVisible(neighborA), isFalse);
    expect(withFog.isHexExplored(neighborA), isTrue);
    expect(withFog.isHexExplored(neighborB), isFalse);

    final roundTrip = GameState.fromJson(
      jsonDecode(jsonEncode(withFog.toJson())) as Map<String, dynamic>,
    );
    expect(roundTrip.fogEnabled, isTrue);
    expect(roundTrip.visibleHexes, contains(origin));
    expect(roundTrip.exploredHexes, containsAll([origin, neighborA]));
  });

  test('HexMapComponent.updateFog marks visible, explored and hidden tiles',
      () {
    const layout = HexLayout(32);
    final map = HexMapComponent(layout, {});
    final visibleTile = HexTileComponent(
      coord: origin,
      terrain: TerrainType.plains,
      layout: layout,
    );
    final exploredTile = HexTileComponent(
      coord: neighborA,
      terrain: TerrainType.plains,
      layout: layout,
    );
    final hiddenTile = HexTileComponent(
      coord: neighborB,
      terrain: TerrainType.forest,
      layout: layout,
    );
    map.tiles[origin] = visibleTile;
    map.tiles[neighborA] = exploredTile;
    map.tiles[neighborB] = hiddenTile;

    final fogState = GameState.fromJson(_baseJson(
      fogEnabled: true,
      visibleHexes: [
        {'q': 0, 'r': 0, 's': 0},
      ],
      exploredHexes: [
        {'q': 0, 'r': 0, 's': 0},
        {'q': 1, 'r': 0, 's': -1},
      ],
    ));
    map.updateFog(fogState);
    expect(visibleTile.fog, FogState.visible);
    expect(exploredTile.fog, FogState.explored);
    expect(hiddenTile.fog, FogState.hidden);

    final noFogState = GameState.fromJson(_baseJson());
    map.updateFog(noFogState);
    expect(visibleTile.fog, FogState.visible);
    expect(exploredTile.fog, FogState.visible);
    expect(hiddenTile.fog, FogState.visible);
  });

  test('Pathfinding skips hidden fog hexes', () {
    final state = GameState.fromJson(_baseJson(
      fogEnabled: true,
      visibleHexes: [
        {'q': 0, 'r': 0, 's': 0},
        {'q': 1, 'r': 0, 's': -1},
      ],
      exploredHexes: [
        {'q': 0, 'r': 0, 's': 0},
        {'q': 1, 'r': 0, 's': -1},
        {'q': 0, 'r': -1, 's': 1},
      ],
    ));

    final reachable = Pathfinding.reachableHexes(origin, 3, state, 'p1');
    expect(reachable, contains(neighborA));
    expect(reachable, isNot(contains(neighborB)));
  });
}
