import 'package:domain/domain.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hedrion_gpu/hedrion_gpu.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const probe = HedrionGpu();
  tearDown(() => messenger.setMockMethodCallHandler(HedrionGpu.channel, null));
  test('texture limit crosses the sole platform channel', () async {
    messenger.setMockMethodCallHandler(HedrionGpu.channel, (call) async {
      expect(call.method, 'textureLimits');
      return {'renderer': 'Test GPU', 'maxTextureSize': 4096};
    });
    final limits = await probe.inspect() as TextureLimits;
    expect(limits.renderer, 'Test GPU');
    expect(limits.supports(4096), isTrue);
    expect(limits.supports(8192), isFalse);
  });
  test('missing platform and denied permission are recoverable', () async {
    expect(await probe.inspect(), isA<GraphicsUnavailable>());
    messenger.setMockMethodCallHandler(
      HedrionGpu.channel,
      (_) async => throw PlatformException(code: 'denied'),
    );
    final result = await probe.inspect() as GraphicsUnavailable;
    expect(result.permissionDenied, isTrue);
  });
}
