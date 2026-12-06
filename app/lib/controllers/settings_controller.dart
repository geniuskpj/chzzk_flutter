import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SettingsController extends ChangeNotifier {
  static const _pipHeightKey = 'pip_quality_height';

  int _pipHeight = 360;
  bool _loaded = false;

  int get pipHeight => _pipHeight;
  bool get loaded => _loaded;

  Future<void> load() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      _pipHeight = preferences.getInt(_pipHeightKey) ?? 360;
    } catch (_) {
      _pipHeight = 360;
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> setPipHeight(int height) async {
    if (!const [0, 360, 480, 720].contains(height) || height == _pipHeight) return;
    _pipHeight = height;
    notifyListeners();
    final preferences = await SharedPreferences.getInstance();
    await preferences.setInt(_pipHeightKey, height);
  }
}
