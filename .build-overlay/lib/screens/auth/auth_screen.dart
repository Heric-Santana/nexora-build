import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/theme/nexora_theme.dart';
import '../../core/utils/phone_utils.dart';
import '../../core/widgets/nexora_logo.dart';
import '../../services/auth_service.dart';
import 'otp_screen.dart';

enum AuthMethod { phone, email }

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _phoneController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _nameController = TextEditingController();
  final _authService = AuthService();

  AuthMethod _method = AuthMethod.email;
  bool _registering = false;
  bool _loading = false;
  bool _obscurePassword = true;

  @override
  void dispose() {
    _phoneController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _loading = true);

    try {
      if (_method == AuthMethod.phone) {
        final phone = normalizeBrazilianPhone(_phoneController.text);
        await _authService.sendPhoneOtp(
          phone: phone,
          shouldCreateUser: _registering,
          fullName: _registering ? _nameController.text : null,
        );
        if (!mounted) return;
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => OtpScreen(phone: phone),
          ),
        );
      } else if (_registering) {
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
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Align(
                      alignment: Alignment.center,
                      child: NexoraLogo(size: 104),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _registering
                          ? 'Solicite seu acesso privado'
                          : 'Conecte-se de verdade',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: NexoraColors.mutedText),
                    ),
                    const SizedBox(height: 30),
                    SegmentedButton<AuthMethod>(
                      segments: const [
                        ButtonSegment(
                          value: AuthMethod.phone,
                          icon: Icon(Icons.phone_outlined),
                          label: Text('Telefone'),
                          enabled: false,
                        ),
                        ButtonSegment(
                          value: AuthMethod.email,
                          icon: Icon(Icons.mail_outline),
                          label: Text('E-mail'),
                        ),
                      ],
                      selected: {_method},
                      showSelectedIcon: false,
                      onSelectionChanged: _loading
                          ? null
                          : (selection) {
                              setState(() => _method = selection.first);
                            },
                    ),
                    const SizedBox(height: 20),
                    if (_registering) ...[
                      TextFormField(
                        controller: _nameController,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(
                          labelText: 'Seu nome',
                          prefixIcon: Icon(Icons.person_outline),
                        ),
                        validator: (value) {
                          if (!_registering) return null;
                          if ((value ?? '').trim().length < 3) {
                            return 'Informe seu nome.';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 14),
                    ],
                    if (_method == AuthMethod.phone)
                      TextFormField(
                        controller: _phoneController,
                        keyboardType: TextInputType.phone,
                        autofillHints: const [AutofillHints.telephoneNumber],
                        decoration: const InputDecoration(
                          labelText: 'Número de telefone',
                          hintText: '+55 69 99999-9999',
                          prefixIcon: Icon(Icons.smartphone_outlined),
                        ),
                        validator: (value) {
                          if (!isValidBrazilianPhone(value ?? '')) {
                            return 'Informe DDD e número válidos.';
                          }
                          return null;
                        },
                      )
                    else ...[
                      TextFormField(
                        controller: _emailController,
                        keyboardType: TextInputType.emailAddress,
                        autofillHints: const [AutofillHints.email],
                        decoration: const InputDecoration(
                          labelText: 'E-mail',
                          prefixIcon: Icon(Icons.mail_outline),
                        ),
                        validator: (value) {
                          final email = (value ?? '').trim();
                          if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                              .hasMatch(email)) {
                            return 'Informe um e-mail válido.';
                          }
                          return null;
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
                          prefixIcon: const Icon(Icons.lock_outline),
                          suffixIcon: IconButton(
                            onPressed: () => setState(
                              () => _obscurePassword = !_obscurePassword,
                            ),
                            icon: Icon(
                              _obscurePassword
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                          ),
                        ),
                        validator: (value) {
                          if ((value ?? '').length < 8) {
                            return 'Use pelo menos 8 caracteres.';
                          }
                          return null;
                        },
                      ),
                    ],
                    const SizedBox(height: 20),
                    FilledButton.icon(
                      onPressed: _loading ? null : _submit,
                      icon: _loading
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Icon(
                              _method == AuthMethod.phone
                                  ? Icons.arrow_forward
                                  : Icons.login,
                            ),
                      label: Text(
                        _loading
                            ? 'Aguarde...'
                            : _method == AuthMethod.phone
                                ? 'Receber código'
                                : _registering
                                    ? 'Criar conta'
                                    : 'Entrar',
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextButton(
                      onPressed: _loading
                          ? null
                          : () => setState(() {
                                _registering = !_registering;
                              }),
                      child: Text(
                        _registering
                            ? 'Já tenho uma conta'
                            : 'Criar uma conta',
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.shield_outlined,
                          size: 18,
                          color: NexoraColors.primary,
                        ),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'O Nexora está em fase privada. O acesso por '
                            'telefone será ativado após a configuração do SMS.',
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
      ),
    );
  }
}
