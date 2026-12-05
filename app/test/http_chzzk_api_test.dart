import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stream_viewer/config/api_config.dart';
import 'package:stream_viewer/models/auth_models.dart';
import 'package:stream_viewer/services/http_backend_api.dart';

void main() {
  test('live details are fetched directly with NID cookies and LL-HLS is preferred', () async {
    final client = MockClient((request) async {
      expect(request.url.host, 'api.chzzk.naver.com');
      expect(request.url.path, '/service/v2/channels/channel-id/live-detail');
      expect(request.headers['Cookie'], 'NID_AUT=private-a; NID_SES=private-s');
      expect(request.headers['User-Agent'], contains('Chrome'));
      final playback = {
        'media': [
          {'mediaId': 'HLS', 'protocol': 'HLS', 'path': 'https://cdn.example.com/hls.m3u8'},
          {
            'mediaId': 'LLHLS',
            'protocol': 'HLS',
            'path': 'https://cdn.example.com/llhls.m3u8',
            'encodingTrack': [
              {'encodingTrackId': '1080p', 'videoWidth': 1920, 'videoHeight': 1080},
            ],
          },
        ],
      };
      return http.Response(
        jsonEncode({
          'code': 200,
          'content': {
            'status': 'OPEN',
            'liveTitle': 'Live',
            'channel': {'channelId': 'channel-id', 'channelName': 'Streamer'},
            'livePlaybackJson': jsonEncode(playback),
          },
        }),
        200,
      );
    });
    final api = HttpChzzkApi(const ChzzkApiConfig(), client: client);
    final detail = await api.getLiveDetail(
      'channel-id',
      credentials: NaverCredentials(nidAuth: 'private-a', nidSession: 'private-s'),
    );
    expect(detail.isLive, isTrue);
    expect(detail.preferredMedia?.mediaId, 'LLHLS');
    expect(detail.preferredMedia?.tracks.single.height, 1080);
  });

  test('search and chat-token endpoints use their respective CHZZK hosts', () async {
    final hosts = <String>[];
    final client = MockClient((request) async {
      hosts.add(request.url.host);
      if (request.url.path.contains('access-token')) {
        return http.Response(
          jsonEncode({
            'code': 200,
            'content': {'accessToken': 'access', 'extraToken': 'extra'},
          }),
          200,
        );
      }
      return http.Response(
        jsonEncode({
          'code': 200,
          'content': {
            'data': [
              {
                'channel': {'channelId': 'channel-id', 'channelName': 'Streamer'},
              },
            ],
          },
        }),
        200,
      );
    });
    final api = HttpChzzkApi(const ChzzkApiConfig(), client: client);
    final channels = await api.searchChannels('test');
    final token = await api.getChatAccess('chat-id');
    expect(channels.single.channelName, 'Streamer');
    expect(token.extraToken, 'extra');
    expect(hosts, ['api.chzzk.naver.com', 'comm-api.game.naver.com']);
  });
}
