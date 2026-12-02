import 'package:flutter/widgets.dart';

/// A folder's ⋮ (275): the page dims and a sheet rises with 置顶收藏夹, 清除所有失效视频, 缓存全部 (ours), 编辑信息 and
/// 删除收藏夹. An in-page layer, not a route: [open] true shows it; a tap on the dim, a row or back sets it false.
class FolderMoreSheet extends StatelessWidget {
  const FolderMoreSheet({super.key, required this.open, required this.onCacheAll, required this.onSoon});

  final ValueNotifier<bool> open;

  /// 缓存全部; the sheet closes first.
  final VoidCallback onCacheAll;

  /// Every other row (暂未开放); the sheet closes first.
  final VoidCallback onSoon;

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
