import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/nexora_theme.dart';
import '../../models/profile.dart';
import '../../services/chat_service.dart';
import '../../widgets/profile_avatar.dart';
import 'chat_screen.dart';

class NewChatScreen extends StatefulWidget {
  const NewChatScreen({super.key});

  @override
  State<NewChatScreen> createState() => _NewChatScreenState();
}

class _NewChatScreenState extends State<NewChatScreen> {
  final _searchController = TextEditingController();
  final _chatService = ChatService();
  final _groupNameController = TextEditingController();
  late Future<List<UserProfile>> _results;
  Timer? _debounce;
  String? _openingUserId;
  bool _groupMode = false;
  bool _creatingGroup = false;
  final Set<String> _selected = {};

  @override
  void initState() {
    super.initState();
    _results = _chatService.getContacts();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    _groupNameController.dispose();
    super.dispose();
  }

  void _search(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 320), () {
      if (!mounted) return;
      setState(() {
        _results = value.trim().isEmpty
            ? _chatService.getContacts()
            : _chatService.searchPeople(value);
      });
    });
  }

  Future<void> _openChat(UserProfile person) async {
    if (_groupMode) {
      setState(() {
        if (!_selected.add(person.id)) _selected.remove(person.id);
      });
      return;
    }
    setState(() => _openingUserId = person.id);
    try {
      if (_searchController.text.trim().isNotEmpty) {
        await _chatService.addContact(person.id);
      }
      final conversationId =
          await _chatService.startDirectConversation(person.id);
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => ChatScreen(
            conversationId: conversationId,
            title: person.displayName,
            avatarUrl: person.avatarUrl,
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Não foi possível iniciar a conversa.')),
      );
    } finally {
      if (mounted) setState(() => _openingUserId = null);
    }
  }

  Future<void> _createGroup() async {
    final title = _groupNameController.text.trim();
    if (title.length < 3 || _selected.isEmpty || _creatingGroup) return;
    setState(() => _creatingGroup = true);
    try {
      final id = await _chatService.createGroup(
        title: title,
        memberIds: _selected.toList(growable: false),
      );
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => ChatScreen(
            conversationId: id,
            title: title,
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Não foi possível criar o grupo.')),
        );
      }
    } finally {
      if (mounted) setState(() => _creatingGroup = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_groupMode ? 'Novo grupo' : 'Nova conversa'),
        actions: [
          TextButton(
            onPressed: () => setState(() {
              _groupMode = !_groupMode;
              _selected.clear();
            }),
            child: Text(_groupMode ? 'Cancelar' : 'Criar grupo'),
          ),
        ],
      ),
      body: Column(
        children: [
          if (_groupMode)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: TextField(
                controller: _groupNameController,
                maxLength: 80,
                decoration: const InputDecoration(
                  hintText: 'Nome do grupo',
                  prefixIcon: Icon(Icons.groups_outlined),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: TextField(
              controller: _searchController,
              autofocus: true,
              onChanged: _search,
              decoration: const InputDecoration(
                hintText: 'Buscar por nome ou usuário',
                prefixIcon: Icon(Icons.search),
              ),
            ),
          ),
          Expanded(
            child: FutureBuilder<List<UserProfile>>(
              future: _results,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return const _PeopleMessage(
                    icon: Icons.cloud_off_outlined,
                    message: 'Não foi possível carregar os contatos.',
                  );
                }
                final people = snapshot.data ?? const <UserProfile>[];
                if (people.isEmpty) {
                  return const _PeopleMessage(
                    icon: Icons.person_search_outlined,
                    message: 'Nenhuma pessoa encontrada.',
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                  itemCount: people.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final person = people[index];
                    final opening = _openingUserId == person.id;
                    final selected = _selected.contains(person.id);
                    return ListTile(
                      onTap: _openingUserId == null
                          ? () => _openChat(person)
                          : null,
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
                      trailing: _groupMode
                          ? Checkbox(
                              value: selected,
                              onChanged: (_) => _openChat(person),
                            )
                          : opening
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(
                              Icons.chat_bubble_outline,
                              color: NexoraColors.primary,
                            ),
                    );
                  },
                );
              },
            ),
          ),
          if (_groupMode)
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: FilledButton.icon(
                  onPressed: _creatingGroup ? null : _createGroup,
                  icon: _creatingGroup
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.group_add_outlined),
                  label: Text('Criar grupo (${_selected.length})'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PeopleMessage extends StatelessWidget {
  const _PeopleMessage({required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 46, color: NexoraColors.mutedText),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: NexoraColors.mutedText),
            ),
          ],
        ),
      ),
    );
  }
}
