import 'package:flutter_test/flutter_test.dart';
import 'package:stream_viewer/config/api_config.dart';

void main() {
  const config = ChzzkApiConfig();

  test('REST endpoints are fixed CHZZK hosts, not a configurable backend', () {
    final search = config.apiUri('/service/v1/search/channels', {'keyword': '테스트'});
    expect(search.scheme, 'https');
    expect(search.host, 'api.chzzk.naver.com');
    expect(search.path, '/service/v1/search/channels');
    expect(search.queryParameters['keyword'], '테스트');

    final user = config.gameUri('/v1/user/getUserStatus');
    expect(user.host, 'comm-api.game.naver.com');
    expect(user.path, '/nng_main/v1/user/getUserStatus');
  });

  test('chat socket is derived from the CHZZK chat channel ID', () {
    final uri = config.chatSocketUri('channel-id');
    expect(uri.scheme, 'wss');
    expect(uri.host, 'kr-ss8.chat.naver.com');
    expect(uri.path, '/chat');
    expect(uri.hasQuery, isFalse);
  });
}
