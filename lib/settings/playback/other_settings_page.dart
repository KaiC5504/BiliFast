import 'package:flutter/material.dart';

import '../../video/player_prefs.dart';
import '../settings_page.dart';

/// 播放设置 → 其它设置 (279).
class OtherSettingsPage extends StatefulWidget {
  const OtherSettingsPage({super.key, this.prefs});

  /// [PlayerPrefs.shared] unless a test passes its own.
  final PlayerPrefs? prefs;

  @override
  State<OtherSettingsPage> createState() => _OtherSettingsPageState();
}

class _OtherSettingsPageState extends State<OtherSettingsPage> {
  @override
  Widget build(BuildContext context) => const SettingsScaffold(title: '其它设置', children: []);
}
