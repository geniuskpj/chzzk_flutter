import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../controllers/auth_controller.dart';
import '../controllers/chat_controller.dart';
import '../controllers/favorites_controller.dart';
import '../controllers/live_controller.dart';
import '../services/playback_platform.dart';
import '../widgets/channel_results.dart';
import '../widgets/chat_panel.dart';
import '../widgets/common.dart';
import '../widgets/live_player.dart';
import 'naver_login_screen.dart';
import 'settings_pane.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _searchController = TextEditingController();
  final GlobalKey _playerKey = GlobalKey();
  String? _chatKey;
  bool _searchSheetOpen = false;

  void _syncChat(String? channelId, AuthController auth) {
    final key = channelId == null ? null : '$channelId|${auth.sessionRevision}';
    if (key == _chatKey) return;
    _chatKey = key;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || key != _chatKey) return;
      unawaited(
        context.read<ChatController>().connect(
              channelId,
              credentials: auth.credentials,
            ),
      );
    });
  }

  Future<void> _performSearch([String? value]) async {
    final live = context.read<LiveController>();
    await live.search(value ?? _searchController.text);
    if (!mounted || live.selectedChannel == null || _searchSheetOpen) return;
    await _showSearchResults();
  }

  Future<void> _showSearchResults() async {
    if (_searchSheetOpen) return;
    _searchSheetOpen = true;
    final live = context.read<LiveController>();
    try {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (sheetContext) {
          return FractionallySizedBox(
            heightFactor: 0.82,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Search channels',
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                  child: TextField(
                    controller: _searchController,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: 'Search CHZZK channels',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: IconButton(
                        onPressed: () => unawaited(_performSearch()),
                        icon: const Icon(Icons.arrow_forward),
                      ),
                    ),
                    onSubmitted: (value) => unawaited(_performSearch(value)),
                  ),
                ),
                Expanded(
                  child: ChannelResults(
                    onSelected: (channel) {
                      Navigator.of(sheetContext).pop();
                      unawaited(live.selectChannel(channel));
                    },
                  ),
                ),
              ],
            ),
          );
        },
      );
    } finally {
      _searchSheetOpen = false;
    }
  }

  Future<void> _showSettings() async {
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      builder: (_) => const SettingsPane(),
    );
  }

  Future<void> _accountAction() async {
    final auth = context.read<AuthController>();
    if (!auth.isAuthenticated) {
      await showNaverLogin(context);
      return;
    }
    final signOut = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(auth.user!.nickname),
        content: const Text(
          'Sign out and clear Naver cookies saved by this app’s WebView?',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Sign out')),
        ],
      ),
    );
    if (signOut != true || !mounted) return;
    await auth.signOut();
  }

  AppBar _buildAppBar(LiveController live, AuthController auth) {
    return AppBar(
      title: const Text('CHZZK Viewer'),
      actions: [
        if (live.selectedChannel != null) ...[
          IconButton(
            tooltip: 'Search channels',
            onPressed: _showSearchResults,
            icon: const Icon(Icons.search),
          ),
          IconButton(
            tooltip: 'Refresh live details',
            onPressed: live.loadingLive ? null : () => unawaited(live.refresh()),
            icon: const Icon(Icons.refresh),
          ),
        ],
        IconButton(
          tooltip: 'Settings',
          onPressed: _showSettings,
          icon: const Icon(Icons.settings),
        ),
        if (auth.status == AuthStatus.authenticating || auth.status == AuthStatus.restoring)
          const Padding(
            padding: EdgeInsets.all(14),
            child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
          )
        else if (auth.isAuthenticated)
          IconButton(
            tooltip: '${auth.user!.nickname} — sign out',
            onPressed: _accountAction,
            icon: const Icon(Icons.account_circle),
          )
        else
          TextButton.icon(
            onPressed: _accountAction,
            icon: const Icon(Icons.login),
            label: const Text('Naver login'),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final live = context.watch<LiveController>();
    final auth = context.watch<AuthController>();
    // Watching uses the entire screen. Search is an overlay opened by the
    // transparent video icon rather than permanent title/search chrome.
    final hideFixedChrome = live.selectedChannel != null;
    _syncChat(live.selectedChannelId, auth);

    return PopScope(
      // Intercept back: return to the search/results view instead of exiting.
      canPop: live.selectedChannel == null,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        live.backToResults();
        unawaited(_showSearchResults());
      },
      child: Scaffold(
      appBar: hideFixedChrome ? null : _buildAppBar(live, auth),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            if (!hideFixedChrome)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: TextField(
                  controller: _searchController,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: 'Search CHZZK channels',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Clear search',
                          onPressed: _searchController.clear,
                          icon: const Icon(Icons.clear),
                        ),
                        IconButton(
                          tooltip: 'Search',
                          onPressed: () => unawaited(_performSearch()),
                          icon: const Icon(Icons.arrow_forward),
                        ),
                      ],
                    ),
                    isDense: true,
                  ),
                  onSubmitted: (value) => unawaited(_performSearch(value)),
                ),
              ),
            if (!hideFixedChrome && auth.errorMessage != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: ErrorBanner(auth.errorMessage!),
              ),
            Expanded(
              child: live.selectedChannel == null
                  ? const ChannelResults()
                  : WatchLayout(
                      playerKey: _playerKey,
                      onSearch: _showSearchResults,
                      onAccount: _accountAction,
                      onSettings: _showSettings,
                    ),
            ),
          ],
        ),
      ),
      ),
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }
}

