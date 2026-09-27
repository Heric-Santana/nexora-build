import 'dart:async';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/nexora_theme.dart';
import '../../models/message.dart';
import '../../models/profile.dart';
import '../../services/chat_service.dart';
import '../../widgets/message_attachments.dart';
import '../../widgets/profile_avatar.dart';

class ConversationInfoScreen extends StatefulWidget {
  const ConversationInfoScreen({
    super.key,
    required this.conversationId,
    required this.fallbackTitle,
    this.fallbackAvatarUrl,
  });

  final String conversationId;
  final String fallbackTitle;
  final String? fallbackAvatarUrl;

  @override
  State<ConversationInfoScreen> createState() => _ConversationInfoScreenState();
}

class _ConversationInfoScreenState extends State<ConversationInfoScreen> {
  final _service = ChatService();
  late Future<Map<String, dynamic>> _details;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() => _details = _service.getConversationDetails(widget.conversationId);

  String _name(Map<String, dynamic> member) {
    final fullName = (member['full_name'] as String?)?.trim();
    final username = (member['username'] as String?)?.trim();
    if (fullName?.isNotEmpty == true) return fullName!;
    if (username?.isNotEmpty == true) return '@$username';
    return 'Integrante';
  }

  void _error(String message) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _execute(Future<void> Function() action, String error) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) setState(_reload);
    } catch (_) {
      _error(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editAlias(String id, String original, String? alias) async {
    final input = TextEditingController(text: alias ?? '');
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Editar nome para mim'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Esse nome é privado e só aparece no seu Nexora.'),
          const SizedBox(height: 14),
          TextField(
            controller: input,
            autofocus: true,
            maxLength: 80,
            decoration: InputDecoration(labelText: 'Nome', hintText: original),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, input.text), child: const Text('Salvar')),
        ],
      ),
    );
    input.dispose();
    if (value != null) {
      await _execute(
        () => _service.updateContactAlias(contactId: id, alias: value),
        'Não foi possível atualizar o nome.',
      );
    }
  }

  Future<void> _editGroup(Map<String, dynamic> group) async {
    final title = TextEditingController(text: group['title'] as String?);
    final description = TextEditingController(text: group['description'] as String?);
    final value = await showDialog<List<String>>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Editar grupo'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: title,
              maxLength: 80,
              decoration: const InputDecoration(labelText: 'Nome do grupo'),
            ),
            TextField(
              controller: description,
              maxLength: 500,
              minLines: 3,
              maxLines: 6,
              decoration: const InputDecoration(labelText: 'Descrição'),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
          FilledButton(
            onPressed: () => Navigator.pop(context, [title.text, description.text]),
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
    title.dispose();
    description.dispose();
    if (value == null || value.first.trim().length < 3) return;
    await _execute(
      () => _service.updateGroupInfo(
        conversationId: widget.conversationId,
        title: value.first,
        description: value.last,
        avatarUrl: group['avatar_url'] as String?,
      ),
      'Não foi possível editar o grupo.',
    );
  }

  Future<void> _groupPhoto(Map<String, dynamic> group) async {
    final image = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      imageQuality: 82,
      maxWidth: 1280,
    );
    if (image == null) return;
    await _execute(() async {
      final url = await _service.uploadGroupAvatar(
        conversationId: widget.conversationId,
        bytes: await image.readAsBytes(),
        mimeType: image.mimeType ?? 'image/jpeg',
      );
      await _service.updateGroupInfo(
        conversationId: widget.conversationId,
        title: group['title'] as String? ?? widget.fallbackTitle,
        description: group['description'] as String? ?? '',
        avatarUrl: url,
      );
    }, 'Não foi possível atualizar a foto.');
  }

  Future<void> _addMembers(List<Map<String, dynamic>> members) async {
    final ids = await showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _MemberPicker(
        service: _service,
        existing: members.map((e) => e['user_id'] as String).toSet(),
      ),
    );
    if (ids == null || ids.isEmpty) return;
    await _execute(
      () async {
        await _service.addGroupMembers(widget.conversationId, ids);
      },
      'Não foi possível adicionar os integrantes.',
    );
  }

  Future<void> _manageMember(Map<String, dynamic> member, String myRole) async {
    final role = member['role'] as String? ?? 'member';
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Wrap(children: [
          ListTile(title: Text(_name(member)), subtitle: const Text('Gerenciar integrante')),
          if (myRole == 'owner')
            ListTile(
              leading: const Icon(Icons.admin_panel_settings_outlined),
              title: Text(role == 'admin' ? 'Remover administração' : 'Tornar administrador'),
              onTap: () => Navigator.pop(context, 'admin'),
            ),
          if (myRole == 'owner' || (myRole == 'admin' && role == 'member'))
            ListTile(
              leading: const Icon(Icons.person_remove_outlined, color: NexoraColors.danger),
              title: const Text('Remover do grupo'),
              onTap: () => Navigator.pop(context, 'remove'),
            ),
        ]),
      ),
    );
    if (action == 'admin') {
      await _execute(
        () => _service.setGroupMemberAdmin(
          widget.conversationId,
          member['user_id'] as String,
          role != 'admin',
        ),
        'Não foi possível alterar a administração.',
      );
    } else if (action == 'remove') {
      await _execute(
        () => _service.removeGroupMember(widget.conversationId, member['user_id'] as String),
        'Não foi possível remover o integrante.',
      );
    }
  }

  Future<void> _leave() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sair do grupo?'),
        content: const Text('Você deixará de receber mensagens e chamadas deste grupo.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Sair')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _service.leaveGroup(widget.conversationId);
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      _error('Não foi possível sair do grupo.');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Informações')),
        body: FutureBuilder<Map<String, dynamic>>(
          future: _details,
          builder: (context, snapshot) {
            if (!snapshot.hasData && !snapshot.hasError) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return Center(
                child: FilledButton(
                  onPressed: () => setState(_reload),
                  child: const Text('Tentar novamente'),
                ),
              );
            }
            final data = snapshot.requireData;
            final group = data['conversation'] as Map<String, dynamic>;
            final members = (data['members'] as List).cast<Map<String, dynamic>>();
            return group['kind'] == 'group'
                ? _group(data, group, members)
                : _direct(data, members);
          },
        ),
      );

  Widget _direct(Map<String, dynamic> data, List<Map<String, dynamic>> members) {
    final id = data['contact_id'] as String?;
    Map<String, dynamic>? contact;
    for (final member in members) {
      if (member['user_id'] == id) contact = member;
    }
    final original = contact == null ? widget.fallbackTitle : _name(contact);
    final alias = (data['alias'] as String?)?.trim();
    final display = alias?.isNotEmpty == true ? alias! : original;
    final username = contact?['username'] as String?;
    final about = contact?['about'] as String?;
    return ListView(padding: const EdgeInsets.all(24), children: [
      Center(
        child: ProfileAvatar(
          name: display,
          avatarUrl: contact?['avatar_url'] as String? ?? widget.fallbackAvatarUrl,
          radius: 54,
        ),
      ),
      const SizedBox(height: 16),
      Text(display, textAlign: TextAlign.center, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
      if (alias?.isNotEmpty == true && alias != original)
        Text(original, textAlign: TextAlign.center, style: const TextStyle(color: NexoraColors.mutedText)),
      if (username?.isNotEmpty == true)
        Text('@$username', textAlign: TextAlign.center, style: const TextStyle(color: NexoraColors.primary)),
      const SizedBox(height: 22),
      FilledButton.icon(
        onPressed: id == null ? null : () => _editAlias(id, original, alias),
        icon: const Icon(Icons.edit_outlined),
        label: const Text('Editar nome para mim'),
      ),
      if (about?.isNotEmpty == true)
        Padding(
          padding: const EdgeInsets.only(top: 18),
          child: Card(child: ListTile(leading: const Icon(Icons.info_outline), title: const Text('Sobre'), subtitle: Text(about!))),
        ),
    ]);
  }

  Widget _group(
    Map<String, dynamic> data,
    Map<String, dynamic> group,
    List<Map<String, dynamic>> members,
  ) {
    final myId = data['current_user_id'] as String;
    final me = members.firstWhere(
      (e) => e['user_id'] == myId,
      orElse: () => <String, dynamic>{},
    );
    final myRole = me['role'] as String? ?? 'member';
    final admin = myRole == 'owner' || myRole == 'admin';
    final title = group['title'] as String? ?? widget.fallbackTitle;
    final avatar = group['avatar_url'] as String? ?? widget.fallbackAvatarUrl;
    return DefaultTabController(
      length: 2,
      child: Column(children: [
        const TabBar(tabs: [
          Tab(icon: Icon(Icons.groups_outlined), text: 'Grupo'),
          Tab(icon: Icon(Icons.perm_media_outlined), text: 'Mídia'),
        ]),
        Expanded(
          child: TabBarView(children: [
            ListView(padding: const EdgeInsets.only(bottom: 30), children: [
              Padding(
                padding: const EdgeInsets.all(24),
                child: Column(children: [
                  Stack(children: [
                    ProfileAvatar(name: title, avatarUrl: avatar, radius: 54),
                    if (admin)
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: IconButton.filled(
                          tooltip: 'Alterar foto do grupo',
                          onPressed: _busy ? null : () => _groupPhoto(group),
                          icon: const Icon(Icons.camera_alt_rounded),
                        ),
                      ),
                  ]),
                  const SizedBox(height: 14),
                  Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
                  Text('${members.length} integrantes', style: const TextStyle(color: NexoraColors.mutedText)),
                  if ((group['description'] as String?)?.isNotEmpty == true) ...[
                    const SizedBox(height: 14),
                    Text(group['description'] as String, textAlign: TextAlign.center),
                  ],
                  if (admin) ...[
                    const SizedBox(height: 18),
                    Wrap(spacing: 10, children: [
                      OutlinedButton.icon(
                        onPressed: _busy ? null : () => _editGroup(group),
                        icon: const Icon(Icons.edit_outlined),
                        label: const Text('Editar'),
                      ),
                      FilledButton.icon(
                        onPressed: _busy ? null : () => _addMembers(members),
                        icon: const Icon(Icons.person_add_alt_1_rounded),
                        label: const Text('Adicionar'),
                      ),
                    ]),
                  ],
                ]),
              ),
              const Divider(),
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 14, 20, 8),
                child: Text('INTEGRANTES', style: TextStyle(color: NexoraColors.primary, fontWeight: FontWeight.w800)),
              ),
              ...members.map((member) {
                final role = member['role'] as String? ?? 'member';
                final mine = member['user_id'] == myId;
                final manageable = !mine && role != 'owner' &&
                    (myRole == 'owner' || (myRole == 'admin' && role == 'member'));
                return ListTile(
                  onTap: manageable ? () => _manageMember(member, myRole) : null,
                  leading: ProfileAvatar(name: _name(member), avatarUrl: member['avatar_url'] as String?, radius: 23),
                  title: Text('${_name(member)}${mine ? ' (você)' : ''}'),
                  subtitle: member['username'] == null ? null : Text('@${member['username']}'),
                  trailing: role == 'owner' || role == 'admin'
                      ? Chip(label: Text(role == 'owner' ? 'Criador' : 'Admin'))
                      : manageable ? const Icon(Icons.more_vert) : null,
                );
              }),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(foregroundColor: NexoraColors.danger),
                  onPressed: _leave,
                  icon: const Icon(Icons.logout_rounded),
                  label: const Text('Sair do grupo'),
                ),
              ),
            ]),
            _MediaTab(conversationId: widget.conversationId, service: _service),
          ]),
        ),
      ]),
    );
  }
}

