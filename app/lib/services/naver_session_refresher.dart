import 'dart:async';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// Best-effort silent refresh of the Naver SSO session that owns
/// NID_AUT/NID_SES.
///
/// Naver does not publish a cookie-renewal endpoint. Loading a first-party
/// Naver page through the shared native cookie jar lets Naver re-issue fresh
/// cookies when the SSO session is still alive, which extends the stored
/// session without user interaction. This never automates credentials.
class NaverSessionRefresher {
  static final _naverHomeUri = WebUri('https://www.naver.com/');
  static final _chzzkUri = WebUri('https://chzzk.naver.com/');

  /// Returns true when both required cookies are still present afterwards.
  Future<bool> refresh() async {
    final done = Completer<bool>();
    HeadlessInAppWebView? headless;
    try {
      headless = HeadlessInAppWebView(
        initialUrlRequest: URLRequest(url: _naverHomeUri),
        initialSettings: InAppWebViewSettings(
          javaScriptEnabled: true,
          incognito: false,
        ),
        onLoadStop: (controller, url) {
          if (!done.isCompleted) done.complete(true);
        },
        onReceivedError: (controller, request, error) {
          if (!done.isCompleted) done.complete(false);
        },
      );
      await headless.run();
      await done.future.timeout(
        const Duration(seconds: 12),
        onTimeout: () => false,
      );
    } catch (_) {
      return false;
    } finally {
      try {
        await headless?.dispose();
      } catch (_) {
        // Ignore disposal failures; the next refresh starts a fresh view.
      }
    }
    return _hasRequiredCookies();
  }

  Future<bool> _hasRequiredCookies() async {
    try {
      final cookies = await CookieManager.instance().getCookies(url: _chzzkUri);
      final names = {for (final c in cookies) c.name};
      return names.contains('NID_AUT') && names.contains('NID_SES');
    } catch (_) {
      return false;
    }
  }
}
