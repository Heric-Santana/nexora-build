import 'dart:async';

import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/theme/nexora_theme.dart';
import 'core/widgets/nexora_logo.dart';
import 'screens/auth/auth_screen.dart';
import 'screens/auth/pending_approval_screen.dart';
import 'screens/home/home_screen.dart';
import 'services/auth_service.dart';
import 'services/notification_service.dart';

class NexoraApp extends StatelessWidget {
  const NexoraApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Nexora',
      debugShowCheckedModeBanner: false,
      theme: NexoraTheme.dark,
      home: const SessionGate(),
    );
  }
}

class NexoraConfigurationRequiredApp extends StatelessWidget {
  const NexoraConfigurationRequiredApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Nexora',
      debugShowCheckedModeBanner: false,
      theme: NexoraTheme.dark,
      home: const Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  NexoraLogo(size: 112),
                  SizedBox(height: 28),
                  Text(
                    'Configuração necessária',
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
                    textAlign: TextAlign.center,
                  ),
                  SizedBox(height: 12),
                  Text(
                    'Inicie o aplicativo informando SUPABASE_URL e '
                    'SUPABASE_PUBLISHABLE_KEY com --dart-define. Consulte o '
                    'arquivo README.md do projeto.',
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class SessionGate extends StatefulWidget {
  const SessionGate({super.key});

  @override
  State<SessionGate> createState() => _SessionGateState();
}

class _SessionGateState extends State<SessionGate> {
  late Session? _session;
  late final StreamSubscription<AuthState> _subscription;

  @override
  void initState() {
    super.initState();
    final auth = Supabase.instance.client.auth;
    _session = auth.currentSession;
    if (_session != null) {
      unawaited(NotificationService.instance.syncForSignedInUser(
        requestPermission: true,
      ));
    }
    _subscription = auth.onAuthStateChange.listen((state) {
      if (!mounted) return;
      if (state.session == null) {
        unawaited(NotificationService.instance.clearLocalRegistration());
      } else {
        unawaited(NotificationService.instance.syncForSignedInUser(
          requestPermission: true,
        ));
      }
      setState(() => _session = state.session);
    });
  }

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_session == null) return const AuthScreen();
    return const AppLockGate(child: ProfileGate());
  }
}

class AppLockGate extends StatefulWidget {
  const AppLockGate({super.key, required this.child});
  final Widget child;

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate>
    with WidgetsBindingObserver {
  bool _locked = false;
  bool _checking = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _unlock();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) setState(() => _locked = true);
    if (state == AppLifecycleState.resumed) _unlock();
  }

  Future<void> _unlock() async {
    final prefs = await SharedPreferences.getInstance();
    final enabled = prefs.getBool('biometric_lock') ?? false;
    if (!enabled) {
      if (mounted) setState(() { _checking = false; _locked = false; });
      return;
    }
    if (mounted) setState(() { _checking = true; _locked = true; });
    final allowed = await LocalAuthentication().authenticate(
      localizedReason: 'Desbloqueie a Nexora',
    );
    if (mounted) setState(() { _checking = false; _locked = !allowed; });
  }

  @override
  Widget build(BuildContext context) {
    if (!_locked && !_checking) return widget.child;
    return Scaffold(
      body: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const NexoraLogo(size: 86),
          const SizedBox(height: 18),
          Text(_checking ? 'Verificando…' : 'Nexora bloqueada'),
          if (!_checking) ...[
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: _unlock,
              icon: const Icon(Icons.fingerprint),
              label: const Text('Desbloquear'),
            ),
          ],
        ]),
      ),
    );
  }
}

class ProfileGate extends StatefulWidget {
  const ProfileGate({super.key});

  @override
  State<ProfileGate> createState() => _ProfileGateState();
}

class _ProfileGateState extends State<ProfileGate> {
  final _authService = AuthService();
  late Future<UserProfile> _profileFuture;

  @override
  void initState() {
    super.initState();
    _profileFuture = _authService.ensureMyProfile();
  }

  void _refresh() {
    setState(() => _profileFuture = _authService.ensureMyProfile());
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<UserProfile>(
      future: _profileFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        if (snapshot.hasError) {
          return Scaffold(
            body: SafeArea(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.cloud_off_outlined, size: 48),
                      const SizedBox(height: 16),
                      const Text(
                        'Não foi possível carregar seu perfil.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        snapshot.error.toString(),
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: NexoraColors.mutedText),
                      ),
                      const SizedBox(height: 20),
                      FilledButton(
                        onPressed: _refresh,
                        child: const Text('Tentar novamente'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }

        final profile = snapshot.requireData;
        if (!profile.isActive) {
          return PendingApprovalScreen(onRefresh: _refresh);
        }
        return HomeScreen(profile: profile);
      },
    );
  }
}
