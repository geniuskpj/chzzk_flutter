import 'dart:async';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:provider/provider.dart';

import '../config/api_config.dart';
import '../controllers/settings_controller.dart';
import '../models/live_detail.dart';
import '../services/hls_playlist.dart';
import '../services/playback_platform.dart';
import '../services/playback_recovery.dart';
import '../services/recording_controller.dart';
import '../services/seek_guard.dart';
import 'common.dart';

class LiveVideoSection extends StatelessWidget {
  const LiveVideoSection({
    super.key,
    required this.playerKey,
    required this.loading,
    required this.live,
    required this.error,
    required this.onRefresh,
    required this.onSearch,
  });

  final GlobalKey playerKey;
  final bool loading;
  final LiveDetail? live;
  final String? error;
  final Future<void> Function() onRefresh;
  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) {
    final media = live?.preferredMedia;
    final title = live?.liveTitle.isNotEmpty == true
        ? live!.liveTitle
        : live?.channel.channelName ?? 'Live stream';
    final Widget child;
    if (loading && live == null) {
      child = const Center(child: CircularProgressIndicator());
    } else if (error != null && media == null) {
      child = Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ErrorBanner(error!),
              const SizedBox(height: 12),
              FilledButton.tonalIcon(
                onPressed: () => unawaited(onRefresh()),
                icon: const Icon(Icons.refresh),
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    } else if (media == null) {
      child = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.podcasts_outlined, size: 44),
            const SizedBox(height: 10),
            Text(live == null ? 'No live details' : 'This channel is offline'),
            if (live != null)
              TextButton.icon(
                onPressed: () => unawaited(onRefresh()),
                icon: const Icon(Icons.refresh),
                label: const Text('Check again'),
              ),
          ],
        ),
      );
    } else {
      child = LivePlayer(
        key: playerKey,
        media: media,
        title: title,
        onRefresh: onRefresh,
        onSearch: onSearch,
      );
    }
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: ColoredBox(color: Colors.black, child: child),
    );
  }
}

class LivePlayer extends StatefulWidget {
  const LivePlayer({
    super.key,
    required this.media,
    required this.title,
    required this.onRefresh,
    required this.onSearch,
  });

  final LiveMedia media;
  final String title;
  final Future<void> Function() onRefresh;
  final VoidCallback onSearch;

  @override
  State<LivePlayer> createState() => _LivePlayerState();
}

class _LivePlayerState extends State<LivePlayer> {
  late final Player _player;
  late final VideoController _controller;
  late final PlaybackPlatform _platform;
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  final PlaybackRetryPolicy _retryPolicy = PlaybackRetryPolicy();
  final HlsPlaylistService _hlsPlaylist = HlsPlaylistService();
  late final RecordingController _recording;

  List<VideoTrack> _tracks = const [];
  List<HlsVariant> _variants = const [];
  String _selectedTrackId = 'auto';
  late String _activeSourceUrl;
  bool _wasPipMode = false;
  int _lastPipHeight = 0;
  bool _pipQualityChanged = false;
  String? _qualityBeforePip;
  bool _playing = false;
  bool _buffering = false;
  bool _recovering = false;
  String? _error;
  int _generation = 0;
  int _videoWidth = 16;
  int _videoHeight = 9;
  Timer? _retryTimer;
  Timer? _stableTimer;
  Timer? _watchdog;
  Duration? _lastPosition;
  DateTime? _lastProgress;
  bool _freshUrlRequested = false;
  bool _controlsVisible = true;
  Timer? _controlsTimer;
  double _dragDeltaX = 0;
  int _dragSeconds = 0;
  Duration? _dragPosition;
  Duration _bufferPosition = Duration.zero;
  String? _pendingRecoveryReason;
  Timer? _pipAutoResumeTimer;
  bool _pipAutoResumeUsed = false;

