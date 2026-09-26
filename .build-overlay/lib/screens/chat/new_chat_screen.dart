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
          TextButton.icon(
            onPressed: () => setState(() {
              _groupMode = !_groupMode;
              _selected.clear();
            }),
            icon: Icon(_groupMode ? Icons.close_rounded : Icons.groups_rounded),
            label: Text(_groupMode ? 'Cancelar' : 'Grupo'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 14),
            child: Text(
              _groupMode
                  ? 'Escolha participantes e dê um nome ao grupo.'
                  : 'Encontre alguém pelo nome ou @usuário.',
              style: const TextStyle(
                color: NexoraColors.mutedText,
                fontSize: 13,
              ),
            ),
          ),
          if (_groupMode)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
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
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            child: TextField(
              controller: _searchController,
              autofocus: true,
              onChanged: _search,
              decoration: const InputDecoration(
                hintText: 'Nome ou @usuário',
                prefixIcon: Icon(Icons.search_rounded),
              ),
            ),
          ),
          if (_groupMode && _selected.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
              child: Text(
                '${_selected.length} participante${_selected.length == 1 ? '' : 's'} selecionado${_selected.length == 1 ? '' : 's'}',
                style: const TextStyle(
                  color: NexoraColors.primary,
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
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
                    title: 'Não foi possível carregar',
                    message: 'Verifique sua conexão e tente novamente.',
                  );
                }
                final people = snapshot.data ?? const <UserProfile>[];
                if (people.isEmpty) {
                  return const _PeopleMessage(
                    icon: Icons.person_search_outlined,
                    title: 'Nenhuma pessoa encontrada',
                    message: 'Tente outro nome ou @usuário.',
                  );
                }
                return ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 2, 16, 24),
                  itemCount: people.length,
                  itemBuilder: (context, index) {
                    final person = people[index];
                    final opening = _openingUserId == person.id;
                    final selected = _selected.contains(person.id);
                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      decoration: BoxDecoration(
                        color: selected
                            ? const Color(0x1F2EEA82)
                            : NexoraColors.surface,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: selected
                              ? const Color(0x662EEA82)
                              : NexoraColors.outline,
                        ),
                      ),
                      child: ListTile(
                        minTileHeight: 76,
                        onTap: _openingUserId == null
                            ? () => _openChat(person)
                            : null,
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
                              ? 'Pessoa na Nexora'
                              : '@${person.username}',
                          style: const TextStyle(
                            color: NexoraColors.mutedText,
                            fontSize: 12,
                          ),
                        ),
                        trailing: _groupMode
                            ? AnimatedContainer(
                                duration: const Duration(milliseconds: 180),
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  color: selected
                                      ? NexoraColors.primary
                                      : NexoraColors.surfaceHigh,
                                  shape: BoxShape.circle,
                                  border:
                                      Border.all(color: NexoraColors.outline),
                                ),
                                child: Icon(
                                  selected
                                      ? Icons.check_rounded
                                      : Icons.add_rounded,
                                  color: selected
                                      ? const Color(0xFF032312)
                                      : NexoraColors.mutedText,
                                ),
                              )
                            : opening
                                ? const SizedBox.square(
                                    dimension: 22,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(
                                    Icons.arrow_forward_rounded,
                                    color: NexoraColors.primary,
                                  ),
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
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                decoration: const BoxDecoration(
                  color: NexoraColors.background,
                  border: Border(
                    top: BorderSide(color: NexoraColors.outline),
                  ),
                ),
                child: FilledButton.icon(
                  onPressed: _creatingGroup ? null : _createGroup,
                  icon: _creatingGroup
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.group_add_rounded),
                  label: Text('Criar grupo (${_selected.length})'),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PeopleMessage extends StatelessWidget {
  const _PeopleMessage({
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
          padding: const EdgeInsets.all(30),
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
