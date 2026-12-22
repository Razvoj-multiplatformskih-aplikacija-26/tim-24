import 'package:domain/domain.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hedrion_api_client/hedrion_api_client.dart';
import 'package:platform_session/platform_session.dart';
import 'main.dart';
import 'sqlite_persistence.dart';
import 'studio_theme.dart';
import 'initial_route.dart';
import 'studio_auth_backdrop.dart';

class LiveStudio extends StatefulWidget {
  const LiveStudio({super.key});
  @override
  State<LiveStudio> createState() => _LiveStudioState();
}

class _LiveStudioState extends State<LiveStudio> {
  final initialLocation = creatorInitialRoute(
    Uri.base,
    fallback: kIsWeb
        ? '/'
        : WidgetsBinding.instance.platformDispatcher.defaultRouteName,
  );
  final client = HedrionApiClient(
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android
        ? const String.fromEnvironment(
            'HEDRION_API_URL',
            defaultValue: 'http://10.0.2.2:8080',
          )
        : const String.fromEnvironment(
            'HEDRION_API_URL',
            defaultValue: 'http://localhost:8080',
          ),
    sessionStorage: kIsWeb
        ? null
        : const SecureSessionStorage(key: 'hedrion-session'),
  );
  AssetRepository? repository;
  OfflineAssetRepository? offline;
  OfflinePersistence? persistence;
  bool get nativeLibrary =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  bool restoring = true, busy = false, register = false;
  String? error;
  final email = TextEditingController(),
      password = TextEditingController(),
      name = TextEditingController();
  @override
  void initState() {
    super.initState();
    client.onSessionExpired = sessionExpired;
    restore();
  }

  Future<void> restore() async {
    try {
      if (await client.restoreSession(verifyNative: !nativeLibrary)) {
        await configure();
      } else if (nativeLibrary) {
        await purgeInactive();
      }
    } on DomainException catch (e) {
      error ??= errorMessage(e.error);
    } catch (_) {
      error = 'Sačuvana sesija nije dostupna. Prijavite se ponovo.';
    }
    if (mounted) {
      setState(() => restoring = false);
    }
  }

  Future<void> purgeInactive() async {
    final db = openOfflinePersistence('');
    try {
      await db.purgeSession();
    } finally {
      await db.close();
    }
  }

  Future<void> configure() async {
    final remote = ApiAssetRepository(client);
    if (nativeLibrary) {
      final owner = UserId(client.user!['id'] as String);
      persistence = openOfflinePersistence(owner.value);
      offline = OfflineAssetRepository(remote, persistence!, ownerId: owner);
      await offline!.initialize();
      repository = offline;
    } else {
      repository = remote;
    }
  }

  Future<void> authenticate() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (register) {
        await client.register(
          email.text.trim(),
          password.text,
          name.text.trim(),
        );
      } else {
        await client.login(email.text.trim(), password.text);
      }
      await configure();
      password.clear();
    } on DomainException catch (e) {
      error = errorMessage(e.error);
    } catch (_) {
      error = 'Prijava nije uspela. Proverite podatke i pokušajte ponovo.';
    }
    if (mounted) {
      setState(() => busy = false);
    }
  }

  Future<void> logout() async {
    if (busy) return;
    setState(() {
      busy = true;
      repository = null;
      restoring = true;
    });
    var localOnly = false, storageFailure = false;
    try {
      await Future.wait([
        if (offline != null) offline!.close(logout: true),
        client.logout(),
      ]);
    } on DomainException {
      localOnly = true;
    } catch (_) {
      storageFailure = true;
    } finally {
      await endSession(localOnly: localOnly, storageFailure: storageFailure);
    }
  }

  Future<void> sessionExpired() => endSession(expired: true);

  Future<void> endSession({
    bool expired = false,
    bool localOnly = false,
    bool storageFailure = false,
  }) async {
    final oldPersistence = persistence;
    final oldOffline = offline;
    persistence = null;
    offline = null;
    password.clear();
    email.clear();
    name.clear();
    if (mounted) {
      setState(() {
        repository = null;
        restoring = true;
        busy = true;
      });
    }
    try {
      if (expired) {
        if (oldOffline != null) {
          await oldOffline.close(logout: true);
        } else if (nativeLibrary) {
          await purgeInactive();
        }
      }
    } catch (_) {
      storageFailure = true;
    }
    try {
      await oldPersistence?.close();
    } catch (_) {
      storageFailure = true;
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          restoring = false;
          register = false;
          error = storageFailure
              ? 'Lokalni podaci možda nisu potpuno obrisani. Ponovo pokrenite aplikaciju pre sledeće prijave.'
              : expired
              ? 'Sesija je istekla. Prijavite se ponovo. Neposlate izmene čekaju isti nalog.'
              : localOnly
              ? 'Odjava na uređaju je završena. Server nije dostupan. Neposlate izmene čekaju isti nalog.'
              : null;
        });
      }
    }
  }

  @override
  void dispose() {
    client.close();
    email.dispose();
    password.dispose();
    name.dispose();
    offline?.close();
    persistence?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (repository != null) {
      return HedrionStudio(
        key: ValueKey(client.user?['id']),
        repository: repository,
        api: client,
        offline: offline,
        onLogout: logout,
        initialLocation: initialLocation,
      );
    }
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Hedrion · Prijava',
      theme: studioTheme(),
      home: StudioAuthBackdrop(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: restoring
              ? const Center(child: CircularProgressIndicator())
              : Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(30),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const Icon(
                                Icons.view_in_ar_rounded,
                                color: accent,
                                size: 48,
                              ),
                              const SizedBox(height: 16),
                              const Text(
                                'hedrion',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 32,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                register
                                    ? 'Otvori svoj 3D studio'
                                    : 'Dobro došao u svoj studio',
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: muted),
                              ),
                              const SizedBox(height: 30),
                              if (register) ...[
                                TextField(
                                  controller: name,
                                  decoration: const InputDecoration(
                                    labelText: 'Ime za prikaz',
                                  ),
                                ),
                                const SizedBox(height: 14),
                              ],
                              TextField(
                                controller: email,
                                keyboardType: TextInputType.emailAddress,
                                autofillHints: const [AutofillHints.email],
                                decoration: const InputDecoration(
                                  labelText: 'E-mail',
                                ),
                              ),
                              const SizedBox(height: 14),
                              TextField(
                                controller: password,
                                obscureText: true,
                                autofillHints: const [AutofillHints.password],
                                decoration: const InputDecoration(
                                  labelText: 'Lozinka',
                                ),
                                onSubmitted: (_) {
                                  if (!busy) {
                                    authenticate();
                                  }
                                },
                              ),
                              const SizedBox(height: 10),
                              if (error != null)
                                Text(
                                  error!,
                                  style: const TextStyle(
                                    color: Color(0xffffa49e),
                                  ),
                                ),
                              const SizedBox(height: 20),
                              FilledButton(
                                onPressed: busy ? null : authenticate,
                                child: Text(
                                  busy
                                      ? 'Sačekajte…'
                                      : register
                                      ? 'Registruj se'
                                      : 'Prijavi se',
                                ),
                              ),
                              TextButton(
                                onPressed: busy
                                    ? null
                                    : () =>
                                          setState(() => register = !register),
                                child: Text(
                                  register
                                      ? 'Već imam nalog'
                                      : 'Napravi novi nalog',
                                ),
                              ),
                              const SizedBox(height: 14),
                              const Text(
                                'Isti nalog, modeli i poslovi na telefonu i vebu. Generisanje zahteva internet.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: muted,
                                  fontSize: 11,
                                  height: 1.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}
