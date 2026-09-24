import 'package:flutter/material.dart';

import '../../core/theme/nexora_theme.dart';
import '../../services/auth_service.dart';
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

  @override
  void initState() {
    super.initState();
    _profile = widget.profile;
  }

  Future<void> _editProfile() async {
    final nameController = TextEditingController(text: _profile.fullName);
    final usernameController = TextEditingController(text: _profile.username);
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
      return;
    }

    try {
      final updated = await _authService.updateMyProfile(
        fullName: nameController.text,
        username: usernameController.text,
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
        const ListTile(
          leading: Icon(Icons.notifications_outlined),
          title: Text('Notificações'),
          subtitle: Text('Configuração será adicionada na próxima versão.'),
        ),
        const ListTile(
          leading: Icon(Icons.info_outline),
          title: Text('Versão'),
          subtitle: Text('Nexora 0.1.0 MVP'),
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
