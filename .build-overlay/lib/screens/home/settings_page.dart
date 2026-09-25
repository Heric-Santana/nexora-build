import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/theme/nexora_theme.dart';
import '../../services/auth_service.dart';
import '../../services/notification_service.dart';
import '../../widgets/profile_avatar.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.profile});

  final UserProfile profile;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _authService = AuthService();
  late UserProfile _profile;
  bool _signingOut = false;
  bool _biometricLock = false;
  bool _notifications = true;

  @override
  void initState() {
    super.initState();
    _profile = widget.profile;
    _loadPreferences();
  }

  Future<void> _loadPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _biometricLock = prefs.getBool('biometric_lock') ?? false;
      _notifications = prefs.getBool('notifications') ?? true;
    });
  }

  Future<void> _setBiometric(bool value) async {
    if (value) {
      final auth = LocalAuthentication();
      final supported = await auth.isDeviceSupported();
      if (!supported || !mounted) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Biometria não disponível neste aparelho.')));
        return;
      }
      final allowed = await auth.authenticate(localizedReason: 'Ativar o bloqueio da Nexora');
      if (!allowed) return;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('biometric_lock', value);
    if (mounted) setState(() => _biometricLock = value);
  }

  Future<void> _setNotifications(bool value) async {
    try {
      final enabled = value
          ? await NotificationService.instance
              .syncForSignedInUser(requestPermission: true)
          : true;
      if (value && !enabled) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Permita notificações nas configurações do aparelho.'),
          ));
        }
        return;
      }
      if (!value) {
        await NotificationService.instance.disableForCurrentDevice();
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('notifications', value);
      if (mounted) setState(() => _notifications = value);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Não foi possível atualizar as notificações.'),
        ));
      }
    }
  }

  Future<void> _editProfile() async {
    final nameController = TextEditingController(text: _profile.fullName);
    final usernameController = TextEditingController(text: _profile.username);
    final aboutController = TextEditingController(text: _profile.about);
    final formKey = GlobalKey<FormState>();

    final save = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Editar perfil'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: nameController,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Nome'),
                validator: (value) => (value ?? '').trim().length < 3
                    ? 'Informe seu nome.'
                    : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: aboutController,
                maxLength: 140,
                decoration: const InputDecoration(labelText: 'Recado'),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: usernameController,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: 'Nome de usuário',
                  prefixText: '@',
                ),
                validator: (value) {
                  final username = (value ?? '').trim();
                  if (!RegExp(r'^[a-zA-Z0-9_]{3,24}$').hasMatch(username)) {
                    return 'Use 3 a 24 letras, números ou _.';
                  }
                  return null;
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.pop(context, true);
              }
            },
            child: const Text('Salvar'),
          ),
        ],
      ),
    );

    if (save != true) {
      nameController.dispose();
      usernameController.dispose();
      aboutController.dispose();
      return;
    }

    try {
      final updated = await _authService.updateMyProfile(
        fullName: nameController.text,
        username: usernameController.text,
        about: aboutController.text,
      );
      if (mounted) {
        setState(() => _profile = updated);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Perfil atualizado.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Não foi possível salvar. O usuário pode já existir.'),
          ),
        );
      }
    } finally {
      nameController.dispose();
      usernameController.dispose();
      aboutController.dispose();
    }
  }

  Future<void> _signOut() async {
    setState(() => _signingOut = true);
    try {
      await _authService.signOut();
    } finally {
      if (mounted) setState(() => _signingOut = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = _authService.currentUser;
    final identity = user?.email ?? user?.phone ?? 'Conta Nexora';

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 28),
      children: [
        const Text(
          'Configurações',
          style: TextStyle(fontSize: 29, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 22),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                ProfileAvatar(
                  name: _profile.displayName,
                  avatarUrl: _profile.avatarUrl,
                  radius: 31,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _profile.displayName,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        _profile.username == null
                            ? identity
                            : '@${_profile.username}',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: NexoraColors.mutedText),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Editar perfil',
                  onPressed: _editProfile,
                  icon: const Icon(Icons.edit_outlined),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),
        const ListTile(
          leading: Icon(Icons.shield_outlined, color: NexoraColors.primary),
          title: Text('Conta privada'),
          subtitle: Text('Seu acesso foi aprovado no Nexora.'),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.notifications_outlined),
          title: const Text('Notificações'),
          subtitle: const Text('Alertas e contador de mensagens não lidas.'),
          value: _notifications,
          onChanged: _setNotifications,
        ),
        SwitchListTile(
          secondary: const Icon(Icons.fingerprint),
          title: const Text('Bloqueio biométrico'),
          subtitle: const Text('Protege a abertura do aplicativo.'),
          value: _biometricLock,
          onChanged: _setBiometric,
        ),
        SwitchListTile(
          secondary: const Icon(Icons.visibility_outlined),
          title: const Text('Mostrar última conexão'),
          value: _profile.showLastSeen,
          onChanged: (value) async {
            final updated = await _authService.updateMyProfile(
              fullName: _profile.fullName ?? _profile.displayName,
              username: _profile.username ?? 'usuario_${_profile.id.substring(0, 6)}',
              about: _profile.about,
              showLastSeen: value,
            );
            if (mounted) setState(() => _profile = updated);
          },
        ),
        const ListTile(
          leading: Icon(Icons.info_outline),
          title: Text('Versão'),
          subtitle: Text('Nexora 0.4.0'),
        ),
        const SizedBox(height: 18),
        OutlinedButton.icon(
          onPressed: _signingOut ? null : _signOut,
          icon: const Icon(Icons.logout),
          label: Text(_signingOut ? 'Saindo...' : 'Sair da conta'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(52),
            foregroundColor: NexoraColors.danger,
          ),
        ),
      ],
    );
  }
}
