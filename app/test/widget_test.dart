import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stream_viewer/models/chat_message.dart';
import 'package:stream_viewer/widgets/chat_panel.dart';

void main() {
  testWidgets('chat tiles render the sender and message', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChatMessageTile(
            ChatMessage(
              id: 'message-id',
              kind: 'chat',
              nickname: 'Viewer',
              message: 'Hello CHZZK',
              time: DateTime.fromMillisecondsSinceEpoch(0),
            ),
          ),
        ),
      ),
    );
    final richText = tester.widget<RichText>(find.byType(RichText));
    expect(richText.text.toPlainText(), contains('Viewer'));
    expect(richText.text.toPlainText(), contains('Hello CHZZK'));
  });
}
