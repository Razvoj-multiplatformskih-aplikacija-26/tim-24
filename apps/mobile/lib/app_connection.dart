import 'package:flutter/material.dart';
import 'package:hedrion_api_client/hedrion_api_client.dart';
import 'studio_workflows.dart';

class StudioConnection extends InheritedWidget {
  const StudioConnection({
    super.key,
    required super.child,
    required this.workflows,
    this.client,
    this.offline,
    this.syncVersion = 0,
    this.onLogout,
  });
  final HedrionApiClient? client;
  final StudioWorkflows workflows;
  Map<String, dynamic>? get user => client?.user;
  Future<void> verifySession() async {
    await client?.me();
  }

  final int syncVersion;
  final OfflineAssetRepository? offline;
  Future<void> confirmLogout(BuildContext context) async {
    final local = offline;
    if (local != null && (!local.online || local.pendingCount > 0)) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Odjava sa uređaja'),
          content: Text(
            'Biblioteka i obaveštenja će biti obrisani. '
            'Izmene na čekanju (${local.pendingCount}) ostaju sačuvane i šalju se tek kada se ponovo prijaviš na isti nalog.'
            '${local.online ? '' : ' Bez veze server možda neće primiti odjavu.'}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Odustani'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Odjavi se'),
            ),
          ],
        ),
      );
      if (confirmed != true || !context.mounted) return;
    }
    onLogout?.call();
  }

  final VoidCallback? onLogout;
  static StudioConnection? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<StudioConnection>();
  @override
  bool updateShouldNotify(StudioConnection oldWidget) =>
      syncVersion != oldWidget.syncVersion ||
      client != oldWidget.client ||
      offline != oldWidget.offline ||
      workflows != oldWidget.workflows;
}
