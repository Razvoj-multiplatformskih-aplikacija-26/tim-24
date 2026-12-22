import 'package:domain/domain.dart';
import 'package:flutter/material.dart';
import 'package:hedrion_api_client/hedrion_api_client.dart';
import 'app_connection.dart';
import 'studio_theme.dart';

String _lastRefresh(DateTime? utc) {
  if (utc == null) return 'Još nema uspešnog osvežavanja';
  final time = utc.toLocal();
  String pad(int value) => value.toString().padLeft(2, '0');
  return 'Osveženo ${time.day}.${time.month}.${time.year}. ${pad(time.hour)}:${pad(time.minute)}:${pad(time.second)}';
}

String rejectionReason(RejectedEdit notice) => switch (notice.reason.code) {
  ErrorCode.revisionConflict =>
    'Drugi uređaj je prvi sačuvao izmene. Proveri važeću verziju pre novog uređivanja.',
  ErrorCode.notFound => 'Model je obrisan ili više nemaš pristup.',
  _ => errorMessage(notice.reason),
};

class SyncPanel extends StatelessWidget {
  const SyncPanel({super.key});
  @override
  Widget build(BuildContext context) {
    final repo = StudioConnection.maybeOf(context)?.offline;
    if (repo == null) return const SizedBox.shrink();
    final rejected = repo.rejected;
    final problem = repo.failure;
    final status = problem?.code == ErrorCode.localStorage
        ? 'Greška lokalne baze'
        : repo.checking
        ? 'Provera veze…'
        : !repo.online
        ? 'Nema veze sa serverom'
        : problem == null
        ? 'Povezano'
        : 'Osvežavanje odbijeno';
    final warning = rejected.isNotEmpty;
    return Material(
      color: warning ? const Color(0xff3d2533) : const Color(0xff1b2437),
      child: Row(
        children: [
          const SizedBox(width: 14),
          Icon(
            repo.online ? Icons.cloud_done_outlined : Icons.cloud_off,
            size: 18,
            color: repo.online ? accent : const Color(0xffffcd8b),
          ),
          Expanded(
            child: InkWell(
              onTap: () => _details(context, repo),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$status · Čeka slanje (${repo.pendingCount})',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      _lastRefresh(repo.refreshedAt),
                      style: const TextStyle(
                        fontSize: 11,
                        color: Colors.white70,
                      ),
                    ),
                    if (problem != null &&
                        problem.code != ErrorCode.unavailable)
                      Text(
                        errorMessage(problem),
                        style: const TextStyle(fontSize: 12),
                      ),
                    if (warning)
                      Text(
                        'Server je odbio izmene (${rejected.length}) · Vidi razlog',
                        style: const TextStyle(
                          color: Color(0xffffb9ad),
                          fontSize: 12,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (repo.pendingCount > 0 || warning)
            IconButton(
              tooltip: 'Pregled izmena',
              onPressed: () => _details(context, repo),
              icon: Icon(
                warning ? Icons.error_outline : Icons.outbox_outlined,
                size: 20,
              ),
            ),
          IconButton(
            tooltip: 'Pokušaj ponovo',
            onPressed: repo.syncing ? null : repo.refresh,
            icon: repo.syncing
                ? const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.sync, size: 20),
          ),
        ],
      ),
    );
  }

  Future<void> _details(BuildContext context, OfflineAssetRepository repo) =>
      showDialog<void>(
        context: context,
        builder: (context) => StreamBuilder<void>(
          stream: repo.changes,
          builder: (context, _) => AlertDialog(
            title: const Text('Izmene u biblioteci'),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (repo.pendingCount == 0 && repo.rejected.isEmpty)
                      const Text('Nema izmena na čekanju ni odbijenih izmena.'),
                    for (final edit in repo.pending)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.schedule),
                        title: Text(edit.title),
                        subtitle: const Text(
                          'Čeka slanje · automatski pokušaj po povratku veze',
                        ),
                      ),
                    for (final notice in repo.rejected) ...[
                      const Divider(),
                      SelectableText(
                        'Odbijeno · ${notice.edit.title}',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 6),
                      Text(rejectionReason(notice)),
                      if (notice.edit.description.isNotEmpty)
                        SelectableText(
                          'Tvoj opis — ${notice.edit.description}',
                        ),
                      Text(
                        notice.edit.favorite
                            ? 'Omiljeni model'
                            : 'Uklonjen iz omiljenih',
                      ),
                      TextButton(
                        onPressed: () => repo.acknowledge(notice.edit.key),
                        child: const Text('Označi kao pročitano'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Zatvori'),
              ),
            ],
          ),
        ),
      );
}

class EditStatus extends StatelessWidget {
  const EditStatus(this.asset, {super.key});
  final Asset asset;
  @override
  Widget build(BuildContext context) {
    final repo = StudioConnection.maybeOf(context)?.offline;
    final pending =
        repo?.pending.any((edit) => edit.assetId == asset.id.value) ?? false;
    final rejected =
        repo?.rejected.any((notice) => notice.edit.assetId == asset.id.value) ??
        false;
    return Text(
      [
        if (asset.shared) 'Timski model',
        if (pending) 'Čeka slanje',
        if (rejected) 'Odbijena izmena',
      ].join(' · '),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: rejected ? const Color(0xffffa49e) : accent,
        fontSize: 11,
      ),
    );
  }
}
