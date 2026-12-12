import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/auth_models.dart';
import '../services/backend_api.dart';
import '../services/naver_session_refresher.dart';
import '../services/session_storage.dart';

enum AuthStatus { restoring, unauthenticated, authenticating, authenticated }

class AuthController extends ChangeNotifier {
  AuthController(this._api, this._credentialStore, {this.sessionRefresher});

  final ChzzkApi _api;
  final NaverCredentialStore _credentialStore;
  final NaverSessionRefresher? sessionRefresher;
  Timer? _refreshTimer;

  AuthStatus _status = AuthStatus.restoring;
  NaverUser? _user;
  NaverCredentials? _credentials;
  String? _errorMessage;
  int _sessionRevision = 0;
  bool _disposed = false;

  AuthStatus get status => _status;
  NaverUser? get user => _user;
  String? get errorMessage => _errorMessage;
  int get sessionRevision => _sessionRevision;
  bool get isAuthenticated => _status == AuthStatus.authenticated && _user != null;

  /// Returns an owned copy so UI code can clear its own temporary credential
  /// object without erasing the session used by the direct CHZZK clients.
  NaverCredentials? get credentials => _credentials?.clone();

  void _emit() {
    if (!_disposed) notifyListeners();
  }

  void _setCredentials(NaverCredentials? credentials) {
    _credentials?.clear();
    _credentials = credentials;
    _sessionRevision += 1;
  }

  Future<void> restore() async {
    _status = AuthStatus.restoring;
    _errorMessage = null;
    _emit();
    NaverCredentials? saved;
    try {
      saved = await _credentialStore.readCredentials();
    } catch (_) {
      _status = AuthStatus.unauthenticated;
      _errorMessage = 'Could not read Naver’s native cookie store.';
      _emit();
      return;
    }
    if (saved == null) {
      _setCredentials(null);
      _status = AuthStatus.unauthenticated;
      _emit();
      return;
    }

    _setCredentials(saved);
    _startSessionRefresh();
    try {
      _user = await _api.validateCredentials(saved);
      _status = AuthStatus.authenticated;
    } on ApiException catch (error) {
      _status = AuthStatus.unauthenticated;
      _user = null;
      if (error.isAuthenticationError) {
        _setCredentials(null);
        await _clearNativeCookies();
        _errorMessage = 'Your Naver session expired. Sign in again.';
      } else {
        // Retain native cookies during a network outage for a later restore.
        _errorMessage = 'Could not verify the Naver session. Check your connection.';
      }
    } catch (_) {
      _status = AuthStatus.unauthenticated;
      _user = null;
      _errorMessage = 'Could not restore the Naver session.';
    }
    _emit();
  }

  Future<bool> signIn(NaverCredentials credentials) async {
    _status = AuthStatus.authenticating;
    _errorMessage = null;
    _emit();
    final candidate = credentials.clone();
    try {
      final user = await _api.validateCredentials(candidate);
      _setCredentials(candidate);
      _user = user;
      _status = AuthStatus.authenticated;
      _startSessionRefresh();
      _emit();
      return true;
    } on ApiException catch (error) {
      candidate.clear();
      _status = AuthStatus.unauthenticated;
      _user = null;
      _errorMessage = error.message;
      _emit();
      return false;
    } catch (_) {
      candidate.clear();
      _status = AuthStatus.unauthenticated;
      _user = null;
      _errorMessage = 'Sign-in failed. Try again.';
      _emit();
      return false;
    }
  }

  void _startSessionRefresh() {
    if (sessionRefresher == null) return;
    _refreshTimer?.cancel();
    // Keep the Naver SSO session warm while the app is in use.
    _refreshTimer = Timer.periodic(const Duration(hours: 6), (_) {
      unawaited(_silentRefresh());
    });
    // Run once shortly after login/restore completes.
    Timer(const Duration(seconds: 3), () {
      unawaited(_silentRefresh());
    });
  }

  Future<void> _silentRefresh() async {
    final refresher = sessionRefresher;
    if (refresher == null || _disposed || _status != AuthStatus.authenticated) return;
    try {
      final kept = await refresher.refresh();
      if (!kept) return; // reactively re-login via existing 401 handling
      final fresh = await _credentialStore.readCredentials();
      if (fresh == null) return;
      final user = await _api.validateCredentials(fresh);
      _setCredentials(fresh);
      _user = user;
      _emit();
    } catch (_) {
      // Silent refresh is best-effort. Expiry is handled reactively on 401s.
    }
  }

  Future<void> expireSession() async {
    _refreshTimer?.cancel();
    _refreshTimer = null;
    _setCredentials(null);
    _user = null;
    _status = AuthStatus.unauthenticated;
    _errorMessage = 'Your Naver session expired. Sign in again.';
    await _clearNativeCookies();
    _emit();
  }

  Future<void> _clearNativeCookies() async {
    try {
      await _credentialStore.clear();
    } catch (_) {
      // In-memory credentials are cleared even if the native cookie manager fails.
    }
  }

  Future<void> signOut() async {
    _refreshTimer?.cancel();
    _refreshTimer = null;
    _setCredentials(null);
    _user = null;
    _status = AuthStatus.unauthenticated;
    _errorMessage = null;
    await _clearNativeCookies();
    _emit();
  }

  @override
  void dispose() {
    _disposed = true;
    _refreshTimer?.cancel();
    _credentials?.clear();
    super.dispose();
  }
}
