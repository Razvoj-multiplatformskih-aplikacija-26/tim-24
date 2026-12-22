import 'package:blocs/blocs.dart';
import 'package:domain/domain.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';
import 'app_connection.dart';
import 'collaborators_dialog.dart';
import 'asset_preview.dart';
import 'studio_theme.dart';
import 'studio_chrome.dart';
import 'studio_welcome.dart';
export 'studio_chrome.dart' show StudioShell;
import 'generation_history.dart';
import 'generation_request.dart';
import 'reference_image_button.dart';
import 'asset_fields.dart';
import 'project_filter.dart';
import 'sync_panel.dart';
import 'texture_inspector.dart';

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({
    super.key,
    this.projectsOnly = false,
    this.submissionsOnly = false,
  });
  final bool projectsOnly, submissionsOnly;
  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  String query = '', category = 'all', project = 'all';
  AssetLifecycle? status;
  bool favorite = false, sharedWithMe = false;

  void _selectScope(bool shared) => setState(() {
    sharedWithMe = shared;
    status = null;
    favorite = false;
    project = category = 'all';
  });

  @override
  Widget build(BuildContext context) => StudioShell(
    title: widget.projectsOnly
        ? 'Projekti'
        : widget.submissionsOnly
        ? 'Moje prijave'
        : 'Moj studio',
    child: BlocBuilder<AssetBloc, AssetState>(
      builder: (context, state) {
        if ((state.status == AssetLoadStatus.loading && state.assets.isEmpty) ||
            state.status == AssetLoadStatus.initial) {
          return const Center(child: CircularProgressIndicator());
        }
        if (state.status == AssetLoadStatus.failure && state.assets.isEmpty) {
          return MessageState(
            icon: Icons.cloud_off_outlined,
            title: 'Biblioteka nije učitana',
            description: errorMessage(state.error!),
            action: FilledButton.icon(
              onPressed: () =>
                  context.read<AssetBloc>().add(const LoadAssets()),
              icon: const Icon(Icons.refresh),
              label: const Text('Pokušaj ponovo'),
            ),
          );
        }
        final account = StudioConnection.maybeOf(context)?.user?['id'];
        final assets = state.assets
            .where(
              (a) =>
                  (!sharedWithMe || (a.shared && a.ownerId.value != account)) &&
                  (!widget.submissionsOnly ||
                      account == null ||
                      a.ownerId.value == account) &&
                  '${a.title} ${a.description} ${a.tags.join(' ')}'
                      .toLowerCase()
                      .contains(query.toLowerCase()) &&
                  (status == null || a.lifecycle == status) &&
                  (!favorite || a.favorite) &&
                  (category == 'all' || a.category == category) &&
                  (project == 'all' ||
                      (project == 'unassigned' && a.projectId == null) ||
                      a.projectId == project) &&
                  (!widget.submissionsOnly ||
                      [
                        AssetLifecycle.pendingReview,
                        AssetLifecycle.published,
                        AssetLifecycle.rejected,
                      ].contains(a.lifecycle)),
            )
            .toList();
        final categories = state.assets.map((a) => a.category).toSet().toList()
          ..sort();
        if (category != 'all' && !categories.contains(category)) {
          categories.add(category);
        }
        return CustomScrollView(
          slivers: [
            if (state.error != null)
              SliverToBoxAdapter(
                child: MaterialBanner(
                  content: Text(errorMessage(state.error!)),
                  actions: [
                    TextButton(
                      onPressed: () =>
                          context.read<AssetBloc>().add(const LoadAssets()),
                      child: const Text('Pokušaj ponovo'),
                    ),
                  ],
                ),
              ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(24, 30, 24, 0),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!widget.submissionsOnly) const StudioWelcome(),
                    const SizedBox(height: 24),
                    Text(
                      widget.submissionsOnly
                          ? 'Moje javne prijave'
                          : 'My Assets',
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 20),
                    TextField(
                      decoration: const InputDecoration(
                        hintText: 'Pretraži svoju biblioteku...',
                        prefixIcon: Icon(Icons.search),
                      ),
                      onChanged: (value) => setState(() => query = value),
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        FilterChip(
                          label: const Text('Svi modeli'),
                          selected:
                              status == null && !favorite && !sharedWithMe,
                          onSelected: (_) => _selectScope(false),
                        ),
                        if (!widget.submissionsOnly && account != null)
                          FilterChip(
                            label: const Text('Podeljeno sa mnom'),
                            avatar: const Icon(Icons.group_outlined, size: 16),
                            selected: sharedWithMe,
                            onSelected: _selectScope,
                          ),
                        FilterChip(
                          label: const Text('Omiljeni'),
                          avatar: const Icon(Icons.star_outline, size: 16),
                          selected: favorite,
                          onSelected: (v) => setState(() => favorite = v),
                        ),
                        for (final s in [
                          AssetLifecycle.ready,
                          AssetLifecycle.generating,
                          AssetLifecycle.pendingReview,
                          AssetLifecycle.failed,
                        ])
                          FilterChip(
                            label: Text(lifecycleLabel(s)),
                            selected: status == s,
                            onSelected: (v) =>
                                setState(() => status = v ? s : null),
                          ),
                        DropdownButton<String>(
                          key: const Key('category-filter'),
                          value: category,
                          underline: const SizedBox(),
                          items: [
                            const DropdownMenuItem(
                              value: 'all',
                              child: Text('Sve kategorije'),
                            ),
                            for (final c in categories)
                              DropdownMenuItem(value: c, child: Text(c)),
                          ],
                          onChanged: (v) =>
                              setState(() => category = v ?? 'all'),
                        ),
                        ProjectFilter(
                          value: project,
                          onChanged: (value) => setState(() => project = value),
                          assetProjectIds: state.assets
                              .map((a) => a.projectId)
                              .whereType<String>()
                              .toSet(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 22),
                    Text(
                      '${assets.length} modela',
                      style: const TextStyle(color: muted, fontSize: 12),
                    ),
                    const SizedBox(height: 14),
                  ],
                ),
              ),
            ),
            if (assets.isEmpty)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: MessageState(
                  icon: Icons.search_off,
                  title: 'Nema modela za ovaj izbor',
                  description: 'Promenite pretragu ili napravite prvi model.',
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 30),
                sliver: SliverLayoutBuilder(
                  builder: (context, constraints) => SliverGrid.builder(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: (constraints.crossAxisExtent / 260)
                          .floor()
                          .clamp(1, 5),
                      mainAxisSpacing: 18,
                      crossAxisSpacing: 18,
                      mainAxisExtent: 364,
                    ),
                    itemCount: assets.length,
                    itemBuilder: (context, index) =>
                        _AssetCard(asset: assets[index]),
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
}

class _AssetCard extends StatelessWidget {
  const _AssetCard({required this.asset});
  final Asset asset;
  @override
  Widget build(BuildContext context) => Card(
    child: InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: () => context.go('/assets/${asset.id.value}'),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if ((asset.previewFileId == null &&
                StudioConnection.maybeOf(context)?.workflows.supportsSamples ==
                    false))
              Container(
                height: 170,
                width: double.infinity,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  color: background,
                ),
                child: Icon(
                  asset.shared
                      ? Icons.group_outlined
                      : Icons.view_in_ar_outlined,
                  color: muted,
                  size: 44,
                ),
              )
            else
              StudioPreview(asset: asset),
            Padding(
              padding: const EdgeInsets.fromLTRB(5, 14, 5, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      asset.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Icon(
                    asset.favorite ? Icons.star : Icons.star_border,
                    color: asset.favorite ? accent : muted,
                    size: 18,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5),
              child: Row(
                children: [
                  Flexible(child: StatusBadge(asset.lifecycle)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      asset.category,
                      textAlign: TextAlign.right,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: muted, fontSize: 10),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5),
              child: Text(
                asset.tags.isEmpty
                    ? 'Bez oznaka'
                    : asset.tags.map((tag) => '#$tag').join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: accent, fontSize: 10),
              ),
            ),
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5),
              child: EditStatus(asset),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5),
              child: Text(
                asset.ownerName != null
                    ? 'Vlasnik · ${asset.ownerName}'
                    : 'Kreirano ${asset.createdAt.toLocal().toIso8601String().split('T').first}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: muted, fontSize: 10),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class AssetDetailScreen extends StatelessWidget {
  const AssetDetailScreen({super.key, required this.id});
  final AssetId id;
  @override
  Widget build(BuildContext context) => StudioShell(
    child: BlocBuilder<AssetBloc, AssetState>(
      builder: (context, state) {
        final matches = state.assets.where((a) => a.id == id);
        if (matches.isEmpty) {
          return MessageState(
            icon: Icons.view_in_ar_outlined,
            title: 'Model nije dostupan',
            description: 'Osvežite biblioteku ili proverite adresu.',
            action: TextButton(
              onPressed: () => context.go('/'),
              child: const Text('Moj studio'),
            ),
          );
        }
        final asset = matches.first;
        final connection = StudioConnection.maybeOf(context);
        final editor =
            asset.shared && asset.ownerId.value != connection?.user?['id'];
        final network = connection?.workflows.online ?? true;
        final waiting =
            connection?.offline?.pending.any(
              (e) => e.assetId == asset.id.value,
            ) ??
            false;
        final allowActions = !editor && network && !waiting;
        return SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1000),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextButton.icon(
                    onPressed: () => context.go('/'),
                    icon: const Icon(Icons.arrow_back, size: 18),
                    label: const Text('Biblioteka'),
                  ),
                  const SizedBox(height: 18),
                  Wrap(
                    spacing: 18,
                    runSpacing: 12,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        asset.title,
                        style: Theme.of(context).textTheme.headlineMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      StatusBadge(asset.lifecycle),
                      EditStatus(asset),
                    ],
                  ),
                  if (editor)
                    Text(
                      '${asset.ownerName == null ? '' : 'Vlasnik · ${asset.ownerName}\n'}Kao saradnik možeš da menjaš naziv, opis i timski favorit.',
                      style: const TextStyle(color: muted),
                    ),
                  if (!network)
                    const Text(
                      'Pregled fajlova, generisanje i objavljivanje zahtevaju vezu.',
                      style: TextStyle(color: muted),
                    ),
                  if (asset.previewFileId != null) ...[
                    const SizedBox(height: 18),
                    StudioPreview(asset: asset, height: 380, interactive: true),
                    const SizedBox(height: 12),
                    if (network && !asset.isImage)
                      Text(
                        StudioConnection.maybeOf(
                                  context,
                                )?.workflows.supportsSamples !=
                                false
                            ? 'Demo ilustracija modela'
                            : '3D pregled · prevuci za rotaciju, približi za detalje',
                        style: const TextStyle(color: muted, fontSize: 12),
                      ),
                  ],
                  const SizedBox(height: 24),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      if (network &&
                          asset.outputFileId != null &&
                          StudioConnection.maybeOf(
                                context,
                              )?.workflows.supportsFiles ==
                              true)
                        _DownloadButton(asset: asset),
                      if (allowActions &&
                          !asset.isImage &&
                          [
                            AssetLifecycle.draft,
                            AssetLifecycle.failed,
                          ].contains(asset.lifecycle) &&
                          StudioConnection.maybeOf(
                                context,
                              )?.workflows.supportsFiles ==
                              true)
                        ReferenceImageButton(asset: asset),
                      FilledButton.tonalIcon(
                        onPressed: state.busy
                            ? null
                            : () => _edit(context, asset),
                        icon: const Icon(Icons.edit_outlined),
                        label: const Text('Uredi detalje'),
                      ),
                      OutlinedButton.icon(
                        onPressed: state.busy
                            ? null
                            : () => context.read<AssetBloc>().add(
                                UpdateAsset(
                                  asset.copyWith(favorite: !asset.favorite),
                                  asset.revision,
                                ),
                              ),
                        icon: Icon(
                          asset.favorite ? Icons.star : Icons.star_border,
                        ),
                        label: Text(
                          asset.favorite ? 'Ukloni iz omiljenih' : 'Omiljeni',
                        ),
                      ),
                      if (connection?.client != null &&
                          connection?.user?['role'] == 'creator' &&
                          asset.ownerId.value == connection?.user?['id'])
                        OutlinedButton.icon(
                          icon: const Icon(Icons.group_add_outlined),
                          label: Text(
                            network ? 'Saradnici' : 'Saradnici · potrebna veza',
                          ),
                          onPressed: !network || state.busy
                              ? null
                              : () {
                                  final bloc = context.read<AssetBloc>();
                                  showDialog<void>(
                                    context: context,
                                    builder: (_) => CollaboratorsDialog(
                                      client: connection!.client!,
                                      asset: asset,
                                      onChanged: () {
                                        if (!bloc.isClosed) {
                                          bloc.add(const LoadAssets());
                                        }
                                      },
                                    ),
                                  );
                                },
                        ),
                      if (!asset.isImage) const TextureInspector(),
                      if (allowActions &&
                          [
                            AssetLifecycle.draft,
                            AssetLifecycle.failed,
                          ].contains(asset.lifecycle))
                        AssetGenerationButton(
                          asset: asset,
                          disabled: state.busy,
                        ),
                      if (allowActions &&
                          !asset.isImage &&
                          asset.lifecycle == AssetLifecycle.ready)
                        FilledButton.icon(
                          onPressed: state.busy
                              ? null
                              : () => _publish(context, asset),
                          icon: const Icon(Icons.public),
                          label: const Text('Predloži za javnu biblioteku'),
                        ),
                      if (allowActions &&
                          asset.lifecycle == AssetLifecycle.rejected)
                        FilledButton.icon(
                          onPressed: state.busy
                              ? null
                              : () => context.read<AssetBloc>().add(
                                  TransitionAsset(
                                    asset.id,
                                    AssetLifecycle.ready,
                                    baseRevision: asset.revision,
                                  ),
                                ),
                          icon: const Icon(Icons.edit_note),
                          label: const Text('Pripremi novu prijavu'),
                        ),
                      if (allowActions &&
                          [
                            AssetLifecycle.published,
                            AssetLifecycle.pendingReview,
                          ].contains(asset.lifecycle))
                        OutlinedButton.icon(
                          onPressed: state.busy
                              ? null
                              : () => _withdraw(context, asset),
                          icon: const Icon(Icons.public_off),
                          label: Text(
                            asset.lifecycle == AssetLifecycle.published
                                ? 'Ukloni iz javne biblioteke'
                                : 'Povuci javnu prijavu',
                          ),
                        ),
                      if (allowActions)
                        OutlinedButton.icon(
                          onPressed: state.busy
                              ? null
                              : () => _delete(context, asset),
                          icon: const Icon(Icons.delete_outline),
                          label: const Text('Obriši'),
                        ),
                    ],
                  ),
                  if (state.busy)
                    const Padding(
                      padding: EdgeInsets.only(top: 18),
                      child: LinearProgressIndicator(),
                    ),
                  const SizedBox(height: 26),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(22),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'O modelu',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            asset.description.isEmpty
                                ? 'Opis još nije dodat.'
                                : asset.description,
                            style: const TextStyle(color: muted, height: 1.6),
                          ),
                          if (asset.tags.isNotEmpty) ...[
                            const SizedBox(height: 16),
                            Wrap(
                              spacing: 7,
                              runSpacing: 7,
                              children: [
                                for (final tag in asset.tags)
                                  ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 250,
                                    ),
                                    child: Chip(
                                      label: Text(
                                        '#$tag',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                          const SizedBox(height: 20),
                          Wrap(
                            spacing: 30,
                            runSpacing: 16,
                            children: [
                              _detail('KATEGORIJA', asset.category),
                              _detail(
                                waiting ? 'LOKALNA REVIZIJA' : 'REVIZIJA',
                                '${asset.revision}',
                              ),
                              if (!editor)
                                _detail(
                                  'PROJEKAT',
                                  asset.projectId ?? 'Nedodeljen',
                                ),
                              _detail(
                                'VIDLJIVOST',
                                asset.lifecycle == AssetLifecycle.published
                                    ? 'Javno'
                                    : asset.shared
                                    ? 'Timski'
                                    : 'Privatno',
                              ),
                              _detail('FORMAT', asset.isImage ? 'PNG' : 'GLB'),
                            ],
                          ),
                          if (asset.rejectionReason != null) ...[
                            const SizedBox(height: 20),
                            Text(
                              'Razlog odbijanja: ${asset.rejectionReason}',
                              style: const TextStyle(color: Color(0xffffa49e)),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  if (network && !editor) GenerationHistory(asset: asset),
                  if (asset.lifecycle == AssetLifecycle.queued ||
                      asset.lifecycle == AssetLifecycle.generating)
                    Card(
                      child: Padding(
                        padding: EdgeInsets.all(20),
                        child: Text(
                          StudioConnection.maybeOf(
                                    context,
                                  )?.workflows.supportsSamples !=
                                  false
                              ? 'KT1 čuva zahtev u lokalnoj memoriji. Serverski red i worker aktiviraju se u API režimu.'
                              : 'Posao se izvršava na serveru. Napuštanje stranice neće ga zaustaviti. Stanje se automatski osvežava.',
                          style: TextStyle(color: muted),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
  Widget _detail(String label, String value) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: const TextStyle(color: muted, fontSize: 10, letterSpacing: 1.2),
      ),
      const SizedBox(height: 8),
      Text(value),
    ],
  );
  Future<void> _edit(BuildContext context, Asset asset) async {
    var title = asset.title;
    var description = asset.description;
    var tags = asset.tags.join(', ');
    final connection = StudioConnection.maybeOf(context)!;
    final canEditTags =
        connection.workflows.canModifyCollections &&
        (!asset.shared || asset.ownerId.value == connection.user?['id']);
    final key = GlobalKey<FormState>();
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Uredi model'),
        scrollable: true,
        content: SizedBox(
          width: 440,
          child: Form(
            key: key,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  initialValue: title,
                  onChanged: (value) => title = value,
                  decoration: const InputDecoration(labelText: 'Naziv'),
                  maxLength: titleMaxLength,
                  validator: (value) {
                    final r = validateTitle(value ?? '');
                    return r.isValid ? null : errorMessage(r.error!);
                  },
                ),
                const SizedBox(height: 16),
                TextFormField(
                  initialValue: description,
                  onChanged: (value) => description = value,
                  decoration: const InputDecoration(labelText: 'Opis'),
                  maxLines: 3,
                  maxLength: 2000,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  key: const Key('edit-tags'),
                  initialValue: tags,
                  onChanged: (value) => tags = value,
                  enabled: canEditTags,
                  validator: validateTagsField,
                  decoration: InputDecoration(
                    labelText: 'Oznake',
                    helperMaxLines: 2,
                    helperText: canEditTags
                        ? 'Odvoji oznake zarezom.'
                        : 'Oznake uređuje vlasnik nakon sinhronizacije.',
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Odustani'),
          ),
          FilledButton(
            onPressed: () {
              if (key.currentState!.validate()) {
                Navigator.pop(context, true);
              }
            },
            child: const Text('Sačuvaj'),
          ),
        ],
      ),
    );
    if (result == true && context.mounted) {
      context.read<AssetBloc>().add(
        UpdateAsset(
          asset.copyWith(
            title: title,
            description: description,
            tags: canEditTags ? parseTags(tags) : asset.tags,
          ),
          asset.revision,
        ),
      );
    }
  }

  Future<void> _publish(BuildContext context, Asset asset) async {
    bool rights = false;
    bool allowDownload = true;
    AssetLicense license = AssetLicense.ccBy;
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('Predlog za javnu biblioteku'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Moderator proverava ovu verziju modela. Tek odobrena prijava postaje javna.',
              ),
              const SizedBox(height: 18),
              DropdownButtonFormField<AssetLicense>(
                initialValue: license,
                decoration: const InputDecoration(labelText: 'Licenca'),
                items: const [
                  DropdownMenuItem(
                    value: AssetLicense.ccBy,
                    child: Text('CC BY 4.0 · uz navođenje autora'),
                  ),
                  DropdownMenuItem(
                    value: AssetLicense.cc0,
                    child: Text('CC0 · javni domen'),
                  ),
                  DropdownMenuItem(
                    value: AssetLicense.allRightsReserved,
                    child: Text('Sva prava zadržana · samo pregled'),
                  ),
                ],
                onChanged: (value) => setState(() {
                  license = value ?? AssetLicense.ccBy;
                  if (license == AssetLicense.allRightsReserved) {
                    allowDownload = false;
                  }
                }),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: allowDownload,
                onChanged: license == AssetLicense.allRightsReserved
                    ? null
                    : (value) => setState(() => allowDownload = value),
                title: const Text('Dozvoli javno preuzimanje'),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: rights,
                onChanged: (v) => setState(() => rights = v ?? false),
                title: const Text('Imam pravo da podelim ulaz i model.'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Odustani'),
            ),
            FilledButton(
              onPressed: rights ? () => Navigator.pop(context, true) : null,
              child: const Text('Pošalji na proveru'),
            ),
          ],
        ),
      ),
    );
    if (result == true && context.mounted) {
      context.read<AssetBloc>().add(
        SubmitPublication(
          asset.id,
          baseRevision: asset.revision,
          license: license,
          allowDownload: allowDownload,
          confirmRights: rights,
          idempotencyKey: '${asset.id.value}-${asset.revision}-publication',
        ),
      );
    }
  }

  Future<void> _delete(BuildContext context, Asset asset) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Obrisati model?'),
        content: Text(
          '„${asset.title}“ će biti obrisan iz biblioteke. Ovu radnju nije moguće poništiti.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Odustani'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Obriši model'),
          ),
        ],
      ),
    );
    if (result == true && context.mounted) {
      context.read<AssetBloc>().add(DeleteAsset(asset.id, asset.revision));
      context.go('/');
    }
  }

  Future<void> _withdraw(BuildContext context, Asset asset) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Vrati model u privatnu biblioteku?'),
        content: const Text(
          'Javni prikaz ili prijava biće povučeni. Tvoj model i rezultat ostaju sačuvani u privatnoj biblioteci. Za novo objavljivanje šalje se nova prijava.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Odustani'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Povuci objavljivanje'),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      context.read<AssetBloc>().add(
        TransitionAsset(
          asset.id,
          AssetLifecycle.ready,
          baseRevision: asset.revision,
          idempotencyKey: '${asset.id.value}-${asset.revision}-withdraw',
        ),
      );
    }
  }
}

