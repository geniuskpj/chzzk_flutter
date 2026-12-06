import 'package:flutter_test/flutter_test.dart';
import 'package:stream_viewer/services/playback_recovery.dart';

void main() {
  test('retry policy is bounded and backs off', () {
    final policy = PlaybackRetryPolicy();
    final delays = List.generate(6, (_) => policy.nextDelaySeconds());
    expect(delays, [2, 4, 8, 16, 30, null]);
    expect(policy.attempts, PlaybackRetryPolicy.maxAttempts);
  });

  test('stable playback resets the retry budget', () {
    final policy = PlaybackRetryPolicy();
    policy.nextDelaySeconds();
    policy.nextDelaySeconds();
    policy.reset();
    expect(policy.attempts, 0);
    expect(policy.nextDelaySeconds(), 2);
  });
}
