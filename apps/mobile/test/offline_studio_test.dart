import 'dart:async';
import 'dart:convert';
import 'package:domain/domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hedrion_api_client/hedrion_api_client.dart';
import 'package:hedrion_mobile/main.dart';
import 'package:hedrion_mobile/texture_inspector.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

final class _Local implements OfflinePersistence {
  _Local(Asset model)
    : library = LocalLibrary(
        assets: [model],
        refreshedAt: DateTime.utc(2026, 12, 12),
      );
  final LocalLibrary library;
  final _events = StreamController<LocalLibrary>.broadcast();
  @override
  String get ownerId => 'creator';
  @override
  Future<LocalLibrary> read() async => library;
  @override
  Stream<LocalLibrary> watch() async* {
    yield library;
    yield* _events.stream;
  }

  @override
  Future<void> transaction(void Function(LocalLibrary) action) async {
    action(library);
    _events.add(library);
  }

  @override
  Future<void> purgeSession() async => library.assets.clear();
  @override
  Future<void> close() => _events.close();
}

final class _Probe implements GraphicsProbe {
  const _Probe(this.result);
  final GraphicsResult result;
  @override
  Future<GraphicsResult> inspect() async => result;
}

void main() {
  testWidgets('3D texture sizes and permission errors remain readable', (
    tester,
  ) async {
    Future<void> inspect(GraphicsResult result) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: TextureInspector(probe: _Probe(result))),
        ),
      );
      await tester.tap(find.text('Proveri teksture'));
      await tester.pumpAndSettle();
    }

    await inspect(const TextureLimits('Test GPU', 4096));
    expect(find.text('Test GPU'), findsOneWidget);
    expect(find.textContaining('4096 × 4096 px · podržano'), findsOneWidget);
    expect(find.textContaining('8192 × 8192 px · smanji'), findsOneWidget);
    await tester.tap(find.text('Zatvori'));
    await tester.pumpAndSettle();
    await inspect(const GraphicsUnavailable(permissionDenied: true));
    expect(
      find.textContaining('Pristup grafičkim podacima je odbijen'),
      findsOneWidget,
    );
  });

  testWidgets(
    'airplane mode, edit, delayed conflict on another screen and GPU fallback',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final model = Asset(
        id: const AssetId('team'),
        ownerId: const UserId('author'),
        title: 'Svetionik',
        shared: true,
        lifecycle: AssetLifecycle.draft,
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      );
      final store = _Local(model);
      var connected = false;
      final winner = model.copyWith(revision: 2, title: 'Svetionik na severu');
      final api = HedrionApiClient(
        'http://localhost',
        client: MockClient((request) async {
          if (!connected) throw http.ClientException('offline');
          if (request.method == 'POST') {
            final key = request.headers['Idempotency-Key']!;
            return http.Response(
              jsonEncode({
                'results': [
                  {
                    'clientOperationId': key,
                    'status': 'conflict',
                    'code': 'revisionConflict',
                    'asset': winner.toJson(),
                  },
                ],
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode({
              'assets': [winner.toJson()],
            }),
            200,
          );
        }),
      )..user = {'id': 'creator', 'displayName': 'Sara'};
      final offline = OfflineAssetRepository(
        ApiAssetRepository(api),
        store,
        ownerId: const UserId('creator'),
      );
      await offline.initialize();
      await tester.pumpWidget(
        HedrionStudio(
          repository: offline,
          offline: offline,
          api: api,
          initialLocation: '/assets/team',
          onLogout: () {},
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Svetionik'), findsOneWidget);
      expect(find.textContaining('Nema veze sa serverom'), findsOneWidget);
      expect(find.textContaining('Osveženo'), findsOneWidget);
      expect(find.text('Obriši'), findsNothing);
      await tester.tap(find.text('Proveri teksture'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('nije dostupna na ovoj platformi'),
        findsOneWidget,
      );
      await tester.tap(find.text('Zatvori'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Uredi detalje'));
      await tester.pumpAndSettle();
      final fields = find.byType(TextFormField);
      expect(tester.widget<TextFormField>(fields.at(2)).enabled, isFalse);
      await tester.enterText(fields.at(0), 'Južni svetionik');
      await tester.enterText(fields.at(1), 'Osvetljen toranj');
      await tester.tap(find.text('Sačuvaj'));
      await tester.pumpAndSettle();
      expect(find.text('Južni svetionik'), findsOneWidget);
      expect(offline.pending.single.description, 'Osvetljen toranj');
      await tester.tap(find.text('Omiljeni'));
      await tester.pumpAndSettle();
      expect(find.text('Ukloni iz omiljenih'), findsOneWidget);
      expect(offline.pendingCount, 2);
      expect(find.textContaining('Timski model · Čeka slanje'), findsOneWidget);
      await tester.tap(find.text('Profile'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Odjavi se'));
      await tester.pumpAndSettle();
      expect(find.textContaining('ostaju sačuvane'), findsOneWidget);
      await tester.tap(find.text('Odustani'));
      await tester.pumpAndSettle();
      connected = true;
      await tester.pump(const Duration(seconds: 8));
      await tester.pumpAndSettle();
      expect(offline.pendingCount, 0);
      expect(store.library.visible.values.single.title, winner.title);
      expect(find.textContaining('Server je odbio izmene'), findsOneWidget);
      await tester.tap(find.byTooltip('Pregled izmena'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Drugi uređaj je prvi'), findsNWidgets(2));
      expect(
        find.textContaining('Tvoj opis — Osvetljen toranj'),
        findsNWidgets(2),
      );
      for (var i = 0; i < 2; i++) {
        final acknowledge = find.text('Označi kao pročitano').first;
        await tester.ensureVisible(acknowledge);
        await tester.tap(acknowledge);
        await tester.pumpAndSettle();
      }
      expect(offline.rejected, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
      await offline.close();
      await store.close();
      api.close();
    },
  );
}
