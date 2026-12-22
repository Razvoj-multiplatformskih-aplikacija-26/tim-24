import 'package:domain/domain.dart';
import 'package:flutter/material.dart';
import 'package:hedrion_gpu/hedrion_gpu.dart';

class TextureInspector extends StatelessWidget {
  const TextureInspector({super.key, this.probe = const HedrionGpu()});
  final GraphicsProbe probe;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    icon: const Icon(Icons.memory_outlined),
    label: const Text('Proveri teksture'),
    onPressed: () {
      final limits = probe.inspect();
      showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Teksture za 3D prikaz'),
          scrollable: true,
          content: FutureBuilder<GraphicsResult>(
            future: limits,
            builder: (context, result) {
              if (result.connectionState != ConnectionState.done) {
                return const LinearProgressIndicator();
              }
              return switch (result.data) {
                TextureLimits limits => Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(limits.renderer),
                    const SizedBox(height: 12),
                    Text(
                      'Najveća stranica teksture je ${limits.maxTextureSize} px.',
                    ),
                    const SizedBox(height: 12),
                    for (final edge in [2048, 4096, 8192])
                      Row(
                        children: [
                          Icon(
                            limits.supports(edge)
                                ? Icons.check_circle_outline
                                : Icons.block,
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '$edge × $edge px · ${limits.supports(edge) ? "podržano" : "smanji rezoluciju"}',
                            ),
                          ),
                        ],
                      ),
                    const SizedBox(height: 12),
                    const Text(
                      'Ovo je granica dimenzije za OpenGL ES. Za složene modele koristi manje teksture radi uštede memorije.',
                    ),
                  ],
                ),
                GraphicsUnavailable(permissionDenied: true) => const Text(
                  'Pristup grafičkim podacima je odbijen. Pregled biblioteke je i dalje dostupan.',
                ),
                _ => const Text(
                  'Provera tekstura nije dostupna na ovoj platformi ili uređaju. Možeš nastaviti da koristiš biblioteku.',
                ),
              };
            },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Zatvori'),
            ),
          ],
        ),
      );
    },
  );
}
