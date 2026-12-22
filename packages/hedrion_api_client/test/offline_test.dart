import 'dart:async';
import 'dart:convert';
import 'package:domain/domain.dart';
import 'package:hedrion_api_client/hedrion_api_client.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

final class MemoryDisk implements OfflinePersistence {
  MemoryDisk([this.ownerId = 'owner']);
  @override
  final String ownerId;
  bool full = false;
  LocalLibrary library = LocalLibrary();
  final changes = StreamController<LocalLibrary>.broadcast();
  @override
  Future<LocalLibrary> read() async => library;
  @override
  Stream<LocalLibrary> watch() async* {
    yield library;
    yield* changes.stream;
  }

  @override
  Future<void> transaction(void Function(LocalLibrary) callback) async {
    if (full) throw StateError('disk full');
    callback(library);
    changes.add(library);
  }

  @override
  Future<void> purgeSession() async {
    library = LocalLibrary(pending: library.pending);
    changes.add(library);
  }

  @override
  Future<void> close() => changes.close();
}

final class Remote implements SyncAssetRepository {
  bool offline = false;
  bool dropResponse = false;
  bool deleted = false;
  final attempts = <Map<String, dynamic>>[];
  Completer<void>? gate;
  Asset record = seedAssets(
    ownerId: const UserId('owner'),
  ).first.copyWith(favorite: false);
  final Map<String, Asset> applied = {};
  @override
  Future<List<Asset>> loadAssets() async {
    if (offline) {
      throw const DomainException(DomainError(ErrorCode.unavailable));
    }
    return deleted ? [] : [record];
  }

  @override
  Future<Asset> updateAsset(Asset asset, int baseRevision) async {
    if (record.revision != baseRevision) {
      throw const DomainException(DomainError(ErrorCode.revisionConflict));
    }
    return record = asset.copyWith(revision: record.revision + 1);
  }

  @override
  Future<SyncOutcome> sendEdit(PendingEdit edit) async {
    attempts.add(edit.toJson());
    await gate?.future;
    if (offline) {
      throw const DomainException(DomainError(ErrorCode.unavailable));
    }
    if (deleted) {
      return const SyncOutcome.rejected(DomainError(ErrorCode.notFound), null);
    }
    if (applied.containsKey(edit.key)) {
      return SyncOutcome.applied(applied[edit.key]!);
    }
    if (record.revision != edit.baseRevision) {
      return SyncOutcome.rejected(
        const DomainError(ErrorCode.revisionConflict),
        record,
      );
    }
    applied[edit.key] = record = edit.apply(record);
    if (dropResponse) {
      throw const DomainException(DomainError(ErrorCode.unavailable));
    }
    return SyncOutcome.applied(record);
  }

  @override
  Future<Asset> createAsset(AssetDraft draft) async =>
      throw UnimplementedError();
  @override
  Future<void> deleteAsset(AssetId id, int baseRevision) async =>
      throw UnimplementedError();
  @override
  Future<Asset> transitionAsset(
    AssetId id,
    AssetLifecycle target, {
    required int baseRevision,
    String? reason,
    String? idempotencyKey,
  }) async => throw UnimplementedError();
}

