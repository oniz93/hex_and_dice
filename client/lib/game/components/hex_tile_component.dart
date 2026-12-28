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
  final TerrainType terrain;
  final HexLayout layout;
  final Sprite? sprite;

  HighlightType highlight = HighlightType.none;
  FogState fog = FogState.visible;

  HexTileComponent({
    required this.coord,
    required this.terrain,
    required this.layout,
    this.sprite,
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

  @override
  void render(Canvas canvas) {
    super.render(canvas);

    if (sprite != null) {
      sprite!.render(canvas, size: size);
    } else {
      // Fallback rendering
      final path = Path();
      for (int i = 0; i < 6; i++) {
        final angle = 2 * math.pi / 6 * (i + 0.5);
        final x = layout.hexSize + layout.hexSize * math.cos(angle);
        final y = layout.hexSize + layout.hexSize * math.sin(angle);
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      path.close();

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
          path,
          Paint()
            ..color = terrainColor
            ..style = PaintingStyle.fill);

      canvas.drawPath(
          path,
          Paint()
            ..color = const Color(0xFF000000)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1);
    }

    // Render highlight overlay
    if (highlight != HighlightType.none) {
      final path = Path();
      for (int i = 0; i < 6; i++) {
        final angle = 2 * math.pi / 6 * (i + 0.5);
        // Position relative to center (0,0) in local coords
        final x = size.x / 2 + layout.hexSize * math.cos(angle);
        final y = size.y / 2 + layout.hexSize * math.sin(angle);
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      path.close();

      final highlightColor = highlight == HighlightType.move
          ? const Color(0x660000FF)
          : const Color(0x66FF0000);
      canvas.drawPath(
          path,
          Paint()
            ..color = highlightColor
            ..style = PaintingStyle.fill);
    }

    // Fog of war overlay: explored-but-not-visible hexes are darkened terrain
    // memory; hidden tiles are nearly opaque.
    if (fog != FogState.visible) {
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

      final fogColor = fog == FogState.explored
          ? const Color(0x99060A12)
          : const Color(0xF2060A12);
      canvas.drawPath(
          path,
          Paint()
            ..color = fogColor
            ..style = PaintingStyle.fill);
    }
  }
}
