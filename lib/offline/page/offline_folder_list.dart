import 'dart:io' show File;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../player/bili_player.dart' show PlayerStatus;
import '../../shared/cover_placeholder.dart';
import '../../shared/theme.dart';
import '../../video/page_session.dart' show SessionPlaylist;
import '../../video/player_session.dart' show Episode;
import '../../video/queue/play_queue.dart' show QueueItem, QueueOrder;
import '../../video/queue/queue_row.dart';
import '../../video/queue/queue_sheet.dart';
import '../offline_library.dart';
import '../offline_models.dart';
import '../pages/offline_selector.dart';
import 'offline_page_body.dart' show offlinePageSize;

/// What a row of an offline line shows of a part: equal while the row would draw the same, so a download's progress
/// or a saved position leaves it as it is.
@immutable
final class OfflineLinePart {
  const OfflineLinePart({
    required this.episode,
    required this.owner,
    required this.bytes,
    required this.vip,
    required this.cover,
  });

  final Episode episode;
  final String owner;
  final int bytes;

  /// Cached at a 大会员 quality: 大会员专享 before the size, in pink (158).
  final bool vip;

  /// The cover saved on the phone; null without one.
  final String? cover;

  int get cid => episode.cid;

  /// 78.4M, or 大会员专享 · 75.0M.
  String get size => vip ? '大会员专享 · ${offlinePageSize(bytes)}' : offlinePageSize(bytes);

  @override
  bool operator ==(Object other) =>
      other is OfflineLinePart &&
      other.episode == episode &&
      other.owner == owner &&
      other.bytes == bytes &&
      other.vip == vip &&
      other.cover == cover;

  @override
  int get hashCode => Object.hash(episode, owner, bytes, vip, cover);
}

/// [playlist]'s parts in its order, each with what its row shows from [library]; a part the library no longer holds is
/// left out.
List<OfflineLinePart> offlineLineParts(OfflineLibrary library, SessionPlaylist playlist) => [
  for (final episode in playlist.episodes)
    if (library.item(episode.cid) case final item?)
      OfflineLinePart(
        episode: episode,
        owner: item.request.ownerName,
        bytes: item.totalBytes > 0 ? item.totalBytes : item.bytes,
        vip: item.vipOnly,
        cover: playlist.coverFileOf(episode.cid),
      ),
];

/// A part of an offline line as the queue's row draws it (296, 298): the cover saved on the phone (the grey 小电视
/// without one) with its length, the title, pink after the bars while it plays, the uploader and, in place of the
/// counts, the size as 158 writes it.
class OfflineLineRow extends StatelessWidget {
  const OfflineLineRow({
    super.key,
    required this.part,
    required this.playing,
    required this.divider,
    required this.inks,
    required this.onTap,
    this.onMore,
    this.status,
    this.textRight = BiliMetrics.gutter,
  });

  final OfflineLinePart part;
  final bool playing;
  final bool divider;
  final QueueRowInks inks;
  final VoidCallback onTap;
  final VoidCallback? onMore;

  /// The player's: the bars move only while it plays.
  final ValueListenable<PlayerStatus>? status;
  final double textRight;

  @override
  Widget build(BuildContext context) {
    final episode = part.episode;
    return QueueRow(
      item: QueueItem(
        bvid: episode.bvid,
        cid: episode.cid,
        title: episode.title,
        ownerName: part.owner,
        duration: episode.duration,
      ),
      playing: playing,
      divider: divider,
      inks: inks,
      onTap: onTap,
      onMore: onMore,
      textRight: textRight,
      cover: _LocalCover(path: part.cover),
      note: part.size,
      noteInk: part.vip ? OfflinePageTheme.vip : null,
      status: status,
    );
  }
}

class _LocalCover extends StatelessWidget {
  const _LocalCover({required this.path});

  final String? path;

  @override
  Widget build(BuildContext context) {
    final path = this.path;
    if (path == null) return const CoverPlaceholder();
    return Image.file(
      File(path),
      fit: BoxFit.cover,
      cacheWidth: (BiliMetrics.sheetCoverWidth * MediaQuery.devicePixelRatioOf(context)).round(),
      excludeFromSemantics: true,
      errorBuilder: (context, error, stack) => const CoverPlaceholder(),
    );
  }
}

/// An offline page's list under its band while it plays through a line of 离线缓存 (a 收藏夹, a 合集 or a video in
/// parts), drawn as the queue's sheet (296) without what needs Bilibili or folds a sheet: the line's name pinned at the
/// top, its `N个视频` scrolling away and floating back as 305's count does, 选集 with the order control pinned under the
/// name, then a row per part in [playlist]'s order and 内容到底啦. A tap plays the part, ⋮ opens its sheet (159). It
/// opens on the part [playing], and brings it back in sight when another part plays or the order turns.
class OfflineFolderList extends StatefulWidget {
  const OfflineFolderList({
    super.key,
    required this.library,
    required this.playlist,
    required this.playing,
    required this.status,
    required this.onPlay,
    required this.onMore,
  });

