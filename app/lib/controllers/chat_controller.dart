import 'dart:async';

import 'package:flutter/foundation.dart';

import '../config/api_config.dart';
import '../models/auth_models.dart';
import '../models/chat_message.dart';
import '../services/backend_api.dart';
import '../services/chzzk_chat_connection.dart';

enum ChatConnectionStatus { disconnected, connecting, connected, reconnecting }

class ChatController extends ChangeNotifier {
  ChatController(this._api, this._config, {Future<void> Function()? onAuthExpired})
      : _onAuthExpired = onAuthExpired;

  final ChzzkApi _api;
  final ChzzkApiConfig _config;
  final Future<void> Function()? _onAuthExpired;
  final ChatHistory _history = ChatHistory();

  ChatConnectionStatus _status = ChatConnectionStatus.disconnected;
  bool _canSend = false;
  bool _sending = false;
  String? _errorMessage;
  String? _channelId;
  NaverCredentials? _credentials;
  ChzzkChatConnection? _connection;
  bool _wantsConnection = false;
  int _generation = 0;
  int _reconnectAttempts = 0;
  Timer? _reconnectTimer;
  bool _disposed = false;

  ChatConnectionStatus get status => _status;
  bool get canSend => _canSend;
  bool get sending => _sending;
  String? get errorMessage => _errorMessage;
  List<ChatMessage> get messages => _history.messages;
  ChatMessage? get notice => _history.notice;

  void _emit() {
    if (!_disposed) notifyListeners();
  }

  bool _sameCredentials(NaverCredentials? other) {
    final current = _credentials;
    if (current == null || other == null) return current == null && other == null;
    return current.nidAuth == other.nidAuth && current.nidSession == other.nidSession;
  }

  Future<void> connect(String? channelId, {NaverCredentials? credentials}) async {
    if (channelId == _channelId && _sameCredentials(credentials) && _wantsConnection) return;
    await _closeSocket();
    _channelId = channelId;
    _credentials?.clear();
    _credentials = credentials?.clone();
    _history.clear();
    _errorMessage = null;
    _canSend = false;
    if (channelId == null) {
      _status = ChatConnectionStatus.disconnected;
      _emit();
      return;
    }
    _wantsConnection = true;
    _reconnectAttempts = 0;
    await _open();
  }

  Future<void> _open() async {
    final channelId = _channelId;
    if (!_wantsConnection || channelId == null) return;
    final generation = ++_generation;
    _status = _reconnectAttempts == 0
        ? ChatConnectionStatus.connecting
        : ChatConnectionStatus.reconnecting;
    _emit();
    final connection = ChzzkChatConnection(
      api: _api,
      config: _config,
      channelId: channelId,
      credentials: _credentials,
      onStatus: (status) {
        if (generation != _generation) return;
        _status = status == 'connected'
            ? ChatConnectionStatus.connected
            : ChatConnectionStatus.connecting;
        _canSend = _status == ChatConnectionStatus.connected && _credentials != null;
        if (_status == ChatConnectionStatus.connected) {
          _reconnectAttempts = 0;
          _errorMessage = null;
        }
        _emit();
      },
      onMessage: (message) {
        if (generation == _generation && _history.add(message)) _emit();
      },
      onNotice: (notice) {
        if (generation != _generation) return;
        _history.notice = notice;
        _emit();
      },
      onDisconnected: () => _socketEnded(generation),
    );
    _connection = connection;
    try {
      await connection.connect();
    } catch (error) {
      if (generation != _generation) return;
      if (error is ApiException) {
        _errorMessage = error.message;
        if (error.isAuthenticationError) _expireAuth();
      }
      _socketEnded(generation);
    }
  }

  void _expireAuth() {
    final callback = _onAuthExpired;
    if (callback != null) unawaited(callback());
  }

  void _socketEnded(int generation) {
    if (generation != _generation) return;
    _generation += 1;
    final connection = _connection;
    _connection = null;
    if (connection != null) unawaited(connection.close());
    _canSend = false;
    if (_wantsConnection) _scheduleReconnect();
  }

  void _scheduleReconnect() {
    if (!_wantsConnection || _reconnectTimer != null || _disposed) return;
    _status = ChatConnectionStatus.reconnecting;
    _emit();
    _reconnectAttempts += 1;
    final seconds = _reconnectAttempts <= 4 ? 1 << (_reconnectAttempts - 1) : 15;
    _reconnectTimer = Timer(Duration(seconds: seconds), () {
      _reconnectTimer = null;
      unawaited(_open());
    });
  }

  Future<bool> send(String text) async {
    final connection = _connection;
    final message = text.trim();
    if (_credentials == null) {
      _errorMessage = 'Sign in with Naver before sending chat.';
      _emit();
      return false;
    }
    if (connection == null) {
      _errorMessage = 'Wait for CHZZK chat to connect.';
      _emit();
      return false;
    }
    if (message.isEmpty || message.runes.length > 100 || message.contains(RegExp(r'[\r\n]'))) {
      _errorMessage = 'Enter one line containing 1 to 100 characters.';
      _emit();
      return false;
    }
    _sending = true;
    _errorMessage = null;
    _emit();
    try {
      await connection.sendChat(message);
      return true;
    } on ApiException catch (error) {
      _errorMessage = error.message;
      if (error.isAuthenticationError) _expireAuth();
      return false;
    } catch (_) {
      _errorMessage = 'Could not send the message.';
      return false;
    } finally {
      _sending = false;
      _emit();
    }
  }

  Future<void> _closeSocket() async {
    _wantsConnection = false;
    _generation += 1;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    final connection = _connection;
    _connection = null;
    if (connection != null) {
      try {
        await connection.close();
      } catch (_) {
        // A failed close must not prevent the next direct CHZZK connection.
      }
    }
  }

  Future<void> disconnect() => connect(null);

  @override
  void dispose() {
    _disposed = true;
    _wantsConnection = false;
    _reconnectTimer?.cancel();
    unawaited(_connection?.close());
    _credentials?.clear();
    _history.clear();
    super.dispose();
  }
}
