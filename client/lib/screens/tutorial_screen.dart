import 'package:flutter/material.dart';
import 'package:flame/game.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../game/hex/cube_coord.dart';
import '../game/hex_game.dart';
import '../game/tutorial/tutorial_controller.dart';
import '../game/tutorial/tutorial_scenario.dart';
import '../models/attack_event.dart';
import '../models/enums.dart';
import '../providers/core_providers.dart';
import '../providers/settings_provider.dart';

class TutorialScreen extends ConsumerStatefulWidget {
  const TutorialScreen({super.key});

  @override
  ConsumerState<TutorialScreen> createState() => _TutorialScreenState();
}

class _TutorialScreenState extends ConsumerState<TutorialScreen> {
  late final TutorialController _controller;
  late HexGame _game;
  bool _completedSaved = false;

  @override
  void initState() {
    super.initState();
    _controller = TutorialController();
    _attachGame();
  }

  void _attachGame() {
    _game = HexGame();
    _game.onHexTap = _handleHexTap;
    _game.updateGameState(_controller.state);
    _game.updateSelection(
      _controller.highlightedMoves,
      _controller.highlightedAttacks,
    );
  }

  void _pushStateToGame() {
    _game.updateGameState(_controller.state);
    _game.updateSelection(
      _controller.highlightedMoves,
      _controller.highlightedAttacks,
    );
    if (mounted) {
      setState(() {});
    }
  }

  void _handleHexTap(CubeCoord hex) {
    final previousStep = _controller.step;
    final attackerHex = _controller.state.troops[tutorialMarineId]?.hex;
    final accepted = _controller.handleHexTap(hex);
    if (!accepted) {
      // Refresh so the controller's contextual hint appears in the card.
      if (mounted) setState(() {});
      return;
    }

    final audio = ref.read(audioServiceProvider);
    if (previousStep == TutorialStep.move &&
        _controller.step == TutorialStep.attack) {
      audio.playTroopMove();
    } else if (previousStep == TutorialStep.attack &&
        _controller.step == TutorialStep.purchase) {
      _game.showAttackArrow(AttackEvent(
        fromHex: attackerHex ?? tutorialMoveTarget,
        toHex: tutorialEnemyHex,
        attackerId: tutorialMarineId,
        targetId: tutorialEnemyId,
        hit: true,
        killed: true,
        captured: false,
        damage: 4,
      ));
      audio.playAttackHit();
      audio.playTroopDeath();
    }

    if (_controller.isComplete) {
      _markTutorialCompleted();
    }
    _pushStateToGame();
  }

  void _buyTroop(TroopType type) {
    if (!_controller.purchaseTroop(type)) return;
    ref.read(audioServiceProvider).playPurchase();
    if (_controller.isComplete) {
      _markTutorialCompleted();
    }
    _pushStateToGame();
  }

  void _markTutorialCompleted() {
    if (_completedSaved) return;
    _completedSaved = true;
    ref.read(settingsProvider.notifier).setTutorialCompleted(true);
  }

  void _restart() {
    _controller.restart();
    _completedSaved = false;
    _game = HexGame();
    _game.onHexTap = _handleHexTap;
    _game.updateGameState(_controller.state);
    _game.updateSelection(
      _controller.highlightedMoves,
      _controller.highlightedAttacks,
    );
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final step = _controller.step;
    final player = _controller.state.players.firstWhere(
      (p) => p.id == tutorialPlayerId,
      orElse: () => _controller.state.players.first,
    );
    final isComplete = _controller.isComplete;

    return Scaffold(
      body: Stack(
        children: [
          GameWidget(key: ValueKey(_game), game: _game),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Container(
              color: Colors.black54,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.close, color: Colors.white),
                        tooltip: 'Exit tutorial',
                        onPressed: () => context.go('/'),
                      ),
                      const Text(
                        'TUTORIAL',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1.5,
                        ),
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          isComplete
                              ? 'COMPLETE'
                              : 'STEP ${_controller.stepNumber}/3',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.monetization_on,
                              color: Colors.yellow,
                              size: 16,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '${player.coins}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 16,
            child: SafeArea(
              child: Card(
                color: Colors.black87,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (isComplete)
                            const Icon(
                              Icons.check_circle,
                              color: Colors.greenAccent,
                            )
                          else
                            CircleAvatar(
                              radius: 12,
                              backgroundColor: Colors.blueAccent,
                              child: Text(
                                '${_controller.stepNumber}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          const SizedBox(width: 8),
                          Text(
                            isComplete
                                ? 'Tutorial Complete!'
                                : _controller.stepTitle,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _controller.instruction,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 14,
                        ),
                      ),
                      if (_controller.hint != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          _controller.hint!,
                          style: const TextStyle(
                            color: Colors.amberAccent,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                      if (step == TutorialStep.purchase &&
                          _controller.canBuy) ...[
                        const SizedBox(height: 12),
                        ElevatedButton.icon(
                          onPressed: () => _buyTroop(TroopType.marine),
                          icon: const Icon(Icons.add_circle_outline),
                          label: const Text('BUY MARINE (100 🪙)'),
                        ),
                      ],
                      if (isComplete) ...[
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            ElevatedButton(
                              onPressed: () => context.go('/play'),
                              child: const Text('PLAY A GAME'),
                            ),
                            OutlinedButton(
                              onPressed: _restart,
                              child: const Text('REPLAY'),
                            ),
                            TextButton(
                              onPressed: () => context.go('/'),
                              child: const Text('TITLE'),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
