import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class PlaybackPlatform extends ChangeNotifier {
  static const _channel = MethodChannel('app.streamviewer/playback');

  bool _initialized = false;
  bool _isPip = false;
  bool _pipSupported = false;
  bool _backgroundRequested = false;
  final Set<VoidCallback> _backgroundStopListeners = {};
  final Set<VoidCallback> _pipPlayPauseListeners = {};

  bool get isPip => _isPip;
  bool get pipSupported => _pipSupported;
  bool get backgroundRequested => _backgroundRequested;

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    _channel.setMethodCallHandler(_handleNativeCall);
    try {
      _pipSupported = await _channel.invokeMethod<bool>('isPipSupported') ?? false;
      _isPip = await _channel.invokeMethod<bool>('getPipState') ?? false;
    } on PlatformException {
      _pipSupported = false;
      _isPip = false;
    }
  }

  Future<void> _handleNativeCall(MethodCall call) async {
    switch (call.method) {
      case 'onPipChanged':
        _isPip = call.arguments as bool? ?? false;
        if (_isPip) _backgroundRequested = false;
        notifyListeners();
        break;
      case 'onBackgroundStop':
        _backgroundRequested = false;
        for (final listener in _backgroundStopListeners) {
          listener();
        }
        notifyListeners();
        break;
      case 'onPipPlayPause':
        for (final listener in _pipPlayPauseListeners) {
          listener();
        }
        break;
    }
  }

  void addBackgroundStopListener(VoidCallback listener) {
    _backgroundStopListeners.add(listener);
  }

  void removeBackgroundStopListener(VoidCallback listener) {
    _backgroundStopListeners.remove(listener);
  }

  void addPipPlayPauseListener(VoidCallback listener) {
    _pipPlayPauseListeners.add(listener);
  }

  void removePipPlayPauseListener(VoidCallback listener) {
    _pipPlayPauseListeners.remove(listener);
  }

  Future<void> setPlaybackState({
    required bool playing,
    bool stalled = false,
    required String title,
    int width = 16,
    int height = 9,
  }) {
    return _channel.invokeMethod<void>('setPlaybackState', {
      'playing': playing,
      'stalled': stalled,
      'title': title,
      'width': width,
      'height': height,
    }).catchError((_) {});
  }

  Future<bool> enterPip() async {
    if (!_pipSupported) return false;
    try {
      return await _channel.invokeMethod<bool>('enterPip') ?? false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> backgroundPlay() async {
    try {
      final result = await _channel.invokeMethod<bool>('backgroundPlay') ?? false;
      _backgroundRequested = result;
      notifyListeners();
      return result;
    } on PlatformException {
      return false;
    }
  }

  Future<void> stopBackground() {
    _backgroundRequested = false;
    return _channel.invokeMethod<void>('stopBackground').catchError((_) {});
  }
}