class _DownloadButton extends StatefulWidget {
  const _DownloadButton({required this.asset});
  final Asset asset;
  @override
  State<_DownloadButton> createState() => _DownloadButtonState();
}

class _DownloadButtonState extends State<_DownloadButton> {
  bool busy = false;
  String get format => widget.asset.isImage ? 'PNG' : 'GLB';
  Future<void> download() async {
    final workflows = StudioConnection.maybeOf(context)!.workflows;
    setState(() => busy = true);
    try {
      final bytes = await workflows.download(widget.asset);
      final name =
          '${widget.asset.title.replaceAll(RegExp(r'[^a-zA-Z0-9\u0400-\u04ff\u0100-\u017f_-]'), '_')}.${format.toLowerCase()}';
      final file = XFile.fromData(
        bytes,
        mimeType: widget.asset.outputMime ?? 'model/gltf-binary',
        name: name,
      );
      if (kIsWeb) {
        await file.saveTo(name);
      } else {
        await SharePlus.instance.share(
          ShareParams(
            files: [file],
            fileNameOverrides: [name],
            title: widget.asset.isImage ? 'Sačuvaj sliku' : 'Sačuvaj 3D model',
          ),
        );
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$format preuzet · ${bytes.length} bajtova.')),
        );
      }
    } on DomainException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(errorMessage(e.error))));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Fajl nije sačuvan. Pokušajte ponovo.')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => FilledButton.icon(
    onPressed: busy ? null : download,
    icon: busy
        ? const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : const Icon(Icons.download),
    label: Text(busy ? 'Preuzimanje…' : 'Preuzmi $format'),
  );
}
