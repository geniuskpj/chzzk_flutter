import 'package:flutter_test/flutter_test.dart';
import 'package:stream_viewer/models/chat_message.dart';
import 'package:stream_viewer/models/live_detail.dart';

void main() {
  test('live detail selects the backend preferred media and parses tracks', () {
    final detail = LiveDetail.fromJson({
      'channel': {'channelId': 'channel-id', 'channelName': 'Streamer'},
      'status': 'OPEN',
      'isLive': true,
      'liveTitle': 'Title',
      'concurrentUserCount': 42,
      'chatActive': true,
      'preferredMediaId': 'LLHLS',
      'media': [
        {'mediaId': 'HLS', 'protocol': 'HLS', 'url': 'https://cdn.example.com/hls.m3u8', 'tracks': []},
        {
          'mediaId': 'LLHLS',
          'protocol': 'HLS',
          'url': 'https://cdn.example.com/llhls.m3u8',
          'tracks': [
            {'id': '1080p', 'width': 1920, 'height': 1080, 'videoFrameRate': '60'},
          ],
        },
      ],
    });
    expect(detail.preferredMedia?.mediaId, 'LLHLS');
    expect(detail.preferredMedia?.tracks.single.height, 1080);
    expect(detail.channel.channelName, 'Streamer');
  });

  test('chat history deduplicates, keeps newest first, and enforces its limit', () {
    final history = ChatHistory(limit: 2);
    ChatMessage message(String id) => ChatMessage(
          id: id,
          kind: 'chat',
          nickname: 'Viewer',
          message: id,
          time: DateTime.fromMillisecondsSinceEpoch(0),
        );
    expect(history.add(message('one')), isTrue);
    expect(history.add(message('one')), isFalse);
    history.add(message('two'));
    history.add(message('three'));
    expect(history.messages.map((item) => item.id), ['three', 'two']);
    history.notice = message('notice');
    history.clear();
    expect(history.messages, isEmpty);
    expect(history.notice, isNull);
  });
}
