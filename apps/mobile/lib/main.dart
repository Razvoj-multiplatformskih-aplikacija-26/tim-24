import 'dart:async';
import 'package:blocs/blocs.dart';
import 'package:domain/domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:hedrion_api_client/hedrion_api_client.dart';
import 'app_connection.dart';
import 'live_studio.dart';
import 'memory_asset_repository.dart';
import 'studio_theme.dart';
import 'studio_screens.dart';
import 'projects_screen.dart';
import 'profile_screen.dart';
import 'workspace_screen.dart';
import 'generation_setup.dart';
import 'studio_workflows.dart';
import 'studio_workflow_adapters.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const LiveStudio());
}

class HedrionStudio extends StatefulWidget {
  const HedrionStudio({
    super.key,
    this.repository,
    this.api,
    this.offline,
    this.onLogout,
    this.initialLocation,
    this.workflows,
  });
  final AssetRepository? repository;
  final HedrionApiClient? api;
  final OfflineAssetRepository? offline;
  final VoidCallback? onLogout;
  final String? initialLocation;
  final StudioWorkflows? workflows;

  @override
  State<HedrionStudio> createState() => _HedrionStudioState();
}

class _HedrionStudioState extends State<HedrionStudio> {
  Timer? timer;
  AppLifecycleListener? lifecycle;
  StreamSubscription<void>? syncChanges;
  int syncVersion = 0;
  @override
  void initState() {
    super.initState();
    final offline = widget.offline;
    if (offline != null) {
      syncChanges = offline.changes.listen((_) {
        if (mounted) setState(() => syncVersion++);
      });
      offline.start();
      lifecycle = AppLifecycleListener(onResume: offline.refresh);
    } else if (widget.api != null) {
      timer = Timer.periodic(const Duration(seconds: 8), (_) {
        if (!bloc.state.busy && bloc.state.status != AssetLoadStatus.loading) {
          bloc.add(const LoadAssets());
        }
      });
    }
  }

  late final AssetRepository repository =
      widget.repository ?? MemoryAssetRepository();
  late final StudioWorkflows workflows =
      widget.workflows ??
      createStudioWorkflows(
        repository: repository,
        client: widget.api,
        offline: widget.offline,
      );
  late final AssetBloc bloc = AssetBloc(repository)..add(const LoadAssets());

  //Ruter za rute za frontend
  late final router = GoRouter(
    initialLocation: widget.initialLocation,
    overridePlatformDefaultLocation: widget.initialLocation != null,
    routes: [
      GoRoute(path: '/', builder: (context, state) => const LibraryScreen()),
      GoRoute(
        path: '/create',
        builder: (context, state) => WorkspaceScreen(
          flow: GenerationFlow.fromRoute(state.uri.queryParameters['flow']),
        ),
      ),
      GoRoute(
        path: '/workspace',
        builder: (context, state) => WorkspaceScreen(
          flow: GenerationFlow.fromRoute(state.uri.queryParameters['flow']),
        ),
      ),
      GoRoute(path: '/draft', redirect: (context, state) => '/workspace'),
      GoRoute(
        path: '/assets/:id',
        builder: (context, state) =>
            AssetDetailScreen(id: AssetId(state.pathParameters['id']!)),
      ),
      GoRoute(
        path: '/projects',
        builder: (context, state) => const ProjectsScreen(),
      ),
      GoRoute(
        path: '/profile',
        builder: (context, state) => const ProfileScreen(),
      ),
      GoRoute(
        path: '/submissions',
        builder: (context, state) => const LibraryScreen(submissionsOnly: true),
      ),
    ],
    errorBuilder: (context, state) => Scaffold(
      appBar: AppBar(title: const Text('Hedrion')),
      body: MessageState(
        icon: Icons.link_off,
        title: 'Stranica ne postoji',
        description: 'Vratite se u svoju biblioteku.',
        action: FilledButton(
          onPressed: () => context.go('/'),
          child: const Text('Moj studio'),
        ),
      ),
    ),
  );
  @override
  void dispose() {
    timer?.cancel();
    lifecycle?.dispose();
    syncChanges?.cancel();
    router.dispose();
    bloc.close();
    super.dispose();
  }

  ///Ovo se zove posle init, pravimo ekran
  @override
  Widget build(BuildContext context) => StudioConnection(
    workflows: workflows,
    syncVersion: syncVersion,
    client: widget.api, // veza ka apiu
    offline:
        widget.offline, // repozitorijum za rad i sinhrnizaciju kad ema mreze
    onLogout:
        widget.onLogout, //Funkcija koja se pozove kada korisnik izabere odjavu
    child: RepositoryProvider<AssetRepository>.value(
      value: repository, // postavljamo repo sa nasi fejk asseti
      child: BlocProvider.value(
        value: bloc,
        child: MaterialApp.router(
          title: 'Hedrion • Moj studio',
          debugShowCheckedModeBanner: false,
          theme: studioTheme(),
          routerConfig: router,
        ),
      ),
    ),
  );
}
