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

  void updateTerrain(Map<CubeCoord, TerrainType> terrain) {
    for (final entry in terrain.entries) {
      if (!tiles.containsKey(entry.key)) {
        final tile = HexTileComponent(
          coord: entry.key,
          terrain: entry.value,
          layout: layout,
          sprite: _spriteFor(entry.key, entry.value),
        );
        tiles[entry.key] = tile;
        add(tile);
      }
    }
  }

  /// Updates per-tile fog state from the latest (filtered) snapshot.
  /// Visible hexes are full color, explored-not-visible hexes are darkened,
  /// and unexplored tiles are hidden/fogged.
  void updateFog(GameState state) {
    if (!state.fogEnabled) {
      for (final tile in tiles.values) {
        tile.fog = FogState.visible;
      }
      return;
    }
    for (final entry in tiles.entries) {
      final coord = entry.key;
      if (state.visibleHexes.contains(coord)) {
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
