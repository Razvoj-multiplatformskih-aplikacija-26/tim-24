import 'dart:convert';
import 'dart:io';
import 'package:domain/domain.dart';
import 'package:hedrion_api_client/hedrion_api_client.dart';

/// A disposable draft on the local fake system. No generation or quota needed.
Future<void> main(List<String> args) async {
  final base = args.isEmpty ? 'http://localhost:8080' : args.single;
  final uri = Uri.parse(base);
  if (!{'127.0.0.1', 'localhost', '::1'}.contains(uri.host)) {
    throw ArgumentError('Koristite lokalni demo server.');
  }
  final client = HedrionApiClient(base);
  final api = ApiAssetRepository(client);
  void check(bool ok, String name) {
    if (!ok) throw StateError(name);
    stdout.writeln('OK  $name');
  }

  try {
    check((await client.generationCapabilities()).demo, 'Lokalni fake worker');
    await client.login(
      'creator1@hedrion.test',
      Platform.environment['DEMO_CREATOR_PASSWORD'] ?? 'HedrionCreator123!',
    );
    final draft = await api.createAsset(AssetDraft(title: 'KT3 probni nacrt'));
    final key = 'kt3-${draft.id.value}';
    stdout.writeln('Idempotency-Key = $key');
    final edit = PendingEdit.fromAsset(
      key,
      draft.copyWith(title: 'KT3 potvrđen upis'),
      draft.revision,
    );
    try {
      final first = await api.sendEdit(edit);
      final repeat = await api.sendEdit(edit);
      check(
        first.current != null &&
            first.rejection == null &&
            jsonEncode(first.current!.toJson()) ==
                jsonEncode(repeat.current?.toJson()),
        'Dva identična zahteva daju isti odgovor',
      );
      final changed = await api.sendEdit(
        PendingEdit.fromAsset(
          key,
          draft.copyWith(title: 'Drugo telo'),
          draft.revision,
        ),
      );
      check(
        changed.rejection?.code == ErrorCode.idempotencyConflict,
        'Izmenjeno telo pod istim ključem je odbijeno',
      );
      final saved = (await api.loadAssets()).singleWhere(
        (item) => item.id == draft.id,
      );
      check(
        saved.title == edit.title && saved.revision == draft.revision + 1,
        'Revizija je uvećana samo jednom',
      );
    } finally {
      final current = (await api.loadAssets())
          .where((a) => a.id == draft.id)
          .firstOrNull;
      if (current != null) await api.deleteAsset(current.id, current.revision);
    }
  } finally {
    try {
      if (client.token != null) await client.logout();
    } finally {
      client.close();
    }
  }
}