class _MemberPicker extends StatefulWidget {
  const _MemberPicker({required this.service, required this.existing});
  final ChatService service;
  final Set<String> existing;

  @override
  State<_MemberPicker> createState() => _MemberPickerState();
}

class _MemberPickerState extends State<_MemberPicker> {
  final _search = TextEditingController();
  final _selected = <String>{};
  Timer? _timer;
  late Future<List<UserProfile>> _people = widget.service.getContacts();

  @override
  void dispose() {
    _timer?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _find(String value) {
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 300), () {
      if (mounted) setState(() => _people = value.trim().isEmpty ? widget.service.getContacts() : widget.service.searchPeople(value));
    });
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        height: MediaQuery.sizeOf(context).height * .82,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              controller: _search,
              autofocus: true,
              onChanged: _find,
              decoration: const InputDecoration(hintText: 'Adicionar integrantes', prefixIcon: Icon(Icons.search)),
            ),
          ),
          Expanded(
            child: FutureBuilder<List<UserProfile>>(
              future: _people,
              builder: (context, snapshot) {
                if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
                final people = snapshot.requireData.where((e) => !widget.existing.contains(e.id)).toList();
                if (people.isEmpty) return const Center(child: Text('Nenhuma pessoa disponível.'));
                return ListView(
                  children: people.map((person) => CheckboxListTile(
                    value: _selected.contains(person.id),
                    onChanged: (_) => setState(() {
                      if (!_selected.add(person.id)) _selected.remove(person.id);
                    }),
                    secondary: ProfileAvatar(name: person.displayName, avatarUrl: person.avatarUrl, radius: 21),
                    title: Text(person.displayName),
                    subtitle: person.username == null ? null : Text('@${person.username}'),
                  )).toList(),
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: FilledButton(
                onPressed: _selected.isEmpty ? null : () => Navigator.pop(context, _selected.toList()),
                child: Text('Adicionar (${_selected.length})'),
              ),
            ),
          ),
        ]),
      );
}

