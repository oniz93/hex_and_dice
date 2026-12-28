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
  List<dynamic> visibleHexes = const [],
  List<dynamic> exploredHexes = const [],
  Map<String, dynamic>? terrain,
  String mapSize = 'small',
}) {
  final json = <String, dynamic>{
    'id': 'g1',
    'phase': 'player_action',
    'map_size': mapSize,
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

  test('GameState parses Go wire format string coord lists', () {
    final state = GameState.fromJson(_baseJson(
      fogEnabled: true,
      visibleHexes: ['0,0,0', '1,0,-1'],
      exploredHexes: ['0,0,0', '1,0,-1', '0,-1,1'],
    ));
    expect(state.fogEnabled, isTrue);
    expect(state.visibleHexes, containsAll([origin, neighborA]));
    expect(state.exploredHexes, containsAll([origin, neighborA, neighborB]));
    expect(state.isHexVisible(neighborA), isTrue);
    expect(state.isHexVisible(neighborB), isFalse);
    expect(state.isHexExplored(neighborB), isTrue);

    // Round-trip JSON also uses the Go-compatible "q,r,s" string format.
    final encoded = state.toJson();
    expect(encoded['visible_hexes'], isA<List<dynamic>>());
    expect(
      (encoded['visible_hexes'] as List).every((e) => e is String),
      isTrue,
    );
    final roundTrip = GameState.fromJson(
      jsonDecode(jsonEncode(encoded)) as Map<String, dynamic>,
    );
    expect(roundTrip.visibleHexes, containsAll([origin, neighborA]));
    expect(roundTrip.exploredHexes, containsAll([origin, neighborA, neighborB]));
  });

  test('MapSize radius matches server MapSize.Radius()', () {
    expect(MapSize.small.radius, 7);
    expect(MapSize.medium.radius, 10);
    expect(MapSize.large.radius, 13);
  });

  test('HexMapComponent builds full fog placeholder map and upgrades revealed tiles',
      () {
    const layout = HexLayout(32);
    final map = HexMapComponent(layout, {});
    final state1 = GameState.fromJson(_baseJson(
      fogEnabled: true,
      terrain: {
        '0,0,0': 'plains',
        '1,0,-1': 'forest',
      },
      visibleHexes: ['0,0,0'],
      exploredHexes: ['0,0,0', '1,0,-1'],
    ));

    map.updateTerrain(
      state1.terrain,
      fogEnabled: state1.fogEnabled,
      radius: state1.mapSize.radius,
    );
    map.updateFog(state1);

    // Small map radius 7 -> 1 + 6*(1+...+7) = 169 tiles.
    expect(map.tiles.length, 169);
    final originTile = map.tiles[origin]!;
    expect(originTile.revealed, isTrue);
    expect(originTile.terrain, TerrainType.plains);
    expect(originTile.fog, FogState.visible);

    final exploredTile = map.tiles[neighborA]!;
    expect(exploredTile.revealed, isTrue);
    expect(exploredTile.terrain, TerrainType.forest);
    expect(exploredTile.fog, FogState.explored);

    final placeholder = map.tiles[neighborB]!;
    expect(placeholder.revealed, isFalse,
        reason: 'unexplored terrain must not be sent by the server');
    expect(placeholder.fog, FogState.hidden);
    expect(placeholder.sprite, isNull,
        reason: 'placeholder must never render a revealed terrain sprite');

    // Server now reveals neighborB as forest and it is freshly explored.
    final state2 = GameState.fromJson(_baseJson(
      fogEnabled: true,
      terrain: {
        '0,0,0': 'plains',
        '1,0,-1': 'forest',
        '0,-1,1': 'hills',
        '0,1,-1': 'water',
      },
      visibleHexes: ['0,0,0', '0,-1,1'],
      exploredHexes: ['0,0,0', '1,0,-1', '0,-1,1', '0,1,-1'],
    ));
    map.updateTerrain(
      state2.terrain,
      fogEnabled: state2.fogEnabled,
      radius: state2.mapSize.radius,
    );
    map.updateFog(state2);

    final upgraded = map.tiles[neighborB]!;
    expect(upgraded.revealed, isTrue);
    expect(upgraded.terrain, TerrainType.hills);
    expect(upgraded.fog, FogState.visible);

    final newlyExplored = map.tiles[const CubeCoord(0, 1, -1)]!;
    expect(newlyExplored.revealed, isTrue);
    expect(newlyExplored.terrain, TerrainType.water);
    expect(newlyExplored.fog, FogState.explored);

    // Tiles that are still unexplored stay hidden placeholders.
    final stillHidden = map.tiles[const CubeCoord(-1, 0, 1)]!;
    expect(stillHidden.revealed, isFalse);
    expect(stillHidden.fog, FogState.hidden);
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