class WatchLayout extends StatelessWidget {
  const WatchLayout({
    super.key,
    required this.playerKey,
    required this.onSearch,
    required this.onAccount,
    required this.onSettings,
  });

  final GlobalKey playerKey;
  final VoidCallback onSearch;
  final VoidCallback onAccount;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<LiveController>();
    final playback = context.watch<PlaybackPlatform>();
    final video = LiveVideoSection(
      playerKey: playerKey,
      loading: controller.loadingLive,
      live: controller.live,
      error: controller.liveError,
      onRefresh: controller.refresh,
      onSearch: onSearch,
    );
    final isPip = playback.isPip;
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 760 && !isPip;
        final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
        if (wide) {
          // Keep the video subtree stable between layouts: it must always
          // appear as the first child of the scroll column so PiP transitions
          // never unmount the player surface.
          return Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      video,
                      LiveHeader(onSearch: onSearch, onAccount: onAccount, onSettings: onSettings),
                    ],
                  ),
                ),
              ),
              const VerticalDivider(width: 1),
              const SizedBox(width: 360, child: ChatPanel()),
            ],
          );
        }
        // Phone / PiP: keep `video` pinned as the first child at all times.
        // PiP only hides the surrounding chrome instead of replacing the tree,
        // which would tear down the player and reset its buffer.
        return ColoredBox(
          color: const Color(0xFF000000),
          child: Column(
            children: [
              Offstage(offstage: keyboardOpen, child: video),
              if (!isPip) LiveHeader(onSearch: onSearch, onAccount: onAccount, onSettings: onSettings),
              if (!isPip && !keyboardOpen) const Divider(height: 1),
              if (!isPip)
                Expanded(
                  child: Offstage(
                    offstage: keyboardOpen,
                    child: const ChatPanel(),
                  ),
                )
              else
                const Expanded(child: SizedBox.expand()),
            ],
          ),
        );
      },
    );
  }
}

class LiveHeader extends StatelessWidget {
  const LiveHeader({
    super.key,
    required this.onSearch,
    required this.onAccount,
    required this.onSettings,
  });

  final VoidCallback onSearch;
  final VoidCallback onAccount;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<LiveController>();
    final auth = context.watch<AuthController>();
    final favorites = context.watch<FavoritesController>();
    final channel = controller.selectedChannel!;
    final live = controller.live;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          IconButton(
            tooltip: 'Search channels',
            onPressed: onSearch,
            icon: const Icon(Icons.search),
          ),
          ChannelAvatar(imageUrl: channel.channelImageUrl),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  live?.liveTitle.isNotEmpty == true ? live!.liveTitle : channel.channelName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                Text(
                  '${channel.channelName} · ${live?.concurrentUserCount ?? 0} watching'
                  '${live?.liveCategoryValue == null ? '' : ' · ${live!.liveCategoryValue}'}',
                  maxLines: 2,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Refresh live details',
            onPressed: controller.loadingLive ? null : () => unawaited(controller.refresh()),
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: favorites.isFavorite(channel.channelId) ? 'Remove from favorites' : 'Add to favorites',
            onPressed: () {
              unawaited(favorites.toggle(channel));
            },
            icon: Icon(
              favorites.isFavorite(channel.channelId) ? Icons.star : Icons.star_border,
              color: favorites.isFavorite(channel.channelId) ? Colors.amberAccent : null,
            ),
          ),
          IconButton(
            tooltip: 'Settings',
            onPressed: onSettings,
            icon: const Icon(Icons.settings),
          ),
          IconButton(
            tooltip: auth.isAuthenticated ? '${auth.user!.nickname} — sign out' : 'Naver login',
            onPressed: onAccount,
            icon: Icon(auth.isAuthenticated ? Icons.account_circle : Icons.login),
          ),
        ],
      ),
    );
  }
}
