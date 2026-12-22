import 'dart:typed_data';
import 'package:domain/domain.dart';

/// Persist these values together. An edit contains only the exact wire fields,
/// so logout can remove every model without invalidating a retry.
final class PendingEdit {
  const PendingEdit({
    required this.key,
    required this.assetId,
    required this.baseRevision,
    required this.title,
    required this.description,
    required this.favorite,
  });

  final String key, assetId, title, description;
  final int baseRevision;
  final bool favorite;

  factory PendingEdit.fromAsset(String key, Asset asset, int baseRevision) =>
      PendingEdit(
        key: key,
        assetId: asset.id.value,
        baseRevision: baseRevision,
        title: asset.title.trim(),
        description: asset.description,
        favorite: asset.favorite,
      );

  Asset apply(Asset original) => original.copyWith(
    title: title,
    description: description,
    favorite: favorite,
    revision: baseRevision + 1,
  );

  Map<String, dynamic> toJson() => {
    'key': key,
    'assetId': assetId,
    'baseRevision': baseRevision,
    'title': title,
    'description': description,
    'favorite': favorite,
  };

  factory PendingEdit.fromJson(Map<String, dynamic> json) => PendingEdit(
    key: json['key'] as String,
    assetId: json['assetId'] as String,
    baseRevision: json['baseRevision'] as int,
    title: json['title'] as String,
    description: json['description'] as String,
    favorite: json['favorite'] as bool,
  );
}

final class RejectedEdit {
  const RejectedEdit(this.edit, this.reason);
  final PendingEdit edit;
  final DomainError reason;

  Map<String, dynamic> toJson() => {
    'edit': edit.toJson(),
    'code': reason.code.name,
    'details': reason.details,
  };
  factory RejectedEdit.fromJson(Map<String, dynamic> json) => RejectedEdit(
    PendingEdit.fromJson(json['edit'] as Map<String, dynamic>),
    DomainError(
      ErrorCode.values.byName(json['code'] as String),
      json['details'],
    ),
  );
}

final class LocalLibrary {
  LocalLibrary({
    Iterable<Asset> assets = const [],
    Iterable<PendingEdit> pending = const [],
    Iterable<RejectedEdit> rejected = const [],
    this.refreshedAt,
  }) : assets = {for (final asset in assets) asset.id.value: asset},
       pending = List.of(pending),
       rejected = List.of(rejected);
  final Map<String, Asset> assets;
  final List<PendingEdit> pending;
  final List<RejectedEdit> rejected;
  DateTime? refreshedAt;

  Map<String, Asset> get visible {
    final result = Map.of(assets);
    for (final edit in pending) {
      final original = result[edit.assetId];
      if (original != null) result[edit.assetId] = edit.apply(original);
    }
    return result;
  }
}

/// A store is scoped to one signed-in user. No platform dependency here.
abstract interface class OfflinePersistence {
  String get ownerId;
  Future<LocalLibrary> read();
  Stream<LocalLibrary> watch();
  Future<void> transaction(void Function(LocalLibrary library) edit);
  Future<void> purgeSession();
  Future<void> close();
}

abstract interface class PreviewPersistence {
  Future<Uint8List?> readPreview(String fileId);
  Future<void> storePreview(String fileId, Uint8List bytes);
}

final class SyncOutcome {
  const SyncOutcome.applied(Asset saved) : current = saved, rejection = null;
  const SyncOutcome.rejected(DomainError error, this.current)
    : rejection = error;
  final Asset? current;
  final DomainError? rejection;
}

abstract interface class SyncAssetRepository implements AssetRepository {
  Future<SyncOutcome> sendEdit(PendingEdit edit);
}
