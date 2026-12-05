import 'dart:async';
import 'dart:convert';

import 'package:web_socket_channel/io.dart';

import '../config/api_config.dart';
import '../models/auth_models.dart';
import '../models/chat_message.dart';
import 'backend_api.dart';
import 'chat_protocol.dart';

class ChzzkChatConnection {
  ChzzkChatConnection({
    required ChzzkApi api,
    required ChzzkApiConfig config,
    required this.channelId,
    required NaverCredentials? credentials,
    required this.onStatus,
    required this.onMessage,
    required this.onNotice,
    required this.onDisconnected,
  })  : _api = api,
        _config = config,
        _credentials = credentials?.clone();

  final ChzzkApi _api;
  final ChzzkApiConfig _config;
  final String channelId;
  NaverCredentials? _credentials;
  final void Function(String status) onStatus;
  final void Function(ChatMessage message) onMessage;
  final void Function(ChatMessage? notice) onNotice;
  final void Function() onDisconnected;

  IOWebSocketChannel? _socket;
  StreamSubscription<dynamic>? _subscription;
  Timer? _pingTimer;
  String? _chatChannelId;
  String? _sid;
  String? _uid;
  ChatAccessToken? _access;
  bool _connected = false;
  bool _closed = false;
  bool _disconnectNotified = false;
  int _tid = 1;
  Completer<void>? _handshake;
  final Map<String, Completer<void>> _pendingSends = {};

  Future<void> connect() async {
    try {
      if (_closed) {
        throw const ApiException(409, 'CHAT_CLOSED', 'CHZZK chat connection closed.');
      }
      final chatChannelId = await _api.getChatChannelId(
        channelId,
        credentials: _credentials,
      );
      if (chatChannelId == null || chatChannelId.isEmpty) {
        throw const ApiException(409, 'CHAT_UNAVAILABLE', 'CHZZK chat is not currently available.');
      }
      _chatChannelId = chatChannelId;
      if (_credentials != null) {
        final user = await _api.validateCredentials(_credentials!);
        _uid = user.userIdHash;
      }
      _access = await _api.getChatAccess(chatChannelId, credentials: _credentials);
      if (_closed) {
        throw const ApiException(409, 'CHAT_CLOSED', 'CHZZK chat connection closed.');
      }

      final socket = IOWebSocketChannel.connect(_config.chatSocketUri(chatChannelId));
      _socket = socket;
      await socket.ready.timeout(const Duration(seconds: 12));
      if (_closed) {
        throw const ApiException(409, 'CHAT_CLOSED', 'CHZZK chat connection closed.');
      }
      _subscription = socket.stream.listen(
        _handleRaw,
        onDone: _handleDisconnect,
        onError: (_) => _handleDisconnect(),
      );
      _handshake = Completer<void>();
      _send(ChatProtocol.connectFrame(
        chatChannelId: chatChannelId,
        accessToken: _access!.accessToken,
        uid: _uid,
      ));
      await _handshake!.future.timeout(const Duration(seconds: 12));
    } catch (_) {
      await close();
      rethrow;
    }
  }

  int _nextTid() => ++_tid;

  void _send(Map<String, dynamic> frame) {
    final socket = _socket;
    if (_closed || socket == null) {
      throw const ApiException(409, 'CHAT_NOT_READY', 'CHZZK chat is not connected.');
    }
    socket.sink.add(jsonEncode(frame));
  }

  void _handleRaw(dynamic raw) {
    if (_closed) return;
    try {
      final text = raw is String ? raw : utf8.decode(raw as List<int>);
      final frame = Map<String, dynamic>.from(jsonDecode(text) as Map);
      final cmd = (frame['cmd'] as num?)?.toInt();
      final body = frame['bdy'];
      switch (cmd) {
        case ChatProtocol.ping:
          _send(ChatProtocol.pongFrame());
          break;
        case ChatProtocol.connected:
          final sid = body is Map ? body['sid'] as String? : null;
          if (sid == null || sid.isEmpty) {
            _failHandshake(const ApiException(
              502,
              'CHAT_HANDSHAKE_FAILED',
              'CHZZK did not return a chat session ID.',
            ));
            return;
          }
          _sid = sid;
          _connected = true;
          onStatus('connected');
          if (_handshake?.isCompleted == false) _handshake!.complete();
          _resetPingTimer();
          try {
            _send(ChatProtocol.recentChatFrame(
              chatChannelId: _chatChannelId!,
              sid: sid,
              tid: _nextTid(),
            ));
          } catch (_) {
            // Live messages still work if recent-history retrieval fails.
          }
          break;
        case ChatProtocol.sendChatAck:
          _handleSendAck(frame);
          break;
        case ChatProtocol.chat:
        case ChatProtocol.recentChat:
        case ChatProtocol.donation:
          _handleMessageBatch(cmd!, body, isRecent: cmd == ChatProtocol.recentChat);
          break;
        case ChatProtocol.notice:
          if (body is Map && body.isNotEmpty) {
            final notice = parseChatMessage('notice', body.cast<String, dynamic>());
            if (notice != null) onNotice(notice);
          } else {
            onNotice(null);
          }
          break;
      }
      if (cmd != null && cmd != ChatProtocol.pong) _resetPingTimer();
    } catch (_) {
      // Ignore malformed individual frames without dropping the whole chat.
    }
  }

