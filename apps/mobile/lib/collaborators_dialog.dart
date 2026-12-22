import 'package:domain/domain.dart';
import 'package:flutter/material.dart';
import 'package:hedrion_api_client/hedrion_api_client.dart';

class CollaboratorsDialog extends StatefulWidget {
  const CollaboratorsDialog({
    super.key,
    required this.client,
    required this.asset,
    required this.onChanged,
  });

  final HedrionApiClient client;
  final Asset asset;
  final VoidCallback onChanged;

  @override
  State<CollaboratorsDialog> createState() => _CollaboratorsDialogState();
}

class _CollaboratorsDialogState extends State<CollaboratorsDialog> {
  final _email = TextEditingController();
  List<CollaboratorDto>? _people;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  void _load() => _run(() => widget.client.collaborators(widget.asset.id));

  Future<void> _run(
    Future<List<CollaboratorDto>> Function() request, {
    bool changed = false,
    bool clearEmail = false,
  }) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final people = await request();
      if (changed) widget.onChanged();
      if (!mounted) return;
      _people = people;
      if (clearEmail) _email.clear();
    } on DomainException catch (e) {
      _error = errorMessage(e.error);
    } catch (_) {
      _error = 'Proveri vezu i pokušaj ponovo.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _add() {
    final address = _email.text.trim().toLowerCase();
    if (_people!.any((p) => p.email.toLowerCase() == address)) {
      setState(() => _error = 'Taj kreator već ima pristup.');
      return;
    }
    _run(
      () => widget.client.addCollaborator(widget.asset.id, address),
      changed: true,
      clearEmail: true,
    );
  }

  Future<void> _remove(CollaboratorDto person) async {
    final remove = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Ukloniti pristup?'),
        content: Text(
          '${person.email} gubi pristup ovom modelu. Server će odbiti izmene koje još nisu poslate.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Odustani'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Ukloni'),
          ),
        ],
      ),
    );
    if (remove == true && mounted) {
      await _run(
        () => widget.client.removeCollaborator(widget.asset.id, person.id),
        changed: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Saradnici'),
    content: SizedBox(
      width: 420,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            widget.asset.title,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          const Text(
            'Registrovani kreator odmah dobija pravo da uređuje naziv, opis i timski favorit. Privatni fajlovi ostaju kod tebe.',
          ),
          const SizedBox(height: 16),
          if (_people != null) ...[
            TextField(
              controller: _email,
              enabled: !_busy,
              decoration: const InputDecoration(labelText: 'Imejl kreatora'),
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              onSubmitted: (_) => _add(),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: _busy ? null : _add,
              icon: const Icon(Icons.person_add_alt),
              label: const Text('Dodaj'),
            ),
          ],
          if (_busy) const LinearProgressIndicator(),
          if (_error != null) ...[
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            if (_people == null)
              TextButton(onPressed: _load, child: const Text('Pokušaj ponovo')),
          ],
          if (_people != null) ...[
            const Divider(height: 32),
            if (_people!.isEmpty) const Text('Još nema saradnika.'),
            for (final person in _people!)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(person.displayName),
                subtitle: Text(person.email),
                trailing: IconButton(
                  tooltip: 'Ukloni ${person.email}',
                  onPressed: _busy ? null : () => _remove(person),
                  icon: const Icon(Icons.person_remove_outlined),
                ),
              ),
          ],
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Zatvori'),
      ),
    ],
  );
}