  final OfflineLibrary library;
  final SessionPlaylist playlist;

  /// The part on the player; its row is pink.
  final int? playing;

  /// The player's status: the bars move while it plays. Null before the page has its session.
  final ValueListenable<PlayerStatus>? status;
  final ValueChanged<OfflineItem> onPlay;
  final ValueChanged<OfflineItem> onMore;

  @override
  State<OfflineFolderList> createState() => _OfflineFolderListState();
}

class _OfflineFolderListState extends State<OfflineFolderList> {
  final _scroll = ScrollController();

  /// Where the rows start in the list's scroll, and how much of it stays pinned over them.
  static const _rowsStart = QueueTheme.lineInfoHeight + QueueTheme.sectionHeight;
  static const _pinned = QueueTheme.sectionHeight;

  List<OfflineLinePart> _parts = const [];
  late QueueOrder _order = widget.playlist.order;

  @override
  void initState() {
    super.initState();
    widget.playlist.addListener(_playlistChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _revealPlaying());
  }

  @override
  void didUpdateWidget(OfflineFolderList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.playlist, widget.playlist)) {
      oldWidget.playlist.removeListener(_playlistChanged);
      widget.playlist.addListener(_playlistChanged);
      _order = widget.playlist.order;
    }
    // Picked elsewhere (landscape's 选集, the part before ending): brought in if it isn't.
    if (oldWidget.playing != widget.playing) WidgetsBinding.instance.addPostFrameCallback((_) => _revealPlaying());
  }

  @override
  void dispose() {
    widget.playlist.removeListener(_playlistChanged);
    _scroll.dispose();
    super.dispose();
  }

  void _playlistChanged() {
    final order = widget.playlist.order;
    if (order == _order) return;
    _order = order;
    // A new order keeps the offset, which would leave the one playing anywhere.
    WidgetsBinding.instance.addPostFrameCallback((_) => _revealPlaying(fromTop: true));
  }

  void _revealPlaying({bool fromTop = false}) {
    if (!mounted || !_scroll.hasClients) return;
    final index = _parts.indexWhere((part) => part.cid == widget.playing);
    if (index < 0) return;
    revealQueueRow(_scroll.position, index, rowsStart: _rowsStart, pinned: _pinned, fromTop: fromTop);
  }

  void _turnOrder() => widget.playlist.setOrder(nextQueueOrder(widget.playlist.order));

  void _withItem(int cid, ValueChanged<OfflineItem> action) {
    if (widget.library.item(cid) case final item?) action(item);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.playlist,
    builder: (context, _) => LibrarySelector<List<OfflineLinePart>>(
      library: widget.library,
      select: (library) => offlineLineParts(library, widget.playlist),
      equals: listEquals,
      builder: _list,
    ),
  );

  Widget _list(BuildContext context, List<OfflineLinePart> parts) {
    _parts = parts;
    final playlist = widget.playlist;
    final fill = QueueTheme.lineFill;
    final inks = QueueRowInks.sheet();
    return ColoredBox(
      key: const ValueKey('offline-line'),
      color: fill,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            right: 0,
            top: QueueTheme.lineTitleRowHeight,
            bottom: 0,
            child: CustomScrollView(
              key: const ValueKey('offline-line-list'),
              controller: _scroll,
              primary: false,
              slivers: [
                SliverFloatingHeader(
                  snapMode: FloatingHeaderSnapMode.scroll,
                  child: QueueSheetInfo(total: parts.length, height: QueueTheme.lineInfoHeight, fill: fill),
                ),
                PinnedHeaderSliver(
                  child: QueueSection(order: playlist.order, onOrder: _turnOrder, fill: fill),
                ),
                SliverFixedExtentList(
                  itemExtent: QueueTheme.rowExtent,
                  delegate: SliverChildBuilderDelegate((context, index) {
                    final part = parts[index];
                    return OfflineLineRow(
                      key: ValueKey('offline-line-row-${part.cid}'),
                      part: part,
                      playing: part.cid == widget.playing,
                      divider: index > 0,
                      inks: inks,
                      status: widget.status,
                      onTap: () => _withItem(part.cid, widget.onPlay),
                      onMore: () => _withItem(part.cid, widget.onMore),
                    );
                  }, childCount: parts.length),
                ),
                SliverToBoxAdapter(child: QueueEnd(ink: inks.footer)),
                SliverPadding(padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom)),
              ],
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: QueueTheme.lineTitleRowHeight,
            child: QueueTitleRow(title: playlist.title ?? '', centre: QueueTheme.lineTitleCentre),
          ),
        ],
      ),
    );
  }
}
