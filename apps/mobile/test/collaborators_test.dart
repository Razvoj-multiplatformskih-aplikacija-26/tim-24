import 'dart:convert';

import 'package:domain/domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hedrion_api_client/hedrion_api_client.dart';
import 'package:hedrion_mobile/main.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  Future<void> openStudio(WidgetTester tester, {required bool owner}) async {
    tester.view.physicalSize = const Size(410, 920);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var created = !owner, shared = !owner;
    Asset model(String id, String title, String user) => Asset(
      id: AssetId(id),
      ownerId: UserId(user),
      title: title,
      lifecycle: AssetLifecycle.draft,
      shared: shared && id == 'model',
      ownerName: !owner && user == 'a' ? 'Ana' : null,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
    final api = HedrionApiClient(
      'http://localhost:8080',
      client: MockClient((request) async {
        final path = request.url.path;
        final draft = model('model', 'Plavi toranj', 'a').toJson();
        http.Response ok(Object data) => http.Response(jsonEncode(data), 200);
        if (path.endsWith('/capabilities')) {
          return ok({'textTo3d': true, 'demo': false});
        }
        if (path.endsWith('/assets')) {
          if (request.method == 'POST') {
            expect(jsonDecode(request.body)['title'], 'Plavi toranj');
            created = true;
            return ok({'asset': draft});
          }
          return ok({
            'assets': [
              if (created) draft,
              if (!owner) model('mine', 'Moja kuca', 'b').toJson(),
            ],
          });
        }
        if (path.endsWith('/collaborators') ||
            path.endsWith('/collaborators/b')) {
          expect(owner, isTrue);
          if (request.method == 'POST') {
            expect(jsonDecode(request.body), {'email': 'b@example.test'});
            shared = true;
          }
          if (request.method == 'DELETE') {
            expect(path, endsWith('/collaborators/b'));
            shared = false;
          }
          return ok({
            'collaborators': [
              if (shared)
                {'id': 'b', 'email': 'b@example.test', 'displayName': 'Boris'},
            ],
          });
        }
        if (path.endsWith('/generations')) {
          expect(request.method, 'GET');
          return ok({'jobs': []});
        }
        return ok({'projects': []});
      }),
    )..user = {'id': owner ? 'a' : 'b', 'role': 'creator'};
    addTearDown(api.close);
    await tester.pumpWidget(
      HedrionStudio(
        repository: ApiAssetRepository(api),
        api: api,
        initialLocation: owner ? '/workspace' : '/',
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> press(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'owner saves a draft without generation and manages collaborators',
    (tester) async {
      await openStudio(tester, owner: true);
      await press(tester, find.text('Assets').first);
      expect(find.text('Session'), findsNothing);
      expect(find.text('Nema modela za ovaj izbor'), findsOneWidget);
      await press(tester, find.text('Preview'));
      expect(find.textContaining('Faces'), findsNothing);
      await press(tester, find.text('Create').first);
      await tester.enterText(
        find.byKey(const Key('generation-prompt')),
        'Plavi toranj',
      );
      await press(tester, find.text('Sačuvaj nacrt'));
      await press(tester, find.text('Saradnici'));
      expect(find.text('Još nema saradnika.'), findsOneWidget);
      final email = find.widgetWithText(TextField, 'Imejl kreatora');
      await tester.enterText(email, 'x');
      await press(tester, find.text('Dodaj'));
      expect(find.text('Unesi ispravnu imejl adresu.'), findsOneWidget);
      await tester.enterText(email, ' B@EXAMPLE.TEST ');
      await press(tester, find.text('Dodaj'));
      expect(find.text('Boris'), findsOneWidget);
      await press(tester, find.byTooltip('Ukloni b@example.test'));
      await press(tester, find.text('Odustani'));
      expect(find.text('Boris'), findsOneWidget);
      await press(tester, find.byTooltip('Ukloni b@example.test'));
      await press(tester, find.text('Ukloni'));
      expect(find.text('Još nema saradnika.'), findsOneWidget);
      await press(tester, find.text('Zatvori'));
      expect(find.text('Privatno'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('recipient filters received models and only gets edit actions', (
    tester,
  ) async {
    await openStudio(tester, owner: false);
    await press(tester, find.text('Podeljeno sa mnom'));
    expect(find.text('Moja kuca'), findsNothing);
    expect(find.text('Vlasnik · Ana'), findsOneWidget);
    await press(tester, find.text('Plavi toranj'));
    expect(find.textContaining('Kao saradnik'), findsOneWidget);
    expect(find.text('Uredi detalje'), findsOneWidget);
    expect(find.text('Saradnici'), findsNothing);
    expect(find.textContaining('Obriši'), findsNothing);
    expect(find.text('PROJEKAT'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