class _MediaTab extends StatelessWidget {
  const _MediaTab({required this.conversationId, required this.service});
  final String conversationId;
  final ChatService service;

  @override
  Widget build(BuildContext context) => FutureBuilder<List<ChatMessage>>(
        future: service.getConversationMedia(conversationId),
        builder: (context, snapshot) {
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
          final items = snapshot.requireData;
          if (items.isEmpty) return const Center(child: Text('Nenhuma mídia enviada neste grupo.'));
          return ListView.builder(
            padding: const EdgeInsets.all(14),
            itemCount: items.length,
            itemBuilder: (context, index) {
              final message = items[index];
              if (message.type == 'image') {
                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  clipBehavior: Clip.antiAlias,
                  child: ImageMessageAttachment(message: message, service: service),
                );
              }
              if (message.type == 'audio') {
                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: AudioMessageAttachment(message: message, service: service),
                  ),
                );
              }
              return Card(
                child: ListTile(
                  leading: const Icon(Icons.insert_drive_file_outlined),
                  title: Text(message.attachmentName ?? 'Arquivo'),
                  trailing: const Icon(Icons.open_in_new),
                  onTap: () async {
                    final url = await service.createAttachmentUrl(message.attachmentPath!);
                    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
                  },
                ),
              );
            },
          );
        },
      );
}
