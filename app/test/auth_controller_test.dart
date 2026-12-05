import 'package:flutter_test/flutter_test.dart';
import 'package:stream_viewer/controllers/auth_controller.dart';
import 'package:stream_viewer/models/auth_models.dart';
import 'package:stream_viewer/models/channel_summary.dart';
import 'package:stream_viewer/models/live_detail.dart';
import 'package:stream_viewer/services/backend_api.dart';
import 'package:stream_viewer/services/session_storage.dart';

class MemoryCredentialStore implements NaverCredentialStore {
  NaverCredentials? saved;
  int clearCount = 0;

  @override
  Future<NaverCredentials?> readCredentials() async => saved?.clone();

  @override
  Future<void> clear() async {
    saved?.clear();
    saved = null;
    clearCount += 1;
  }
}

class FakeChzzkApi implements ChzzkApi {
  static const user = NaverUser(nickname: 'Tester', userIdHash: 'hash');

  @override
  Future<NaverUser> validateCredentials(NaverCredentials credentials) async => user;

  @override
  Future<List<ChannelSummary>> searchChannels(
    String keyword, {
    NaverCredentials? credentials,
  }) async => [];

  @override
  Future<LiveDetail> getLiveDetail(
    String channelId, {
    NaverCredentials? credentials,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<String?> getChatChannelId(
    String channelId, {
    NaverCredentials? credentials,
  }) async => null;

  @override
  Future<ChatAccessToken> getChatAccess(
    String chatChannelId, {
    NaverCredentials? credentials,
  }) {
    throw UnimplementedError();
  }
}

void main() {
  test('sign-in keeps an owned in-memory credential copy without duplicating it to storage', () async {
    final api = FakeChzzkApi();
    final store = MemoryCredentialStore();
    final auth = AuthController(api, store);
    final credentials = NaverCredentials(nidAuth: 'private-a', nidSession: 'private-s');
    final result = await auth.signIn(credentials);
    expect(result, isTrue);
    expect(auth.isAuthenticated, isTrue);
    expect(store.saved, isNull);

    final sessionCredentials = auth.credentials!;
    credentials.clear();
    expect(sessionCredentials.nidAuth, 'private-a');
    expect(sessionCredentials.nidSession, 'private-s');
    sessionCredentials.clear();
    expect(auth.credentials!.nidAuth, 'private-a');
    auth.dispose();
  });

  test('native cookies restore directly and sign-out clears their native store', () async {
    final api = FakeChzzkApi();
    final store = MemoryCredentialStore()
      ..saved = NaverCredentials(nidAuth: 'private-a', nidSession: 'private-s');
    final auth = AuthController(api, store);
    await auth.restore();
    expect(auth.status, AuthStatus.authenticated);
    expect(auth.user?.nickname, 'Tester');
    await auth.signOut();
    expect(store.clearCount, 1);
    expect(store.saved, isNull);
    expect(auth.credentials, isNull);
    expect(auth.status, AuthStatus.unauthenticated);
    auth.dispose();
  });
}
