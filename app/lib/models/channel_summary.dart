class ChannelSummary {
  const ChannelSummary({
    required this.channelId,
    required this.channelName,
    this.channelImageUrl,
    this.verifiedMark = false,
    this.followerCount = 0,
    this.openLive = false,
  });

  factory ChannelSummary.fromJson(Map<String, dynamic> json) {
    return ChannelSummary(
      channelId: json['channelId'] as String? ?? '',
      channelName: json['channelName'] as String? ?? 'Unknown channel',
      channelImageUrl: json['channelImageUrl'] as String?,
      verifiedMark: json['verifiedMark'] as bool? ?? false,
      followerCount: (json['followerCount'] as num?)?.toInt() ?? 0,
      openLive: json['openLive'] as bool? ?? false,
    );
  }

  final String channelId;
  final String channelName;
  final String? channelImageUrl;
  final bool verifiedMark;
  final int followerCount;
  final bool openLive;

  Map<String, dynamic> toJson() => {
        'channelId': channelId,
        'channelName': channelName,
        'channelImageUrl': channelImageUrl,
        'verifiedMark': verifiedMark,
        'followerCount': followerCount,
        'openLive': openLive,
      };
}
