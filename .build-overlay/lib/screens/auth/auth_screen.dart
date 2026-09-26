import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/theme/nexora_theme.dart';
import '../../core/widgets/nexora_logo.dart';
import '../../services/auth_service.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _nameController = TextEditingController();
  final _authService = AuthService();

  bool _registering = false;
  bool _loading = false;
  bool _obscurePassword = true;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _loading = true);

    try {
      if (_registering) {
        final signedIn = await _authService.signUpWithEmail(
          email: _emailController.text,
          password: _passwordController.text,
          fullName: _nameController.text,
        );
        if (!mounted || signedIn) return;
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Confirme seu e-mail'),
            content: const Text(
              'Enviamos uma confirmação para seu e-mail. Depois de confirmar, '
              'volte ao Nexora para entrar.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Entendi'),
              ),
            ],
          ),
        );
        if (mounted) setState(() => _registering = false);
      } else {
        await _authService.signInWithEmail(
          email: _emailController.text,
          password: _passwordController.text,
        );
      }
    } on AuthException catch (error) {
      _showError(_translateAuthError(error.message));
    } catch (_) {
      _showError('Não foi possível concluir o acesso. Verifique sua conexão.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  String _translateAuthError(String message) {
    final normalized = message.toLowerCase();
    if (normalized.contains('invalid login credentials')) {
      return 'E-mail ou senha incorretos.';
    }
    if (normalized.contains('user not found')) {
      return 'Usuário não encontrado.';
    }
    if (normalized.contains('password')) {
      return 'A senha informada não atende aos requisitos.';
    }
    if (normalized.contains('rate limit')) {
      return 'Muitas tentativas. Aguarde um pouco e tente novamente.';
    }
    return message;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: Alignment.topCenter,
                  radius: 1.15,
                  colors: [
                    Color(0x332EEA82),
                    NexoraColors.background,
                    NexoraColors.background,
                  ],
                  stops: [0, .42, 1],
                ),
              ),
            ),
          ),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(22, 28, 22, 28),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Center(child: NexoraLogo(size: 96)),
                      const SizedBox(height: 16),
                      const Text(
                        'Nexora',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 34,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -1.2,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _registering
                            ? 'Crie seu perfil e comece a conversar.'
                            : 'Suas conversas, do seu jeito.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: NexoraColors.mutedText,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 28),
                      Container(
                        padding: const EdgeInsets.all(22),
                        decoration: BoxDecoration(
                          color: NexoraColors.surface,
                          borderRadius: BorderRadius.circular(28),
                          border: Border.all(color: NexoraColors.outline),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x66000000),
                              blurRadius: 30,
                              offset: Offset(0, 14),
                            ),
                          ],
                        ),
                        child: Form(
                          key: _formKey,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                _registering ? 'Nova conta' : 'Bem-vindo de volta',
                                style: const TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: -.4,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                _registering
                                    ? 'Use um e-mail válido para confirmar seu acesso.'
                                    : 'Entre com seu e-mail e sua senha.',
                                style: const TextStyle(
                                  color: NexoraColors.mutedText,
                                  fontSize: 13,
                                ),
                              ),
                              const SizedBox(height: 22),
                              if (_registering) ...[
                                TextFormField(
                                  controller: _nameController,
                                  textCapitalization: TextCapitalization.words,
                                  decoration: const InputDecoration(
                                    labelText: 'Seu nome',
                                    prefixIcon: Icon(Icons.person_outline_rounded),
                                  ),
                                  validator: (value) {
                                    if (!_registering) return null;
                                    return (value ?? '').trim().length < 3
                                        ? 'Informe seu nome.'
                                        : null;
                                  },
                                ),
                                const SizedBox(height: 14),
                              ],
                              TextFormField(
                                controller: _emailController,
                                keyboardType: TextInputType.emailAddress,
                                autofillHints: const [AutofillHints.email],
                                decoration: const InputDecoration(
                                  labelText: 'E-mail',
                                  prefixIcon: Icon(Icons.alternate_email_rounded),
                                ),
                                validator: (value) {
                                  final email = (value ?? '').trim();
                                  return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                                          .hasMatch(email)
                                      ? null
                                      : 'Informe um e-mail válido.';
                                },
                              ),
                              const SizedBox(height: 14),
                              TextFormField(
                                controller: _passwordController,
                                obscureText: _obscurePassword,
                                autofillHints: _registering
                                    ? const [AutofillHints.newPassword]
                                    : const [AutofillHints.password],
                                decoration: InputDecoration(
                                  labelText: 'Senha',
                                  prefixIcon:
                                      const Icon(Icons.lock_outline_rounded),
                                  suffixIcon: IconButton(
                                    tooltip: _obscurePassword
                                        ? 'Mostrar senha'
                                        : 'Ocultar senha',
                                    onPressed: () => setState(() =>
                                        _obscurePassword = !_obscurePassword),
                                    icon: Icon(
                                      _obscurePassword
                                          ? Icons.visibility_outlined
                                          : Icons.visibility_off_outlined,
                                    ),
                                  ),
                                ),
                                validator: (value) =>
                                    (value ?? '').length < 8
                                        ? 'Use pelo menos 8 caracteres.'
                                        : null,
                              ),
                              const SizedBox(height: 20),
                              FilledButton.icon(
                                onPressed: _loading ? null : _submit,
                                icon: _loading
                                    ? const SizedBox.square(
                                        dimension: 20,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : Icon(_registering
                                        ? Icons.person_add_alt_1_rounded
                                        : Icons.arrow_forward_rounded),
                                label: Text(_loading
                                    ? 'Aguarde...'
                                    : _registering
                                        ? 'Criar minha conta'
                                        : 'Entrar na Nexora'),
                              ),
                              const SizedBox(height: 10),
                              TextButton(
                                onPressed: _loading
                                    ? null
                                    : () => setState(
                                        () => _registering = !_registering),
                                child: Text(_registering
                                    ? 'Já tenho uma conta'
                                    : 'Ainda não tenho conta'),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.lock_rounded,
                            size: 15,
                            color: NexoraColors.primary,
                          ),
                          SizedBox(width: 7),
                          Flexible(
                            child: Text(
                              'Seu e-mail nunca é exibido para outras pessoas.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: NexoraColors.mutedText,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