  void _handleMessageBatch(int cmd, dynamic body, {required bool isRecent}) {
    final notice = body is Map ? body['notice'] : null;
    if (notice is Map && notice.isNotEmpty) {
      final parsedNotice = parseChatMessage('notice', notice.cast<String, dynamic>());
      if (parsedNotice != null) onNotice(parsedNotice);
    }
    final messages = body is Map ? body['messageList'] : body;
    if (messages is! List) return;
    for (final raw in messages.whereType<Map>()) {
      final type = (raw['msgTypeCode'] ?? raw['messageTypeCode']) as num?;
      final kind = switch (cmd) {
        ChatProtocol.donation => 'donation',
        _ when type?.toInt() == 10 => 'donation',
        _ when type?.toInt() == 11 => 'subscription',
        _ when type?.toInt() == 30 => 'systemMessage',
        _ => 'chat',
      };
      final message = parseChatMessage(kind, raw.cast<String, dynamic>(), isRecent: isRecent);
      if (message != null) onMessage(message);
    }
  }

  Future<void> sendChat(String message) async {
    final sid = _sid;
    final chatChannelId = _chatChannelId;
    final access = _access;
    if (!_connected || sid == null || chatChannelId == null) {
      throw const ApiException(409, 'CHAT_NOT_READY', 'Wait for CHZZK chat to connect.');
    }
    if (_uid == null) {
      throw const ApiException(401, 'AUTH_REQUIRED', 'Sign in with Naver before sending chat.');
    }
    if (access == null || access.extraToken.isEmpty) {
      throw const ApiException(409, 'CHAT_TOKEN_MISSING', 'CHZZK did not provide a chat send token.');
    }
    final tid = _nextTid();
    final key = '$tid';
    final completer = Completer<void>();
    _pendingSends[key] = completer;
    try {
      _send(ChatProtocol.sendChatFrame(
        chatChannelId: chatChannelId,
        sid: sid,
        tid: tid,
        message: message,
        extraToken: access.extraToken,
      ));
    } catch (_) {
      _pendingSends.remove(key);
      rethrow;
    }
    return completer.future.timeout(
      const Duration(seconds: 12),
      onTimeout: () {
        _pendingSends.remove(key);
        throw const ApiException(
          504,
          'CHAT_SEND_TIMEOUT',
          'CHZZK did not acknowledge the message in time.',
        );
      },
    );
  }

  void _handleSendAck(Map<String, dynamic> frame) {
    final body = frame['bdy'];
    final bodyMap = body is Map ? body : const {};
    final tid = '${frame['tid'] ?? bodyMap['tid'] ?? ''}';
    final pending = _pendingSends.remove(tid);
    if (pending == null || pending.isCompleted) return;
    final code = (frame['retCode'] ?? bodyMap['retCode']) as num?;
    if (code == null || code == 0) {
      pending.complete();
    } else {
      pending.completeError(ApiException(
        code == 401 || code == 403 ? 401 : 400,
        'CHAT_SEND_REJECTED',
        'CHZZK rejected the message (code $code).',
      ));
    }
  }

  void _resetPingTimer() {
    _pingTimer?.cancel();
    if (_closed || !_connected) return;
    _pingTimer = Timer(const Duration(seconds: 20), () {
      if (_closed) return;
      try {
        _send(ChatProtocol.pingFrame());
        _resetPingTimer();
      } catch (_) {
        _handleDisconnect();
      }
    });
  }

  void _failHandshake(ApiException error) {
    if (_handshake?.isCompleted == false) _handshake!.completeError(error);
  }

  void _failPendingSends() {
    for (final pending in _pendingSends.values) {
      if (!pending.isCompleted) {
        pending.completeError(
          const ApiException(409, 'CHAT_DISCONNECTED', 'CHZZK chat disconnected before acknowledgement.'),
        );
      }
    }
    _pendingSends.clear();
  }

  void _handleDisconnect() {
    if (_closed || _disconnectNotified) return;
    _disconnectNotified = true;
    _connected = false;
    _pingTimer?.cancel();
    _failHandshake(const ApiException(409, 'CHAT_DISCONNECTED', 'CHZZK chat disconnected.'));
    _failPendingSends();
    onDisconnected();
  }

  Future<void> close() async {
    // Cleanup remains idempotent but must also cover a socket created after an
    // earlier close while the asynchronous connect sequence was still running.
    if (_closed && _socket == null && _subscription == null) return;
    _closed = true;
    _connected = false;
    _pingTimer?.cancel();
    _failHandshake(const ApiException(409, 'CHAT_CLOSED', 'CHZZK chat connection closed.'));
    _failPendingSends();
    await _subscription?.cancel();
    _subscription = null;
    final socket = _socket;
    _socket = null;
    if (socket != null) {
      await socket.sink.close().timeout(
        const Duration(seconds: 2),
        onTimeout: () {},
      );
    }
    _credentials?.clear();
    _credentials = null;
    _access = null;
  }
}