void main() {
  test(
    'failed local acknowledgement keeps key and distinguishes a storage problem',
    () async {
      final remote = Remote(), disk = MemoryDisk();
      final cache = OfflineAssetRepository(
        remote,
        disk,
        ownerId: const UserId('owner'),
      );
      await cache.initialize();
      await cache.refresh();
      final original = (await cache.loadAssets()).single;
      await cache.updateAsset(
        original.copyWith(favorite: true),
        original.revision,
      );
      disk.full = true;
      await cache.refresh();
      expect(cache.failure?.code, ErrorCode.localStorage);
      expect(cache.online, isTrue);
      expect(cache.pendingCount, 1);
      disk.full = false;
      await cache.refresh();
      expect(cache.pendingCount, 0);
      expect(remote.attempts.last, remote.attempts.first);
      expect(remote.record.revision, original.revision + 1);
      expect(cache.failure, isNull);
      await cache.close();
      await disk.close();
    },
  );

  test(
    'online metadata persists tags while offline edits never silently drop them',
    () async {
      final remote = Remote(), disk = MemoryDisk();
      final cache = OfflineAssetRepository(
        remote,
        disk,
        ownerId: const UserId('owner'),
      );
      await cache.initialize();
      await cache.refresh();
      final original = (await cache.loadAssets()).single;
      final saved = await cache.updateAsset(
        original.copyWith(tags: ['drvo', 'igra'], projectId: 'project-1'),
        original.revision,
      );
      expect(remote.record.tags, ['drvo', 'igra']);
      expect(saved.projectId, 'project-1');
      remote.offline = true;
      await cache.refresh();
      await expectLater(
        cache.updateAsset(saved.copyWith(tags: ['novo']), saved.revision),
        throwsA(isA<DomainException>()),
      );
      expect(cache.pendingCount, 0);
      expect((await cache.loadAssets()).single.tags, ['drvo', 'igra']);
    },
  );
  test(
    'browser refresh keeps scopes separate and persists session rotation',
    () async {
      var rotations = 0;
      final client = HedrionApiClient(
        'http://localhost:8080',
        browserSession: true,
        browserScope: 'backoffice',
        client: MockClient((request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['browserSession'], isTrue);
          expect(body['browserSessionScope'], 'backoffice');
          if (request.url.path.endsWith('/logout')) {
            return http.Response('{}', 200);
          }
          expect(body.containsKey('refreshToken'), isFalse);
          return http.Response(
            jsonEncode({
              'token': 'rotated',
              'user': {'id': 'm', 'role': 'moderator'},
            }),
            200,
          );
        }),
      );
      client.onSessionChanged = () async {
        rotations++;
      };
      await client.refresh();
      expect(client.token, 'rotated');
      expect(client.refreshToken, isNull);
      await client.logout();
      expect(client.token, isNull);
      expect(rotations, 2);
      client.close();
    },
  );
  test(
    'expired metadata session refreshes once and retries with the new token',
    () async {
      var refreshes = 0;
      final client =
          HedrionApiClient(
              'http://localhost:8080',
              client: MockClient((request) async {
                if (request.url.path.endsWith('/refresh')) {
                  refreshes++;
                  return http.Response(
                    jsonEncode({
                      'token': 'new-token',
                      'refreshToken': 'new-refresh',
                      'user': {'id': 'u', 'role': 'creator'},
                    }),
                    200,
                  );
                }
                if (request.headers['Authorization'] == 'Bearer old-token') {
                  return http.Response('{"code":"sessionExpired"}', 401);
                }
                expect(request.headers['Authorization'], 'Bearer new-token');
                return http.Response('{"id":"u","role":"creator"}', 200);
              }),
            )
            ..token = 'old-token'
            ..refreshToken = 'old-refresh';
      expect((await client.me())['id'], 'u');
      expect(refreshes, 1);
      expect(client.refreshToken, 'new-refresh');
      client.close();
    },
  );
  OfflineAssetRepository connect(Remote remote, MemoryDisk disk) =>
      OfflineAssetRepository(remote, disk, ownerId: UserId(disk.ownerId));

  test(
    'offline restart opens from disk and retries automatically on start',
    () async {
      final remote = Remote(), disk = MemoryDisk();
      final first = connect(remote, disk);
      await first.refresh();
      final time = first.refreshedAt;
      remote.offline = true;
      await first.refresh();
      expect(first.online, isFalse);
      expect(first.refreshedAt, time);
      await first.updateAsset(
        remote.record.copyWith(title: 'Izmena bez mreže', favorite: true),
        1,
      );
      final key = first.pending.single.key;
      expect(remote.attempts, isEmpty);
      await first.close();
      final restarted = connect(remote, disk);
      await restarted.initialize();
      expect((await restarted.loadAssets()).single.title, 'Izmena bez mreže');
      expect(restarted.pending.single.key, key);
      remote.offline = false;
      restarted.start();
      await Future<void>.delayed(Duration.zero);
      expect(remote.record.favorite, isTrue);
      expect(remote.applied.keys, [key]);
      expect(restarted.pendingCount, 0);
      await restarted.close();
    },
  );

  test(
    'lost response followed by another edit preserves the original key and body',
    () async {
      final remote = Remote(), disk = MemoryDisk();
      final repo = connect(remote, disk);
      await repo.refresh();
      final first = await repo.updateAsset(
        remote.record.copyWith(title: 'Prvo ime'),
        1,
      );
      remote.dropResponse = true;
      await repo.refresh();
      expect(repo.online, isFalse);
      expect(remote.record.revision, 2);
      await repo.updateAsset(
        first.copyWith(title: 'Drugo ime'),
        first.revision,
      );
      await repo.close();
      final restored = connect(remote, disk);
      remote.dropResponse = false;
      await Future.wait([restored.refresh(), restored.refresh()]);
      expect(remote.attempts, hasLength(3));
      expect(remote.attempts[1], remote.attempts[0]);
      expect(remote.attempts[2]['key'], isNot(remote.attempts[0]['key']));
      expect(remote.record.revision, 3);
      expect(remote.record.title, 'Drugo ime');
      expect(restored.pendingCount, 0);
    },
  );

  test(
    'first writer wins, rollback and a durable notice survive process restart',
    () async {
      final remote = Remote(), disk = MemoryDisk();
      final repo = connect(remote, disk);
      await repo.refresh();
      final first = await repo.updateAsset(
        remote.record.copyWith(title: 'Telefon'),
        1,
      );
      await repo.updateAsset(first.copyWith(favorite: true), first.revision);
      remote.record = remote.record.copyWith(
        title: 'Drugi uređaj',
        revision: 2,
      );
      await repo.refresh();
      expect((await repo.loadAssets()).single.title, 'Drugi uređaj');
      expect(repo.pendingCount, 0);
      expect(repo.rejected, hasLength(2));
      await repo.close();
      final restarted = connect(remote, disk);
      await restarted.initialize();
      expect(restarted.rejected.first.reason.code, ErrorCode.revisionConflict);
      await restarted.refresh();
      expect(remote.attempts, hasLength(1));
      await restarted.acknowledge(restarted.rejected.first.edit.key);
      expect(restarted.rejected.length, 1);
    },
  );

  test(
    'deletion is final and stays visible in history after the model disappears',
    () async {
      final remote = Remote(), disk = MemoryDisk();
      final repo = connect(remote, disk);
      await repo.refresh();
      await repo.updateAsset(remote.record.copyWith(title: 'Izmenjen'), 1);
      remote.deleted = true;
      await repo.refresh();
      await repo.refresh();
      expect(remote.attempts, hasLength(1));
      expect(await repo.loadAssets(), isEmpty);
      expect(repo.pending, isEmpty);
      expect(repo.rejected.single.reason.code, ErrorCode.notFound);
    },
  );

  test('logout during sync leaves only immutable work for its owner', () async {
    final remote = Remote(), disk = MemoryDisk();
    final repo = connect(remote, disk);
    await repo.refresh();
    await repo.updateAsset(remote.record.copyWith(title: 'Izmenjen'), 1);
    remote.gate = Completer<void>();
    final sending = repo.refresh();
    await Future<void>.delayed(Duration.zero);
    await repo.close(logout: true);
    remote.gate!.complete();
    await sending;
    expect(disk.library.assets, isEmpty);
    expect(disk.library.refreshedAt, isNull);
    expect(disk.library.pending.length, 1);
    expect(
      () => OfflineAssetRepository(
        remote,
        disk,
        ownerId: const UserId('stranger'),
      ),
      throwsArgumentError,
    );
    final stranger = connect(remote, MemoryDisk('stranger'));
    await stranger.refresh();
    expect(await stranger.loadAssets(), isEmpty);
    expect(stranger.pendingCount, 0);
    final owner = connect(remote, disk);
    await owner.refresh();
    expect((await owner.loadAssets()).single.title, 'Izmenjen');
    expect(remote.applied.length, 1);
  });

  test('generation is explicitly unavailable offline', () async {
    final remote = Remote();
    final offline = OfflineAssetRepository(
      remote,
      MemoryDisk(),
      ownerId: const UserId('owner'),
    );
    await expectLater(
      offline.transitionAsset(
        remote.record.id,
        AssetLifecycle.queued,
        baseRevision: 1,
      ),
      throwsA(
        isA<DomainException>().having(
          (e) => e.error.code,
          'code',
          ErrorCode.unavailable,
        ),
      ),
    );
  });
  test(
    'HTTP client transmits session/revision and maps quota errors',
    () async {
      final mock = MockClient((request) async {
        if (request.url.path.endsWith('/login')) {
          return http.Response(
            jsonEncode({
              'token': 'session',
              'user': {'id': 'a', 'role': 'creator'},
            }),
            200,
          );
        }
        expect(request.headers['Authorization'], 'Bearer session');
        expect(request.headers['If-Match'], '7');
        expect(request.headers['Idempotency-Key'], 'stable');
        return http.Response(
          jsonEncode({'code': 'DAILY_GENERATION_QUOTA_EXCEEDED'}),
          429,
        );
      });
      final client = HedrionApiClient('http://localhost:8080', client: mock);
      await client.login('a@b.test', 'long-password');
      await expectLater(
        client.generate(
          const AssetId('asset'),
          baseRevision: 7,
          idempotencyKey: 'stable',
        ),
        throwsA(
          isA<DomainException>().having(
            (e) => e.error.code,
            'code',
            ErrorCode.dailyGenerationQuotaExceeded,
          ),
        ),
      );
      client.close();
    },
  );
}
