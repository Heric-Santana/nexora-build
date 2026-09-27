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
  final _searchFocus = FocusNode();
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
    _searchFocus.dispose();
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
    final searching = _searchController.text.trim().isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
          child: Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Contatos',
                      style: TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -.8,
                      ),
                    ),
                    SizedBox(height: 3),
                    Text(
                      'Encontre pessoas e inicie uma conversa.',
                      style: TextStyle(
                        color: NexoraColors.mutedText,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton.filledTonal(
                tooltip: 'Adicionar contato',
                onPressed: () {
                  _searchFocus.requestFocus();
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Digite o nome ou @usuário para adicionar.'),
                      duration: Duration(seconds: 2),
                    ),
                  );
                },
                icon: const Icon(Icons.person_add_alt_1_rounded),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          child: TextField(
            controller: _searchController,
            focusNode: _searchFocus,
            onChanged: (value) {
              setState(() {});
              _search(value);
            },
            decoration: InputDecoration(
              hintText: 'Nome ou @usuário',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: searching
                  ? IconButton(
                      tooltip: 'Limpar busca',
                      onPressed: () {
                        _searchController.clear();
                        _search('');
                        setState(() {});
                      },
                      icon: const Icon(Icons.close_rounded),
                    )
                  : null,
            ),
          ),
        ),
        if (searching)
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 10),
            child: Row(
              children: [
                Icon(
                  Icons.person_add_alt_1_rounded,
                  size: 16,
                  color: NexoraColors.primary,
                ),
                SizedBox(width: 7),
                Text(
                  'Toque em uma pessoa para adicioná-la',
                  style: TextStyle(
                    color: NexoraColors.mutedText,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        Expanded(
          child: FutureBuilder<List<UserProfile>>(
            future: _contacts,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: 5,
                  itemBuilder: (_, __) => Container(
                    height: 76,
                    margin: const EdgeInsets.only(bottom: 10),
                    decoration: BoxDecoration(
                      color: NexoraColors.surface,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: NexoraColors.outline),
                    ),
                  ),
                );
              }
              if (snapshot.hasError) {
                return const _ContactsMessage(
                  icon: Icons.cloud_off_outlined,
                  title: 'Não foi possível carregar',
                  message: 'Verifique sua conexão e tente novamente.',
                );
              }
              final contacts = snapshot.data ?? const <UserProfile>[];
              if (contacts.isEmpty) {
                return _ContactsMessage(
                  icon: searching
                      ? Icons.person_search_outlined
                      : Icons.people_outline_rounded,
                  title: searching
                      ? 'Nenhuma pessoa encontrada'
                      : 'Sua lista está vazia',
                  message: searching
                      ? 'Confira o nome ou o @usuário pesquisado.'
                      : 'Use a busca acima para adicionar seu primeiro contato.',
                );
              }
              return RefreshIndicator(
                onRefresh: () async {
                  setState(() {
                    _contacts = searching
                        ? _chatService.searchPeople(_searchController.text)
                        : _chatService.getContacts();
                  });
                  await _contacts;
                },
                child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 2, 16, 28),
                  itemCount: contacts.length,
                  itemBuilder: (context, index) {
                    final person = contacts[index];
                    final opening = _openingUserId == person.id;
                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      decoration: BoxDecoration(
                        color: NexoraColors.surface,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: NexoraColors.outline),
                      ),
                      child: ListTile(
                        minTileHeight: 76,
                        onTap:
                            _openingUserId == null ? () => _open(person) : null,
                        leading: ProfileAvatar(
                          name: person.displayName,
                          avatarUrl: person.avatarUrl,
                          radius: 24,
                        ),
                        title: Text(
                          person.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                        ),
                        subtitle: Text(
                          person.username == null
                              ? 'Contato Nexora'
                              : '@${person.username}',
                          style: const TextStyle(
                            color: NexoraColors.mutedText,
                            fontSize: 12,
                          ),
                        ),
                        trailing: opening
                            ? const SizedBox.square(
                                dimension: 22,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  color: const Color(0x1F2EEA82),
                                  borderRadius: BorderRadius.circular(13),
                                ),
                                child: Icon(
                                  searching
                                      ? Icons.person_add_alt_1_rounded
                                      : Icons.chat_bubble_outline_rounded,
                                  size: 20,
                                  color: NexoraColors.primary,
                                ),
                              ),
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

class _ContactsMessage extends StatelessWidget {
  const _ContactsMessage({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 74,
                height: 74,
                decoration: const BoxDecoration(
                  color: Color(0x1F2EEA82),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 34, color: NexoraColors.primary),
              ),
              const SizedBox(height: 18),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 7),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: NexoraColors.mutedText,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      );
}
