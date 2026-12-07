abstract final class SeekGuard {
  static const defaultBackWindow = Duration(minutes: 10);

  static Duration clamp({
    required Duration target,
    required Duration position,
    required Duration buffer,
    Duration backWindow = defaultBackWindow,
  }) {
    var start = position - backWindow;
    if (start < Duration.zero) start = Duration.zero;

    var end = buffer;
    if (end < position) end = position;
    if (end > position) {
      final ahead = end - position;
      // Leave a small live-edge margin instead of asking mpv to seek into data
      // that has not arrived yet. If there is less than 1s ahead, stay put.
      end = ahead <= const Duration(seconds: 1) ? position : end - const Duration(seconds: 1);
    }

    if (target < start) return start;
    if (target > end) return end;
    return target;
  }
}
