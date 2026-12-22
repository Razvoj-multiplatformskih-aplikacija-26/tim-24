import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:domain/domain.dart';
import 'local_library.dart';

final class OfflineAssetRepository
    implements WatchedAssetRepository, PublicationRepository {
  OfflineAssetRepository(
    this.remote,
    this.persistence, {
    required this.ownerId,
  }) {
    if (ownerId.value != persistence.ownerId) {
      throw ArgumentError('Wrong storage account');
    }
  }

  final SyncAssetRepository remote;
  final OfflinePersistence persistence;
  final UserId ownerId;
  static const retryInterval = Duration(seconds: 8);
  final _changes = StreamController<void>.broadcast();
  final _random = Random.secure();
  LocalLibrary _snapshot = LocalLibrary();
  Future<void>? _refreshing;
  Timer? _timer;
  bool _closed = false;
  bool? _connected;
  DomainError? failure;
  bool get online => _connected == true;
  bool get checking => _connected == null;
  bool get syncing => _refreshing != null;
  int get pendingCount => _snapshot.pending.length;
  List<PendingEdit> get pending => List.unmodifiable(_snapshot.pending);
  List<RejectedEdit> get rejected => List.unmodifiable(_snapshot.rejected);
  DateTime? get refreshedAt => _snapshot.refreshedAt;
  Stream<void> get changes => _changes.stream;

  void _notify() {
    if (!_closed) _changes.add(null);
  }

  Future<T> _local<T>(Future<T> Function() operation) async {
    try {
      return await operation();
    } on DomainException {
      rethrow;
    } catch (_) {
      throw const DomainException(DomainError(ErrorCode.localStorage));
    }
  }

  Future<void> initialize() async {
    _snapshot = await _local(persistence.read);
  }

  void start() {
    if (_closed || _timer != null) return;
    _timer = Timer.periodic(retryInterval, (_) => unawaited(refresh()));
    unawaited(refresh());
  }

  bool _visible(Asset asset) => asset.ownerId == ownerId || asset.shared;
  List<Asset> _visibleAssets(LocalLibrary library) =>
      List.unmodifiable(library.visible.values.where(_visible));

  @override
  Stream<List<Asset>> watchAssets() => persistence.watch().map((library) {
    _snapshot = library;
    _notify();
    return _visibleAssets(library);
  });

  @override
  Future<List<Asset>> loadAssets() async =>
      _visibleAssets(await _local(persistence.read));

  // No database transaction remains open during a network request. The
  // transaction always rereads the latest row, including edits made in flight.
  Future<void> _write(void Function(LocalLibrary) action) async {
    if (_closed) return;
    await _local(() => persistence.transaction(action));
    if (_closed) return;
    _snapshot = await _local(persistence.read);
    _notify();
  }

  Future<Uint8List> preview(
    Asset asset,
    Future<Uint8List> Function() fetch,
  ) async {
    final store = persistence;
    final id = asset.previewFileId;
    if (store is! PreviewPersistence || id == null || _closed) {
      throw const DomainException(DomainError(ErrorCode.missingOutput));
    }
    final previews = store as PreviewPersistence;
    final cached = await previews.readPreview(id);
    if (cached != null) return cached;
    _requireOnline();
    final bytes = await fetch();
    if (_closed) {
      throw const DomainException(DomainError(ErrorCode.sessionExpired));
    }
    await previews.storePreview(id, bytes);
    final saved = await previews.readPreview(id);
    if (saved == null) {
      throw const DomainException(DomainError(ErrorCode.missingOutput));
    }
    return saved;
  }

  Future<void> acknowledge(String key) => _write((library) {
    library.rejected.removeWhere((notice) => notice.edit.key == key);
  });

  String _newKey() =>
      base64Url.encode(List.generate(24, (_) => _random.nextInt(256)));

  @override
  Future<Asset> updateAsset(Asset asset, int baseRevision) async {
    if (_closed) {
      throw const DomainException(DomainError(ErrorCode.sessionExpired));
    }
    validateDraft(
      AssetDraft(
        title: asset.title,
        description: asset.description,
        category: asset.category,
        tags: asset.tags,
      ),
    ).orThrow;
    final id = asset.id.value;
    final current = (await _local(persistence.read)).visible[id];
    if (current == null ||
        !_visible(current) ||
        asset.ownerId != current.ownerId) {
      throw const DomainException(DomainError(ErrorCode.forbidden));
    }
    if (asset.category != current.category ||
        asset.projectId != current.projectId ||
        jsonEncode(asset.tags) != jsonEncode(current.tags)) {
      _requireOnline();
      if (current.ownerId != ownerId || pending.any((e) => e.assetId == id)) {
        throw const DomainException(DomainError(ErrorCode.forbidden));
      }
      return _saveRemote(remote.updateAsset(asset, baseRevision));
    }

    final edit = PendingEdit.fromAsset(_newKey(), asset, baseRevision);
    await _write((library) {
      final latest = library.visible[id];
      if (latest == null || latest.revision != baseRevision) {
        throw const DomainException(DomainError(ErrorCode.revisionConflict));
      }
      if (latest.title == edit.title &&
          latest.description == edit.description &&
          latest.favorite == edit.favorite) {
        return;
      }
      library.pending.add(edit);
    });
    if (online && _timer != null) unawaited(refresh());
    return _snapshot.visible[id] ?? current;
  }

  @override
  Future<void> refresh() {
    if (_closed) return Future.value();
    return _refreshing ??= _synchronize().whenComplete(() {
      _refreshing = null;
      _notify();
    });
  }

  Future<void> _synchronize() async {
    _notify();
    try {
      while (!_closed) {
        final edit = (await _local(persistence.read)).pending.firstOrNull;
        if (_closed || edit == null) break;
        SyncOutcome outcome;
        try {
          outcome = await remote.sendEdit(edit);
        } on DomainException catch (e) {
          if (_pause(e.error)) rethrow;
          outcome = SyncOutcome.rejected(e.error, null);
        }
        if (_closed) return;
        final error = outcome.rejection;
        if (error != null && _pause(error)) throw DomainException(error);
        final saved = outcome.current;
        if (saved != null &&
            (!_visible(saved) || saved.id.value != edit.assetId)) {
          throw const DomainException(DomainError(ErrorCode.unavailable));
        }
        await _write((library) {
          if (library.pending.firstOrNull?.key != edit.key) return;
          if (saved != null) library.assets[edit.assetId] = saved;
          if (error == null) {
            library.pending.removeAt(0);
          } else {
            if (error.code == ErrorCode.notFound ||
                error.code == ErrorCode.forbidden) {
              library.assets.remove(edit.assetId);
            }
            // Later edits were based on a rejected optimistic revision. They
            // must not overwrite the winner just because its revision fits.
            for (final dependent in library.pending.where(
              (e) => e.assetId == edit.assetId,
            )) {
              library.rejected.add(RejectedEdit(dependent, error));
            }
            library.pending.removeWhere((e) => e.assetId == edit.assetId);
          }
        });
      }
      if (_closed) return;
      final fresh = await remote.loadAssets();
      await _write((library) {
        final pendingIds = library.pending.map((e) => e.assetId).toSet();
        library.assets.removeWhere((id, _) => !pendingIds.contains(id));
        for (final asset in fresh.where(_visible)) {
          if (!pendingIds.contains(asset.id.value)) {
            library.assets[asset.id.value] = asset;
          }
        }
        library.refreshedAt = DateTime.now().toUtc();
      });
      _connected = true;
      failure = null;
    } on DomainException catch (e) {
      if (e.error.code != ErrorCode.localStorage) {
        _connected = e.error.code != ErrorCode.unavailable;
      }
      failure = e.error;
    } catch (_) {
      _connected = false;
      failure = const DomainError(ErrorCode.unavailable);
    }
  }

  bool _pause(DomainError error) => const {
    ErrorCode.unavailable,
    ErrorCode.localStorage,
    ErrorCode.sessionExpired,
    ErrorCode.unauthenticated,
  }.contains(error.code);

  Future<void> close({bool logout = false}) async {
    _closed = true;
    _timer?.cancel();
    await _changes.close();
    if (logout) await persistence.purgeSession();
  }

  Future<Asset> _saveRemote(Future<Asset> request) async {
    final asset = await request;
    await _write((library) => library.assets[asset.id.value] = asset);
    return asset;
  }

  void _requireOnline() {
    if (_closed || !online) {
      throw const DomainException(DomainError(ErrorCode.unavailable));
    }
  }

  @override
  Future<Asset> submitPublication(
    AssetId id, {
    required int baseRevision,
    required AssetLicense license,
    required bool allowDownload,
    required bool confirmRights,
    required String idempotencyKey,
  }) async {
    _requireOnline();
    if (remote is! PublicationRepository) {
      throw const DomainException(DomainError(ErrorCode.unsupportedInput));
    }
    return _saveRemote(
      (remote as PublicationRepository).submitPublication(
        id,
        baseRevision: baseRevision,
        license: license,
        allowDownload: allowDownload,
        confirmRights: confirmRights,
        idempotencyKey: idempotencyKey,
      ),
    );
  }

  @override
  Future<Asset> createAsset(AssetDraft draft) async {
    _requireOnline();
    return _saveRemote(remote.createAsset(draft));
  }

  @override
  Future<Asset> transitionAsset(
    AssetId id,
    AssetLifecycle target, {
    required int baseRevision,
    String? reason,
    String? idempotencyKey,
  }) async {
    _requireOnline();
    return _saveRemote(
      remote.transitionAsset(
        id,
        target,
        baseRevision: baseRevision,
        reason: reason,
        idempotencyKey: idempotencyKey,
      ),
    );
  }

  @override
  Future<void> deleteAsset(AssetId id, int baseRevision) async {
    _requireOnline();
    await remote.deleteAsset(id, baseRevision);
    await _write((library) => library.assets.remove(id.value));
  }
}
