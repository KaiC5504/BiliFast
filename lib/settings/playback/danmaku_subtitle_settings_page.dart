import 'package:flutter/material.dart';

import '../../video/player_prefs.dart';
import '../settings_page.dart';

/// 播放设置 → 弹幕/字幕设置 (282).
class DanmakuSubtitleSettingsPage extends StatefulWidget {
  const DanmakuSubtitleSettingsPage({super.key, this.prefs});

  /// [PlayerPrefs.shared] unless a test passes its own.
  final PlayerPrefs? prefs;

  @override
  State<DanmakuSubtitleSettingsPage> createState() => _DanmakuSubtitleSettingsPageState();
}

class _DanmakuSubtitleSettingsPageState extends State<DanmakuSubtitleSettingsPage> {
  @override
  Widget build(BuildContext context) => const SettingsScaffold(title: '弹幕/字幕设置', children: []);
}
