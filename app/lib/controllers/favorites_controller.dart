import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/channel_summary.dart';

class FavoritesController extends ChangeNotifier {
  static const _storageKey = 'favorite_channels_v1';

  Map<String, ChannelSummary> _favorites = {};
  bool _loaded = false;

  bool get loaded => _loaded;
  List<ChannelSummary> get favorites {
    final list = _favorites.values.toList()
      ..sort((a, b) => a.channelName.compareTo(b.channelName));
    return list;
  }

  bool isFavorite(String channelId) => _favorites.containsKey(channelId);

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey);
      final parsed = <String, ChannelSummary>{};
      if (raw != null) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map) {
              final channel = ChannelSummary.fromJson(item.cast<String, dynamic>());
              if (channel.channelId.isNotEmpty) parsed[channel.channelId] = channel;
            }
          }
        }
      }
      _favorites = parsed;
    } catch (_) {
      _favorites = {};
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> toggle(ChannelSummary channel) async {
    if (channel.channelId.isEmpty) return;
    if (_favorites.containsKey(channel.channelId)) {
      _favorites.remove(channel.channelId);
    } else {
      _favorites[channel.channelId] = channel;
    }
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = jsonEncode(_favorites.values.map((item) => item.toJson()).toList());
      await prefs.setString(_storageKey, encoded);
    } catch (_) {
      // Preferences write failure should not lose the in-memory state.
    }
  }
}
