import 'dart:async';
import 'package:blocs/blocs.dart';
import 'package:domain/domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:hedrion_api_client/hedrion_api_client.dart';
import 'live_backoffice.dart';
import 'memory_moderation_repository.dart';
import 'moderation_screen.dart';
import 'moderation_workflows.dart';
import 'moderation_workflows_adapters.dart';
import 'moderation_workflows_scope.dart';
import 'studio_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const LiveBackoffice());
}

class HedrionBackoffice extends StatefulWidget {
  const HedrionBackoffice({
    super.key,
    this.repository,
    this.api,
    this.workflows,
    this.onLogout,
  });
  final AssetRepository? repository;
  final HedrionApiClient? api;
  final ModerationWorkflows? workflows;
  final VoidCallback? onLogout;
  @override
  State<HedrionBackoffice> createState() => _HedrionBackofficeState();
}

class _HedrionBackofficeState extends State<HedrionBackoffice> {
  late final AssetRepository repository =
      widget.repository ??
      (widget.api == null
          ? MemoryModerationRepository()
          : ApiAssetRepository(widget.api!, moderator: true));
  late final ModerationWorkflows workflows =
      widget.workflows ??
      createModerationWorkflows(repository: repository, client: widget.api);
  late final AssetBloc bloc = AssetBloc(repository)..add(const LoadAssets());
  Timer? _check;
  bool _checking = false;
  bool _disconnected = false;
  @override
  void initState() {
    super.initState();
    if (widget.api != null) {
      _check = Timer.periodic(
        const Duration(seconds: 8),
        (_) => checkConnection(),
      );
    }
  }

  Future<void> checkConnection() async {
    if (_checking) return;
    _checking = true;
    try {
      await widget.api!.me();
      if (mounted && _disconnected) {
        setState(() => _disconnected = false);
        bloc.add(const LoadAssets());
      }
    } on DomainException catch (error) {
      if (mounted && error.error.code == ErrorCode.unavailable) {
        setState(() => _disconnected = true);
      }
    } finally {
      _checking = false;
    }
  }

  @override
  void dispose() {
    _check?.cancel();
    bloc.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => BackofficeConnection(
    workflows: workflows,
    onLogout: widget.onLogout,
    child: RepositoryProvider<AssetRepository>.value(
      value: repository,
      child: BlocProvider.value(
        value: bloc,
        child: MaterialApp(
          title: 'Hedrion • Moderacija',
          debugShowCheckedModeBanner: false,
          theme: studioTheme(),
          home: Stack(
            children: [
              AbsorbPointer(
                absorbing: _disconnected,
                child: const ModerationScreen(),
              ),
              if (_disconnected)
                Positioned.fill(
                  child: Material(
                    color: Colors.black87,
                    child: Center(
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.cloud_off_outlined, size: 32),
                              const SizedBox(height: 12),
                              const Text(
                                'Nema veze sa serverom. Za moderaciju je potrebna mreža.',
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 12),
                              FilledButton(
                                onPressed: checkConnection,
                                child: const Text('Pokušaj ponovo'),
                              ),
                              TextButton(
                                onPressed: widget.onLogout,
                                child: const Text('Odjavi se'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}
