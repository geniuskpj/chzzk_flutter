import 'package:flutter_test/flutter_test.dart';
import 'package:stream_viewer/services/seek_guard.dart';

void main() {
  test('forward seeks stop before the live edge instead of refreshing', () {
    final result = SeekGuard.clamp(
      target: const Duration(minutes: 20),
      position: const Duration(minutes: 5),
      buffer: const Duration(minutes: 5, seconds: 30),
    );
    expect(result, const Duration(minutes: 5, seconds: 29));
  });

  test('forward seeks with no buffered headroom stay at the current position', () {
    final result = SeekGuard.clamp(
      target: const Duration(minutes: 20),
      position: const Duration(minutes: 5),
      buffer: const Duration(minutes: 5),
    );
    expect(result, const Duration(minutes: 5));
  });

  test('backward seeks are limited to the retained back window', () {
    final result = SeekGuard.clamp(
      target: Duration.zero,
      position: const Duration(minutes: 30),
      buffer: const Duration(minutes: 30),
    );
    expect(result, const Duration(minutes: 20));
  });

  test('seeks within the cache pass through unchanged', () {
    final result = SeekGuard.clamp(
      target: const Duration(minutes: 5, seconds: 20),
      position: const Duration(minutes: 5),
      buffer: const Duration(minutes: 6),
    );
    expect(result, const Duration(minutes: 5, seconds: 20));
  });
}
