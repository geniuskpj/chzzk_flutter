import 'channel_summary.dart';

class EncodingTrack {
  const EncodingTrack({
    required this.id,
    this.width,
    this.height,
    this.videoBitRate,
    this.videoFrameRate,
    this.audioOnly = false,
  });

  factory EncodingTrack.fromJson(Map<String, dynamic> json) {
    return EncodingTrack(
      id: json['id'] as String? ?? '',
      width: (json['width'] as num?)?.toInt(),
      height: (json['height'] as num?)?.toInt(),
      videoBitRate: (json['videoBitRate'] as num?)?.toInt(),
      videoFrameRate: json['videoFrameRate'] as String?,
      audioOnly: json['audioOnly'] as bool? ?? false,
    );
  }

  final String id;
  final int? width;
  final int? height;
  final int? videoBitRate;
  final String? videoFrameRate;
  final bool audioOnly;
}

class LiveMedia {
  const LiveMedia({
    required this.mediaId,
    required this.protocol,
    required this.url,
    required this.tracks,
  });

  factory LiveMedia.fromJson(Map<String, dynamic> json) {
    return LiveMedia(
      mediaId: json['mediaId'] as String? ?? '',
      protocol: json['protocol'] as String? ?? 'HLS',
      url: json['url'] as String? ?? '',
      tracks: (json['tracks'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(EncodingTrack.fromJson)
          .toList(growable: false),
    );
  }

  final String mediaId;
  final String protocol;
  final String url;
  final List<EncodingTrack> tracks;
}

class LiveDetail {
  const LiveDetail({
    required this.channel,
    required this.status,
    required this.isLive,
    required this.liveTitle,
    required this.concurrentUserCount,
    required this.chatActive,
    required this.media,
    this.liveImageUrl,
    this.liveCategoryValue,
    this.preferredMediaId,
    this.adult = false,
  });

  factory LiveDetail.fromJson(Map<String, dynamic> json) {
    return LiveDetail(
      channel: ChannelSummary.fromJson(
        (json['channel'] as Map?)?.cast<String, dynamic>() ?? const {},
      ),
      status: json['status'] as String? ?? 'CLOSE',
      isLive: json['isLive'] as bool? ?? false,
      liveTitle: json['liveTitle'] as String? ?? '',
      liveImageUrl: json['liveImageUrl'] as String?,
      concurrentUserCount: (json['concurrentUserCount'] as num?)?.toInt() ?? 0,
      liveCategoryValue: json['liveCategoryValue'] as String?,
      preferredMediaId: json['preferredMediaId'] as String?,
      adult: json['adult'] as bool? ?? false,
      chatActive: json['chatActive'] as bool? ?? true,
      media: (json['media'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(LiveMedia.fromJson)
          .toList(growable: false),
    );
  }

  final ChannelSummary channel;
  final String status;
  final bool isLive;
  final String liveTitle;
  final String? liveImageUrl;
  final int concurrentUserCount;
  final String? liveCategoryValue;
  final String? preferredMediaId;
  final bool adult;
  final bool chatActive;
  final List<LiveMedia> media;

  LiveMedia? get preferredMedia {
    for (final item in media) {
      if (item.mediaId == preferredMediaId && item.url.isNotEmpty) return item;
    }
    return null;
  }
}
