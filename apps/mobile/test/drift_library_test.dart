@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:domain/domain.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hedrion_api_client/hedrion_api_client.dart';
import 'package:hedrion_mobile/drift_library.dart';

void main() {
  late Directory temp;
  late File file;
  const owner = UserId('owner');
  final model = seedAssets(ownerId: owner).first;
  final change = PendingEdit.fromAsset(
    'persistent-key',
    model.copyWith(title: 'Novi naziv'),
    model.revision,
  );
  SqliteOfflinePersistence open([String user = 'owner']) =>
      SqliteOfflinePersistence(user, executor: NativeDatabase(file));
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('hedrion-drift-');
    file = File('${temp.path}/library.db');
  });
  tearDown(() => temp.delete(recursive: true));

  test(
    'Drift stream, atomic rollback, reopen, logout and owner isolation',
    () async {
      var store = open();
      final events = <LocalLibrary>[];
      final listener = store.watch().listen(events.add);
      await store.transaction((db) {
        db.assets[model.id.value] = model;
        db.refreshedAt = DateTime.utc(2026, 12, 12);
      });
      final visible = store.watch().firstWhere((db) => db.pending.isNotEmpty);
      await store.transaction((db) => db.pending.add(change));
      expect(
        (await visible.timeout(
          const Duration(seconds: 5),
        )).visible.values.single.title,
        'Novi naziv',
      );
      await expectLater(
        store.transaction((db) {
          db.pending.clear();
          throw StateError('simulated crash');
        }),
        throwsStateError,
      );
      await listener.cancel();
      expect(events, isNotEmpty);
      await store.close();
      store = open();
      final restored = await store.read();
      expect(restored.refreshedAt, DateTime.utc(2026, 12, 12));
      expect(restored.pending.single.toJson(), change.toJson());
      expect(restored.visible.values.single.title, 'Novi naziv');
      await store.storePreview('thumb', Uint8List.fromList([4, 2]));
      expect(await store.readPreview('thumb'), [4, 2]);
      await store.purgeSession();
      expect(await store.readPreview('thumb'), isNull);
      await store.close();
      final other = open('other');
      expect((await other.read()).pending, isEmpty);
      expect((await other.read()).visible, isEmpty);
      await other.close();
      store = open();
      final afterLogout = await store.read();
      expect(afterLogout.assets, isEmpty);
      expect(afterLogout.refreshedAt, isNull);
      expect(afterLogout.pending.single.key, change.key);
      await store.transaction((db) {
        db.pending.clear();
        db.rejected.add(
          RejectedEdit(change, const DomainError(ErrorCode.revisionConflict)),
        );
      });
      await store.close();
      store = open();
      expect((await store.read()).rejected.single.edit.title, 'Novi naziv');
      await store.purgeSession();
      expect((await store.read()).rejected, isEmpty);
      await store.close();
    },
  );

  test(
    'upgrading a KT2 SQLite file preserves the queued operation and key',
    () async {
      final old = jsonEncode({
        'version': 1,
        'ownerId': owner.value,
        'assets': [model.toJson()],
        'outbox': [
          {
            'entityId': model.id.value,
            'clientOperationId': 'kt2-stable-id',
            'baseRevision': 1,
          },
        ],
      });
      final store = SqliteOfflinePersistence(
        owner.value,
        executor: NativeDatabase(
          file,
          setup: (db) {
            db.execute(
              'CREATE TABLE snapshots(owner_id TEXT PRIMARY KEY,snapshot TEXT NOT NULL)',
            );
            db.execute('INSERT INTO snapshots VALUES(?,?)', [owner.value, old]);
            db.execute('PRAGMA user_version=1');
          },
        ),
      );
      final migrated = await store.read();
      expect(migrated.assets.values.single.id, model.id);
      expect(migrated.pending.single.key, 'kt2-stable-id');
      await store.close();
    },
  );
}
