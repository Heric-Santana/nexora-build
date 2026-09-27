class NexoraCall {
  const NexoraCall({
    required this.id,
    required this.conversationId,
    required this.callerId,
    this.calleeId,
    required this.kind,
    required this.status,
  });

  final String id;
  final String conversationId;
  final String callerId;
  final String? calleeId;
  final String kind;
  final String status;

  bool get isVideo => kind == 'video';
  bool get isGroup => calleeId == null;

  factory NexoraCall.fromMap(Map<String, dynamic> map) => NexoraCall(
        id: map['id'] as String,
        conversationId: map['conversation_id'] as String,
        callerId: map['caller_id'] as String,
        calleeId: map['callee_id'] as String?,
        kind: map['kind'] as String,
        status: map['status'] as String,
      );
}
