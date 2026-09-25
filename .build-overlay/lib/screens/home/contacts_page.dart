import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/nexora_theme.dart';
import '../../models/profile.dart';
import '../../services/chat_service.dart';
import '../../widgets/profile_avatar.dart';
import '../chat/chat_screen.dart';

class ContactsPage extends StatefulWidget {
  const ContactsPage({super.key});

  @override
  State<ContactsPage> createState() => _ContactsPageState();
}

class _ContactsPageState extends State<ContactsPage> {
  final _chatService = ChatService();
  final _searchController = TextEditingController();
  late Future<List<UserProfile>> _contacts;
  Timer? _debounce;
  String? _openingUserId;

  @override
  void initState() {
    super.initState();
    _contacts = _chatService.getContacts();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _search(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      setState(() {
        _contacts = value.trim().isEmpty
            ? _chatService.getContacts()
            : _chatService.searchPeople(value);
      });
    });
  }

  Future<void> _open(UserProfile person) async {
    setState(() => _openingUserId = person.id);
    try {
      if (_searchController.text.trim().isNotEmpty) {
        await _chatService.addContact(person.id);
      }
      final conversationId =
          await _chatService.startDirectConversation(person.id);
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ChatScreen(
            conversationId: conversationId,
            title: person.displayName,
            avatarUrl: person.avatarUrl,
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Não foi possível abrir a conversa.')),
        );
      }
    } finally {
      if (mounted) setState(() => _openingUserId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(18, 18, 18, 12),
          child: Text(
            'Contatos',
            style: TextStyle(fontSize: 29, fontWeight: FontWeight.w900),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: TextField(
            controller: _searchController,
            onChanged: _search,
            decoration: const InputDecoration(
              hintText: 'Buscar por nome ou usuário',
              prefixIcon: Icon(Icons.person_search_outlined),
            ),
          ),
        ),
        Expanded(
          child: FutureBuilder<List<UserProfile>>(
            future: _contacts,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return const Center(
                  child: Text('Não foi possível carregar os contatos.'),
                );
              }
              final contacts = snapshot.data ?? const <UserProfile>[];
              if (contacts.isEmpty) {
                return const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'Nenhum contato adicionado. Busque pelo nome ou '
                      '@usuário para adicionar alguém.',
                      style: TextStyle(color: NexoraColors.mutedText),
                    ),
                  ),
                );
              }
              return RefreshIndicator(
                onRefresh: () async {
                  setState(() {
                    _contacts = _searchController.text.trim().isEmpty
                        ? _chatService.getContacts()
                        : _chatService.searchPeople(_searchController.text);
                  });
                  await _contacts;
                },
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(10, 4, 10, 24),
                  itemCount: contacts.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final person = contacts[index];
                    final opening = _openingUserId == person.id;
                    return ListTile(
                      onTap: _openingUserId == null ? () => _open(person) : null,
                      leading: ProfileAvatar(
                        name: person.displayName,
                        avatarUrl: person.avatarUrl,
                      ),
                      title: Text(
                        person.displayName,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: person.username == null
                          ? null
                          : Text('@${person.username}'),
                      trailing: opening
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Icon(
                              _searchController.text.trim().isEmpty
                                  ? Icons.chat_bubble_outline
                                  : Icons.person_add_alt_1,
                              color: NexoraColors.primary,
                            ),
                    );
                  },
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
