import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stream_viewer/services/hls_playlist.dart';

void main() {
  test('master playlist variants resolve relative URLs and parse quality metadata', () {
    final playlist = parseHlsPlaylist(
      'https://cdn.example.com/live/master.m3u8?token=abc',
      '''
#EXTM3U
#EXT-X-STREAM-INF:BANDWIDTH=4000000,RESOLUTION=1920x1080,FRAME-RATE=60.000
video/1080/playlist.m3u8?token=abc
#EXT-X-STREAM-INF:BANDWIDTH=900000,AVERAGE-BANDWIDTH=800000,RESOLUTION=640x360
https://cdn.example.com/live/video/360/playlist.m3u8?token=abc
''',
    );
    expect(playlist.isMaster, isTrue);
    expect(playlist.variants, hasLength(2));
    expect(playlist.variants[0].height, 1080);
    expect(playlist.variants[0].frameRate, 60);
    expect(
      playlist.variants[0].url,
      'https://cdn.example.com/live/video/1080/playlist.m3u8?token=abc',
    );
    expect(playlist.variants[1].bandwidth, 800000);
  });

  test('PiP selector chooses the highest allowed height or the lowest available', () {
    final playlist = parseHlsPlaylist(
      'https://cdn.example.com/master.m3u8',
      '''
#EXT-X-STREAM-INF:BANDWIDTH=4000000,RESOLUTION=1920x1080
1080.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=2000000,RESOLUTION=1280x720
720.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=900000,RESOLUTION=640x360
360.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=400000,RESOLUTION=426x240
240.m3u8
''',
    );
    expect(selectHlsVariant(playlist.variants, 360)?.height, 360);
    expect(selectHlsVariant(playlist.variants, 200)?.height, 240);
    expect(selectHlsVariant(playlist.variants, 0), isNull);
  });

  test('same-origin variant inherits a signed query only when it has none', () {
    final playlist = parseHlsPlaylist(
      'https://cdn.example.com/live/master.m3u8?token=abc',
      '''
#EXTM3U
#EXT-X-STREAM-INF:BANDWIDTH=900000,RESOLUTION=640x360
360.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=4000000,RESOLUTION=1920x1080
https://other.example.com/1080.m3u8
''',
    );
    expect(
      playlist.variants.firstWhere((variant) => variant.height == 360).url,
      'https://cdn.example.com/live/360.m3u8?token=abc',
    );
    expect(
      playlist.variants.firstWhere((variant) => variant.height == 1080).url,
      'https://other.example.com/1080.m3u8',
    );
  });

  test('Auto master probe resolves the actual fMP4 variant format', () async {
    final client = MockClient((request) async {
      if (request.url.path == '/master.m3u8') {
        return http.Response(
          '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=4000000,RESOLUTION=1920x1080\n1080.m3u8\n',
          200,
        );
      }
      if (request.url.path == '/1080.m3u8') {
        return http.Response(
          '#EXTM3U\n#EXT-X-MAP:URI="init.mp4"\n#EXTINF:2,\nseg-1.m4s\n',
          200,
        );
      }
      throw Exception('Unexpected URL: ${request.url}');
    });
    final format = await HlsPlaylistService(client: client).probe(
      'https://cdn.example.com/master.m3u8',
    );
    expect(format, HlsStreamFormat.fragmentedMp4);
  });

  test('recording format detection distinguishes TS and fragmented MP4', () {
    expect(detectHlsStreamFormat('#EXTM3U\n#EXTINF:2,\nseg-1.ts\n'), HlsStreamFormat.mpegTs);
    expect(
      detectHlsStreamFormat('#EXTM3U\n#EXT-X-MAP:URI="init.mp4"\n#EXTINF:2,\nseg-1.m4s\n'),
      HlsStreamFormat.fragmentedMp4,
    );
    expect(detectHlsStreamFormat('#EXTM3U\n'), HlsStreamFormat.unknown);
  });

  test('a media playlist without variants is not a master', () {
    final playlist = parseHlsPlaylist(
      'https://cdn.example.com/live.m3u8',
      '#EXTM3U\n#EXTINF:2.0,\nsegment.ts\n',
    );
    expect(playlist.isMaster, isFalse);
  });
}