  @override
  void initState() {
    super.initState();
    _platform = context.read<PlaybackPlatform>();
    _platform.addBackgroundStopListener(_pauseFromNotification);
    _platform.addPipPlayPauseListener(_resumePlayback);
    _activeSourceUrl = widget.media.url;
    _recording = RecordingController(_hlsPlaylist)..addListener(_onRecordingChanged);
    _player = Player();
    _controller = VideoController(_player);
    _bufferPosition = _player.state.buffer;
    _subscriptions.add(_player.stream.buffer.listen(_onBuffer));
    _subscriptions.add(_player.stream.tracks.listen(_onTracks));
    _subscriptions.add(_player.stream.playing.listen(_onPlaying));
    _subscriptions.add(_player.stream.buffering.listen(_onBuffering));
    _subscriptions.add(_player.stream.position.listen(_onPosition));
    _subscriptions.add(_player.stream.videoParams.listen(_onVideoParams));
    _subscriptions.add(_player.stream.error.listen(_onPlaybackError));
    _watchdog = Timer.periodic(const Duration(seconds: 5), (_) => _checkStall());
    unawaited(_loadVariants());
    unawaited(_initializePlayback());
    _showControls();
  }

  NativePlayer? get _nativePlayer {
    final platform = _player.platform;
    return platform is NativePlayer ? platform : null;
  }

  void _onRecordingChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _initializePlayback() async {
    final native = _nativePlayer;
    if (native != null) {
      try {
        // A small forward target keeps latency low. The bounded back buffer is
        // approximately ten minutes at typical CHZZK bitrates, not a time guarantee.
        // Reconnect at the FFmpeg network layer first so a dropped segment
        // does not force a full stream reopen and wipe the cache. Never use
        // reconnect_streamed: it corrupts some gzipped HLS playlist responses.
        await native.setProperty('network-timeout', '10');
        await native.setProperty('cache', 'yes');
        // ~10s forward runway and 6s active prefetch for live edge; keeps
        // latency low while absorbing normal network jitter.
        await native.setProperty('cache-secs', '10');
        await native.setProperty('demuxer-readahead-secs', '6');
        await native.setProperty('cache-on-disk', 'no');
        await native.setProperty('cache-pause-wait', '2');
        await native.setProperty('cache-pause-initial', 'no');
        await native.setProperty('demuxer-max-bytes', '150MiB');
        await native.setProperty('demuxer-max-back-bytes', '192MiB');
        await native.setProperty('demuxer-seekable-cache', 'yes');
        await native.setProperty('demuxer-hysteresis-secs', '2');
        await native.setProperty(
          'demuxer-lavf-o',
          'reconnect=1,reconnect_on_network_error=1,reconnect_delay_max=5,'
              'seg_max_retry=3,max_reload=10',
        );
      } catch (_) {
        // Cache tuning is optional; playback must still start on older mpv builds.
      }
    }
    await _open(widget.media);
  }

  void _onTracks(Tracks tracks) {
    if (!mounted) return;
    final unique = <String, VideoTrack>{};
    for (final track in tracks.video) {
      if (track.id != 'auto' && track.id != 'no') unique[track.id] = track;
    }
    setState(() {
      _tracks = unique.values.toList(growable: false);
      if (_variants.isEmpty &&
          _selectedTrackId != 'auto' &&
          !unique.containsKey(_selectedTrackId)) {
        _selectedTrackId = 'auto';
      }
    });
  }

  void _onPlaying(bool playing) {
    if (!mounted) return;
    _playing = playing;
    if (playing) _lastProgress = DateTime.now();
    setState(() {});
    _syncNativePlayback();
  }

  void _onBuffering(bool buffering) {
    if (!mounted) return;
    _lastProgress ??= DateTime.now();
    setState(() => _buffering = buffering);
    _syncNativePlayback();
  }

  void _onPosition(Duration position) {
    if (_lastPosition == position) return;
    _lastPosition = position;
    _lastProgress = DateTime.now();
    if (mounted && _controlsVisible) setState(() {});
  }

  void _onBuffer(Duration buffer) {
    if (mounted) setState(() => _bufferPosition = buffer);
  }

  void _onVideoParams(VideoParams params) {
    final width = params.dw ?? params.w;
    final height = params.dh ?? params.h;
    if (width != null && width > 0) _videoWidth = width;
    if (height != null && height > 0) _videoHeight = height;
    _syncNativePlayback();
  }

  void _onPlaybackError(String error) {
    // mpv log messages are deliberately not handled here. Only the player's
    // actual error stream starts recovery; TCP/DNS log noise alone is non-fatal.
    if (error.isNotEmpty) _scheduleRecovery('Playback interrupted');
  }

