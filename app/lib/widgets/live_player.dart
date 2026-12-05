import 'dart:async';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../models/live_detail.dart';
import 'common.dart';

class LiveVideoSection extends StatelessWidget {
  const LiveVideoSection({
    super.key,
    required this.loading,
    required this.live,
    required this.error,
    required this.onRetry,
  });

  final bool loading;
  final LiveDetail? live;
  final String? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final media = live?.preferredMedia;
    final Widget child;
    if (loading && live == null) {
      child = const Center(child: CircularProgressIndicator());
    } else if (error != null) {
      child = Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ErrorBanner(error!),
              const SizedBox(height: 12),
              FilledButton.tonalIcon(
                onPressed: onRetry,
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
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
                label: const Text('Check again'),
              ),
          ],
        ),
      );
    } else {
      child = LivePlayer(key: ValueKey(media.url), media: media);
    }
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: ColoredBox(color: Colors.black, child: child),
    );
  }
}

class LivePlayer extends StatefulWidget {
  const LivePlayer({super.key, required this.media});

  final LiveMedia media;

  @override
  State<LivePlayer> createState() => _LivePlayerState();
}

class _LivePlayerState extends State<LivePlayer> {
  late final Player _player;
  late final VideoController _controller;
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  List<VideoTrack> _tracks = const [];
  String _selectedTrackId = 'auto';
  bool _buffering = false;
  String? _error;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _player = Player();
    _controller = VideoController(_player);
    _subscriptions.add(_player.stream.tracks.listen((tracks) {
      if (!mounted) return;
      final unique = <String, VideoTrack>{};
      for (final track in tracks.video) {
        if (track.id != 'auto' && track.id != 'no') unique[track.id] = track;
      }
      setState(() {
        _tracks = unique.values.toList(growable: false);
        if (_selectedTrackId != 'auto' && !unique.containsKey(_selectedTrackId)) {
          _selectedTrackId = 'auto';
        }
      });
    }));
    _subscriptions.add(_player.stream.buffering.listen((buffering) {
      if (mounted) setState(() => _buffering = buffering);
    }));
    _subscriptions.add(_player.stream.error.listen((error) {
      if (mounted && error.isNotEmpty) setState(() => _error = error);
    }));
    unawaited(_open(widget.media));
  }

  @override
  void didUpdateWidget(covariant LivePlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.media.url != widget.media.url) unawaited(_open(widget.media));
  }

  Future<void> _open(LiveMedia media) async {
    final generation = ++_generation;
    if (mounted) {
      setState(() {
        _error = null;
        _selectedTrackId = 'auto';
      });
    }
    try {
      await _player.open(Media(media.url));
      if (generation != _generation) return;
      await _player.setVideoTrack(VideoTrack.auto());
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(() => _error = 'Could not open this live stream.');
      }
    }
  }

  Future<void> _selectTrack(String id) async {
    setState(() => _selectedTrackId = id);
    try {
      if (id == 'auto') {
        await _player.setVideoTrack(VideoTrack.auto());
        return;
      }
      VideoTrack? selectedTrack;
      for (final track in _tracks) {
        if (track.id == id) {
          selectedTrack = track;
          break;
        }
      }
      if (selectedTrack != null) await _player.setVideoTrack(selectedTrack);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not change video quality.');
    }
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
    return Stack(
      fit: StackFit.expand,
      children: [
        Video(controller: _controller, controls: MaterialVideoControls),
        Positioned(
          top: 8,
          right: 8,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.75),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: _selectedTrackId,
                  isDense: true,
                  dropdownColor: const Color(0xFF202020),
                  items: [
                    const DropdownMenuItem(value: 'auto', child: Text('Auto')),
                    ..._tracks.map(
                      (track) => DropdownMenuItem(
                        value: track.id,
                        child: Text(_trackLabel(track)),
                      ),
                    ),
                  ],
                  onChanged: (id) {
                    if (id != null) unawaited(_selectTrack(id));
                  },
                ),
              ),
            ),
          ),
        ),
        if (_buffering) const Center(child: CircularProgressIndicator()),
        if (_error != null)
          Positioned(
            left: 12,
            right: 12,
            bottom: 12,
            child: ErrorBanner(_error!),
          ),
      ],
    );
  }

  @override
  void dispose() {
    _generation += 1;
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    unawaited(_player.dispose());
    super.dispose();
  }
}
