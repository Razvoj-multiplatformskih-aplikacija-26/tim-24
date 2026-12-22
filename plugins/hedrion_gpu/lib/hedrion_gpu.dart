import 'dart:async';
import 'package:domain/domain.dart';
import 'package:flutter/services.dart';

/// The only Dart binding. Android returns renderer and GL_MAX_TEXTURE_SIZE.
final class HedrionGpu implements GraphicsProbe {
  const HedrionGpu();
  static const channel = MethodChannel('rs.hedrion/gpu');

  @override
  Future<GraphicsResult> inspect() async {
    try {
      final data = await channel
          .invokeMapMethod<String, Object?>('textureLimits')
          .timeout(const Duration(seconds: 4));
      final renderer = data?['renderer'];
      final limit = data?['maxTextureSize'];
      if (renderer is String && limit is int && limit > 0) {
        return TextureLimits(renderer, limit);
      }
    } on MissingPluginException {
      return const GraphicsUnavailable();
    } on PlatformException catch (error) {
      return GraphicsUnavailable(permissionDenied: error.code == 'denied');
    } on TimeoutException {
      return const GraphicsUnavailable();
    }
    return const GraphicsUnavailable();
  }
}
