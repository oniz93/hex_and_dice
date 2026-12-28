import 'package:flutter/material.dart' hide Animation;
import 'package:flame/game.dart';
import 'package:flame/components.dart';
import 'package:flame/events.dart';
import '../models/attack_event.dart';
import '../models/game_state.dart';
import '../models/enums.dart';
import '../models/structure.dart';
import 'animation/combat_feedback.dart';
import 'components/hex_map_component.dart';
import 'components/troop_component.dart';
import 'components/structure_component.dart';
import 'components/attack_arrow_component.dart';
import 'components/floating_text_component.dart';
import 'hex/cube_coord.dart';
import 'hex/hex_layout.dart';

class HexGame extends FlameGame with TapCallbacks, ScaleDetector {
  late HexMapComponent hexMap;
  final HexLayout layout =
      const HexLayout(32.0); // 64px hex width (2 * hexSize)

  final Map<TerrainType, List<Sprite>> tileSprites = {};
  final Map<TroopType, Sprite> troopSprites = {};
  final Map<StructureType, Sprite> structureSprites = {};
  final Map<TroopType, List<Sprite>> troopFrames = {};
  final Map<StructureType, List<Sprite>> structureFrames = {};
  final Map<String, TroopComponent> _troopComponents = {};
  final Map<String, StructureComponent> _structureComponents = {};

  bool _loaded = false;
  bool _hasCenteredCamera = false;
  GameState? _pendingState;
  Set<CubeCoord>? _pendingMoves;
  Set<CubeCoord>? _pendingAttacks;
  final Set<String> _animatingEntities = {};
  final Set<String> _destroyedEntities = {};

  // Set from Flutter
  GameState? gameState;
  Function(CubeCoord)? onHexTap;

  HexGame() : super() {
    // Center the camera at 0,0
    camera.viewfinder.position = Vector2.zero();
    camera.viewfinder.zoom = 1.0;
  }

  @override
  Future<void> onLoad() async {
    // Load terrain sprites. Each terrain ships two variants; HexMapComponent
    // picks one per hex from the cube coordinates so large maps do not look
    // tiled.
    tileSprites[TerrainType.plains] = [
      await loadSprite('sprites/plains.png'),
      await loadSprite('sprites/plains_b.png'),
    ];
    tileSprites[TerrainType.forest] = [
      await loadSprite('sprites/forest.png'),
      await loadSprite('sprites/forest_b.png'),
    ];
    tileSprites[TerrainType.water] = [
      await loadSprite('sprites/water.png'),
      await loadSprite('sprites/water_b.png'),
    ];
    tileSprites[TerrainType.mountains] = [
      await loadSprite('sprites/mountain.png'),
      await loadSprite('sprites/mountain_b.png'),
    ];
    tileSprites[TerrainType.hills] = [
      await loadSprite('sprites/hills.png'),
      await loadSprite('sprites/hills_b.png'),
    ];

    // Troop and structure sprites are tinted with the team color at render
    // time, so the PNGs are grayscale. Base sprites remain as a fallback; the
    // 4x4 atlases supply idle/walk(active)/attack/death frames.
    Future<List<Sprite>> loadFrames(String path) async {
      final image = await images.load(path);
      return [
        for (int row = 0; row < 4; row++)
          for (int col = 0; col < 4; col++)
            Sprite(
              image,
              srcPosition: Vector2(col * 32.0, row * 32.0),
              srcSize: Vector2(32, 32),
            ),
      ];
    }

    troopSprites[TroopType.marine] =
        await loadSprite('sprites/troop_marine.png');
    troopFrames[TroopType.marine] =
        await loadFrames('sprites/troop_marine_atlas.png');
    troopSprites[TroopType.sniper] =
        await loadSprite('sprites/troop_sniper.png');
    troopFrames[TroopType.sniper] =
        await loadFrames('sprites/troop_sniper_atlas.png');
    troopSprites[TroopType.hoverbike] =
        await loadSprite('sprites/troop_hoverbike.png');
    troopFrames[TroopType.hoverbike] =
        await loadFrames('sprites/troop_hoverbike_atlas.png');
    troopSprites[TroopType.mech] =
        await loadSprite('sprites/troop_mech.png');
    troopFrames[TroopType.mech] =
        await loadFrames('sprites/troop_mech_atlas.png');
    structureSprites[StructureType.outpost] =
        await loadSprite('sprites/structure_outpost.png');
    structureFrames[StructureType.outpost] =
        await loadFrames('sprites/structure_outpost_atlas.png');
    structureSprites[StructureType.commandCenter] =
        await loadSprite('sprites/structure_command_center.png');
    structureFrames[StructureType.commandCenter] =
        await loadFrames('sprites/structure_command_center_atlas.png');
    structureSprites[StructureType.hq] =
        await loadSprite('sprites/structure_hq.png');
    structureFrames[StructureType.hq] =
        await loadFrames('sprites/structure_hq_atlas.png');

    hexMap = HexMapComponent(layout, tileSprites);
    world.add(hexMap);

    _loaded = true;

    // If a game state arrived before onLoad finished, apply it now
    if (_pendingState != null) {
      updateGameState(_pendingState!);
      _pendingState = null;
    }
    if (_pendingMoves != null && _pendingAttacks != null) {
      hexMap.updateHighlights(_pendingMoves!, _pendingAttacks!);
      _pendingMoves = null;
      _pendingAttacks = null;
    }
  }

