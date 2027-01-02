import 'dart:async';

import 'package:bili_core/api.dart';
import 'package:flutter/widgets.dart';

import '../../app/swipe_back_route.dart';
import '../../favourites/favourite_rows.dart' show FavStateText, FavTap;
import '../../favourites/favourites_api.dart';
import '../../favourites/favourites_glyphs.dart';
import '../../favourites/folder_page.dart';
import '../../shared/theme.dart';
import 'own_tab_cards.dart';
import 'own_tab_paging.dart';

/// A space's 收藏, the account's own (116, 我创建的收藏夹) or [creator]'s (311, TA创建的收藏夹): the header with its
/// count, folding and unfolding at a tap, over rows opening the folder. The folders come a page at a time as the list
/// nears the end.
class OwnFavouritesSliver extends StatefulWidget {
  const OwnFavouritesSliver({super.key, required this.pager, this.count, this.creator});

  final OwnFolderPager pager;

  /// The folders in all, shown until the list is whole; null takes what the first page says.
  final int? count;

  /// Whose folders they are when they are somebody else's; null for the account's own.
  final String? creator;

  /// What the list lies on.
  static Color get fill => OwnSpaceTabsTheme.whitePage;

  @override
  State<OwnFavouritesSliver> createState() => _OwnFavouritesSliverState();
}

/// [mid]'s folders with their covers, kept by the page: all of the account's own, another's public ones.
final class OwnFolderPager extends OwnPager<FavFolder> {
  OwnFolderPager({required this.api, required this.mid, this.name = 'own favourites', super.authorize});

  final FavouritesApi api;
  final int mid;
  final covers = <int, String>{};
  int? _total;

  /// The folders in all as the server counts them; null until a page has said.
  int? get total => _total;

  @override
  final String name;

  @override
  Object idOf(FavFolder item) => item.id;

  @override
  Future<OwnPage<FavFolder>> fetchPage(int page) async {
    final answer = await api.folders(mid: mid, page: page);
    covers.addAll(answer.covers);
    if (answer.count > 0) _total = answer.count;
    return (items: answer.folders, hasMore: answer.hasMore);
  }
}

class _OwnFavouritesSliverState extends State<OwnFavouritesSliver> with OwnPagerView<OwnFavouritesSliver, FavFolder> {
  bool _open = true;
  bool _visible = true;

  @override
  OwnFolderPager get pager => widget.pager;

  /// A space keeps its hidden tabs laid out, where a short page would otherwise ask for the next unseen.
  @override
  bool get pagingWanted => _open && _visible;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = Visibility.of(context);
    if (visible && !_visible) checkPagingAfterFrame();
    _visible = visible;
  }

  void _toggle() {
    setState(() => _open = !_open);
    if (_open) checkPagingAfterFrame();
  }

  void _openFolder(FavFolder folder) => unawaited(
    Navigator.of(context).push(
      SwipeBackPageRoute<void>(
        builder: (_) => FolderPage(folder: folder, api: pager.api, creator: widget.creator),
      ),
    ),
  );

  /// The list's own count once it is whole, so the header agrees with its rows; until then the space's, or else the
  /// first page's.
  String? get _count {
    if (pager.loaded && !pager.hasMore) return '${pager.items.length}';
    final given = widget.count ?? pager.total;
    return given == null ? null : '$given';
  }

  @override
  Widget build(BuildContext context) {
    final pager = this.pager;
    final folders = pager.items;
    final loaded = pager.loaded;
    final failed = pager.failed;
    final own = widget.creator == null;
    return DecoratedSliver(
      decoration: BoxDecoration(color: OwnFavouritesSliver.fill),
      sliver: SliverMainAxisGroup(
        slivers: [
          SliverToBoxAdapter(
            child: _Header(title: own ? '我创建的收藏夹' : 'TA创建的收藏夹', open: _open, count: _count, onTap: _toggle),
          ),
          const SliverToBoxAdapter(child: _Band()),
          if (_open)
            if (folders.isEmpty)
              SliverToBoxAdapter(
                child: !loaded || failed
                    ? OwnFirstLoad(keyPrefix: 'own-favourites', failed: failed, onRetry: pager.retry)
                    : own
                    ? const SizedBox.shrink()
                    : const Padding(
                        key: ValueKey('own-favourites-empty'),
                        padding: EdgeInsets.symmetric(vertical: OwnSpaceTabsTheme.stateTop),
                        child: FavStateText('还没有收藏内容'),
                      ),
              )
            else ...[
              SliverList.builder(
                itemCount: folders.length,
                itemBuilder: (context, index) {
                  final folder = folders[index];
                  return Padding(
                    padding: const EdgeInsets.only(top: OwnSpaceTabsTheme.rowGap),
                    child: OwnFolderRow(
                      key: ValueKey('own-favourites-row-${folder.id}'),
                      folder: folder,
                      cover: pager.covers[folder.id] ?? '',
                      onOpen: () => _openFolder(folder),
                    ),
                  );
                },
              ),
              if (pager.loading || failed)
                SliverToBoxAdapter(
                  child: OwnPagingFooter(keyPrefix: 'own-favourites', failed: failed, onRetry: pager.retry),
                ),
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.only(top: OwnSpaceTabsTheme.rowGap),
                  child: _Band(),
                ),
              ),
            ],
          SliverToBoxAdapter(child: SizedBox(height: MediaQuery.paddingOf(context).bottom)),
          const SliverFillRemaining(hasScrollBody: false, child: SizedBox.shrink()),
        ],
      ),
    );
  }
}

