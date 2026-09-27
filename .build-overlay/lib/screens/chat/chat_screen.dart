import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:record/record.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/nexora_theme.dart';
import '../../models/message.dart';
import '../../services/chat_service.dart';
import '../../services/call_service.dart';
import '../../widgets/message_attachments.dart';
import '../../widgets/profile_avatar.dart';
import '../call/call_screen.dart';
import 'conversation_info_screen.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.conversationId, required this.title, this.avatarUrl});
  final String conversationId;
  final String title;
  final String? avatarUrl;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _service = ChatService();
  final _controller = TextEditingController();
  final _searchController = TextEditingController();
  final _scroll = ScrollController();
  final _recorder = AudioRecorder();
  late Stream<List<ChatMessage>> _messages;
  RealtimeChannel? _typingChannel;
  Timer? _typingTimer;
  Timer? _recordTimer;
  StreamSubscription<Amplitude>? _amplitudeSubscription;
  ChatMessage? _reply;
  bool _busy = false;
  bool _recording = false;
  bool _otherTyping = false;
  Duration _recordDuration = Duration.zero;
  double _recordLevel = 0;
  String? _recordPath;
  late String _displayTitle;
  String? _displayAvatarUrl;
  bool _isGroup = false;
  bool _searching = false;
  String _searchQuery = '';

  String get _userId => Supabase.instance.client.auth.currentUser!.id;

  @override
  void initState() {
    super.initState();
    _displayTitle = widget.title;
    _displayAvatarUrl = widget.avatarUrl;
    unawaited(_refreshConversationDetails());
    _messages = _service.watchMessages(widget.conversationId);
    unawaited(_service.markConversationDelivered(widget.conversationId));
    unawaited(_service.markConversationRead(widget.conversationId));
    _typingChannel = Supabase.instance.client
        .channel('typing:${widget.conversationId}')
        .onBroadcast(event: 'typing', callback: (payload) {
          if (payload['user_id'] == _userId || !mounted) return;
          setState(() => _otherTyping = payload['typing'] == true);
        }).subscribe();
  }

  @override
  void dispose() {
    _typingTimer?.cancel();
    _recordTimer?.cancel();
    _amplitudeSubscription?.cancel();
    final channel = _typingChannel;
    if (channel != null) Supabase.instance.client.removeChannel(channel);
    _recorder.dispose();
    _controller.dispose();
    _searchController.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onTyping(String value) {
    _typingChannel?.sendBroadcastMessage(event: 'typing', payload: {
      'user_id': _userId,
      'typing': value.trim().isNotEmpty,
    });
    _typingTimer?.cancel();
    _typingTimer = Timer(const Duration(seconds: 2), () {
      _typingChannel?.sendBroadcastMessage(event: 'typing', payload: {
        'user_id': _userId,
        'typing': false,
      });
    });
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _busy) return;
    setState(() => _busy = true);
    _controller.clear();
    final reply = _reply;
    setState(() => _reply = null);
    try {
      await _service.sendTextMessage(
        conversationId: widget.conversationId,
        body: text,
        replyToId: reply?.id,
      );
    } catch (_) {
      _controller.text = text;
      if (mounted) _error('Não foi possível enviar a mensagem.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _upload(Uint8List bytes, String name, String mime, String type) async {
    setState(() => _busy = true);
    try {
      await _service.sendAttachment(
        conversationId: widget.conversationId,
        bytes: bytes,
        fileName: name,
        mimeType: mime,
        messageType: type,
      );
    } catch (error) {
      if (mounted) _error(error is ArgumentError ? error.message.toString() : 'Falha ao enviar o arquivo.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickImage(ImageSource source) async {
    final file = await ImagePicker().pickImage(source: source, imageQuality: 82, maxWidth: 1920);
    if (file != null) await _upload(await file.readAsBytes(), file.name, file.mimeType ?? 'image/jpeg', 'image');
  }

  Future<void> _pickFile() async {
    final result = await FilePicker.platform.pickFiles(withData: true);
    final file = result?.files.single;
    if (file?.bytes != null) await _upload(file!.bytes!, file.name, 'application/octet-stream', 'file');
  }

  Future<void> _startRecording() async {
    if (_recording || _busy) return;
    if (!await _recorder.hasPermission()) {
      if (mounted) _error('Permita o acesso ao microfone.');
      return;
    }
    final path = '${Directory.systemTemp.path}/nexora_${DateTime.now().millisecondsSinceEpoch}.m4a';
    await _recorder.start(
      const RecordConfig(
        encoder: AudioEncoder.aacLc,
        bitRate: 64000,
        sampleRate: 48000,
        numChannels: 1,
        autoGain: true,
        echoCancel: true,
        noiseSuppress: true,
      ),
      path: path,
    );
    _recordPath = path;
    _recordDuration = Duration.zero;
    _recordLevel = 0;
    _recordTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        setState(() => _recordDuration += const Duration(seconds: 1));
      }
    });
    _amplitudeSubscription = _recorder
        .onAmplitudeChanged(const Duration(milliseconds: 120))
        .listen((amplitude) {
      final normalized = ((amplitude.current + 60) / 60).clamp(0.0, 1.0);
      if (mounted) setState(() => _recordLevel = normalized);
    });
    if (mounted) setState(() => _recording = true);
  }

  void _stopRecordingUi() {
    _recordTimer?.cancel();
    _recordTimer = null;
    _amplitudeSubscription?.cancel();
    _amplitudeSubscription = null;
    if (mounted) {
      setState(() {
        _recording = false;
        _recordLevel = 0;
      });
    }
  }

  Future<void> _cancelRecording() async {
    if (!_recording) return;
    await _recorder.cancel();
    final path = _recordPath;
    _recordPath = null;
    _stopRecordingUi();
    if (path != null) {
      final file = File(path);
      if (await file.exists()) await file.delete();
    }
  }

  Future<void> _sendRecording() async {
    if (!_recording) return;
    final path = await _recorder.stop() ?? _recordPath;
    _recordPath = null;
    _stopRecordingUi();
    if (path == null) return;
    final file = File(path);
    if (!await file.exists()) return;
    await _upload(
      await file.readAsBytes(),
      'voz_${DateTime.now().millisecondsSinceEpoch}.m4a',
      'audio/mp4',
      'audio',
    );
    if (await file.exists()) await file.delete();
  }

  String _recordTime() =>
      '${_recordDuration.inMinutes}:${_recordDuration.inSeconds.remainder(60).toString().padLeft(2, '0')}';

  void _attachments() {
    showModalBottomSheet<void>(context: context, builder: (context) => SafeArea(child: Wrap(children: [
      ListTile(leading: const Icon(Icons.photo_camera_outlined), title: const Text('Câmera'), onTap: () { Navigator.pop(context); _pickImage(ImageSource.camera); }),
      ListTile(leading: const Icon(Icons.photo_library_outlined), title: const Text('Galeria'), onTap: () { Navigator.pop(context); _pickImage(ImageSource.gallery); }),
      ListTile(leading: const Icon(Icons.attach_file), title: const Text('Documento'), onTap: () { Navigator.pop(context); _pickFile(); }),
    ])));
  }

  Future<void> _actions(ChatMessage message, bool mine) async {
    final action = await showModalBottomSheet<String>(context: context, builder: (context) => SafeArea(child: Wrap(children: [
      ListTile(leading: const Icon(Icons.reply), title: const Text('Responder'), onTap: () => Navigator.pop(context, 'reply')),
      if (!message.isDeleted && message.body != null) ListTile(leading: const Icon(Icons.copy), title: const Text('Copiar'), onTap: () => Navigator.pop(context, 'copy')),
      if (mine && !message.isDeleted && message.type == 'text') ListTile(leading: const Icon(Icons.edit_outlined), title: const Text('Editar'), onTap: () => Navigator.pop(context, 'edit')),
      if (mine && !message.isDeleted) ListTile(leading: const Icon(Icons.delete_outline), title: const Text('Apagar'), onTap: () => Navigator.pop(context, 'delete')),
      const Divider(),
      Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: ['👍','❤️','😂','😮','😢'].map((e) => TextButton(onPressed: () => Navigator.pop(context, 'react:$e'), child: Text(e, style: const TextStyle(fontSize: 24)))).toList()),
    ])));
    if (action == 'reply') setState(() => _reply = message);
    if (action == 'copy') await Clipboard.setData(ClipboardData(text: message.body ?? ''));
    if (action == 'delete') await _service.deleteMessage(message.id);
    if (action == 'edit') await _edit(message);
    if (action != null && action.startsWith('react:')) await _service.toggleReaction(message.id, action.substring(6));
  }

  Future<void> _edit(ChatMessage message) async {
    final input = TextEditingController(text: message.body);
    final value = await showDialog<String>(context: context, builder: (context) => AlertDialog(
      title: const Text('Editar mensagem'),
      content: TextField(controller: input, autofocus: true, maxLines: 5),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')), FilledButton(onPressed: () => Navigator.pop(context, input.text), child: const Text('Salvar'))],
    ));
    input.dispose();
    if (value != null) await _service.editMessage(message.id, value);
  }

  void _error(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _startCall(bool video) async {
    try {
      final call = await CallService().startCall(
        conversationId: widget.conversationId,
        video: video,
      );
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => CallScreen(call: call, title: _displayTitle),
      ));
    } catch (_) {
      if (mounted) _error('Não foi possível iniciar a chamada.');
    }
  }

  Future<void> _conversationAction(String action) async {
    if (action == 'report') {
      final reason = await showDialog<String>(
        context: context,
        builder: (context) => SimpleDialog(
          title: const Text('Denunciar conversa'),
          children: [
            SimpleDialogOption(onPressed: () => Navigator.pop(context, 'spam'), child: const Text('Spam')),
            SimpleDialogOption(onPressed: () => Navigator.pop(context, 'harassment'), child: const Text('Assédio ou ameaça')),
            SimpleDialogOption(onPressed: () => Navigator.pop(context, 'impersonation'), child: const Text('Falsa identidade')),
            SimpleDialogOption(onPressed: () => Navigator.pop(context, 'illegal'), child: const Text('Conteúdo ilegal')),
            SimpleDialogOption(onPressed: () => Navigator.pop(context, 'other'), child: const Text('Outro motivo')),
          ],
        ),
      );
      if (reason == null) return;
      try {
        await _service.reportConversation(
          conversationId: widget.conversationId,
          reason: reason,
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Denúncia enviada para análise.')),
          );
        }
      } catch (_) {
        if (mounted) _error('Não foi possível enviar a denúncia.');
      }
      return;
    }

    if (action == 'block') {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Bloquear este usuário?'),
          content: const Text(
            'Você deixará de receber mensagens e notificações desta pessoa.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Bloquear'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
      try {
        final otherId =
            await _service.getOtherParticipantId(widget.conversationId);
        if (otherId == null) throw StateError('Contato não encontrado.');
        await _service.blockUser(otherId);
        if (mounted) Navigator.pop(context);
      } catch (_) {
        if (mounted) _error('Não foi possível bloquear este usuário.');
      }
    }
  }

  Future<void> _openConversationInfo() async {
    final leftGroup = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ConversationInfoScreen(
          conversationId: widget.conversationId,
          fallbackTitle: _displayTitle,
          fallbackAvatarUrl: _displayAvatarUrl,
        ),
      ),
    );
    if (!mounted) return;
    if (leftGroup == true) {
      Navigator.pop(context);
      return;
    }
    await _refreshConversationDetails();
  }

  Future<void> _refreshConversationDetails() async {
    try {
      final data = await _service.getConversationDetails(widget.conversationId);
      if (!mounted) return;
      final conversation = data['conversation'] as Map<String, dynamic>;
      final members = (data['members'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      String title;
      String? avatarUrl;
      if (conversation['kind'] == 'group') {
        title = (conversation['title'] as String?)?.trim() ?? '';
        if (title.isEmpty) title = widget.title;
        avatarUrl = conversation['avatar_url'] as String? ?? widget.avatarUrl;
      } else {
        final contactId = data['contact_id'] as String?;
        Map<String, dynamic>? contact;
        for (final member in members) {
          if (member['user_id'] == contactId) {
            contact = member;
            break;
          }
        }
        final alias = (data['alias'] as String?)?.trim();
        final fullName = (contact?['full_name'] as String?)?.trim();
        final username = (contact?['username'] as String?)?.trim();
        title = alias != null && alias.isNotEmpty
            ? alias
            : fullName != null && fullName.isNotEmpty
                ? fullName
                : username != null && username.isNotEmpty
                    ? '@$username'
                    : widget.title;
        avatarUrl = contact?['avatar_url'] as String? ?? widget.avatarUrl;
      }
      setState(() {
        _displayTitle = title;
        _displayAvatarUrl = avatarUrl;
        _isGroup = conversation['kind'] == 'group';
      });
    } catch (_) {
      // Mantém os dados já exibidos se a atualização falhar.
    }
  }

  void _afterRender() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_service.markConversationDelivered(widget.conversationId));
      unawaited(_service.markConversationRead(widget.conversationId));
      if (!_searching && _scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
      }
    });
  }

  void _closeSearch() {
    _searchController.clear();
    setState(() {
      _searching = false;
      _searchQuery = '';
    });
  }

  void _reconnectMessages() {
    setState(() {
      _messages = _service.watchMessages(widget.conversationId);
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(toolbarHeight: 66, titleSpacing: 4, title: _searching
      ? TextField(
          controller: _searchController,
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(
            hintText: 'Pesquisar na conversa…',
            border: InputBorder.none,
          ),
          onChanged: (value) => setState(() => _searchQuery = value.trim().toLowerCase()),
        )
      : InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: _openConversationInfo,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(children: [
          ProfileAvatar(name: _displayTitle, avatarUrl: _displayAvatarUrl, radius: 19),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            Text(_otherTyping ? 'digitando…' : 'Toque para ver informações', style: TextStyle(color: _otherTyping ? NexoraColors.primary : NexoraColors.mutedText, fontSize: 11)),
          ])),
        ]),
      ),
    ), actions: [
      if (_searching)
        IconButton(tooltip: 'Fechar pesquisa', onPressed: _closeSearch, icon: const Icon(Icons.close))
      else ...[
      IconButton(tooltip: 'Pesquisar', onPressed: () => setState(() => _searching = true), icon: const Icon(Icons.search)),
      IconButton(tooltip: 'Ligação de voz', onPressed: () => _startCall(false), icon: const Icon(Icons.call_outlined)),
      IconButton(tooltip: 'Videochamada', onPressed: () => _startCall(true), icon: const Icon(Icons.videocam_outlined)),
      PopupMenuButton<String>(
        tooltip: 'Segurança da conversa',
        onSelected: _conversationAction,
        itemBuilder: (_) => [
          const PopupMenuItem(
            value: 'report',
            child: ListTile(
              leading: Icon(Icons.flag_outlined),
              title: Text('Denunciar'),
            ),
          ),
          if (!_isGroup)
            const PopupMenuItem(
              value: 'block',
              child: ListTile(
                leading: Icon(Icons.block, color: NexoraColors.danger),
                title: Text('Bloquear usuário'),
              ),
            ),
        ],
      ),
      ],
    ]),
    body: Column(children: [
      Expanded(child: StreamBuilder<List<ChatMessage>>(stream: _messages, builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) return const Center(child: CircularProgressIndicator());
        if (snapshot.hasError) {
          return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.cloud_off_outlined, size: 36, color: NexoraColors.mutedText),
            const SizedBox(height: 10),
            const Text('Conexão interrompida.'),
            const SizedBox(height: 8),
            TextButton.icon(onPressed: _reconnectMessages, icon: const Icon(Icons.refresh), label: const Text('Reconectar')),
          ]));
        }
        final allMessages = List<ChatMessage>.of(
          snapshot.data ?? const <ChatMessage>[],
        )..sort((first, second) {
            final byDate = first.createdAt.compareTo(second.createdAt);
            return byDate != 0 ? byDate : first.id.compareTo(second.id);
          });
        final messages = _searchQuery.isEmpty
            ? allMessages
            : allMessages.where((message) {
                final body = message.body?.toLowerCase() ?? '';
                final attachment = message.attachmentName?.toLowerCase() ?? '';
                return body.contains(_searchQuery) || attachment.contains(_searchQuery);
              }).toList(growable: false);
        _afterRender();
        if (messages.isEmpty && _searchQuery.isNotEmpty) {
          return const Center(child: Text('Nenhuma mensagem encontrada.'));
        }
        if (messages.isEmpty) return const _EmptyChat();
        return Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [NexoraColors.background, Color(0xFF0B110E)],
            ),
          ),
          child: ListView.builder(
          controller: _scroll,
          reverse: false,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(12, 14, 12, 18),
          itemCount: messages.length,
          itemBuilder: (context, index) {
          final message = messages[index];
          final mine = message.senderId == _userId;
          return GestureDetector(onLongPress: () => _actions(message, mine), child: _MessageBubble(message: message, mine: mine, service: _service));
        }));
      })),
      if (_reply != null) Container(margin: const EdgeInsets.fromLTRB(10, 6, 10, 0), padding: const EdgeInsets.symmetric(horizontal: 14), decoration: BoxDecoration(color: NexoraColors.surfaceHigh, borderRadius: BorderRadius.circular(16), border: Border.all(color: NexoraColors.outline)), child: Row(children: [
        const Icon(Icons.reply, size: 18, color: NexoraColors.primary), const SizedBox(width: 8),
        Expanded(child: Text(_reply!.body ?? 'Arquivo', maxLines: 1, overflow: TextOverflow.ellipsis)),
        IconButton(onPressed: () => setState(() => _reply = null), icon: const Icon(Icons.close, size: 18)),
      ])),
      SafeArea(top: false, child: Container(padding: const EdgeInsets.fromLTRB(8, 8, 8, 10), decoration: const BoxDecoration(color: NexoraColors.background, border: Border(top: BorderSide(color: NexoraColors.outline))), child: _recording
          ? Row(children: [
              IconButton(onPressed: _cancelRecording, color: NexoraColors.danger, icon: const Icon(Icons.delete_outline)),
              const Icon(Icons.fiber_manual_record, size: 15, color: NexoraColors.danger),
              const SizedBox(width: 7),
              Text(_recordTime(), style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(width: 12),
              Expanded(child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: List.generate(14, (index) {
                final factor = .25 + ((index % 5) * .16);
                return AnimatedContainer(duration: const Duration(milliseconds: 100), width: 3, height: 8 + (30 * _recordLevel * factor), decoration: BoxDecoration(color: NexoraColors.primary, borderRadius: BorderRadius.circular(4)));
              }))),
              IconButton.filled(onPressed: _sendRecording, icon: const Icon(Icons.send_rounded)),
            ])
          : Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              IconButton(onPressed: _busy ? null : _attachments, icon: const Icon(Icons.add_circle_outline)),
              Expanded(child: TextField(controller: _controller, minLines: 1, maxLines: 5, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(hintText: 'Mensagem…'), onChanged: _onTyping, onSubmitted: (_) => _send())),
              IconButton(onPressed: _busy ? null : _startRecording, icon: const Icon(Icons.mic_none)),
              IconButton.filled(onPressed: _busy ? null : _send, icon: _busy ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send_rounded)),
            ]))),
    ]),
  );
}

