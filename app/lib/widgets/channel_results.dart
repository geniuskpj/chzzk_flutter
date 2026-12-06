import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../controllers/live_controller.dart';
import '../models/channel_summary.dart';
import 'common.dart';

class ChannelResults extends StatelessWidget {
  const ChannelResults({super.key, this.onSelected});

  final void Function(ChannelSummary channel)? onSelected;

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<LiveController>();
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
      separatorBuilder: (_, index) => const Divider(height: 1, indent: 76),
      itemBuilder: (context, index) {
        final channel = controller.channels[index];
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
          trailing: channel.openLive
              ? const Chip(label: Text('LIVE'), visualDensity: VisualDensity.compact)
              : const Icon(Icons.chevron_right),
          onTap: () {
            if (onSelected != null) {
              onSelected!(channel);
            } else {
              unawaited(controller.selectChannel(channel));
            }
          },
        );
      },
    );
  }
}
