import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:domain/domain.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:hedrion_api_client/hedrion_api_client.dart';
import 'package:path_provider/path_provider.dart';

OfflinePersistence openOfflinePersistence(String ownerId) =>
    SqliteOfflinePersistence(ownerId);

Future<QueryExecutor> _androidDatabase() async {
  // Reuse the KT2 sqflite path so upgrades preserve unsent changes.
  final support = await getApplicationSupportDirectory();
  final directory = Directory('${support.parent.path}/databases');
  await directory.create(recursive: true);
  return NativeDatabase.createInBackground(
    File('${directory.path}/hedrion_offline.db'),
  );
}

/// The database is private to the Android application. Explicit SQL keeps the
/// migration from the KT2 snapshot in the same transaction as the new schema.
final class _Database extends GeneratedDatabase {
  _Database(super.executor);
  @override
  int get schemaVersion => 2;
  @override
  Iterable<TableInfo> get allTables => const [];

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (_) => _create(),
    onUpgrade: (_, from, to) async {
      if (from != 1) throw StateError('Unknown offline database version');
      await transaction(() async {
        await _create();
        for (final row in await customSelect('SELECT * FROM snapshots').get()) {
          final owner = row.read<String>('owner_id');
          final old =
              jsonDecode(row.read<String>('snapshot')) as Map<String, dynamic>;
          if (old['ownerId'] != owner) continue;
          final assets = <String, Asset>{};
          for (final value in old['assets'] as List) {
            final asset = Asset.fromJson(value as Map<String, dynamic>);
            if (asset.ownerId.value == owner) assets[asset.id.value] = asset;
          }
          final library = LocalLibrary(assets: assets.values);
          for (final value in old['outbox'] as List) {
            final op = value as Map<String, dynamic>;
            final model = assets[op['entityId']]!;
            final edit = PendingEdit.fromAsset(
              op['clientOperationId'] as String,
              model,
              op['baseRevision'] as int,
            );
            if (op['server'] is Map) {
              library.assets[edit.assetId] = Asset.fromJson(
                op['server'] as Map<String, dynamic>,
              );
              library.rejected.add(
                RejectedEdit(
                  edit,
                  const DomainError(ErrorCode.revisionConflict),
                ),
              );
            } else {
              library.pending.add(edit);
            }
          }
          await _save(owner, LocalLibrary(), library);
        }
        await customStatement('DROP TABLE snapshots');
      });
    },
    beforeOpen: (_) async => customStatement('PRAGMA secure_delete = ON'),
  );

  Future<void> _create() async {
    for (final table in ['models', 'outbox', 'rejections']) {
      await customStatement(
        'CREATE TABLE $table (owner TEXT NOT NULL, id TEXT NOT NULL, data TEXT NOT NULL, PRIMARY KEY(owner,id))',
      );
    }
    await customStatement(
      'CREATE TABLE previews (owner TEXT NOT NULL, id TEXT NOT NULL, bytes BLOB NOT NULL, PRIMARY KEY(owner,id))',
    );
    await customStatement(
      'CREATE TABLE refresh_times (owner TEXT PRIMARY KEY, refreshed_at TEXT NOT NULL)',
    );
  }

  Future<LocalLibrary> _read(String owner) async {
    Future<List<Map<String, dynamic>>> rows(String table) async {
      final found = await customSelect(
        'SELECT data FROM $table WHERE owner=? ORDER BY rowid',
        variables: [Variable(owner)],
      ).get();
      return [
        for (final row in found)
          jsonDecode(row.read<String>('data')) as Map<String, dynamic>,
      ];
    }

    final date = await customSelect(
      'SELECT refreshed_at FROM refresh_times WHERE owner=?',
      variables: [Variable(owner)],
    ).getSingleOrNull();
    return LocalLibrary(
      assets: (await rows('models')).map(Asset.fromJson),
      pending: (await rows('outbox')).map(PendingEdit.fromJson),
      rejected: (await rows('rejections')).map(RejectedEdit.fromJson),
      refreshedAt: date == null
          ? null
          : DateTime.parse(date.read<String>('refreshed_at')),
    );
  }

  Future<void> _save(
    String owner,
    LocalLibrary before,
    LocalLibrary after,
  ) async {
    Future<void> diff<T>(
      String table,
      Map<String, T> old,
      Map<String, T> next,
    ) async {
      for (final id in old.keys.where((id) => !next.containsKey(id))) {
        await customStatement('DELETE FROM $table WHERE owner=? AND id=?', [
          owner,
          id,
        ]);
      }
      for (final entry in next.entries) {
        if (identical(old[entry.key], entry.value)) continue;
        final data = jsonEncode(entry.value);
        if (old.containsKey(entry.key) && jsonEncode(old[entry.key]) == data) {
          continue;
        }
        await customStatement(
          'INSERT INTO $table(owner,id,data) VALUES(?,?,?) ON CONFLICT(owner,id) DO UPDATE SET data=excluded.data',
          [owner, entry.key, data],
        );
      }
    }

    await diff('models', before.assets, after.assets);
    for (final model in before.assets.values) {
      if (model.previewFileId != null &&
          after.assets[model.id.value]?.previewFileId != model.previewFileId) {
        await customStatement('DELETE FROM previews WHERE owner=? AND id=?', [
          owner,
          model.previewFileId,
        ]);
      }
    }
    await diff(
      'outbox',
      {for (final e in before.pending) e.key: e},
      {for (final e in after.pending) e.key: e},
    );
    await diff(
      'rejections',
      {for (final e in before.rejected) e.edit.key: e},
      {for (final e in after.rejected) e.edit.key: e},
    );
    if (after.refreshedAt != null && before.refreshedAt != after.refreshedAt) {
      await customStatement(
        'INSERT OR REPLACE INTO refresh_times VALUES(?,?)',
        [owner, after.refreshedAt!.toUtc().toIso8601String()],
      );
    }
  }
}

