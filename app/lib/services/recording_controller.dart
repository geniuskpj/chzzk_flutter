import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path_provider/path_provider.dart';

import 'hls_playlist.dart';

class RecordingController extends ChangeNotifier {
  RecordingController(this._playlist);

  final HlsPlaylistService _playlist;
  final List<String> _chunks = [];
  Timer? _chunkTimer;
  Directory? _directory;
  bool _recording = false;
  bool _busy = false;
  int _sequence = 0;
  String? _currentFile;
  String? _lastMessage;

  bool get isRecording => _recording;
  bool get isBusy => _busy;
  String? get currentFile => _currentFile;
  String? get lastMessage => _lastMessage;
  List<String> get chunks => List.unmodifiable(_chunks);

  Future<Directory> _recordingsDirectory() async {
    final existing = _directory;
    if (existing != null) return existing;
    final external = await getExternalStorageDirectory();
    final base = external ?? await getApplicationDocumentsDirectory();
    final directory = Directory('${base.path}/recordings');
    await directory.create(recursive: true);
    _directory = directory;
    return directory;
  }

  Future<String> _extension(String sourceUrl) async {
    try {
      return switch (await _playlist.probe(sourceUrl)) {
        HlsStreamFormat.fragmentedMp4 => 'mp4',
        _ => 'ts',
      };
    } catch (_) {
      // MPEG-TS is the least surprising fallback for CHZZK HLS and does not
      // require an additional network request to block recording forever.
      return 'ts';
    }
  }

  Future<String> _newFile(String sourceUrl) async {
    final directory = await _recordingsDirectory();
    final extension = await _extension(sourceUrl);
    final timestamp = DateTime.now()
        .toUtc()
        .toIso8601String()
        .replaceAll(':', '-')
        .replaceAll('.', '-');
    final path = '${directory.path}/${timestamp}_${_sequence++}.$extension';
    return path;
  }

  Future<void> start(NativePlayer player, String sourceUrl) async {
    if (_recording || _busy) return;
    _busy = true;
    _lastMessage = null;
    notifyListeners();
    try {
      final path = await _newFile(sourceUrl);
      await player.setProperty('stream-record', path);
      _chunks
        ..clear()
        ..add(path);
      _currentFile = path;
      _recording = true;
      _lastMessage = 'Recording started';
      _chunkTimer = Timer.periodic(const Duration(minutes: 10), (_) {
        unawaited(_rotate(player, sourceUrl));
      });
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<void> _rotate(NativePlayer player, String sourceUrl) async {
    if (!_recording || _busy) return;
    _busy = true;
    notifyListeners();
    try {
      final path = await _newFile(sourceUrl);
      // stop() may have run while the file was being created. Do not restart
      // recording after the user explicitly stopped it.
      if (!_recording) return;
      // mpv closes the previous chunk before opening the next one. This is a
      // demuxer-level byte copy, not a video re-encode or a second download.
      await player.setProperty('stream-record', path);
      _chunks.add(path);
      _currentFile = path;
      _lastMessage = 'Started a new recording chunk';
    } catch (error) {
      _lastMessage = 'Recording chunk failed: $error';
      await stop(player);
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<List<String>> stop(NativePlayer player) async {
    if (!_recording && _currentFile == null) return chunks;
    _chunkTimer?.cancel();
    _chunkTimer = null;
    try {
      await player.setProperty('stream-record', '');
      _lastMessage = 'Recording saved: ${_chunks.length} chunk(s)';
    } finally {
      _recording = false;
      _currentFile = null;
      notifyListeners();
    }
    return chunks;
  }

  Future<String> saveBufferedClip(NativePlayer player, String sourceUrl) async {
    if (_busy) throw StateError('Another recording operation is in progress.');
    _busy = true;
    _lastMessage = null;
    notifyListeners();
    try {
      final end = player.state.position.inSeconds;
      if (end <= 0) throw StateError('There is no buffered clip to save yet.');
      final start = (end - 600).clamp(0, end);
      final path = await _newFile(sourceUrl);
      // This exports already received bytes without another download or a
      // re-encode. mpv may briefly pause while a large cache is dumped.
      await player.command(['dump-cache', '$start', '$end', path]);
      _lastMessage = 'Buffered clip saved: $path';
      return path;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _chunkTimer?.cancel();
    super.dispose();
  }
}
