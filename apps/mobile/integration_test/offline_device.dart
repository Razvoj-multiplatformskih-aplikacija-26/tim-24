import 'dart:io';
import 'package:domain/domain.dart';
import 'package:flutter/material.dart';
import 'package:hedrion_api_client/hedrion_api_client.dart';
import 'package:hedrion_gpu/hedrion_gpu.dart';
import 'package:hedrion_mobile/drift_library.dart';
import 'package:path_provider/path_provider.dart';
import 'package:platform_session/platform_session.dart';

class DeviceTestScreen extends StatelessWidget {
  const DeviceTestScreen({super.key});
  @override
  Widget build(BuildContext context) => const Scaffold(
    body: Center(child: Text('Hedrion · provera sinhronizacije')),
  );
}

/// The host launches one installed debug APK three times with a different
/// initial route. An installation failure must never erase the previous leg.
Future<void> main() async {
  final binding = WidgetsFlutterBinding.ensureInitialized();
  final route = Uri.parse(
    binding.platformDispatcher.defaultRouteName,
  ).pathSegments;
  runApp(const MaterialApp(home: DeviceTestScreen()));
  final directory = await getApplicationSupportDirectory();
  const stamp = String.fromEnvironment('DEVICE_TEST_RUN');
  final result = File('${directory.path}/kt3-result-$stamp');
  final phase = route.firstOrNull ?? 'unknown';
  try {
    final message = await verifyDevicePhase(
      phase,
      route.length > 1 ? route[1] : '',
    );
    await result.writeAsString('OK $phase $message', flush: true);
    debugPrint(message);
  } catch (error, stack) {
    debugPrint('$error\n$stack');
    await result.writeAsString('ERROR $phase $error', flush: true);
  }
}

void _check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

Future<String> verifyDevicePhase(String phase, String expectedId) async {
  const email = String.fromEnvironment('DEVICE_TEST_EMAIL');
  const password = String.fromEnvironment('DEVICE_TEST_PASSWORD');
  const apiUrl = String.fromEnvironment(
    'HEDRION_API_URL',
    defaultValue: 'http://10.0.2.2:8080',
  );
  const conflict = bool.fromEnvironment('DEVICE_TEST_EXPECT_CONFLICT');
  const title = 'Offline izmena posle restarta';
  const session = SecureSessionStorage(key: 'hedrion-device-test-session');
  final api = HedrionApiClient(apiUrl, sessionStorage: session);
  SqliteOfflinePersistence? persistence;
  OfflineAssetRepository? cache;
  try {
    _check(email.isNotEmpty, 'Supply an isolated test account.');
    final remote = ApiAssetRepository(api);
    if (phase == 'prepare') {
      _check(password.isNotEmpty, 'Supply the test password.');
      await api.register(email, password, 'Offline test kreator');
      final created = await remote.createAsset(
        AssetDraft(
          title: 'Test ponovnog pokretanja',
          description: 'Originalni opis.',
        ),
      );
      expectedId = created.id.value;
    } else {
      _check(phase == 'offline' || phase == 'sync', 'Unknown phase.');
      _check(expectedId.isNotEmpty, 'Missing server model ID.');
      _check(
        await api.restoreSession(verifyNative: false),
        'No saved native session.',
      );
      _check(api.user!['email'] == email, 'Wrong restored account.');
    }
    final owner = UserId(api.user!['id'] as String);
    persistence = SqliteOfflinePersistence(owner.value);
    cache = OfflineAssetRepository(remote, persistence, ownerId: owner);
    await cache.initialize();
    if (phase == 'prepare') {
      await cache.refresh();
      _check(cache.online && cache.failure == null, 'Initial load failed.');
    }
    final asset = (await cache.loadAssets()).single;
    _check(
      asset.id.value == expectedId && asset.ownerId == owner,
      'Restored model must match the server ID and owner.',
    );
    if (phase == 'prepare') {
      final gpu = await const HedrionGpu().inspect();
      _check(gpu is TextureLimits, 'No GPU limits from Kotlin.');
      return 'HEDRION_GPU_LIMIT ${(gpu as TextureLimits).maxTextureSize} assetId=$expectedId';
    }
    if (phase == 'offline') {
      await cache.refresh();
      _check(
        !cache.online && cache.failure?.code == ErrorCode.unavailable,
        'The Android API connection must actually fail.',
      );
      final retained = (await cache.loadAssets()).single;
      _check(
        retained.id == asset.id && retained.title == 'Test ponovnog pokretanja',
        'A failed refresh changed the local model.',
      );
      await cache.updateAsset(
        asset.copyWith(title: title, favorite: true),
        asset.revision,
      );
      final edited = (await cache.loadAssets()).single;
      _check(
        cache.pendingCount == 1 && edited.title == title && edited.favorite,
        'The optimistic model and outbox must be committed together.',
      );
      return 'HEDRION_DEVICE_TEST_OFFLINE_PERSISTED outbox=1';
    }
    _check(
      cache.pendingCount == 1 && asset.title == title && asset.favorite,
      'The previous process did not persist its edit.',
    );
    final active = cache;
    active.start();
    // Only observe the startup sync. No explicit manual refresh.
    await active.changes
        .firstWhere((_) => !active.syncing && active.pendingCount == 0)
        .timeout(const Duration(seconds: 75));
    final server = (await remote.loadAssets()).single;
    _check(
      server.id == asset.id &&
          server.revision == 2 &&
          server.favorite == !conflict &&
          server.title == (conflict ? 'Izmena sa drugog klijenta' : title),
      'Expected exactly one accepted version at revision 2.',
    );
    await cache.close();
    cache = null;
    await persistence.close();
    persistence = SqliteOfflinePersistence(owner.value);
    final reopened = await persistence.read();
    _check(
      reopened.pending.isEmpty &&
          reopened.visible[expectedId]?.title == server.title &&
          reopened.visible[expectedId]?.favorite == server.favorite,
      'Reopened Drift database differs from the server.',
    );
    _check(
      conflict
          ? reopened.rejected.single.reason.code == ErrorCode.revisionConflict
          : reopened.rejected.isEmpty,
      'Unexpected persisted rejection.',
    );
    await api.logout();
    _check(await session.read() == null, 'Native credentials survived logout.');
    return 'HEDRION_DEVICE_TEST_SYNCED outbox=0 conflictResolved=$conflict';
  } finally {
    await cache?.close();
    await persistence?.close();
    api.close();
  }
}