final class SqliteOfflinePersistence
    implements OfflinePersistence, PreviewPersistence {
  SqliteOfflinePersistence(this.ownerId, {QueryExecutor? executor})
    : _db = _Database(executor ?? LazyDatabase(_androidDatabase));
  @override
  final String ownerId;
  final _Database _db;

  @override
  Future<LocalLibrary> read() => _db.transaction(() => _db._read(ownerId));

  @override
  Stream<LocalLibrary> watch() {
    // Subscribe before the initial SELECT to avoid losing an intervening commit.
    return Stream<void>.multi((sink) {
      final sub = _db.tableUpdates().listen(
        (_) => sink.add(null),
        onError: sink.addError,
        onDone: sink.close,
      );
      sink.onCancel = sub.cancel;
      sink.add(null);
    }).asyncMap((_) => read());
  }

  @override
  Future<void> transaction(void Function(LocalLibrary library) edit) =>
      _db.transaction(() async {
        final before = await _db._read(ownerId);
        final next = LocalLibrary(
          assets: before.assets.values,
          pending: before.pending,
          rejected: before.rejected,
          refreshedAt: before.refreshedAt,
        );
        edit(next);
        await _db._save(ownerId, before, next);
        _db.notifyUpdates({
          const TableUpdate('models'),
          const TableUpdate('outbox'),
          const TableUpdate('rejections'),
          const TableUpdate('refresh_times'),
        });
      });

  @override
  Future<Uint8List?> readPreview(String fileId) async {
    final row = await _db
        .customSelect(
          'SELECT bytes FROM previews WHERE owner=? AND id=?',
          variables: [Variable(ownerId), Variable(fileId)],
        )
        .getSingleOrNull();
    return row?.read<Uint8List>('bytes');
  }

  @override
  Future<void> storePreview(String fileId, Uint8List bytes) =>
      _db.transaction(() async {
        await _db.customStatement(
          'INSERT OR REPLACE INTO previews VALUES(?,?,?)',
          [ownerId, fileId, bytes],
        );
        await _db.customStatement(
          '''DELETE FROM previews WHERE owner=? AND rowid NOT IN
      (SELECT rowid FROM previews WHERE owner=? ORDER BY rowid DESC LIMIT 32)''',
          [ownerId, ownerId],
        );
      });

  @override
  Future<void> purgeSession() => _db.transaction(() async {
    // Only a single login can be active on the device. Clear old KT2 caches
    // too, even after an interrupted sign-out or cold-start expiry.
    for (final table in ['models', 'rejections', 'refresh_times', 'previews']) {
      await _db.customStatement('DELETE FROM $table');
      _db.notifyUpdates({TableUpdate(table)});
    }
  });

  @override
  Future<void> close() => _db.close();
}
