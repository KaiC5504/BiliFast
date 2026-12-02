import 'package:flutter/material.dart';

import '../../video/player_prefs.dart';
import '../settings_page.dart';

/// 播放设置 → 清晰度设置 (283).
class QualitySettingsPage extends StatefulWidget {
  const QualitySettingsPage({super.key, this.prefs});

  /// [PlayerPrefs.shared] unless a test passes its own.
  final PlayerPrefs? prefs;

  @override
  State<QualitySettingsPage> createState() => _QualitySettingsPageState();
}

class _QualitySettingsPageState extends State<QualitySettingsPage> {
  @override
  Widget build(BuildContext context) => const SettingsScaffold(title: '清晰度设置', children: []);
}
