import 'package:flutter/widgets.dart';

import '../app/interface_prefs.dart';
import 'settings_page.dart';

/// 设置 → 界面设置: BiliFast's own looks, the ones the official app doesn't have.
class InterfaceSettingsPage extends StatelessWidget {
  const InterfaceSettingsPage({super.key, required this.prefs});

  final InterfacePrefs prefs;

  @override
  Widget build(BuildContext context) => const SettingsScaffold(title: '界面设置', children: []);
}
