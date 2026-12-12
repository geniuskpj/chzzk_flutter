import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:media_kit/media_kit.dart';
import 'package:provider/provider.dart';

import 'config/api_config.dart';
import 'controllers/auth_controller.dart';
import 'controllers/chat_controller.dart';
import 'controllers/live_controller.dart';
import 'controllers/favorites_controller.dart';
import 'controllers/settings_controller.dart';
import 'screens/home_screen.dart';
import 'services/backend_api.dart';
import 'services/http_backend_api.dart';
import 'services/naver_session_refresher.dart';
import 'services/playback_platform.dart';
import 'services/session_storage.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  if (defaultTargetPlatform == TargetPlatform.android) {
    await InAppWebViewController.setWebContentsDebuggingEnabled(kDebugMode);
  }

  const config = ChzzkApiConfig();
  final api = HttpChzzkApi(config);
  final sessionRefresher = NaverSessionRefresher();
  final auth = AuthController(api, WebViewNaverCredentialStore(), sessionRefresher: sessionRefresher);
  final playbackPlatform = PlaybackPlatform();
  final settings = SettingsController();
  await playbackPlatform.initialize();
  await settings.load();
  runApp(
    MultiProvider(
      providers: [
        Provider<ChzzkApi>.value(value: api),
        ChangeNotifierProvider<FavoritesController>(
          create: (_) => FavoritesController()..load(),
        ),
        ChangeNotifierProvider<PlaybackPlatform>.value(value: playbackPlatform),
        ChangeNotifierProvider<SettingsController>.value(value: settings),
        ChangeNotifierProvider<AuthController>.value(value: auth),
        ChangeNotifierProvider<LiveController>(
          create: (_) => LiveController(api, credentials: () => auth.credentials),
        ),
        ChangeNotifierProvider<ChatController>(
          create: (_) => ChatController(
            api,
            config,
            onAuthExpired: auth.expireSession,
          ),
        ),
      ],
      child: const StreamViewerApp(),
    ),
  );
  unawaited(auth.restore());
}

class StreamViewerApp extends StatelessWidget {
  const StreamViewerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'CHZZK Viewer',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark,
      home: const HomeScreen(),
    );
  }
}
