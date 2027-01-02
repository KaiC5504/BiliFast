import 'package:flutter/widgets.dart';

import '../dynamic/card/dynamic_open.dart' show DynamicArt;
import '../offline/sheet/sheet_art.dart';
import '../settings/settings_page.dart' show SettingsSwitch;
import '../shared/theme.dart';
import 'favourite_rows.dart';
import 'favourites_glyphs.dart';

/// The official icon font's glyphs 275 draws, and 播放全部's from the same font (assets/README.md), white at 3× for
/// tinting; 缓存全部 and 自动缓存 take the 缓存 sheet's, 举报 (313) the 动态 sheet's.
abstract final class FolderMoreArt {
  static const top = 'assets/images/favourites/folder_more_top.png';
  static const clear = 'assets/images/favourites/folder_more_clear.png';
  static const play = 'assets/images/favourites/folder_more_play.png';
  static const edit = 'assets/images/favourites/folder_more_edit.png';
  static const delete = 'assets/images/favourites/folder_more_delete.png';
  static const cache = SheetArt.download;
  static const autoCache = SheetArt.download;
  static const report = DynamicArt.report;
}

/// A folder's ⋮: the page dims and a sheet rises with [FolderMoreSheet.own]'s rows or [FolderMoreSheet.visitor]'s. An
/// in-page layer, not a route: [open] true shows it; a tap on the dim, on a row without a switch or back sets it
/// false.
class FolderMoreSheet extends StatefulWidget {
  /// The account's own folder (275): 置顶收藏夹, 清除所有失效视频, 播放全部, 缓存全部 and 自动缓存 (ours), 编辑信息 and
  /// 删除收藏夹. [autoCache] is 自动缓存's switch, null without the row; [onSoon] answers the rows that do nothing else.
  FolderMoreSheet.own({
    super.key,
    required this.open,
    required VoidCallback onPlayAll,
    required VoidCallback onCacheAll,
    required bool? autoCache,
    required ValueChanged<bool> onAutoCache,
    required VoidCallback onSoon,
  }) : _rows = [
         _Row(
           name: '置顶收藏夹',
           note: '将收藏夹调整到默认收藏夹后',
           icon: FolderMoreArt.top,
           iconWidth: FavouritesTheme.moreTopIcon,
           onTap: onSoon,
           tapKey: 'fav-more-top',
         ),
         _Row(
           name: '清除所有失效视频',
           icon: FolderMoreArt.clear,
           iconWidth: FavouritesTheme.moreClearIcon,
           onTap: onSoon,
           tapKey: 'fav-more-clear',
         ),
         _Row.playAll(onPlayAll),
         _Row.cacheAll(onCacheAll),
         if (autoCache case final on?)
           _Row(
             name: '自动缓存',
             note: '收藏到这里的视频会自动缓存',
             icon: FolderMoreArt.autoCache,
             iconWidth: FavouritesTheme.moreCacheIcon,
             onTap: () => onAutoCache(!on),
             tapKey: 'fav-more-auto-cache',
             toggled: on,
           ),
         _Row(
           name: '编辑信息',
           icon: FolderMoreArt.edit,
           iconWidth: FavouritesTheme.moreEditIcon,
           onTap: onSoon,
           tapKey: 'fav-more-edit',
           chevron: true,
         ),
         _Row(
           name: '删除收藏夹',
           icon: FolderMoreArt.delete,
           iconWidth: FavouritesTheme.moreDeleteIcon,
           onTap: onSoon,
           tapKey: 'fav-more-delete',
         ),
       ];

  /// Somebody else's folder (313): 播放全部 and 缓存全部 (ours), then 举报, which [onSoon] answers.
  FolderMoreSheet.visitor({
    super.key,
    required this.open,
    required VoidCallback onPlayAll,
    required VoidCallback onCacheAll,
    required VoidCallback onSoon,
  }) : _rows = [
         _Row.playAll(onPlayAll),
         _Row.cacheAll(onCacheAll),
         _Row(
           name: '举报',
           icon: FolderMoreArt.report,
           iconWidth: FavouritesTheme.moreReportIcon,
           onTap: onSoon,
           tapKey: 'fav-more-report',
           chevron: true,
         ),
       ];

