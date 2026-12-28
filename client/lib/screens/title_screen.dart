import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../providers/settings_provider.dart';
import '../services/app_updater.dart';

class TitleScreen extends ConsumerStatefulWidget {
  const TitleScreen({super.key});

  @override
  ConsumerState<TitleScreen> createState() => _TitleScreenState();
}

class _TitleScreenState extends ConsumerState<TitleScreen> {
  bool _prompted = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShowFirstRunPrompt());
  }

  void _maybeShowFirstRunPrompt() {
    if (!mounted || _prompted) return;
    _prompted = true;
    if (ref.read(settingsProvider).tutorialCompleted) return;

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Welcome to Hex & Dice'),
        content: const Text(
          'New commander? Take a quick interactive tutorial to learn how to '
          'move, attack, and purchase troops.',
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await ref
                  .read(settingsProvider.notifier)
                  .setTutorialCompleted(true);
              if (dialogContext.mounted) Navigator.of(dialogContext).pop();
            },
            child: const Text('SKIP'),
          ),
          TextButton(
            onPressed: () async {
              await ref
                  .read(settingsProvider.notifier)
                  .setTutorialCompleted(true);
              if (dialogContext.mounted) Navigator.of(dialogContext).pop();
              if (mounted) context.go('/play');
            },
            child: const Text('PLAY'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.of(dialogContext).pop();
              if (mounted) context.go('/tutorial');
            },
            child: const Text('START TUTORIAL'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Text('Hex & Dice', style: TextStyle(fontSize: 48)),
                const SizedBox(height: 50),
                ElevatedButton(
                  onPressed: () {
                    context.go('/play');
                  },
                  child: const Text('Play'),
                ),
                ElevatedButton(
                  onPressed: () {
                    context.go('/tutorial');
                  },
                  child: const Text('How to Play'),
                ),
              ],
            ),
          ),
          Positioned(
            top: 16,
            right: 16,
            child: TextButton(
              onPressed: forceUpdateApp,
              child: const Text(
                'UPDATE APP',
                style: TextStyle(color: Colors.orange, fontSize: 12),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
