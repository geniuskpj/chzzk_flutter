import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../models/auth_models.dart';

/// Reads Naver's native WebView cookie jar. No duplicate cookie copy is written
/// to Flutter preferences, files, or secure storage.
abstract interface class NaverCredentialStore {
  Future<NaverCredentials?> readCredentials();
  Future<void> clear();
}

class WebViewNaverCredentialStore implements NaverCredentialStore {
  static final _chzzkUri = WebUri('https://chzzk.naver.com/');

  @override
  Future<NaverCredentials?> readCredentials() async {
    final cookies = await CookieManager.instance().getCookies(url: _chzzkUri);
    String? nidAuth;
    String? nidSession;
    for (final cookie in cookies) {
      if (cookie.name == 'NID_AUT') nidAuth = cookie.value;
      if (cookie.name == 'NID_SES') nidSession = cookie.value;
    }
    if (nidAuth?.isNotEmpty != true || nidSession?.isNotEmpty != true) return null;
    final credentials = NaverCredentials(nidAuth: nidAuth!, nidSession: nidSession!);
    return credentials.isValid ? credentials : null;
  }

  @override
  Future<void> clear() => CookieManager.instance().deleteAllCookies();
}
