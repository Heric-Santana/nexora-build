import 'package:flutter/material.dart';

import '../../core/theme/nexora_theme.dart';
import '../../services/chat_service.dart';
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
  State<ConversationInfoScreen> createState() =>
      _ConversationInfoScreenState();
}

class _ConversationInfoScreenState extends State<ConversationInfoScreen> {
  final _service = ChatService();
  late Future<Map<String, dynamic>> _details;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _details = _service.getConversationDetails(widget.conversationId);
  }

  String _memberName(Map<String, dynamic> member) {
    final name = (member['full_name'] as String?)?.trim();
    final username = (member['username'] as String?)?.trim();
    if (name != null && name.isNotEmpty) return name;
    if (username != null && username.isNotEmpty) return '@$username';
    return 'Integrante';
  }

  Future<void> _editAlias(
    String contactId,
    String originalName,
    String? currentAlias,
  ) async {
    final controller = TextEditingController(text: currentAlias ?? '');
    final alias = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Editar nome para mim'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Esse nome é privado e só aparece no seu Nexora. Deixe vazio para usar o nome original.',
            ),
            const SizedBox(height: 16),
            TextField(
              controller: controller,
              autofocus: true,
              maxLength: 80,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: 'Nome do contato',
                hintText: originalName,
              ),
              onSubmitted: (value) => Navigator.pop(context, value),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (alias == null) return;
    try {
      await _service.updateContactAlias(contactId: contactId, alias: alias);
      if (!mounted) return;
      setState(_reload);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nome do contato atualizado.')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Não foi possível atualizar o nome.')),
      );
    }
  }

  String _formatDate(Object? value) {
    final date = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
    if (date == null) return '';
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/${date.year}';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Informações')),
        body: FutureBuilder<Map<String, dynamic>>(
          future: _details,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError || !snapshot.hasData) {
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.error_outline, size: 40),
                    const SizedBox(height: 12),
                    const Text('Não foi possível carregar as informações.'),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () => setState(_reload),
                      child: const Text('Tentar novamente'),
                    ),
                  ],
                ),
              );
            }

            final data = snapshot.data!;
            final conversation =
                data['conversation'] as Map<String, dynamic>;
            final members = (data['members'] as List<dynamic>)
                .cast<Map<String, dynamic>>();
            return conversation['kind'] == 'group'
                ? _groupView(conversation, members)
                : _directView(data, conversation, members);
          },
        ),
      );

  Widget _directView(
    Map<String, dynamic> data,
    Map<String, dynamic> conversation,
    List<Map<String, dynamic>> members,
  ) {
    final contactId = data['contact_id'] as String?;
    final member = members.cast<Map<String, dynamic>?>().firstWhere(
          (item) => item?['user_id'] == contactId,
          orElse: () => null,
        );
    final originalName = member == null ? widget.fallbackTitle : _memberName(member);
    final alias = (data['alias'] as String?)?.trim();
    final displayName = alias != null && alias.isNotEmpty ? alias : originalName;
    final avatarUrl = member?['avatar_url'] as String? ?? widget.fallbackAvatarUrl;
    final username = (member?['username'] as String?)?.trim();
    final about = (member?['about'] as String?)?.trim();
    final showLastSeen = member?['show_last_seen'] == true;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 32),
      children: [
        Center(
          child: ProfileAvatar(
            name: displayName,
            avatarUrl: avatarUrl,
            radius: 52,
          ),
        ),
        const SizedBox(height: 16),
        Text(
          displayName,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
        ),
        if (alias != null && alias.isNotEmpty && alias != originalName)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              originalName,
              textAlign: TextAlign.center,
              style: const TextStyle(color: NexoraColors.mutedText),
            ),
          ),
        if (username != null && username.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Text(
              '@$username',
              textAlign: TextAlign.center,
              style: const TextStyle(color: NexoraColors.primary),
            ),
          ),
        const SizedBox(height: 24),
        FilledButton.icon(
          onPressed: contactId == null
              ? null
              : () => _editAlias(contactId, originalName, alias),
          icon: const Icon(Icons.edit_outlined),
          label: const Text('Editar nome para mim'),
        ),
        const SizedBox(height: 20),
        if (about != null && about.isNotEmpty)
          _InfoCard(
            icon: Icons.info_outline,
            title: 'Sobre',
            value: about,
          ),
        if (showLastSeen && member?['last_seen_at'] != null)
          _InfoCard(
            icon: Icons.schedule,
            title: 'Visto por último',
            value: _formatDate(member?['last_seen_at']),
          ),
        const _PrivacyNote(),
      ],
    );
  }

  Widget _groupView(
    Map<String, dynamic> conversation,
    List<Map<String, dynamic>> members,
  ) {
    final title = (conversation['title'] as String?)?.trim();
    final displayTitle = title == null || title.isEmpty ? widget.fallbackTitle : title;
    final avatarUrl = conversation['avatar_url'] as String? ?? widget.fallbackAvatarUrl;
    final sorted = List<Map<String, dynamic>>.of(members)
      ..sort((a, b) {
        final aRole = a['role'] == 'owner' ? 0 : a['role'] == 'admin' ? 1 : 2;
        final bRole = b['role'] == 'owner' ? 0 : b['role'] == 'admin' ? 1 : 2;
        if (aRole != bRole) return aRole.compareTo(bRole);
        return _memberName(a).compareTo(_memberName(b));
      });

    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 28, 20, 24),
          child: Column(
            children: [
              ProfileAvatar(name: displayTitle, avatarUrl: avatarUrl, radius: 52),
              const SizedBox(height: 16),
              Text(
                displayTitle,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              const SizedBox(height: 5),
              Text(
                '${members.length} ${members.length == 1 ? 'integrante' : 'integrantes'} · criado em ${_formatDate(conversation['created_at'])}',
                textAlign: TextAlign.center,
                style: const TextStyle(color: NexoraColors.mutedText),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 10),
          child: Text(
            'INTEGRANTES',
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: NexoraColors.primary,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.1,
                ),
          ),
        ),
        ...sorted.map((member) {
          final role = member['role'] as String?;
          final username = (member['username'] as String?)?.trim();
          return ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
            leading: ProfileAvatar(
              name: _memberName(member),
              avatarUrl: member['avatar_url'] as String?,
              radius: 23,
            ),
            title: Text(
              _memberName(member),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: username == null || username.isEmpty ? null : Text('@$username'),
            trailing: role == 'owner' || role == 'admin'
                ? Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                      color: NexoraColors.primary.withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      role == 'owner' ? 'Criador' : 'Admin',
                      style: const TextStyle(
                        color: NexoraColors.primary,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  )
                : null,
          );
        }),
      ],
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.icon, required this.title, required this.value});
  final IconData icon;
  final String title;
  final String value;

  @override
  Widget build(BuildContext context) => Card(
        margin: const EdgeInsets.only(bottom: 10),
        child: ListTile(
          leading: Icon(icon, color: NexoraColors.primary),
          title: Text(title),
          subtitle: Text(value),
        ),
      );
}

class _PrivacyNote extends StatelessWidget {
  const _PrivacyNote();

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(top: 16),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: NexoraColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: NexoraColors.outline),
        ),
        child: const Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.lock_outline, size: 19, color: NexoraColors.primary),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                'O nome personalizado fica visível somente para você.',
                style: TextStyle(color: NexoraColors.mutedText),
              ),
            ),
          ],
        ),
      );
}
