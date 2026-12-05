import 'dart:convert';

import '../models/chat_message.dart';

abstract final class ChatProtocol {
  static const ping = 0;
  static const pong = 10000;
  static const connect = 100;
  static const connected = 10100;
  static const requestRecentChat = 5101;
  static const recentChat = 15101;
  static const chat = 93101;
  static const donation = 93102;
  static const sendChat = 3101;
  static const sendChatAck = 13101;
  static const notice = 94010;

  static Map<String, dynamic> connectFrame({
    required String chatChannelId,
    required String accessToken,
    required String? uid,
  }) {
    return {
      'bdy': {
        'accTkn': accessToken,
        'auth': uid == null ? 'READ' : 'SEND',
        'devType': 2001,
        'uid': uid,
      },
      'cmd': connect,
      'tid': 1,
      'cid': chatChannelId,
      'svcid': 'game',
      'ver': '2',
    };
  }

  static Map<String, dynamic> recentChatFrame({
    required String chatChannelId,
    required String sid,
    required int tid,
    int count = 50,
  }) {
    return {
      'bdy': {'recentMessageCount': count},
      'cmd': requestRecentChat,
      'sid': sid,
      'tid': tid,
      'cid': chatChannelId,
      'svcid': 'game',
      'ver': '2',
    };
  }

  static Map<String, dynamic> sendChatFrame({
    required String chatChannelId,
    required String sid,
    required int tid,
    required String message,
    required String extraToken,
  }) {
    final extras = jsonEncode({
      'chatType': 'STREAMING',
      'emojis': <String, String>{},
      'osType': 'PC',
      'streamingChannelId': chatChannelId,
      'extraToken': extraToken,
    });
    return {
      'bdy': {
        'extras': extras,
        'msg': message,
        'msgTime': DateTime.now().millisecondsSinceEpoch,
        'msgTypeCode': 1,
      },
      'retry': false,
      'cmd': sendChat,
      'sid': sid,
      'tid': tid,
      'cid': chatChannelId,
      'svcid': 'game',
      'ver': '2',
    };
  }

  static Map<String, dynamic> pingFrame() => {'cmd': ping, 'ver': '2'};
  static Map<String, dynamic> pongFrame() => {'cmd': pong, 'ver': '2'};
}

Map<String, dynamic> _jsonObject(dynamic value) {
  try {
    if (value is String && value.isNotEmpty) {
      final decoded = jsonDecode(value);
      return decoded is Map ? decoded.cast<String, dynamic>() : const {};
    }
    if (value is Map) return value.cast<String, dynamic>();
  } catch (_) {
    // A malformed profile/extras object only affects its own chat message.
  }
  return const {};
}

ChatMessage? parseChatMessage(
  String kind,
  Map<String, dynamic> raw, {
  bool isRecent = false,
}) {
  const supportedKinds = {'chat', 'donation', 'subscription', 'systemMessage', 'notice'};
  if (!supportedKinds.contains(kind)) return null;
  final profile = _jsonObject(raw['profile']);
  final extras = _jsonObject(raw['extras']);
  final messageType = (raw['msgTypeCode'] ?? raw['messageTypeCode']) as num?;
  final actualKind = kind == 'chat'
      ? switch (messageType?.toInt()) {
          10 => 'donation',
          11 => 'subscription',
          30 => 'systemMessage',
          _ => 'chat',
        }
      : kind;
  final userId = profile['userIdHash'] as String? ?? '';
  final rawMessage = (raw['msg'] ?? raw['content']) as String? ?? '';
  final time = ((raw['msgTime'] ?? raw['messageTime']) as num?)?.toInt() ?? 0;
  final hidden = (raw['msgStatusType'] ?? raw['messageStatusType']) == 'HIDDEN';
  final description = extras['description'] as String?;
  final payAmount = (extras['payAmount'] as num?)?.toInt();
  final month = (extras['month'] as num?)?.toInt();
  final id = [
    actualKind,
    time,
    userId,
    rawMessage,
    payAmount ?? '',
    description ?? '',
  ].join('|');

  return ChatMessage(
    id: id,
    kind: actualKind,
    nickname: profile['nickname'] as String? ??
        (actualKind == 'donation' ? 'Anonymous' : 'CHZZK'),
    profileImageUrl: profile['profileImageUrl'] as String?,
    message: actualKind == 'systemMessage'
        ? description ?? rawMessage
        : hidden
            ? '[Hidden message]'
            : rawMessage,
    hidden: hidden,
    time: DateTime.fromMillisecondsSinceEpoch(time),
    payAmount: payAmount,
    month: month,
  );
}
