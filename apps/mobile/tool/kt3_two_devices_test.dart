@TestOn('vm')
library;

import 'dart:io';
import 'dart:math';
import 'package:domain/domain.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hedrion_api_client/hedrion_api_client.dart';
import 'package:hedrion_mobile/drift_library.dart';
import 'package:http/http.dart' as http;

/// Drop the first acknowledgement *after* the real API commits the operation.
final class _Link extends http.BaseClient {
  final _http = http.Client();
  bool offline = false, dropNextReply = false;
  final keys = <String>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (offline) throw http.ClientException('offline');
    final edit = request.url.path.endsWith('/sync/operations');
    if (edit) keys.add(request.headers['Idempotency-Key']!);
    final response = await _http.send(request);
    if (edit && dropNextReply) {
      dropNextReply = false;
      await response.stream.drain<void>();
      throw http.ClientException('lost acknowledgement');
    }
    return response;
  }

  @override
  void close() => _http.close();
}

final class _Device {
  _Device(this.file);
  final File file;
  late String teamId;
  final link = _Link();
  late final HedrionApiClient api;
  late SqliteOfflinePersistence store;
  late OfflineAssetRepository repo;

  Future<void> signIn(String base, int creator) async {
    api = HedrionApiClient(base, client: link);
    addTearDown(api.close);
    expect((await api.generationCapabilities()).demo, isTrue);
    final random = Random.secure();
    await api.register(
      'kt3-$creator-${DateTime.now().microsecondsSinceEpoch}@example.test',
      'Kt3!${random.nextInt(1 << 31)}-${random.nextInt(1 << 31)}',
      'Kreator $creator',
    );
    addTearDown(api.logout);
    await _open();
    addTearDown(() async {
      await repo.close();
      await store.close();
    });
    await repo.refresh();
    expect(repo.failure, isNull);
  }

  Future<void> _open() async {
    final owner = UserId(api.user!['id'] as String);
    store = SqliteOfflinePersistence(
      owner.value,
      executor: NativeDatabase(file),
    );
    repo = OfflineAssetRepository(
      ApiAssetRepository(api),
      store,
      ownerId: owner,
    );
    await repo.initialize();
  }

  Future<void> restart() async {
    await repo.close();
    await store.close();
    await _open();
  }

  Future<Asset> get model async => (await store.read()).visible[teamId]!;

  Future<void> edit(String title) async {
    link.offline = true;
    await repo.refresh();
    expect(repo.online, isFalse);
    final old = await model;
    await repo.updateAsset(old.copyWith(title: title), old.revision);
    expect((await model).title, title);
    expect(repo.pendingCount, 1);
  }

  Future<void> reconnect() async {
    link.offline = false;
    await repo.refresh();
  }
}

void main() {
  test(
    'two creators with separate Drift databases recover against Compose',
    () async {
      const base = String.fromEnvironment('KT3_TEST_API');
      final uri = Uri.parse(base);
      expect(
        uri.host,
        isIn(['localhost', '127.0.0.1', '::1']),
        reason:
            'Supply --dart-define=KT3_TEST_API for an isolated local test server with fake generation.',
      );
      // Each virtual phone intentionally uses a separate file and executor.
      final previous = driftRuntimeOptions.dontWarnAboutMultipleDatabases;
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      addTearDown(() {
        driftRuntimeOptions.dontWarnAboutMultipleDatabases = previous;
      });
      final dir = await Directory.systemTemp.createTemp('hedrion-kt3-');
      addTearDown(() => dir.delete(recursive: true));
      final a = _Device(File('${dir.path}/a.db'));
      final b = _Device(File('${dir.path}/b.db'));
      await a.signIn(base, 1);
      await b.signIn(base, 2);
      expect(a.repo.ownerId, isNot(b.repo.ownerId));
      final draft = await a.repo.createAsset(
        AssetDraft(title: 'Originalni svetionik'),
      );
      a.teamId = b.teamId = draft.id.value;
      await b.reconnect();
      expect((await b.store.read()).visible, isEmpty);
      final members = await a.api.addCollaborator(
        draft.id,
        b.api.user!['email'] as String,
      );
      expect(members.single.id, b.repo.ownerId.value);
      await a.reconnect();
      await b.reconnect();
      expect((await b.model).ownerName, 'Kreator 1');
      final initial = await a.model;
      expect(initial.shared, isTrue);
      expect((await b.model).revision, initial.revision);
      final winner = 'Severni svetionik ${initial.revision}';
      await a.edit(winner);
      await b.edit('Južni svetionik ${initial.revision}');
      await b.restart();
      expect(b.repo.pendingCount, 1);
      a.link.dropNextReply = true;
      await a.reconnect();
      expect(a.repo.pendingCount, 1);
      await a.restart();
      await a.reconnect();
      expect(a.link.keys, [a.link.keys.first, a.link.keys.first]);
      expect(a.repo.pendingCount, 0);
      await b.reconnect();
      await b.restart();
      expect(b.repo.pendingCount, 0);
      expect(b.repo.rejected.single.reason.code, ErrorCode.revisionConflict);
      for (final device in [a, b]) {
        expect((await device.model).title, winner);
        expect((await device.model).revision, initial.revision + 1);
      }

      // Both users restore the original title. Identical intent must apply once.
      await a.edit(initial.title);
      await b.edit(initial.title);
      await b.reconnect();
      await a.reconnect();
      for (final device in [a, b]) {
        expect(device.repo.pendingCount, 0);
        expect((await device.model).title, initial.title);
        expect((await device.model).revision, initial.revision + 2);
      }
      expect(a.repo.rejected, isEmpty);
      expect(b.repo.rejected, hasLength(1));

      await b.edit('Izmena bez pristupa');
      expect(
        await a.api.removeCollaborator(draft.id, b.repo.ownerId.value),
        isEmpty,
      );
      await b.reconnect();
      await b.restart();
      expect(b.repo.pendingCount, 0);
      expect((await b.store.read()).visible, isEmpty);
      expect(
        b.repo.rejected.map((r) => r.reason.code),
        contains(ErrorCode.notFound),
      );
      await a.reconnect();
      expect((await a.model).shared, isFalse);
      expect((await a.model).title, initial.title);
      expect((await a.model).revision, initial.revision + 2);
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
