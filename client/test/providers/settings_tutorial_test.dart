import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:client/providers/core_providers.dart';
import 'package:client/providers/settings_provider.dart';
import 'package:client/services/storage_service.dart';

void main() {
  test('StorageService persists tutorialCompleted', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final storage = StorageService(prefs);

    expect(storage.tutorialCompleted, isFalse);
    await storage.setTutorialCompleted(true);
    expect(storage.tutorialCompleted, isTrue);

    final reopened = StorageService(prefs);
    expect(reopened.tutorialCompleted, isTrue);
  });

  test('SettingsProvider exposes and persists tutorialCompleted', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);

    expect(container.read(settingsProvider).tutorialCompleted, isFalse);

    await container
        .read(settingsProvider.notifier)
        .setTutorialCompleted(true);
    expect(container.read(settingsProvider).tutorialCompleted, isTrue);
    expect(prefs.getBool('tutorialCompleted'), isTrue);

    final stored = StorageService(prefs);
    expect(stored.tutorialCompleted, isTrue);
  });
}
