/// Device capability used to plan textures before downloading a GLB.
abstract interface class GraphicsProbe {
  Future<GraphicsResult> inspect();
}

sealed class GraphicsResult {
  const GraphicsResult();
}

final class TextureLimits extends GraphicsResult {
  const TextureLimits(this.renderer, this.maxTextureSize);
  final String renderer;
  final int maxTextureSize;

  bool supports(int edge) => edge > 0 && edge <= maxTextureSize;
}

final class GraphicsUnavailable extends GraphicsResult {
  const GraphicsUnavailable({this.permissionDenied = false});
  final bool permissionDenied;
}