  void _checkStall() {
    if (!_playing || _recovering) return;
    final progress = _lastProgress;
    if (progress != null && DateTime.now().difference(progress) > const Duration(seconds: 15)) {
      _scheduleRecovery('Stream stalled');
    }
  }

  bool get _isStalled {
    return _buffering || _recovering || _error != null || _pendingRecoveryReason != null;
  }

  void _syncNativePlayback() {
    unawaited(_platform.setPlaybackState(
      playing: _playing,
      stalled: _isStalled,
      title: widget.title,
      width: _videoWidth,
      height: _videoHeight,
    ));
  }

  void _pauseFromNotification() {
    unawaited(_player.pause());
  }

  @override
  void didUpdateWidget(covariant LivePlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.media.url != widget.media.url || oldWidget.title != widget.title) {
      if (oldWidget.title != widget.title) _syncNativePlayback();
      if (oldWidget.media.url != widget.media.url) {
        _activeSourceUrl = widget.media.url;
        _selectedTrackId = 'auto';
        unawaited(_loadVariants());
        unawaited(_open(widget.media));
      }
    }
  }

  Future<void> _loadVariants() async {
    final sourceUrl = widget.media.url;
    try {
      final playlist = await _hlsPlaylist.load(sourceUrl);
      if (!mounted || sourceUrl != widget.media.url) return;
      setState(() => _variants = playlist.variants);
    } catch (_) {
      if (!mounted || sourceUrl != widget.media.url) return;
      setState(() => _variants = const []);
    }
  }

  Future<void> _open(
    LiveMedia media, {
    bool recovery = false,
    String? recoveryReason,
    bool allowInPip = false,
  }) async {
    if (recovery && _platform.isPip && !allowInPip) {
      // The PiP state can change while a delayed retry is queued. Recovery is
      // never allowed to reopen a stream inside PiP.
      _pendingRecoveryReason = recoveryReason ?? 'Playback recovery';
      _schedulePipAutoResume();
      _syncNativePlayback();
      return;
    }
    if (_recording.isRecording) {
      final native = _nativePlayer;
      if (native != null) {
        try {
          await _recording.stop(native);
        } catch (_) {
          // A recording cleanup failure must not block stream recovery.
        }
      }
    }
    final generation = ++_generation;
    _retryTimer?.cancel();
    _retryTimer = null;
    _stableTimer?.cancel();
    if (!recovery) {
      _retryPolicy.reset();
      _freshUrlRequested = false;
    }
    _lastPosition = null;
    _lastProgress = DateTime.now();
    if (mounted) {
      setState(() {
        _recovering = true;
        _buffering = false;
        _error = null;
      });
    }
    if (recovery && _platform.isPip && !allowInPip) {
      _pendingRecoveryReason = recoveryReason ?? 'Playback recovery';
      _schedulePipAutoResume();
      _syncNativePlayback();
      return;
    }
    try {
      await _player.open(Media(
        _activeSourceUrl,
        httpHeaders: const {'User-Agent': ChzzkApiConfig.userAgent},
      ));
      if (generation != _generation) return;
      if (_variants.isEmpty && _selectedTrackId != 'auto') {
        await _applyNativeTrack(_selectedTrackId, updateSelection: false);
      }
      if (generation != _generation || !mounted) return;
      setState(() {
        _recovering = false;
        _error = null;
        _lastProgress = DateTime.now();
      });
      _syncNativePlayback();
      _stableTimer = Timer(const Duration(seconds: 30), () {
        _retryPolicy.reset();
        _freshUrlRequested = false;
      });
    } catch (_) {
      if (generation == _generation) _scheduleRecovery('Could not open the live stream');
    }
  }

  void _scheduleRecovery(String reason) {
    if (_platform.isPip) {
      // PiP must not clear/reopen the live cache merely because the small
      // window caused a transient stall. Resume recovery after PiP exits.
      _pendingRecoveryReason = reason;
      _schedulePipAutoResume();
      _syncNativePlayback();
      return;
    }
    if (!mounted || _retryTimer != null) return;
    final delay = _retryPolicy.nextDelaySeconds();
    if (delay == null) {
      setState(() {
        _recovering = false;
        _error = 'Playback failed after several attempts. Check your network/DNS and retry.';
      });
      if (!_freshUrlRequested) {
        _freshUrlRequested = true;
        // A fresh signed URL is requested only after same-URL retries are exhausted.
        unawaited(widget.onRefresh());
      }
      return;
    }
    setState(() {
      _recovering = true;
      _error = '$reason. Retrying in ${delay}s…';
    });
    _retryTimer = Timer(Duration(seconds: delay), () {
      _retryTimer = null;
      if (_platform.isPip) {
        _pendingRecoveryReason = reason;
        _schedulePipAutoResume();
        _syncNativePlayback();
        return;
      }
      unawaited(_open(widget.media, recovery: true, recoveryReason: reason));
    });
  }

  void _schedulePipAutoResume() {
    if (_pipAutoResumeUsed) return;
    _pipAutoResumeUsed = true;
    _pipAutoResumeTimer?.cancel();
    _pipAutoResumeTimer = Timer(const Duration(seconds: 12), () {
      // One attempt only. A later stall requires an explicit Resume action.
      if (_platform.isPip && _isStalled) {
        unawaited(_resumePlayback());
      }
    });
  }

  void _syncPipLifecycle(bool isPip) {
    if (isPip && !_wasPipMode) {
      _pipAutoResumeUsed = false;
      _pipAutoResumeTimer?.cancel();
    } else if (!isPip && _wasPipMode) {
      _pipAutoResumeTimer?.cancel();
      _pipAutoResumeUsed = false;
    }
    _wasPipMode = isPip;
  }

  void _showControls() {
    if (!mounted) return;
    _controlsTimer?.cancel();
    if (!_controlsVisible) setState(() => _controlsVisible = true);
    _controlsTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _controlsVisible = false);
    });
  }

  Future<void> _guardedSeek(Duration target) async {
    final position = _player.state.position;
    final guarded = SeekGuard.clamp(
      target: target,
      position: position,
      buffer: _bufferPosition,
    );
    if (guarded == position) {
      if (target != position && mounted) {
        setState(() => _error = target > position
            ? 'Live edge reached. Seeking stopped at the buffered limit.'
            : 'Back buffer limit reached.');
      }
      return;
    }
    try {
      await _player.seek(guarded);
    } catch (_) {
      if (mounted) setState(() => _error = 'Seek is available only inside the cached range.');
    }
  }

  void _onDoubleTapSeek(TapDownDetails details) {
    final width = context.size?.width ?? 1;
    final position = _player.state.position;
    if (details.localPosition.dx < width / 3) {
      unawaited(_guardedSeek(position - const Duration(seconds: 10)));
    } else if (details.localPosition.dx > width * 2 / 3) {
      unawaited(_guardedSeek(position + const Duration(seconds: 10)));
    } else {
      unawaited(_player.playOrPause());
    }
  }

  void _onSeekDragUpdate(DragUpdateDetails details) {
    final width = context.size?.width ?? 1;
    _dragDeltaX += details.delta.dx;
    _dragSeconds = (_dragDeltaX / width * 60).round();
    if (mounted) setState(() {});
  }

  void _onSeekDragEnd(DragEndDetails details) {
    final seconds = _dragSeconds;
    _dragDeltaX = 0;
    _dragSeconds = 0;
    if (seconds != 0) {
      unawaited(_guardedSeek(_player.state.position + Duration(seconds: seconds)));
    }
    if (mounted) setState(() {});
  }

  String _formatTime(Duration duration) {
    final minutes = duration.inMinutes;
    final seconds = duration.inSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  Future<void> _manualRetry() async {
    _retryTimer?.cancel();
    _retryTimer = null;
    _stableTimer?.cancel();
    _retryPolicy.reset();
    _freshUrlRequested = false;
    final previousUrl = widget.media.url;
    await widget.onRefresh();
    if (!mounted) return;
    if (previousUrl == widget.media.url) await _open(widget.media);
  }

  Future<void> _resumePlayback() async {
    _pipAutoResumeTimer?.cancel();
    _pipAutoResumeUsed = true;
    final reason = _pendingRecoveryReason ?? 'Resume playback';
    _pendingRecoveryReason = null;
    // This is an explicit recovery action, not a play/pause toggle. In
    // particular, a frozen player may still report playing == true.
    try {
      await _player.stop();
    } catch (_) {
      // Continue with a fresh open even if the previous source was already stopped.
    }
    await _open(
      widget.media,
      recovery: true,
      recoveryReason: reason,
      allowInPip: true,
    );
  }

  Future<void> _toggleRecording() async {
    final native = _nativePlayer;
    if (native == null) {
      setState(() => _error = 'Recording is unavailable on this platform.');
      return;
    }
    try {
      if (_recording.isRecording) {
        final chunks = await _recording.stop(native);
        if (mounted) setState(() => _error = 'Recording saved: ${chunks.length} chunk(s).');
      } else {
        await _recording.start(native, _activeSourceUrl);
        if (mounted) setState(() => _error = null);
      }
    } catch (error) {
      if (mounted) setState(() => _error = 'Recording failed: $error');
    }
  }

  Future<void> _saveBufferedClip() async {
    final native = _nativePlayer;
    if (native == null) {
      setState(() => _error = 'Clip export is unavailable on this platform.');
      return;
    }
    try {
      final path = await _recording.saveBufferedClip(native, _activeSourceUrl);
      if (mounted) setState(() => _error = 'Clip saved: $path');
    } catch (error) {
      if (mounted) setState(() => _error = 'Clip export failed: $error');
    }
  }

  Future<void> _selectQuality(String id) async {
    if (!mounted) return;
    if (id == 'auto') {
      setState(() {
        _selectedTrackId = 'auto';
        _activeSourceUrl = widget.media.url;
      });
      await _open(widget.media);
      return;
    }
    for (final variant in _variants) {
      if (variant.url == id) {
        setState(() {
          _selectedTrackId = id;
          _activeSourceUrl = variant.url;
        });
        // Opening the variant playlist is reliable even when libmpv exposes
        // only one decoder track for the entire HLS master playlist.
        await _open(widget.media);
        return;
      }
    }
    _activeSourceUrl = widget.media.url;
    await _applyNativeTrack(id);
  }

  Future<void> _applyNativeTrack(String id, {bool updateSelection = true}) async {
    try {
      if (id == 'auto') {
        await _player.setVideoTrack(VideoTrack.auto());
      } else {
        VideoTrack? selectedTrack;
        for (final track in _tracks) {
          if (track.id == id) {
            selectedTrack = track;
            break;
          }
        }
        if (selectedTrack != null) await _player.setVideoTrack(selectedTrack);
      }
      if (updateSelection && mounted) setState(() => _selectedTrackId = id);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not change video quality.');
    }
  }

  String? _pipTrackId(int maximumHeight) {
    if (maximumHeight <= 0) return 'auto';
    final variant = selectHlsVariant(_variants, maximumHeight);
    if (variant != null) return variant.url;
    final tracks = _tracks.where((track) => track.h != null).toList()
      ..sort((a, b) => b.h!.compareTo(a.h!));
    for (final track in tracks) {
      if (track.h! <= maximumHeight) return track.id;
    }
    return tracks.isEmpty ? null : tracks.last.id;
  }

  void _applyPipQuality(bool isPip, int maximumHeight) {
    final modeChanged = isPip != _wasPipMode;
    final settingChanged = maximumHeight != _lastPipHeight;

    if (modeChanged) {
      // Never reopen on a PiP transition: variant selection clears the cache.
      // A fixed setting is applied only when the user changes it in PiP, not
      // merely because PiP was entered or exited.
      if (!isPip && _pipQualityChanged && _qualityBeforePip != null) {
        final restore = _qualityBeforePip!;
        unawaited(_selectQuality(restore));
      }
      _pipQualityChanged = false;
      _qualityBeforePip = null;
    } else if (isPip && settingChanged && maximumHeight > 0) {
      // Changing the setting is an explicit user action. Apply it once and
      // remember the source only for this deliberate quality change.
      final target = _pipTrackId(maximumHeight);
      if (target != null && target != _selectedTrackId) {
        _qualityBeforePip ??= _selectedTrackId;
        _pipQualityChanged = true;
        unawaited(_selectQuality(target));
      }
    }
    _wasPipMode = isPip;
    _lastPipHeight = maximumHeight;
  }

  String _variantLabel(HlsVariant variant) {
    final parts = <String>[];
    if (variant.height != null) parts.add('${variant.height}p');
    if (variant.frameRate != null) parts.add('${variant.frameRate!.toStringAsFixed(0)} fps');
    if (variant.bandwidth != null) {
      parts.add('${(variant.bandwidth! / 1000000).toStringAsFixed(1)} Mbps');
    }
    return parts.isEmpty ? 'Variant' : parts.join(' · ');
  }

  String _trackLabel(VideoTrack track) {
    final parts = <String>[];
    final title = track.title;
    final fps = track.fps;
    final bitrate = track.bitrate;
    if (track.h != null) parts.add('${track.h}p');
    if (title != null && title.isNotEmpty) parts.add(title);
    if (fps != null) parts.add('${fps.toStringAsFixed(0)} fps');
    if (bitrate != null && bitrate > 0) {
      parts.add('${(bitrate / 1000000).toStringAsFixed(1)} Mbps');
    }
    return parts.isEmpty ? 'Track ${track.id}' : parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final isPip = context.watch<PlaybackPlatform>().isPip;
    final settings = context.watch<SettingsController>();
    _syncPipLifecycle(isPip);
    if (!isPip && _pendingRecoveryReason != null && _isStalled) {
      final reason = _pendingRecoveryReason!;
      _pendingRecoveryReason = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scheduleRecovery(reason);
      });
    } else if (!isPip && !_isStalled) {
      _pendingRecoveryReason = null;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _applyPipQuality(isPip, settings.pipHeight);
    });
    final optionIds = <String>{
      'auto',
      if (_variants.isNotEmpty) ..._variants.map((variant) => variant.url),
      if (_variants.isEmpty) ..._tracks.map((track) => track.id),
    };
    final selectedValue = optionIds.contains(_selectedTrackId) ? _selectedTrackId : 'auto';
    const controlsTheme = MaterialVideoControlsThemeData(
      displaySeekBar: false,
      seekGesture: false,
      seekOnDoubleTap: false,
      seekOnDoubleTapEnabledWhileControlsVisible: false,
      controlsHoverDuration: Duration(seconds: 3),
      automaticallyImplySkipNextButton: false,
      automaticallyImplySkipPreviousButton: false,
    );
    return Listener(
      onPointerDown: (_) => _showControls(),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onDoubleTapDown: _onDoubleTapSeek,
        onHorizontalDragUpdate: _onSeekDragUpdate,
        onHorizontalDragEnd: _onSeekDragEnd,
        child: Stack(
      fit: StackFit.expand,
      children: [
        MaterialVideoControlsTheme(
          normal: controlsTheme,
          fullscreen: controlsTheme,
          child: Video(
            controller: _controller,
            controls: isPip ? NoVideoControls : MaterialVideoControls,
          ),
        ),
        // In PiP the system window only shows the Flutter surface. Keep a
        // recovery affordance whenever playback is paused, stalled, or errored;
        // otherwise auto-hide after 3s like the rest of the controls.
        if (isPip && (_controlsVisible || !_playing || _isStalled || _error != null))
          Center(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.6),
                shape: BoxShape.circle,
              ),
              child: IconButton(
                tooltip: 'Resume stream',
                onPressed: () => unawaited(_resumePlayback()),
                icon: const Icon(Icons.play_arrow, size: 32),
              ),
            ),
          ),
        if (!isPip && _controlsVisible)
          Positioned(
            top: 8,
            left: 8,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.55),
                shape: BoxShape.circle,
              ),
              child: IconButton(
                tooltip: 'Search channels',
                onPressed: widget.onSearch,
                icon: const Icon(Icons.search, color: Colors.white),
              ),
            ),
          ),
        if (!isPip && _controlsVisible)
          Positioned(
            top: 8,
            right: 8,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.75),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: selectedValue,
                      isDense: true,
                      dropdownColor: const Color(0xFF202020),
                      items: [
                        const DropdownMenuItem(value: 'auto', child: Text('Auto')),
                        if (_variants.isNotEmpty)
                          ..._variants.map(
                            (variant) => DropdownMenuItem(
                              value: variant.url,
                              child: Text(_variantLabel(variant)),
                            ),
                          )
                        else
                          ..._tracks.map(
                            (track) => DropdownMenuItem(
                              value: track.id,
                              child: Text(_trackLabel(track)),
                            ),
                          ),
                      ],
                      onChanged: (id) {
                        if (id != null) unawaited(_selectQuality(id));
                      },
                    ),
                  ),
                  IconButton(
                    tooltip: _recording.isRecording ? 'Stop recording' : 'Record live video',
                    onPressed: _recording.isBusy ? null : () => unawaited(_toggleRecording()),
                    icon: Icon(
                      _recording.isRecording ? Icons.stop_circle : Icons.fiber_manual_record,
                      color: Colors.redAccent,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Save last 10 minutes',
                    onPressed: _recording.isBusy ? null : () => unawaited(_saveBufferedClip()),
                    icon: const Icon(Icons.save_alt),
                  ),
                  IconButton(
                    tooltip: 'Background play',
                    onPressed: () => unawaited(_platform.backgroundPlay()),
                    icon: const Icon(Icons.headphones),
                  ),
                  IconButton(
                    tooltip: 'Picture in picture',
                    onPressed: () => unawaited(_platform.enterPip()),
                    icon: const Icon(Icons.picture_in_picture_alt),
                  ),
                ],
              ),
            ),
          ),
        if (!isPip && _controlsVisible) ...[
          Positioned(
            left: 12,
            right: 12,
            bottom: 64,
            child: _buildSeekBar(),
          ),
          if (_dragSeconds != 0)
            Center(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.75),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    '${_dragSeconds > 0 ? '+' : ''}$_dragSeconds s',
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ),
        ],
        if (_error != null && !isPip)
          Positioned(
            left: 12,
            right: 12,
            bottom: 12,
            child: Card(
              color: Colors.black.withValues(alpha: 0.85),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: Row(
                  children: [
                    Expanded(child: Text(_error!, maxLines: 3)),
                    if (!_recovering)
                      TextButton(
                        onPressed: () => unawaited(_manualRetry()),
                        child: const Text('Retry'),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
  }

  Widget _buildSeekBar() {
    final position = _dragPosition ?? _lastPosition ?? _player.state.position;
    final buffer = _bufferPosition;
    final maximum = buffer > position ? buffer : position + const Duration(seconds: 1);
    final maximumMs = maximum.inMilliseconds.toDouble();
    final valueMs = position.inMilliseconds.toDouble().clamp(0.0, maximumMs).toDouble();
    return Row(
      children: [
        Text(_formatTime(position), style: const TextStyle(fontSize: 11)),
        const SizedBox(width: 8),
        Expanded(
          child: SliderTheme(
            data: const SliderThemeData(
              trackHeight: 2,
              thumbShape: RoundSliderThumbShape(enabledThumbRadius: 5),
              overlayShape: RoundSliderOverlayShape(overlayRadius: 10),
            ),
            child: Slider(
              min: 0.0,
              max: maximumMs,
              value: valueMs,
              onChanged: (value) {
                setState(() => _dragPosition = Duration(milliseconds: value.round()));
              },
              onChangeEnd: (value) {
                final target = Duration(milliseconds: value.round());
                _dragPosition = null;
                unawaited(_guardedSeek(target));
              },
            ),
          ),
        ),
        const SizedBox(width: 8),
        const Text('LIVE', style: TextStyle(fontSize: 11, color: Colors.greenAccent)),
      ],
    );
  }

  @override
  void dispose() {
    _generation += 1;
    _retryTimer?.cancel();
    _stableTimer?.cancel();
    _watchdog?.cancel();
    _controlsTimer?.cancel();
    _pipAutoResumeTimer?.cancel();
    _platform.removeBackgroundStopListener(_pauseFromNotification);
    _platform.removePipPlayPauseListener(_resumePlayback);
    _recording.removeListener(_onRecordingChanged);
    _hlsPlaylist.dispose();
    unawaited(_platform.setPlaybackState(playing: false, title: widget.title));
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    unawaited(_disposePlayer());
    super.dispose();
  }

  Future<void> _disposePlayer() async {
    final native = _nativePlayer;
    if (native != null && _recording.isRecording) {
      try {
        await _recording.stop(native);
      } catch (_) {
        // Continue releasing native playback resources.
      }
    }
    _recording.dispose();
    await _player.dispose();
  }
}
