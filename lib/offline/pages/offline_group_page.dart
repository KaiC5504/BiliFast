import 'dart:async';

import 'package:bili_core/devlog.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../app/app_scope.dart';
import '../../player_ui/panels/panel_glyphs.dart';
import '../../shared/theme.dart';
import '../../shared/toast.dart';
import '../../skin/skin.dart';
import '../offline_library.dart';
import '../offline_prefs.dart';
import 'offline_bar.dart';
import 'offline_page_kit.dart';
import 'offline_rows.dart';
import 'offline_selector.dart';
import 'offline_shelf.dart';
import 'offline_text.dart';

typedef _T = OfflineListTheme;

/// A 合集's page (156), a 收藏夹's (no screenshot, a 合集's) or a multi-part video's (no screenshot, the same): N个视频
/// and the line's order over its finished parts in that order, a multi-part video's each by its part's name
/// ([partName]), each playing on a tap; ☰ is edit mode. Once its last part is deleted it closes.
class OfflineGroupPage extends StatefulWidget {
  const OfflineGroupPage({
    super.key,
    required this.group,
    required this.title,
    this.library,
    this.prefs,
    this.skin,
    this.openItem,
  });

  final ShelfGroup group;
  final String title;

  /// [AppScope]'s by default.
  final OfflineLibrary? library;

  /// [AppScope]'s by default.
  final OfflinePrefs? prefs;
  final ValueListenable<Skin?>? skin;
  final OfflineOpener? openItem;

  @override
  State<OfflineGroupPage> createState() => _OfflineGroupPageState();
}

class _OfflineGroupPageState extends State<OfflineGroupPage> with OfflineEditing {
  OfflineLibrary? _library;
  OfflinePrefs? _prefs;
  bool _closing = false;

  @override
  OfflineLibrary get library => _library!;

  OfflinePrefs get prefs => _prefs!;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _library ??= widget.library ?? AppScope.of(context).offline;
    _prefs ??= widget.prefs ?? AppScope.of(context).offlinePrefs;
  }

  List<int> _parts(OfflineLibrary library) => [
    for (final item in groupParts(library.items, widget.group, order: lineOrderOf(prefs, widget.group))) item.cid,
  ];

  @override
  Map<String, List<int>> selectable() => {
    for (final cid in _parts(library)) '$cid': [cid],
  };

  void _close() {
    if (_closing) return;
    _closing = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(Navigator.of(context).maybePop());
    });
  }

  /// A failed save puts the old order back (the prefs log it), and the user is told.
  Future<void> _turn(LineOrder order) async {
    final next = order == LineOrder.forward ? LineOrder.reverse : LineOrder.forward;
    final group = widget.group;
    final kind = group.favourite != null ? 'favourite' : (group.collection != null ? 'collection' : 'video');
    Logger.shared.info(LogCategory.ui, 'offline line order', {'line': kind, 'order': next.name});
    try {
      await prefs.setLineOrder(group.key, next);
    } catch (_) {
      if (mounted) showToast(context, '设置失败，请稍后重试');
    }
  }

  @override
  Widget build(BuildContext context) => offlineScaffold(
    skin: widget.skin ?? AppScope.of(context).skin,
    canPop: !editing,
    onBack: closeEditLayer,
    builder: (look) => ListenableBuilder(
      listenable: prefs,
      builder: (context, _) => LibrarySelector<List<int>>(
        library: library,
        select: _parts,
        equals: listEquals,
        builder: (context, parts) {
          pruneSelection();
          if (parts.isEmpty) _close();
          final order = lineOrderOf(prefs, widget.group);
          return Stack(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  OfflineBar(
                    look: look,
                    title: widget.title,
                    onBack: () => unawaited(Navigator.of(context).maybePop()),
                    onEdit: parts.isEmpty ? null : startEdit,
                    onDone: editing ? endEdit : null,
                  ),
                  Expanded(
                    child: offlineScroll(context, key: const ValueKey('offline-group'), [
                      SliverToBoxAdapter(
                        child: _SortRow(
                          count: parts.length,
                          order: order,
                          folder: widget.group.favourite != null,
                          onTap: editing ? null : () => unawaited(_turn(order)),
                        ),
                      ),
                      SliverFixedExtentList.builder(
                        itemExtent: _T.row,
                        itemCount: parts.length,
                        itemBuilder: (context, index) {
                          final cid = parts[index];
                          return ListenableBuilder(
                            key: ValueKey('offline-part-$cid'),
                            listenable: selection,
                            builder: (context, _) => DoneRow(
                              library: library,
                              cid: cid,
                              editing: editing,
                              chosen: selection.contains('$cid'),
                              divider: index < parts.length - 1,
                              titleOf: (item) => partName(item.request, widget.group),
                              onTap: editing
                                  ? (_) => toggle('$cid', [cid])
                                  : (item) => (widget.openItem ?? openItemPage)(context, item),
                            ),
                          );
                        },
                      ),
                    ]),
                  ),
                  if (editing) editBar() else SpaceFooter(library: library, centre: _T.folderFooterCentre),
                ],
              ),
              if (confirming) confirmLayer(),
            ],
          );
        },
      ),
    ),
  );
}

/// N个视频 and, at the right, the order, as 我的关注's row (164): a 收藏夹 reads 最新在前 or 最早在前, a 合集 or a
/// video 正序 or 倒序. A tap on the order turns it; a null [onTap] (edit mode) leaves it as it is.
class _SortRow extends StatelessWidget {
  const _SortRow({required this.count, required this.order, required this.folder, required this.onTap});

  final int count;
  final LineOrder order;
  final bool folder;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final countStyle = offlineStyle(_T.sortCountText, _T.sortCountInk, line: _T.sortLine);
    final sortStyle = offlineStyle(_T.sortText, _T.sortInk, line: _T.sortLine);
    final forward = order == LineOrder.forward;
    final label = folder ? (forward ? '最新在前' : '最早在前') : (forward ? '正序' : '倒序');
    return SizedBox(
      key: const ValueKey('offline-sort'),
      height: _T.sortRow,
      child: Stack(
        children: [
          Positioned(
            left: _T.sortInset,
            right: _T.sortTarget,
            top: _T.sortCountCentre - _T.sortLine / 2,
            height: _T.sortLine,
            child: offlineLine('$count个视频', countStyle, key: const ValueKey('offline-count')),
          ),
          Positioned(
            right: 0,
            top: 0,
            bottom: 0,
            width: _T.sortTarget,
            child: Semantics(
              button: true,
              enabled: onTap != null,
              label: '排序方式，$label',
              onTap: onTap,
              excludeSemantics: true,
              child: GestureDetector(
                key: const ValueKey('offline-order'),
                behavior: HitTestBehavior.opaque,
                onTap: onTap,
                child: Stack(
                  children: [
                    Positioned(
                      right: _T.sortInset,
                      top: _T.sortCentre - _T.sortLine / 2,
                      height: _T.sortLine,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          PanelGlyph(
                            forward ? PanelGlyphKind.order : PanelGlyphKind.reverseOrder,
                            key: ValueKey('offline-order-${order.name}'),
                            color: _T.sortInk,
                          ),
                          const SizedBox(width: _T.sortGap),
                          offlineLine(label, sortStyle, key: const ValueKey('offline-order-label')),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
