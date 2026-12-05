import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:stream_viewer/services/chat_protocol.dart';

void main() {
  test('anonymous and authenticated connect frames use READ and SEND', () {
    final read = ChatProtocol.connectFrame(
      chatChannelId: 'chat-id',
      accessToken: 'access-token',
      uid: null,
    );
    final send = ChatProtocol.connectFrame(
      chatChannelId: 'chat-id',
      accessToken: 'access-token',
      uid: 'user-hash',
    );
    expect(read['bdy'], containsPair('auth', 'READ'));
    expect(read['bdy'], containsPair('uid', null));
    expect(send['bdy'], containsPair('auth', 'SEND'));
    expect(send['bdy'], containsPair('uid', 'user-hash'));
  });

  test('outgoing chat includes extraToken inside the extras JSON string', () {
    final frame = ChatProtocol.sendChatFrame(
      chatChannelId: 'chat-id',
      sid: 'session-id',
      tid: 3,
      message: 'Hello',
      extraToken: 'required-extra-token',
    );
    expect(frame['cmd'], ChatProtocol.sendChat);
    final body = frame['bdy'] as Map<String, dynamic>;
    final extras = jsonDecode(body['extras'] as String) as Map<String, dynamic>;
    expect(extras['extraToken'], 'required-extra-token');
    expect(extras['streamingChannelId'], 'chat-id');
    expect(body['msg'], 'Hello');
  });

  test('incoming messages expose whitelisted fields rather than raw extras', () {
    final message = parseChatMessage('chat', {
      'msgTypeCode': 1,
      'msg': 'Hello',
      'msgTime': 1234,
      'profile': jsonEncode({'userIdHash': 'hash', 'nickname': 'Viewer'}),
      'extras': jsonEncode({'extraToken': 'do-not-expose'}),
    });
    expect(message, isNotNull);
    expect(message!.kind, 'chat');
    expect(message.nickname, 'Viewer');
    expect(message.message, 'Hello');
    expect(message.id.contains('do-not-expose'), isFalse);
  });
}