  final ValueNotifier<bool> open;
  final List<_Row> _rows;

  @override
  State<FolderMoreSheet> createState() => _FolderMoreSheetState();
}

class _FolderMoreSheetState extends State<FolderMoreSheet> with SingleTickerProviderStateMixin {
  late final AnimationController _motion = AnimationController(
    vsync: this,
    duration: FavouritesTheme.sheetIn,
    reverseDuration: FavouritesTheme.sheetOut,
  );
  late final CurvedAnimation _curve = CurvedAnimation(
    parent: _motion,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );

  /// Up, or still going away after a close.
  var _shown = false;

  @override
  void initState() {
    super.initState();
    widget.open.addListener(_changed);
    _motion.addStatusListener((status) {
      if (status == AnimationStatus.dismissed && !widget.open.value && mounted) setState(() => _shown = false);
    });
    if (widget.open.value) {
      _shown = true;
      _motion.value = 1;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.disableAnimationsOf(context);
    _motion
      ..duration = still ? Duration.zero : FavouritesTheme.sheetIn
      ..reverseDuration = still ? Duration.zero : FavouritesTheme.sheetOut;
  }

  @override
  void didUpdateWidget(FolderMoreSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.open, widget.open)) {
      oldWidget.open.removeListener(_changed);
      widget.open.addListener(_changed);
    }
  }

  @override
  void dispose() {
    widget.open.removeListener(_changed);
    _curve.dispose();
    _motion.dispose();
    super.dispose();
  }

  void _changed() {
    if (!widget.open.value) {
      if (_shown) _motion.reverse();
      return;
    }
    setState(() => _shown = true);
    _motion.forward();
  }

  void _close() => widget.open.value = false;

  /// The sheet closes before the row acts, but stays up for a switch so it is seen moving.
  void _press(_Row row) {
    if (row.toggled == null) _close();
    row.onTap();
  }

  @override
  Widget build(BuildContext context) {
    if (!_shown) return const SizedBox.shrink();
    final open = widget.open.value;
    return IgnorePointer(
      ignoring: !open,
      child: ExcludeSemantics(
        excluding: !open,
        child: BlockSemantics(
          blocking: open,
          child: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  key: const ValueKey('fav-more-dim'),
                  behavior: HitTestBehavior.opaque,
                  onTap: _close,
                  child: FadeTransition(
                    opacity: _curve,
                    child: const ColoredBox(color: FavouritesTheme.moreDim),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: SlideTransition(
                  position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(_curve),
                  child: _Sheet(rows: widget._rows, onPress: _press),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Sheet extends StatelessWidget {
  const _Sheet({required this.rows, required this.onPress});

  final List<_Row> rows;
  final ValueChanged<_Row> onPress;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      key: const ValueKey('fav-more-sheet'),
      decoration: BoxDecoration(
        color: FavouritesTheme.moreFill,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(FavouritesTheme.moreRadius)),
      ),
      child: Padding(
        padding: EdgeInsets.only(
          left: FavouritesTheme.moreCardInset,
          right: FavouritesTheme.moreCardInset,
          bottom: FavouritesTheme.moreCardBottom + MediaQuery.paddingOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: FavouritesTheme.moreCardTop,
              child: Align(
                alignment: Alignment.topCenter,
                child: Padding(
                  padding: const EdgeInsets.only(top: FavouritesTheme.moreGrabberTop),
                  child: Container(
                    width: FavouritesTheme.moreGrabberWidth,
                    height: FavouritesTheme.moreGrabberHeight,
                    decoration: BoxDecoration(
                      color: FavouritesTheme.moreGrabberInk,
                      borderRadius: BorderRadius.circular(FavouritesTheme.moreGrabberHeight / 2),
                    ),
                  ),
                ),
              ),
            ),
            ClipRRect(
              borderRadius: BorderRadius.circular(FavouritesTheme.moreCardRadius),
              child: ColoredBox(
                color: FavouritesTheme.moreCardFill,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (index, row) in rows.indexed)
                      row.build(onTap: () => onPress(row), last: index == rows.length - 1),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Row {
  const _Row({
    required this.name,
    required this.icon,
    required this.iconWidth,
    required this.onTap,
    required this.tapKey,
    this.note,
    this.chevron = false,
    this.toggled,
  });

  // No reference draws this row: the circle takes 编辑信息's ink width, the nearest shape in the sheet.
  const _Row.playAll(VoidCallback onTap)
    : this(
        name: '播放全部',
        icon: FolderMoreArt.play,
        iconWidth: FavouritesTheme.moreEditIcon,
        onTap: onTap,
        tapKey: 'fav-more-play',
      );

  const _Row.cacheAll(VoidCallback onTap)
    : this(
        name: '缓存全部',
        icon: FolderMoreArt.cache,
        iconWidth: FavouritesTheme.moreCacheIcon,
        onTap: onTap,
        tapKey: 'fav-more-cache',
      );

  final String name;
  final String? note;
  final String icon;
  final double iconWidth;
  final VoidCallback onTap;
  final String tapKey;
  final bool chevron;

  /// The switch's state, drawn at the row's end; null for a row without one.
  final bool? toggled;

  Widget build({required VoidCallback onTap, required bool last}) {
    final words = favStyle(FavouritesTheme.moreText, FavouritesTheme.moreInk, line: FavouritesTheme.moreLine);
    final grey = favStyle(
      FavouritesTheme.moreNoteText,
      FavouritesTheme.moreNoteInk,
      line: FavouritesTheme.moreNoteLine,
    );
    final toggled = this.toggled;
    Widget line(String text, TextStyle style, double centre) => Positioned(
      left: FavouritesTheme.moreTextLeft,
      right: toggled == null ? 0 : FavouritesTheme.moreSwitchTextRight,
      top: centre - style.height! * style.fontSize! / 2,
      child: Text(text, maxLines: 1, style: style, strutStyle: BiliFonts.strut(style)),
    );
    final note = this.note;
    return _Tap(
      key: ValueKey(tapKey),
      label: name,
      onTap: onTap,
      toggled: toggled,
      child: SizedBox(
        height: FavouritesTheme.moreRow,
        child: Stack(
          children: [
            Positioned(
              left: FavouritesTheme.moreIconCentre - FavouritesTheme.moreTextLeft / 2,
              width: FavouritesTheme.moreTextLeft,
              top: 0,
              bottom: 0,
              child: Center(
                child: Image.asset(
                  icon,
                  width: iconWidth,
                  fit: BoxFit.contain,
                  color: FavouritesTheme.moreInk,
                  colorBlendMode: BlendMode.srcIn,
                  filterQuality: FilterQuality.medium,
                  excludeFromSemantics: true,
                ),
              ),
            ),
            if (note == null)
              line(name, words, FavouritesTheme.moreTextCentre)
            else ...[
              line(name, words, FavouritesTheme.moreTitleCentre),
              line(note, grey, FavouritesTheme.moreNoteCentre),
            ],
            if (chevron)
              Positioned(
                right: FavouritesTheme.moreChevronRight,
                top: 0,
                bottom: 0,
                child: Center(
                  child: FavGlyphIcon(
                    FavGlyph.chevron,
                    width: FavouritesTheme.moreChevronWidth,
                    height: FavouritesTheme.moreChevronHeight,
                    color: FavouritesTheme.moreChevronInk,
                    stroke: FavouritesTheme.moreChevronStroke,
                  ),
                ),
              ),
            if (toggled != null)
              Positioned(
                right: FavouritesTheme.moreSwitchRight,
                top: 0,
                bottom: 0,
                child: Center(child: SettingsSwitch(on: toggled)),
              ),
            if (!last)
              Positioned(
                left: FavouritesTheme.moreTextLeft,
                right: 0,
                bottom: 0,
                height: FavouritesTheme.moreRule,
                child: ColoredBox(color: FavouritesTheme.moreRuleInk),
              ),
          ],
        ),
      ),
    );
  }
}

/// [FavTap], or with [toggled] set a switch's: VoiceOver reads its state, and a press flips it.
class _Tap extends StatelessWidget {
  const _Tap({super.key, required this.label, required this.onTap, required this.toggled, required this.child});

  final String label;
  final VoidCallback onTap;
  final bool? toggled;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final toggled = this.toggled;
    if (toggled == null) return FavTap(label: label, onTap: onTap, child: child);
    return Semantics(
      toggled: toggled,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: child),
    );
  }
}