class _EmptyChat extends StatelessWidget {
  const _EmptyChat();
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(30),
          child: Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: NexoraColors.surface,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: NexoraColors.outline),
            ),
            child: const Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.lock_rounded,
                  size: 34,
                  color: NexoraColors.primary,
                ),
                SizedBox(height: 12),
                Text(
                  'Conversa privada',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
                ),
                SizedBox(height: 6),
                Text(
                  'Envie uma mensagem para começar.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: NexoraColors.mutedText),
                ),
              ],
            ),
          ),
        ),
      );
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({required this.message, required this.mine, required this.service});
  final ChatMessage message;
  final bool mine;
  final ChatService service;

  Future<void> _open() async {
    final path = message.attachmentPath;
    if (path == null) return;
    final url = await service.createAttachmentUrl(path);
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final color = mine ? const Color(0xFF0C7545) : NexoraColors.surfaceHigh;
    final text = message.isDeleted ? 'Mensagem apagada' : message.body;
    return Align(alignment: mine ? Alignment.centerRight : Alignment.centerLeft, child: Container(
      constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .78), margin: EdgeInsets.only(bottom: 8, left: mine ? 42 : 0, right: mine ? 0 : 42), padding: const EdgeInsets.fromLTRB(14, 10, 11, 8),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.only(topLeft: const Radius.circular(17), topRight: const Radius.circular(17), bottomLeft: Radius.circular(mine ? 17 : 4), bottomRight: Radius.circular(mine ? 4 : 17))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (message.replyToId != null) const Padding(padding: EdgeInsets.only(bottom: 5), child: Text('↩ Resposta', style: TextStyle(color: NexoraColors.primary, fontSize: 11))),
        if (!message.isDeleted && message.attachmentPath != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: message.type == 'image'
                ? ImageMessageAttachment(message: message, service: service)
                : message.type == 'audio'
                    ? AudioMessageAttachment(message: message, service: service)
                    : InkWell(onTap: _open, child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.insert_drive_file_outlined), const SizedBox(width: 8),
                        Flexible(child: Text(message.attachmentName ?? 'Arquivo', maxLines: 2, overflow: TextOverflow.ellipsis)),
                      ])),
          ),
        if (text != null || message.isDeleted) Text(text ?? 'Conteúdo indisponível', style: TextStyle(color: message.isDeleted ? NexoraColors.mutedText : NexoraColors.text, fontStyle: message.isDeleted ? FontStyle.italic : FontStyle.normal, fontSize: 15)),
        const SizedBox(height: 3),
        Row(mainAxisSize: MainAxisSize.min, children: [
          if (message.editedAt != null) const Text('editada · ', style: TextStyle(color: NexoraColors.mutedText, fontSize: 9)),
          Text('${message.createdAt.hour.toString().padLeft(2, '0')}:${message.createdAt.minute.toString().padLeft(2, '0')}', style: TextStyle(color: mine ? const Color(0xCCFFFFFF) : NexoraColors.mutedText, fontSize: 10)),
          if (mine) Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Icon(
              message.deliveryStatus == MessageDeliveryStatus.sent
                  ? Icons.done
                  : Icons.done_all,
              size: 14,
              color: message.deliveryStatus == MessageDeliveryStatus.read
                  ? const Color(0xFF8DFFC2)
                  : const Color(0xB3FFFFFF),
            ),
          ),
        ]),
      ]),
    ));
  }
}