  Color getPlayerColor(String? playerId) {
    // Neutral structures/units have no owner. Use gray rather than black so
    // grayscale sprites tinted with BlendMode.modulate stay readable
    // (black would turn them into solid silhouettes).
    if (playerId == null || playerId.isEmpty) {
      return const Color(0xFF9E9E9E);
    }
    if (gameState == null) return const Color(0xFF9E9E9E);

    final index = gameState!.players.indexWhere((p) => p.id == playerId);
    if (index == 0) return Colors.red;
    if (index == 1) return Colors.blue;
    return const Color(0xFF9E9E9E);
  }

  void updateGameState(GameState state) {
    // Buffer state if the game engine hasn't finished loading yet
    if (!_loaded) {
      _pendingState = state;
      return;
    }

    gameState = state;
    hexMap.updateTerrain(
      state.terrain,
      fogEnabled: state.fogEnabled,
      radius: state.mapSize.radius,
    );
    hexMap.updateFog(state);

    if (!_hasCenteredCamera) {
      _hasCenteredCamera = true;
      if (state.fogEnabled) {
        _centerCameraOnVisibleArea(state);
      }
    }

    // Update structures
    for (final s in state.structures.values) {
      final existing = _structureComponents[s.id];
      final color = getPlayerColor(s.ownerId);
      if (existing == null) {
        final sc = StructureComponent(
          structure: s,
          layout: layout,
          teamColor: color,
          sprite: structureSprites[s.type],
          frames: structureFrames[s.type],
        );
        _structureComponents[s.id] = sc;
        world.add(sc);
      } else {
        // Don't update structures that are mid-animation
        if (!_animatingEntities.contains(s.id)) {
          existing.updateStructure(s, color);
        }
      }
    }

    // Update troops
    for (final t in state.troops.values) {
      final existing = _troopComponents[t.id];
      final color = getPlayerColor(t.ownerId);
      if (existing == null) {
        final tc = TroopComponent(
          troop: t,
          layout: layout,
          teamColor: color,
          sprite: troopSprites[t.type],
          frames: troopFrames[t.type],
        );
        _troopComponents[t.id] = tc;
        world.add(tc);
      } else {
        // Don't update troops that are mid-animation
        if (!_animatingEntities.contains(t.id)) {
          existing.updateTroop(t, color);
        }
      }
    }

    // Remove missing troops. Under fog of war an entity can vanish from the
    // filtered snapshot merely by leaving sight, so only entities explicitly
    // marked destroyed (or already mid attack-impact animation) may play the
    // death animation; everything else disappears silently.
    final missingTroops = _troopComponents.keys
        .where((id) => !state.troops.containsKey(id))
        .toList();
    for (final id in missingTroops) {
      final tc = _troopComponents[id];
      if (tc == null) continue;
      if (_animatingEntities.contains(id)) {
        // Managed by the projectile impact callback.
        _destroyedEntities.remove(id);
        continue;
      }
      final explicitlyDestroyed = _destroyedEntities.remove(id);
      if (!state.fogEnabled || explicitlyDestroyed) {
        _animatingEntities.add(id);
        tc.startDeath(() {
          tc.removeFromParent();
          if (identical(_troopComponents[id], tc)) {
            _troopComponents.remove(id);
          }
          _animatingEntities.remove(id);
        });
      } else {
        tc.removeFromParent();
        if (identical(_troopComponents[id], tc)) {
          _troopComponents.remove(id);
        }
      }
    }

    // Same for structures (e.g. if a future rule destroys one). Under fog,
    // structures that merely leave sight are removed silently.
    final missingStructures = _structureComponents.keys
        .where((id) => !state.structures.containsKey(id))
        .toList();
    for (final id in missingStructures) {
      final sc = _structureComponents[id];
      if (sc == null) continue;
      if (_animatingEntities.contains(id)) {
        _destroyedEntities.remove(id);
        continue;
      }
      final explicitlyDestroyed = _destroyedEntities.remove(id);
      if (!state.fogEnabled || explicitlyDestroyed) {
        _animatingEntities.add(id);
        sc.startDeath(() {
          sc.removeFromParent();
          if (identical(_structureComponents[id], sc)) {
            _structureComponents.remove(id);
          }
          _animatingEntities.remove(id);
        });
      } else {
        sc.removeFromParent();
        if (identical(_structureComponents[id], sc)) {
          _structureComponents.remove(id);
        }
      }
    }
  }

