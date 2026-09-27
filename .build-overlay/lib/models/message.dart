enum MessageDeliveryStatus { sent, delivered, read }

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.conversationId,
    required this.senderId,
    required this.type,
    required this.createdAt,
    this.body,
    this.replyToId,
    this.attachmentPath,
    this.attachmentName,
    this.attachmentMime,
    this.attachmentSize,
    this.editedAt,
    this.deletedAt,
    this.deliveryStatus = MessageDeliveryStatus.sent,
  });

  final String id;
  final String conversationId;
  final String senderId;
  final String type;
  final String? body;
  final String? replyToId;
  final String? attachmentPath;
  final String? attachmentName;
  final String? attachmentMime;
  final int? attachmentSize;
  final DateTime createdAt;
  final DateTime? editedAt;
  final DateTime? deletedAt;
  final MessageDeliveryStatus deliveryStatus;

  bool get isDeleted => deletedAt != null;

  ChatMessage copyWith({MessageDeliveryStatus? deliveryStatus}) => ChatMessage(
        id: id,
        conversationId: conversationId,
        senderId: senderId,
        type: type,
        createdAt: createdAt,
        body: body,
        replyToId: replyToId,
        attachmentPath: attachmentPath,
        attachmentName: attachmentName,
        attachmentMime: attachmentMime,
        attachmentSize: attachmentSize,
        editedAt: editedAt,
        deletedAt: deletedAt,
        deliveryStatus: deliveryStatus ?? this.deliveryStatus,
      );

  factory ChatMessage.fromMap(Map<String, dynamic> map) {
    DateTime? optionalDate(String key) {
      final value = map[key] as String?;
      return value == null ? null : DateTime.parse(value).toLocal();
    }

    return ChatMessage(
      id: map['id'] as String,
      conversationId: map['conversation_id'] as String,
      senderId: map['sender_id'] as String,
      type: (map['message_type'] as String?) ?? 'text',
      body: map['body'] as String?,
      replyToId: map['reply_to_id'] as String?,
      attachmentPath: map['attachment_path'] as String?,
      attachmentName: map['attachment_name'] as String?,
      attachmentMime: map['attachment_mime'] as String?,
      attachmentSize: (map['attachment_size'] as num?)?.toInt(),
      createdAt: DateTime.parse(map['created_at'] as String).toLocal(),
      editedAt: optionalDate('edited_at'),
      deletedAt: optionalDate('deleted_at'),
    );
  }
}
