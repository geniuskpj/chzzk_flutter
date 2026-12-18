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
        child: SingleChildScrollView(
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
              subtitle: const Text('Enter/exit never changes source. Fixed quality applies only when changed here.'),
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
            const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.fiber_manual_record),
              title: Text('Live recording'),
              subtitle: Text('Opt-in raw capture in 10-minute chunks. No re-encode or second download.'),
            ),
            const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.save_alt),
              title: Text('Cached clip export'),
              subtitle: Text('Save up to the last 10 minutes from the bounded buffer. Export may briefly pause.'),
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
      ),
    );
  }
}
