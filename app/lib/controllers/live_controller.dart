import 'package:flutter/foundation.dart';

import '../models/auth_models.dart';
import '../models/channel_summary.dart';
import '../models/live_detail.dart';
import '../services/backend_api.dart';

class LiveController extends ChangeNotifier {
  LiveController(this._api, {NaverCredentials? Function()? credentials})
      : _credentials = credentials ?? (() => null);

  final ChzzkApi _api;
  final NaverCredentials? Function() _credentials;

  List<ChannelSummary> _channels = [];
  ChannelSummary? _selectedChannel;
  LiveDetail? _live;
  bool _searching = false;
  bool _hasSearched = false;
  bool _loadingLive = false;
  String? _searchError;
  String? _liveError;
  int _searchGeneration = 0;
  int _liveGeneration = 0;
  bool _disposed = false;

  List<ChannelSummary> get channels => List.unmodifiable(_channels);
  ChannelSummary? get selectedChannel => _selectedChannel;
  LiveDetail? get live => _live;
  bool get searching => _searching;
  bool get hasSearched => _hasSearched;
  bool get loadingLive => _loadingLive;
  String? get searchError => _searchError;
  String? get liveError => _liveError;
  String? get selectedChannelId => _selectedChannel?.channelId;

  void _emit() {
    if (!_disposed) notifyListeners();
  }

  String _errorMessage(Object error, String fallback) {
    return error is ApiException ? error.message : fallback;
  }

  Future<void> search(String keyword) async {
    final query = keyword.trim();
    if (query.isEmpty) {
      _searchError = 'Enter a channel name.';
      _emit();
      return;
    }
    final generation = ++_searchGeneration;
    _searching = true;
    _hasSearched = true;
    _searchError = null;
    _emit();
    try {
      final result = await _api.searchChannels(query, credentials: _credentials());
      if (generation != _searchGeneration) return;
      _channels = result;
    } catch (error) {
      if (generation != _searchGeneration) return;
      _channels = [];
      _searchError = _errorMessage(error, 'Channel search failed.');
    } finally {
      if (generation == _searchGeneration) {
        _searching = false;
        _emit();
      }
    }
  }

  Future<void> selectChannel(ChannelSummary channel) async {
    _selectedChannel = channel;
    _live = null;
    _liveError = null;
    await _loadSelected();
  }

  Future<void> refresh() => _loadSelected();

  Future<void> _loadSelected() async {
    final channel = _selectedChannel;
    if (channel == null) return;
    final generation = ++_liveGeneration;
    _loadingLive = true;
    _liveError = null;
    _emit();
    try {
      final result = await _api.getLiveDetail(
        channel.channelId,
        credentials: _credentials(),
      );
      if (generation != _liveGeneration) return;
      _live = result;
    } catch (error) {
      if (generation != _liveGeneration) return;
      _liveError = _errorMessage(error, 'Could not load live details.');
    } finally {
      if (generation == _liveGeneration) {
        _loadingLive = false;
        _emit();
      }
    }
  }

  void backToResults() {
    _liveGeneration += 1;
    _selectedChannel = null;
    _live = null;
    _loadingLive = false;
    _liveError = null;
    _emit();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