  /// Marks an entity as explicitly destroyed by the server (e.g. a
  /// `troop_destroyed` delta) so it plays the death animation even under fog.
  void markTroopDestroyed(String unitId) {
    _destroyedEntities.add(unitId);
  }

  void _centerCameraOnVisibleArea(GameState state) {
    Structure? hq;
    for (final structure in state.structures.values) {
      if (structure.type == StructureType.hq) {
        hq = structure;
        break;
      }
    }
    if (hq != null) {
      final pos = layout.hexToPixel(hq.hex);
      camera.viewfinder.position = Vector2(pos.dx, pos.dy);
      return;
    }
    if (state.visibleHexes.isEmpty) return;
    double sumX = 0;
    double sumY = 0;
    for (final hex in state.visibleHexes) {
      final pos = layout.hexToPixel(hex);
      sumX += pos.dx;
      sumY += pos.dy;
    }
    final count = state.visibleHexes.length;
    camera.viewfinder.position = Vector2(sumX / count, sumY / count);
  }

  /// Test-only hook that prepares the component maps without loading image
  /// assets through the Flame engine.
  @visibleForTesting
  void debugPrepareForTest() {
    hexMap = HexMapComponent(layout, tileSprites);
    world.add(hexMap);
    _loaded = true;
  }

  /// Test-only accessor for troop components.
  @visibleForTesting
  TroopComponent? debugTroopComponent(String id) => _troopComponents[id];

  /// Test-only accessor for structure components.
  @visibleForTesting
  StructureComponent? debugStructureComponent(String id) =>
      _structureComponents[id];

  void updateSelection(Set<CubeCoord> moves, Set<CubeCoord> attacks) {
    if (!_loaded) {
      _pendingMoves = moves;
      _pendingAttacks = attacks;
      return;
    }
    hexMap.updateHighlights(moves, attacks);
  }

  ProjectileStyle _styleForAttacker(AttackEvent event) {
    if (event.attackerIsStructure) return ProjectileStyle.emplacement;
    final attacker = event.attackerId != null
        ? _troopComponents[event.attackerId!]?.troop.type
        : null;
    if (attacker != null) return projectileStyleForTroop(attacker);
    return ProjectileStyle.bullet;
  }

  double _durationForStyle(ProjectileStyle style) {
    switch (style) {
      case ProjectileStyle.bullet:
        return 0.30;
      case ProjectileStyle.beam:
        return 0.18;
      case ProjectileStyle.plasma:
        return 0.38;
      case ProjectileStyle.shell:
        return 0.48;
      case ProjectileStyle.emplacement:
        return 0.40;
    }
  }

  /// Shows an animated projectile from attacker to target and applies the
  /// impact animation when it arrives.
  void showAttackArrow(AttackEvent event) {
    if (!_loaded) return;
    final fromPixel = layout.hexToPixel(event.fromHex);
    final toPixel = layout.hexToPixel(event.toHex);

    // Mark the target as animating whenever it will be affected so
    // updateGameState won't remove/update it mid-flight.
    if (event.hit) {
      _animatingEntities.add(event.targetId);
    }

    final style = _styleForAttacker(event);
    if (event.attackerId != null) {
      if (event.attackerIsStructure) {
        _structureComponents[event.attackerId!]?.playAttack();
      } else {
        _troopComponents[event.attackerId!]?.playAttack();
      }
    }

    final isHit = event.hit;
    final arrow = AttackArrowComponent(
      from: Vector2(fromPixel.dx, fromPixel.dy),
      to: Vector2(toPixel.dx, toPixel.dy),
      duration: _durationForStyle(style),
      style: style,
      hit: isHit,
      onImpact: () {
        _spawnCombatFeedback(event, fromPixel, toPixel);

        if (!isHit) {
          // Miss -- nothing to flash, just clean up
          _animatingEntities.remove(event.targetId);
          return;
        }

        if (event.targetIsStructure) {
          _handleStructureImpact(
              event.targetId, event.killed, event.captured, event.newOwner);
        } else {
          _handleTroopImpact(event.targetId, event.killed);
        }
      },
    );
    world.add(arrow);
  }

