import 'dart:ui';
import 'package:flame/components.dart';
import '../../models/enums.dart';
import '../hex/cube_coord.dart';
import '../hex/hex_layout.dart';
import 'dart:math' as math;

enum HighlightType { none, move, attack }

enum FogState { visible, explored, hidden }

class HexTileComponent extends PositionComponent {
  final CubeCoord coord;
  TerrainType terrain;
  final HexLayout layout;
  Sprite? sprite;

  /// False for unexplored placeholder tiles created when fog of war is on.
  /// They render as dark fog until the server reveals their terrain.
  bool revealed;

  HighlightType highlight = HighlightType.none;
  FogState fog = FogState.visible;

  HexTileComponent({
    required this.coord,
    required this.terrain,
    required this.layout,
    this.sprite,
    this.revealed = true,
  }) {
    final pos = layout.hexToPixel(coord);
    position = Vector2(pos.dx, pos.dy);
    anchor = Anchor.center;
    // For flat-topped hexes with size=R, width=2R, height=sqrt(3)R
    // Our R=32, so width=64, height=55.4
    // But the sprite is 64x64. Let's use the sprite's size if it exists.
    size = sprite?.srcSize ?? Vector2(layout.hexSize * 2, layout.hexSize * 2);
    priority = 1;
  }

  /// Upgrades a previously hidden placeholder tile with its revealed terrain
  /// type and sprite once the server includes it in the explored terrain.
  void reveal(TerrainType newTerrain, Sprite? newSprite) {
    terrain = newTerrain;
    sprite = newSprite;
    revealed = true;
  }

  void updateTerrain(TerrainType newTerrain, Sprite? newSprite) {
    terrain = newTerrain;
    sprite = newSprite;
    revealed = true;
  }

  Path _hexPath() {
    final path = Path();
    for (int i = 0; i < 6; i++) {
      final angle = 2 * math.pi / 6 * (i + 0.5);
      final x = size.x / 2 + layout.hexSize * math.cos(angle);
      final y = size.y / 2 + layout.hexSize * math.sin(angle);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    path.close();
    return path;
  }

  @override
  void render(Canvas canvas) {
    super.render(canvas);

    final hexPath = _hexPath();

    // Unexplored placeholders / hidden tiles are an opaque dark fog polygon
    // with a subtle outline. Never draw terrain sprites or colors underneath.
    if (!revealed || fog == FogState.hidden) {
      canvas.drawPath(
          hexPath,
          Paint()
            ..color = const Color(0xF2060A12)
            ..style = PaintingStyle.fill);
      canvas.drawPath(
          hexPath,
          Paint()
            ..color = const Color(0xFF1B2638)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1);
      return;
    }

    if (sprite != null) {
      sprite!.render(canvas, size: size);
    } else {
      // Fallback rendering
      Color terrainColor;
      switch (terrain) {
        case TerrainType.plains:
          terrainColor = const Color(0xFF7CC24A);
          break;
        case TerrainType.forest:
          terrainColor = const Color(0xFF4E9B3A);
          break;
        case TerrainType.hills:
          terrainColor = const Color(0xFFDEB25E);
          break;
        case TerrainType.water:
          terrainColor = const Color(0xFF3A96DE);
          break;
        case TerrainType.mountains:
          terrainColor = const Color(0xFF8E8E9C);
          break;
      }

      canvas.drawPath(
          hexPath,
          Paint()
            ..color = terrainColor
            ..style = PaintingStyle.fill);

      canvas.drawPath(
          hexPath,
          Paint()
            ..color = const Color(0xFF000000)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1);
    }

    // Render highlight overlay
    if (highlight != HighlightType.none) {
      final highlightColor = highlight == HighlightType.move
          ? const Color(0x660000FF)
          : const Color(0x66FF0000);
      canvas.drawPath(
          hexPath,
          Paint()
            ..color = highlightColor
            ..style = PaintingStyle.fill);
    }

    // Fog of war overlay: explored-but-not-visible hexes are darkened terrain
    // memory; hidden tiles never reach this point.
    if (fog != FogState.visible) {
      final fogColor = fog == FogState.explored
          ? const Color(0x99060A12)
          : const Color(0xF2060A12);
      canvas.drawPath(
          hexPath,
          Paint()
            ..color = fogColor
            ..style = PaintingStyle.fill);
    }
  }
}
