class NaverUser {
  const NaverUser({
    required this.nickname,
    required this.userIdHash,
    this.profileImageUrl,
    this.verifiedMark = false,
  });

  factory NaverUser.fromJson(Map<String, dynamic> json) {
    return NaverUser(
      nickname: json['nickname'] as String? ?? 'Naver user',
      userIdHash: json['userIdHash'] as String? ?? '',
      profileImageUrl: json['profileImageUrl'] as String?,
      verifiedMark: json['verifiedMark'] as bool? ?? false,
    );
  }

  final String nickname;
  final String userIdHash;
  final String? profileImageUrl;
  final bool verifiedMark;
}

class NaverCredentials {
  NaverCredentials({required this.nidAuth, required this.nidSession});

  String nidAuth;
  String nidSession;

  bool get isValid {
    bool validValue(String value) {
      return value.isNotEmpty &&
          value.length <= 4096 &&
          !RegExp(r'[\u0000-\u0020\u007f;]').hasMatch(value);
    }

    return validValue(nidAuth) && validValue(nidSession);
  }

  NaverCredentials clone() {
    return NaverCredentials(nidAuth: nidAuth, nidSession: nidSession);
  }

  void clear() {
    nidAuth = '';
    nidSession = '';
  }
}
