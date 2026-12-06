import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../controllers/settings_controller.dart';

class SettingsPane extends StatelessWidget {
  const SettingsPane({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Settings', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
            const SizedBox(height: 16),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.picture_in_picture_alt),
              title: const Text('PiP video quality'),
              subtitle: const Text('Previous quality is restored when PiP closes.'),
              trailing: DropdownButton<int>(
                value: settings.pipHeight,
                items: const [
                  DropdownMenuItem(value: 360, child: Text('360p')),
                  DropdownMenuItem(value: 480, child: Text('480p')),
                  DropdownMenuItem(value: 720, child: Text('720p')),
                  DropdownMenuItem(value: 0, child: Text('Auto')),
                ],
                onChanged: (height) {
                  if (height != null) unawaited(settings.setPipHeight(height));
                },
              ),
            ),
            const Divider(),
            const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.headphones),
              title: Text('Background play'),
              subtitle: Text('Use the headphone button in the player or press Home with PiP disabled.'),
            ),
          ],
        ),
      ),
    );
  }
}
