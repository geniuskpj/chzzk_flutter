import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../controllers/favorites_controller.dart';
import '../controllers/live_controller.dart';
import '../models/channel_summary.dart';
import 'common.dart';

class ChannelResults extends StatelessWidget {
  const ChannelResults({super.key, this.onSelected});

  final void Function(ChannelSummary channel)? onSelected;

  Widget _tile(
    BuildContext context,
    LiveController controller,
    ChannelSummary channel,
    FavoritesController favorites,
  ) {
    final favorite = favorites.isFavorite(channel.channelId);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      leading: ChannelAvatar(imageUrl: channel.channelImageUrl),
      title: Row(
        children: [
          Flexible(child: Text(channel.channelName, overflow: TextOverflow.ellipsis)),
          if (channel.verifiedMark) ...const [
            SizedBox(width: 4),
            Icon(Icons.verified, size: 16, color: Colors.lightBlueAccent),
          ],
        ],
      ),
      subtitle: Text('${channel.followerCount} followers'),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: favorite ? 'Remove from favorites' : 'Add to favorites',
            icon: Icon(favorite ? Icons.star : Icons.star_border),
            color: favorite ? Colors.amberAccent : null,
            onPressed: () => unawaited(favorites.toggle(channel)),
          ),
          if (channel.openLive)
            const Chip(label: Text('LIVE'), visualDensity: VisualDensity.compact)
          else
            const Icon(Icons.chevron_right),
        ],
      ),
      onTap: () {
        if (onSelected != null) {
          onSelected!(channel);
        } else {
          unawaited(controller.selectChannel(channel));
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<LiveController>();
    final favorites = context.watch<FavoritesController>();
    if (controller.searching && controller.channels.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (controller.searchError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ErrorBanner(controller.searchError!),
        ),
      );
    }

    if (controller.channels.isEmpty) {
      // Fresh home screen: show favorites instead of an empty prompt.
      if (!controller.hasSearched && favorites.favorites.isNotEmpty) {
        return ListView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Text(
                'Favorites',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
            ),
            for (var i = 0; i < favorites.favorites.length; i++) ...[
              _tile(context, controller, favorites.favorites[i], favorites),
              if (i != favorites.favorites.length - 1)
                const Divider(height: 1, indent: 76),
            ],
          ],
        );
      }
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.video_library_outlined, size: 48),
              const SizedBox(height: 12),
              Text(
                controller.hasSearched
                    ? 'No channels found. Try another name.'
                    : 'Search for a channel to start watching.',
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: controller.channels.length,
      separatorBuilder: (context, index) => const Divider(height: 1, indent: 76),
      itemBuilder: (context, index) =>
          _tile(context, controller, controller.channels[index], favorites),
    );
  }
}