  void _spawnCombatFeedback(AttackEvent event, Offset fromPixel, Offset toPixel) {
    final text = combatFeedbackText(
      hit: event.hit,
      damage: event.damage,
      crit: event.crit,
      fumble: event.fumble,
      captured: event.captured,
    );
    final color = combatFeedbackColor(
      hit: event.hit,
      crit: event.crit,
      fumble: event.fumble,
      captured: event.captured,
    );

    // Fumbles float above the attacker; everything else above the target.
    final anchor = event.fumble ? fromPixel : toPixel;
    final pos = Vector2(
      anchor.dx,
      anchor.dy - 26,
    );
    world.add(FloatingTextComponent(
      position: pos,
      text: text,
      color: color,
      fontSize: event.crit ? 17 : 14,
    ));

    if (event.isCounter && event.hit) {
      world.add(FloatingTextComponent(
        position: Vector2(toPixel.dx, toPixel.dy - 42),
        text: 'COUNTER',
        color: const Color(0xFF80D8FF),
        fontSize: 10,
        riseDistance: 18,
        duration: 0.7,
      ));
    }
  }

  void _handleTroopImpact(String troopId, bool killed) {
    final tc = _troopComponents[troopId];
    if (tc == null) {
      _animatingEntities.remove(troopId);
      return;
    }

    if (killed) {
      tc.startDeath(() {
        tc.removeFromParent();
        if (identical(_troopComponents[troopId], tc)) {
          _troopComponents.remove(troopId);
        }
        _animatingEntities.remove(troopId);
      });
      return;
    }

    tc.startFlash(() {
      _animatingEntities.remove(troopId);
      // Re-apply latest game state to this troop if it still exists
      if (gameState != null && gameState!.troops.containsKey(troopId)) {
        final t = gameState!.troops[troopId]!;
        tc.updateTroop(t, getPlayerColor(t.ownerId));
      }
    });
  }

  void _handleStructureImpact(
      String structureId, bool killed, bool captured, String? newOwner) {
    final sc = _structureComponents[structureId];
    if (sc == null) {
      _animatingEntities.remove(structureId);
      return;
    }

    if (killed) {
      sc.startDeath(() {
        sc.removeFromParent();
        if (identical(_structureComponents[structureId], sc)) {
          _structureComponents.remove(structureId);
        }
        _animatingEntities.remove(structureId);
      });
      return;
    }

    sc.startFlash(() {
      _animatingEntities.remove(structureId);
      // Re-apply latest game state (updated owner, HP, etc.)
      if (gameState != null && gameState!.structures.containsKey(structureId)) {
        final s = gameState!.structures[structureId]!;
        sc.updateStructure(s, getPlayerColor(s.ownerId));
      }
    });
  }

  @override
  void onTapDown(TapDownEvent event) {
    if (onHexTap != null) {
      // Need to convert global screen tap to world coordinates
      final pos = camera.globalToLocal(event.canvasPosition);
      final hex = layout.pixelToHex(Offset(pos.x, pos.y));
      onHexTap!(hex);
    }
    super.onTapDown(event);
  }

  bool _isScaling = false;

  @override
  void onScaleStart(ScaleStartInfo info) {
    _isScaling = false;
  }

  @override
  void onScaleUpdate(ScaleUpdateInfo info) {
    // Detect pinch zoom (two fingers)
    final scaleDelta = info.scale.global.x;
    if ((scaleDelta - 1.0).abs() > 0.01) {
      _isScaling = true;
      var zoom = camera.viewfinder.zoom;
      // Dampen the scale factor to reduce sensitivity
      final dampened = 1.0 + (scaleDelta - 1.0) * 0.03;
      zoom *= dampened;
      zoom = zoom.clamp(0.1, 3.0);
      camera.viewfinder.zoom = zoom;
    }

    // Handle pan (single finger drag)
    if (!_isScaling) {
      final delta = info.delta.global;
      camera.viewfinder.position -= delta / camera.viewfinder.zoom;
    }
  }

  @override
  void onScaleEnd(ScaleEndInfo info) {
    _isScaling = false;
  }
}
