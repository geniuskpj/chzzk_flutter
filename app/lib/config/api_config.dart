class ChzzkApiConfig {
  const ChzzkApiConfig();

  static const _apiBase = 'https://api.chzzk.naver.com';
  static const _gameBase = 'https://comm-api.game.naver.com/nng_main';
  static const userAgent =
      'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

  Uri apiUri(String path, [Map<String, String>? queryParameters]) {
    return Uri.parse(_apiBase).replace(path: path, queryParameters: queryParameters);
  }

  Uri gameUri(String path, [Map<String, String>? queryParameters]) {
    final base = Uri.parse(_gameBase);
    return base.replace(path: '${base.path}$path', queryParameters: queryParameters);
  }

  Uri chatSocketUri(String chatChannelId) {
    final serverId = _chatServerId(chatChannelId);
    return Uri.parse('wss://kr-ss$serverId.chat.naver.com/chat');
  }

  static int _chatServerId(String chatChannelId) {
    final sum = chatChannelId.codeUnits.fold<int>(0, (total, unit) => total + unit);
    return sum.abs() % 9 + 1;
  }
}
