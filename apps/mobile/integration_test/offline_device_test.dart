import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'offline_device.dart';

/// This entry point also accepts a single phase through flutter test.
/// The PowerShell runner installs offline_device.dart once for all three.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const phase = String.fromEnvironment(
    'DEVICE_TEST_PHASE',
    defaultValue: 'prepare',
  );
  const id = String.fromEnvironment('DEVICE_TEST_ASSET_ID');
  testWidgets('native SQLite offline process restart / $phase', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: DeviceTestScreen()));
    await tester.runAsync(() async {
      debugPrint(await verifyDevicePhase(phase, id));
    });
  });
}
