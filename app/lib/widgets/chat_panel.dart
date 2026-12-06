import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../controllers/auth_controller.dart';
import '../controllers/chat_controller.dart';
import '../models/chat_message.dart';
import '../screens/naver_login_screen.dart';
import 'common.dart';

class ChatPanel extends StatefulWidget {
  const ChatPanel({super.key});

  @override
  State<ChatPanel> createState() => _ChatPanelState();
}

class _ChatPanelState extends State<ChatPanel> {
  final _composer = TextEditingController();

  Future<void> _send() async {
    final controller = context.read<ChatController>();
    final text = _composer.text;
    if (await controller.send(text)) _composer.clear();
  }

  String _statusLabel(ChatConnectionStatus status) {
    return switch (status) {
      ChatConnectionStatus.disconnected => 'Disconnected',
      ChatConnectionStatus.connecting => 'Connecting…',
      ChatConnectionStatus.connected => 'Connected',
      ChatConnectionStatus.reconnecting => 'Reconnecting…',
    };
  }

  @override
  Widget build(BuildContext context) {
    final chat = context.watch<ChatController>();
    final auth = context.watch<AuthController>();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              Icon(
                Icons.circle,
                size: 10,
                color: chat.status == ChatConnectionStatus.connected
                    ? Colors.greenAccent
                    : Colors.orangeAccent,
              ),
              const SizedBox(width: 8),
              Text('Chat · ${_statusLabel(chat.status)}'),
              const Spacer(),
              Text('${chat.messages.length}'),
            ],
          ),
        ),
        const Divider(height: 1),
        if (chat.notice != null)
          Container(
            width: double.infinity,
            color: Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.3),
            padding: const EdgeInsets.all(10),
            child: Text('📌 ${chat.notice!.message}'),
          ),
        Expanded(
          child: chat.messages.isEmpty
              ? const Center(child: Text('No chat messages yet.'))
              : ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  itemCount: chat.messages.length,
                  itemBuilder: (context, index) => ChatMessageTile(chat.messages[index]),
                ),
        ),
        if (chat.errorMessage != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: ErrorBanner(chat.errorMessage!),
          ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          child: auth.isAuthenticated
              ? Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _composer,
                        enabled: chat.canSend && !chat.sending,
                        maxLength: 100,
                        decoration: InputDecoration(
                          hintText: chat.canSend ? 'Send a message' : 'Connecting to chat…',
                          counterText: '',
                          isDense: true,
                        ),
                        onSubmitted: (_) => unawaited(_send()),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      onPressed: chat.canSend && !chat.sending ? () => unawaited(_send()) : null,
                      icon: chat.sending
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.send),
                    ),
                  ],
                )
              : SizedBox(
                  width: double.infinity,
                  child: FilledButton.tonalIcon(
                    onPressed: () => showNaverLogin(context),
                    icon: const Icon(Icons.login),
                    label: const Text('Sign in with Naver to chat'),
                  ),
                ),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _composer.dispose();
    super.dispose();
  }
}

class ChatMessageTile extends StatelessWidget {
  const ChatMessageTile(this.message, {super.key});

  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    final extra = switch (message.kind) {
      'donation' => ' · ${message.payAmount ?? 0} KRW',
      'subscription' => ' · ${message.month ?? 0} months',
      _ => '',
    };
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: RichText(
        text: TextSpan(
          style: DefaultTextStyle.of(context).style.copyWith(height: 1.3),
          children: [
            TextSpan(
              text: '${message.nickname}$extra\n',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: switch (message.kind) {
                  'donation' => Colors.amberAccent,
                  'subscription' => Colors.purpleAccent,
                  'systemMessage' => colors.primary,
                  _ => Colors.lightBlueAccent,
                },
              ),
            ),
            TextSpan(
              text: message.message,
              style: TextStyle(
                color: message.hidden ? colors.onSurfaceVariant : colors.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
