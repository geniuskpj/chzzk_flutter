import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:provider/provider.dart';

import '../controllers/auth_controller.dart';
import '../models/auth_models.dart';
import '../widgets/common.dart';

Future<void> showNaverLogin(BuildContext context) async {
  await Navigator.of(context).push<bool>(
    MaterialPageRoute<bool>(
      fullscreenDialog: true,
      builder: (_) => const NaverLoginScreen(),
    ),
  );
}

class NaverLoginScreen extends StatefulWidget {
  const NaverLoginScreen({super.key});

  @override
  State<NaverLoginScreen> createState() => _NaverLoginScreenState();
}

class _NaverLoginScreenState extends State<NaverLoginScreen> {
  static final _chzzkUri = WebUri('https://chzzk.naver.com/');
  Timer? _cookieTimer;
  bool _extracting = false;
  bool _signingIn = false;
  int _progress = 0;
  String? _pageError;

  @override
  void initState() {
    super.initState();
    _cookieTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      unawaited(_tryExtractCookies());
    });
  }

  Future<void> _tryExtractCookies() async {
    if (_extracting || _signingIn || !mounted) return;
    _extracting = true;
    try {
      final cookies = await CookieManager.instance().getCookies(url: _chzzkUri);
      if (!mounted) return;
      String? nidAuth;
      String? nidSession;
      for (final cookie in cookies) {
        if (cookie.name == 'NID_AUT') nidAuth = cookie.value;
        if (cookie.name == 'NID_SES') nidSession = cookie.value;
      }
      if (nidAuth?.isNotEmpty == true && nidSession?.isNotEmpty == true) {
        await _signIn(NaverCredentials(nidAuth: nidAuth!, nidSession: nidSession!));
      }
    } catch (_) {
      // Some Android/WebView versions cannot expose native cookies. The manual
      // fallback remains available and no JavaScript cookie access is attempted.
    } finally {
      _extracting = false;
    }
  }

  Future<void> _signIn(NaverCredentials credentials) async {
    if (_signingIn || !mounted) {
      credentials.clear();
      return;
    }
    setState(() {
      _signingIn = true;
      _pageError = null;
    });
    try {
      final success = await context.read<AuthController>().signIn(credentials);
      if (success && mounted) Navigator.of(context).pop(true);
    } finally {
      credentials.clear();
      if (mounted) setState(() => _signingIn = false);
    }
  }

  Future<void> _openManualFallback() async {
    final credentials = await Navigator.of(context).push<NaverCredentials>(
      MaterialPageRoute(builder: (_) => const ManualCredentialsScreen()),
    );
    if (credentials != null) {
      if (mounted) {
        await _signIn(credentials);
      } else {
        credentials.clear();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final authError = context.watch<AuthController>().errorMessage;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Sign in with Naver'),
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: _signingIn ? null : () => Navigator.of(context).pop(),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (_progress < 100 || _signingIn)
              LinearProgressIndicator(value: _signingIn ? null : _progress / 100),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Text(
                _signingIn
                    ? 'Validating your session with CHZZK…'
                    : 'Complete sign-in on Naver’s official page. CAPTCHA and 2FA remain under your control.',
              ),
            ),
            if (_pageError != null || authError != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: ErrorBanner(_pageError ?? authError!),
              ),
            Expanded(
              child: InAppWebView(
                initialUrlRequest: URLRequest(
                  url: WebUri('https://nid.naver.com/nidlogin.login'),
                ),
                initialSettings: InAppWebViewSettings(
                  javaScriptEnabled: true,
                  isInspectable: kDebugMode,
                  thirdPartyCookiesEnabled: true,
                  supportMultipleWindows: false,
                  javaScriptCanOpenWindowsAutomatically: false,
                  useShouldOverrideUrlLoading: true,
                  allowFileAccessFromFileURLs: false,
                  allowUniversalAccessFromFileURLs: false,
                  mixedContentMode: MixedContentMode.MIXED_CONTENT_NEVER_ALLOW,
                ),
                onProgressChanged: (_, progress) {
                  if (mounted) setState(() => _progress = progress);
                },
                onLoadStop: (_, url) => unawaited(_tryExtractCookies()),
                onUpdateVisitedHistory: (_, url, isReload) =>
                    unawaited(_tryExtractCookies()),
                onReceivedError: (_, request, error) {
                  if (mounted) {
                    setState(() => _pageError = 'The Naver login page could not be loaded.');
                  }
                },
                shouldOverrideUrlLoading: (_, action) async {
                  final scheme = action.request.url?.scheme;
                  return scheme == 'https'
                      ? NavigationActionPolicy.ALLOW
                      : NavigationActionPolicy.CANCEL;
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: TextButton.icon(
                onPressed: _signingIn ? null : _openManualFallback,
                icon: const Icon(Icons.key_outlined),
                label: const Text('Cookie capture failed? Enter cookies manually'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _cookieTimer?.cancel();
    super.dispose();
  }
}

class ManualCredentialsScreen extends StatefulWidget {
  const ManualCredentialsScreen({super.key});

  @override
  State<ManualCredentialsScreen> createState() => _ManualCredentialsScreenState();
}

class _ManualCredentialsScreenState extends State<ManualCredentialsScreen> {
  final _formKey = GlobalKey<FormState>();
  final _authController = TextEditingController();
  final _sessionController = TextEditingController();

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.of(context).pop(
      NaverCredentials(
        nidAuth: _authController.text.trim(),
        nidSession: _sessionController.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Manual cookie fallback')),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const Text(
                'Use this only if native cookie capture fails. Values are used directly by this app to call CHZZK and are not saved in Flutter preferences or files.',
              ),
              const SizedBox(height: 20),
              TextFormField(
                controller: _authController,
                obscureText: true,
                enableSuggestions: false,
                autocorrect: false,
                autofillHints: const [],
                maxLength: 4096,
                decoration: const InputDecoration(labelText: 'NID_AUT'),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'NID_AUT is required'
                    : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _sessionController,
                obscureText: true,
                enableSuggestions: false,
                autocorrect: false,
                autofillHints: const [],
                maxLength: 4096,
                decoration: const InputDecoration(labelText: 'NID_SES'),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'NID_SES is required'
                    : null,
              ),
              const SizedBox(height: 20),
              FilledButton(onPressed: _submit, child: const Text('Validate and sign in')),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _authController.dispose();
    _sessionController.dispose();
    super.dispose();
  }
}
