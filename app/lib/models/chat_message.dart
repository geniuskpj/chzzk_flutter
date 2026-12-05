import 'dart:collection';

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.kind,
    required this.nickname,
    required this.message,
    required this.time,
    this.profileImageUrl,
    this.hidden = false,
    this.payAmount,
    this.month,
  });

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    return ChatMessage(
      id: json['id'] as String? ?? '',
      kind: json['kind'] as String? ?? 'chat',
      nickname: json['nickname'] as String? ?? 'CHZZK',
      profileImageUrl: json['profileImageUrl'] as String?,
      message: json['message'] as String? ?? '',
      hidden: json['hidden'] as bool? ?? false,
      time: DateTime.fromMillisecondsSinceEpoch(
        (json['time'] as num?)?.toInt() ?? 0,
      ),
      payAmount: (json['payAmount'] as num?)?.toInt(),
      month: (json['month'] as num?)?.toInt(),
    );
  }

  final String id;
  final String kind;
  final String nickname;
  final String? profileImageUrl;
  final String message;
  final bool hidden;
  final DateTime time;
  final int? payAmount;
  final int? month;
}

class ChatHistory {
  ChatHistory({this.limit = 300});

  final int limit;
  final List<ChatMessage> _messages = [];
  final Set<String> _ids = {};
  ChatMessage? notice;

  UnmodifiableListView<ChatMessage> get messages => UnmodifiableListView(_messages);

  bool add(ChatMessage message) {
    if (message.id.isEmpty || !_ids.add(message.id)) return false;
    _messages.insert(0, message);
    if (_messages.length > limit) {
      final removed = _messages.removeLast();
      _ids.remove(removed.id);
    }
    return true;
  }

  void clear() {
    _messages.clear();
    _ids.clear();
    notice = null;
  }
}
