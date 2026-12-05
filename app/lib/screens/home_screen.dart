import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../controllers/auth_controller.dart';
import '../controllers/chat_controller.dart';
import '../controllers/live_controller.dart';
import '../widgets/channel_results.dart';
import '../widgets/chat_panel.dart';
import '../widgets/common.dart';
import '../widgets/live_player.dart';
import 'naver_login_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _searchController = TextEditingController();
  String? _chatKey;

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

  @override
  Widget build(BuildContext context) {
    final live = context.watch<LiveController>();
    final auth = context.watch<AuthController>();
    _syncChat(live.selectedChannelId, auth);
    return Scaffold(
      appBar: AppBar(
        title: const Text('CHZZK Viewer'),
        actions: [
          if (live.selectedChannel != null)
            IconButton(
              tooltip: 'Refresh live details',
              onPressed: live.loadingLive ? null : () => unawaited(live.refresh()),
              icon: const Icon(Icons.refresh),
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
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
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
                        onPressed: () => unawaited(live.search(_searchController.text)),
                        icon: const Icon(Icons.arrow_forward),
                      ),
                    ],
                  ),
                  isDense: true,
                ),
                onSubmitted: (value) => unawaited(live.search(value)),
              ),
            ),
            if (auth.errorMessage != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: ErrorBanner(auth.errorMessage!),
              ),
            Expanded(
              child: live.selectedChannel == null
                  ? const ChannelResults()
                  : const WatchLayout(),
            ),
          ],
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
  const WatchLayout({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<LiveController>();
    final videoAndInfo = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        LiveVideoSection(
          loading: controller.loadingLive,
          live: controller.live,
          error: controller.liveError,
          onRetry: () => unawaited(controller.refresh()),
        ),
        const LiveHeader(),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 760) {
          return Row(
            children: [
              Expanded(child: SingleChildScrollView(child: videoAndInfo)),
              const VerticalDivider(width: 1),
              const SizedBox(width: 360, child: ChatPanel()),
            ],
          );
        }
        return Column(
          children: [
            videoAndInfo,
            const Divider(height: 1),
            const Expanded(child: ChatPanel()),
          ],
        );
      },
    );
  }
}

class LiveHeader extends StatelessWidget {
  const LiveHeader({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<LiveController>();
    final channel = controller.selectedChannel!;
    final live = controller.live;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconButton(
            tooltip: 'Back to results',
            onPressed: controller.backToResults,
            icon: const Icon(Icons.arrow_back),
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
        ],
      ),
    );
  }
}
