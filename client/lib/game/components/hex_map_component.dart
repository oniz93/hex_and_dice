import 'package:flame/components.dart';
import '../../models/enums.dart';
import '../../models/game_state.dart';
import '../hex/cube_coord.dart';
import '../hex/hex_layout.dart';
import 'hex_tile_component.dart';

class HexMapComponent extends Component {
  final HexLayout layout;
  final Map<TerrainType, List<Sprite>> tileSprites;
  final Map<CubeCoord, HexTileComponent> tiles = {};

  HexMapComponent(this.layout, this.tileSprites);

  /// Creates or upgrades tiles for the current state's terrain.
  ///
  /// When [fogEnabled] is true the server only sends explored terrain, so we
  /// populate the whole map radius with dark fog placeholders first. Any
  /// explored hex in [terrain] is created revealed (or upgraded if it was a
  /// placeholder) so terrain memory renders properly later.
  void updateTerrain(
    Map<CubeCoord, TerrainType> terrain, {
    bool fogEnabled = false,
    int radius = 0,
  }) {
    if (fogEnabled && radius > 0) {
      for (final coord in CubeCoord.origin.spiral(radius)) {
        final terrainType = terrain[coord];
        final existing = tiles[coord];
        if (terrainType != null) {
          final sprite = _spriteFor(coord, terrainType);
          if (existing == null) {
            final tile = HexTileComponent(
              coord: coord,
              terrain: terrainType,
              layout: layout,
              sprite: sprite,
            );
            tiles[coord] = tile;
            add(tile);
          } else if (!existing.revealed) {
            existing.reveal(terrainType, sprite);
          } else if (existing.terrain != terrainType) {
            existing.updateTerrain(terrainType, sprite);
          }
        } else if (existing == null) {
          final tile = HexTileComponent(
            coord: coord,
            terrain: TerrainType.plains,
            layout: layout,
            sprite: null,
            revealed: false,
          );
          tile.fog = FogState.hidden;
          tiles[coord] = tile;
          add(tile);
        }
      }
      return;
    }

    for (final entry in terrain.entries) {
      final existing = tiles[entry.key];
      final sprite = _spriteFor(entry.key, entry.value);
      if (existing == null) {
        final tile = HexTileComponent(
          coord: entry.key,
          terrain: entry.value,
          layout: layout,
          sprite: sprite,
        );
        tiles[entry.key] = tile;
        add(tile);
      } else if (!existing.revealed) {
        existing.reveal(entry.value, sprite);
      } else if (existing.terrain != entry.value) {
        existing.updateTerrain(entry.value, sprite);
      }
    }
  }

  /// Updates per-tile fog state from the latest (filtered) snapshot.
  /// Visible hexes are full color, explored-not-visible hexes are darkened,
  /// and unexplored placeholder tiles stay hidden/fogged.
  void updateFog(GameState state) {
    if (!state.fogEnabled) {
      for (final tile in tiles.values) {
        tile.fog = FogState.visible;
      }
      return;
    }
    for (final entry in tiles.entries) {
      final coord = entry.key;
      if (!entry.value.revealed) {
        entry.value.fog = FogState.hidden;
      } else if (state.visibleHexes.contains(coord)) {
        entry.value.fog = FogState.visible;
      } else if (state.exploredHexes.contains(coord)) {
        entry.value.fog = FogState.explored;
      } else {
        entry.value.fog = FogState.hidden;
      }
    }
  }

  /// Picks one of the terrain's sprite variants from the cube coordinates.
  /// Deterministic, so a hex always keeps the same variant.
  Sprite? _spriteFor(CubeCoord coord, TerrainType terrain) {
    final variants = tileSprites[terrain];
    if (variants == null || variants.isEmpty) return null;
    final index = (coord.q * 7 + coord.r * 13).abs() % variants.length;
    return variants[index];
  }

  void updateHighlights(Set<CubeCoord> moves, Set<CubeCoord> attacks) {
    for (final entry in tiles.entries) {
      final tile = entry.value;
      if (attacks.contains(entry.key)) {
        tile.highlight = HighlightType.attack;
      } else if (moves.contains(entry.key)) {
        tile.highlight = HighlightType.move;
      } else {
        tile.highlight = HighlightType.none;
      }
    }
  }

  void clearHighlights() {
    for (final tile in tiles.values) {
      tile.highlight = HighlightType.none;
    }
  }
}
