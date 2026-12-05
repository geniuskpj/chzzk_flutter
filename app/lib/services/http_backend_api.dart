import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../models/auth_models.dart';
import '../models/channel_summary.dart';
import '../models/live_detail.dart';
import 'backend_api.dart';

class HttpChzzkApi implements ChzzkApi {
  HttpChzzkApi(this.config, {http.Client? client}) : _client = client ?? http.Client();

  final ChzzkApiConfig config;
  final http.Client _client;
  static const _timeout = Duration(seconds: 20);

  Future<Map<String, dynamic>> _get(
    Uri uri, {
    NaverCredentials? credentials,
  }) async {
    late http.Response response;
    try {
      final request = http.Request('GET', uri);
      // Do not forward NID cookies through redirects to another host.
      request.followRedirects = false;
      request.headers['Accept'] = 'application/json';
      request.headers['User-Agent'] = ChzzkApiConfig.userAgent;
      if (credentials != null) {
        if (!credentials.isValid) {
          throw const ApiException(400, 'INVALID_NAVER_CREDENTIALS', 'Naver cookies are invalid.');
        }
        request.headers['Cookie'] =
            'NID_AUT=${credentials.nidAuth}; NID_SES=${credentials.nidSession}';
      }
      final streamed = await _client.send(request).timeout(_timeout);
      response = await http.Response.fromStream(streamed);
    } on TimeoutException {
      throw const ApiException(0, 'NETWORK_TIMEOUT', 'CHZZK did not respond in time.');
    } on SocketException {
      throw const ApiException(0, 'NETWORK_ERROR', 'Could not reach CHZZK.');
    } on http.ClientException {
      throw const ApiException(0, 'NETWORK_ERROR', 'Could not reach CHZZK.');
    }

    if (response.statusCode >= 300 && response.statusCode < 400) {
      throw ApiException(
        credentials == null ? 502 : 401,
        credentials == null ? 'CHZZK_REDIRECT' : 'SESSION_EXPIRED',
        credentials == null
            ? 'CHZZK returned an unexpected redirect.'
            : 'Your Naver session expired. Sign in again.',
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final authFailure = response.statusCode == 401 || response.statusCode == 403;
      throw ApiException(
        authFailure ? 401 : 502,
        authFailure ? 'SESSION_EXPIRED' : 'CHZZK_HTTP_ERROR',
        authFailure ? 'Your Naver session expired. Sign in again.' : 'CHZZK rejected the request.',
      );
    }

    dynamic decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      throw const ApiException(502, 'INVALID_RESPONSE', 'CHZZK returned invalid JSON.');
    }
    if (decoded is! Map) {
      throw const ApiException(502, 'INVALID_RESPONSE', 'CHZZK returned an invalid response.');
    }
    return Map<String, dynamic>.from(decoded);
  }

  Map<String, dynamic>? _content(Map<String, dynamic> root) {
    final code = (root['code'] as num?)?.toInt() ?? 200;
    if (code == 42601) {
      throw const ApiException(
        401,
        'AUTH_REQUIRED',
        'Sign in with Naver to access age-restricted content.',
      );
    }
    if (code == 401 || code == 403) {
      throw const ApiException(401, 'SESSION_EXPIRED', 'Your Naver session expired. Sign in again.');
    }
    if (code != 200) {
      throw ApiException(
        code == 404 ? 404 : 502,
        'CHZZK_API_ERROR',
        'CHZZK could not complete the request (code $code).',
      );
    }
    final content = root['content'];
    if (content == null) return null;
    if (content is! Map) {
      throw const ApiException(502, 'INVALID_RESPONSE', 'CHZZK returned invalid content.');
    }
    return content.cast<String, dynamic>();
  }

  @override
  Future<List<ChannelSummary>> searchChannels(
    String keyword, {
    NaverCredentials? credentials,
  }) async {
    final root = await _get(
      config.apiUri('/service/v1/search/channels', {
        'keyword': keyword,
        'size': '20',
        'offset': '0',
      }),
      credentials: credentials,
    );
    final content = _content(root);
    final data = content?['data'] as List<dynamic>? ?? const [];
    return data
        .whereType<Map<String, dynamic>>()
        .map((item) => item['channel'])
        .whereType<Map<String, dynamic>>()
        .map(ChannelSummary.fromJson)
        .where((channel) => channel.channelId.isNotEmpty)
        .toList(growable: false);
  }

  @override
  Future<LiveDetail> getLiveDetail(
    String channelId, {
    NaverCredentials? credentials,
  }) async {
    final root = await _get(
      config.apiUri('/service/v2/channels/$channelId/live-detail'),
      credentials: credentials,
    );
    final content = _content(root);
    if (content == null) {
      throw const ApiException(404, 'CHANNEL_NOT_FOUND', 'The channel was not found.');
    }
    return _liveDetailFromContent(content, channelId);
  }

