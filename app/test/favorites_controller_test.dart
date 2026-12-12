import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stream_viewer/controllers/favorites_controller.dart';
import 'package:stream_viewer/models/channel_summary.dart';

const channel = ChannelSummary(
  channelId: 'channel-id',
  channelName: 'Streamer',
  channelImageUrl: 'https://example.com/avatar.png',
  followerCount: 123,
  openLive: true,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('favorites toggle and persist across reloads', () async {
    final first = FavoritesController();
    await first.load();
    expect(first.favorites, isEmpty);
    await first.toggle(channel);
    expect(first.isFavorite('channel-id'), isTrue);

    final second = FavoritesController();
    await second.load();
    expect(second.isFavorite('channel-id'), isTrue);
    expect(second.favorites.single.channelName, 'Streamer');
    await second.toggle(channel);
    expect(second.isFavorite('channel-id'), isFalse);
  });

  test('ChannelSummary round-trips through JSON', () {
    final decoded = ChannelSummary.fromJson(channel.toJson());
    expect(decoded.channelId, channel.channelId);
    expect(decoded.channelName, channel.channelName);
    expect(decoded.followerCount, channel.followerCount);
    expect(decoded.openLive, isTrue);
  });
}
