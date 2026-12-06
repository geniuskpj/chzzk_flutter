class PlaybackRetryPolicy {
  static const maxAttempts = 5;
  static const _delaysSeconds = [2, 4, 8, 16, 30];

  int _attempts = 0;

  int get attempts => _attempts;

  int? nextDelaySeconds() {
    if (_attempts >= maxAttempts) return null;
    final delay = _delaysSeconds[_attempts];
    _attempts += 1;
    return delay;
  }

  void reset() {
    _attempts = 0;
  }
}
