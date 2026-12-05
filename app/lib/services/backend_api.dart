import '../models/auth_models.dart';
import '../models/channel_summary.dart';
import '../models/live_detail.dart';

class ChatAccessToken {
  const ChatAccessToken({required this.accessToken, required this.extraToken});

  final String accessToken;
  final String extraToken;
}

abstract interface class ChzzkApi {
  Future<List<ChannelSummary>> searchChannels(
    String keyword, {
    NaverCredentials? credentials,
  });

  Future<LiveDetail> getLiveDetail(
    String channelId, {
    NaverCredentials? credentials,
  });

  Future<NaverUser> validateCredentials(NaverCredentials credentials);

  Future<String?> getChatChannelId(
    String channelId, {
    NaverCredentials? credentials,
  });

  Future<ChatAccessToken> getChatAccess(
    String chatChannelId, {
    NaverCredentials? credentials,
  });
}

class ApiException implements Exception {
  const ApiException(this.statusCode, this.code, this.message);

  final int statusCode;
  final String code;
  final String message;

  bool get isAuthenticationError => statusCode == 401;

  @override
  String toString() => message;
}