  LiveDetail _liveDetailFromContent(Map<String, dynamic> content, String channelId) {
    final playbackValue = content['livePlaybackJson'];
    Map<String, dynamic> playback = const {};
    if (playbackValue is String && playbackValue.isNotEmpty) {
      final decoded = jsonDecode(playbackValue);
      if (decoded is Map) playback = decoded.cast<String, dynamic>();
    } else if (playbackValue is Map) {
      playback = playbackValue.cast<String, dynamic>();
    }

    final media = (playback['media'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(_mediaFromJson)
        .whereType<LiveMedia>()
        .toList(growable: false);
    LiveMedia? preferred;
    for (final candidate in media) {
      if (candidate.mediaId.toUpperCase() == 'LLHLS') {
        preferred = candidate;
        break;
      }
    }
    preferred ??= _firstMedia(media, 'HLS') ?? _firstMedia(media, null);
    final status = content['status'] as String? ?? 'CLOSE';
    final channelJson = Map<String, dynamic>.from(
      (content['channel'] as Map?) ?? {'channelId': channelId},
    );
    channelJson['openLive'] = status == 'OPEN';

    return LiveDetail(
      channel: ChannelSummary.fromJson(channelJson),
      status: status,
      isLive: status == 'OPEN' && preferred != null,
      liveTitle: content['liveTitle'] as String? ?? '',
      liveImageUrl: content['liveImageUrl'] as String?,
      concurrentUserCount: (content['concurrentUserCount'] as num?)?.toInt() ?? 0,
      liveCategoryValue: content['liveCategoryValue'] as String?,
      preferredMediaId: preferred?.mediaId,
      adult: content['adult'] as bool? ?? false,
      chatActive: content['chatActive'] as bool? ?? true,
      media: media,
    );
  }

  LiveMedia? _firstMedia(List<LiveMedia> media, String? mediaId) {
    for (final candidate in media) {
      if (mediaId == null || candidate.mediaId.toUpperCase() == mediaId) return candidate;
    }
    return null;
  }

  LiveMedia? _mediaFromJson(Map<String, dynamic> json) {
    final url = json['path'] as String?;
    final mediaId = json['mediaId'] as String?;
    if (url == null || mediaId == null || Uri.tryParse(url)?.scheme != 'https') return null;
    return LiveMedia(
      mediaId: mediaId,
      protocol: json['protocol'] as String? ?? 'HLS',
      url: url,
      tracks: (json['encodingTrack'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(
            (track) => EncodingTrack(
              id: track['encodingTrackId'] as String? ?? '',
              width: (track['videoWidth'] as num?)?.toInt(),
              height: (track['videoHeight'] as num?)?.toInt(),
              videoBitRate: (track['videoBitRate'] as num?)?.toInt(),
              videoFrameRate: track['videoFrameRate'] as String?,
              audioOnly: track['audioOnly'] as bool? ?? false,
            ),
          )
          .toList(growable: false),
    );
  }

  @override
  Future<NaverUser> validateCredentials(NaverCredentials credentials) async {
    final root = await _get(
      config.gameUri('/v1/user/getUserStatus'),
      credentials: credentials,
    );
    final content = _content(root);
    final user = content == null ? null : NaverUser.fromJson(content);
    if (user == null || user.userIdHash.isEmpty || content?['loggedIn'] == false) {
      throw const ApiException(
        401,
        'NAVER_AUTH_INVALID',
        'The Naver session is invalid or expired. Sign in again.',
      );
    }
    return user;
  }

  @override
  Future<String?> getChatChannelId(
    String channelId, {
    NaverCredentials? credentials,
  }) async {
    final root = await _get(
      config.apiUri('/polling/v2/channels/$channelId/live-status'),
      credentials: credentials,
    );
    return _content(root)?['chatChannelId'] as String?;
  }

  @override
  Future<ChatAccessToken> getChatAccess(
    String chatChannelId, {
    NaverCredentials? credentials,
  }) async {
    final root = await _get(
      config.gameUri('/v1/chats/access-token', {
        'channelId': chatChannelId,
        'chatType': 'STREAMING',
      }),
      credentials: credentials,
    );
    final content = _content(root);
    final accessToken = content?['accessToken'] as String?;
    if (accessToken == null || accessToken.isEmpty) {
      throw const ApiException(409, 'CHAT_UNAVAILABLE', 'CHZZK chat is not available.');
    }
    return ChatAccessToken(
      accessToken: accessToken,
      extraToken: content?['extraToken'] as String? ?? '',
    );
  }
}
