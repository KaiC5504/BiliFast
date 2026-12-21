import 'dart:async';

import 'package:bili_core/devlog.dart';
import 'package:flutter/widgets.dart';

import '../offline/offline_prefs.dart';
import '../offline/pages/offline_shelf.dart';
import '../shared/toast.dart';
import 'settings_page.dart';

/// 设置 → 离线缓存设置: 收藏后自动缓存, 仅Wi-Fi下自动缓存 and 收藏夹默认排序 on [OfflinePrefs]. Ours alone, with no
/// official screen, so it is drawn as 小窗播放/后台听视频设置 (174).
class OfflineSettingsPage extends StatelessWidget {
  const OfflineSettingsPage({super.key, required this.prefs});

  final OfflinePrefs prefs;

  /// A failed save puts the old value back (the prefs log it), and the user is told.
  Future<void> _save(BuildContext context, String key, Object value, Future<void> Function() save) async {
    Logger.shared.info(LogCategory.ui, 'settings offline', {'key': key, 'value': '$value'});
    try {
      await save();
    } catch (_) {
      if (context.mounted) showToast(context, '设置失败，请稍后重试');
    }
  }

  @override
  Widget build(BuildContext context) => SettingsScaffold(
    title: '离线缓存设置',
    children: [
      ListenableBuilder(
        listenable: prefs,
        builder: (context, _) => SettingsSection(
          look: SettingsSectionLook.labelled,
          label: '收藏自动缓存',
          children: [
            SettingsSwitchRow(
              key: const ValueKey('offline-auto-cache'),
              title: '收藏后自动缓存',
              subtitle: '收藏的视频会自动缓存到本地，按收藏夹分组',
              value: prefs.autoCacheFavourites,
              onChanged: (on) =>
                  unawaited(_save(context, 'autoCacheFavourites', on, () => prefs.setAutoCacheFavourites(on))),
            ),
            SettingsSwitchRow(
              key: const ValueKey('offline-wifi-only'),
              title: '仅Wi-Fi下自动缓存',
              subtitle: '使用流量时，连上Wi-Fi后再缓存',
              value: prefs.autoCacheWifiOnly,
              onChanged: (on) =>
                  unawaited(_save(context, 'autoCacheWifiOnly', on, () => prefs.setAutoCacheWifiOnly(on))),
            ),
          ],
        ),
      ),
      ListenableBuilder(
        listenable: prefs,
        builder: (context, _) => SettingsSection(
          look: SettingsSectionLook.labelled,
          label: '收藏夹默认排序',
          children: [
            for (final order in LineOrder.values)
              SettingsPickRow(
                key: ValueKey('offline-folder-order-${order.name}'),
                title: order.label(folder: true),
                chosen: prefs.folderOrder == order,
                onTap: () => unawaited(_save(context, 'folderOrder', order.name, () => prefs.setFolderOrder(order))),
              ),
          ],
        ),
      ),
    ],
  );
}