/// ^ [title] N; the chevron turns over when the list folds.
class _Header extends StatelessWidget {
  const _Header({required this.title, required this.open, required this.count, required this.onTap});

  final String title;
  final bool open;
  final String? count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final titleStyle = ownStyle(
      OwnSpaceTabsTheme.folderHeaderTitleText,
      OwnSpaceTabsTheme.titleInk,
      line: OwnSpaceTabsTheme.headerLine,
    );
    final countStyle = ownStyle(
      OwnSpaceTabsTheme.folderHeaderCountText,
      OwnSpaceTabsTheme.countInk,
      line: OwnSpaceTabsTheme.headerLine,
    );
    final count = this.count;
    const middle = OwnSpaceTabsTheme.folderHeaderHeight / 2;
    return FavTap(
      key: const ValueKey('own-favourites-header'),
      label: '$title${count == null ? '' : '，$count'}',
      selected: open,
      onTap: onTap,
      child: SizedBox(
        height: OwnSpaceTabsTheme.folderHeaderHeight,
        child: Stack(
          children: [
            Positioned(
              left: OwnSpaceTabsTheme.folderChevronLeft,
              top: middle - OwnSpaceTabsTheme.folderChevronHeight / 2,
              child: AnimatedRotation(
                key: const ValueKey('own-favourites-chevron'),
                turns: open ? 0 : 0.5,
                duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : OwnSpaceTabsTheme.folderChevronTurn,
                // 我的收藏's › turned to stand up as ^.
                child: RotatedBox(
                  quarterTurns: 3,
                  child: FavGlyphIcon(
                    FavGlyph.chevron,
                    width: OwnSpaceTabsTheme.folderChevronHeight,
                    height: OwnSpaceTabsTheme.folderChevronWidth,
                    color: OwnSpaceTabsTheme.folderChevronInk,
                    stroke: OwnSpaceTabsTheme.folderChevronStroke,
                  ),
                ),
              ),
            ),
            Positioned(
              left: OwnSpaceTabsTheme.folderHeaderTitleLeft,
              right: OwnSpaceTabsTheme.gutter,
              top: middle - OwnSpaceTabsTheme.headerLine / 2,
              height: OwnSpaceTabsTheme.headerLine,
              child: Row(
                children: [
                  Text(title, maxLines: 1, style: titleStyle, strutStyle: BiliFonts.strut(titleStyle)),
                  if (count != null) ...[
                    const SizedBox(width: OwnSpaceTabsTheme.folderHeaderCountGap),
                    Text(
                      count,
                      key: const ValueKey('own-favourites-count'),
                      maxLines: 1,
                      style: countStyle,
                      strutStyle: BiliFonts.strut(countStyle),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The grey line under the header and after the last row, drawn on whole device pixels: the page's header ends half way
/// down one, which would blur it. Its box stays where it is, so the rows do too.
class _Band extends LeafRenderObjectWidget {
  const _Band();

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderBand(OwnSpaceTabsTheme.folderBandInk, MediaQuery.devicePixelRatioOf(context));

  @override
  void updateRenderObject(BuildContext context, _RenderBand renderObject) => renderObject
    ..ink = OwnSpaceTabsTheme.folderBandInk
    ..ratio = MediaQuery.devicePixelRatioOf(context);
}

class _RenderBand extends RenderBox {
  _RenderBand(this._ink, this._ratio);

  Color _ink;
  set ink(Color value) {
    if (value == _ink) return;
    _ink = value;
    markNeedsPaint();
  }

  double _ratio;
  set ratio(double value) {
    if (value == _ratio) return;
    _ratio = value;
    markNeedsPaint();
  }

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      constraints.constrain(Size(constraints.maxWidth, OwnSpaceTabsTheme.folderBand));

  @override
  void paint(PaintingContext context, Offset offset) {
    // Half a pixel goes down, as in 116 and 311; the hair more is for a half that adds up a little short.
    final top = (offset.dy * _ratio + 0.5 + 1e-3).floorToDouble() / _ratio;
    final height = (size.height * _ratio).roundToDouble() / _ratio;
    context.canvas.drawRect(Rect.fromLTWH(offset.dx, top, size.width, height), Paint()..color = _ink);
  }
}
