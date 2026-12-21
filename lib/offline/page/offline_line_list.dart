import 'dart:io' show File;

import 'package:bili_core/devlog.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../player/bili_player.dart' show PlayerStatus;
import '../../shared/cover_placeholder.dart';
import '../../shared/theme.dart';
import '../../shared/toast.dart';
import '../../video/player_session.dart' show Episode, SessionLine, SessionPlaylist;
import '../../video/queue/play_queue.dart' show QueueItem, QueueOrder;
import '../../video/queue/queue_row.dart';
import '../offline_library.dart';
import '../pages/offline_selector.dart';
import 'offline_page_body.dart' show offlinePageSize;

/// What a row of an offline line shows of a part: equal while the row would draw the same, so a download's progress
/// leaves it as it is.
@immutable
final class OfflineLinePart {
  const OfflineLinePart({
    required this.episode,
    required this.owner,
    required this.bytes,
    required this.vip,
    required this.cover,
    this.position = 0,
  });

  final Episode episode;
  final String owner;
  final int bytes;

  /// Cached at a 大会员 quality: 大会员专享 before the size, in the playing row's ink (158's pink).
  final bool vip;

  /// The cover saved on the phone; null without one.
  final String? cover;

  /// Where it stopped, in whole seconds, for the watched line along the cover's bottom; 0 before it was played.
  final int position;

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
      other.cover == cover &&
      other.position == position;

  @override
  int get hashCode => Object.hash(episode, owner, bytes, vip, cover, position);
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
        position: item.position.round(),
      ),
];

/// A part of an offline line as the queue's row draws it (296, 298): the cover saved on the phone (the grey 小电视
/// without one) with its length and how much was watched, the title, pink after the bars while it plays, the uploader
/// and, in place of the counts, the size as 158 writes it.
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
        progress: part.position,
      ),
      playing: playing,
      divider: divider,
      inks: inks,
      onTap: onTap,
      onMore: onMore,
      textRight: textRight,
      cover: _LocalCover(path: part.cover),
      note: part.size,
      noteInk: part.vip ? inks.playing : null,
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

/// Brings row [index] of a line's list in sight; [turned]: the order has just turned, and the list kept its offset.
typedef OfflineLineReveal = void Function(ScrollPosition position, int index, {required bool turned});

/// What a line's list gives the frame it is drawn in: the line, for its name and its order control, which [turnOrder]
/// turns; its [count] of parts; and [list], the scrolling rows under the slivers of a header.
final class OfflineLineView {
  const OfflineLineView({required this.line, required this.count, required this.turnOrder, required this.list});

  final SessionLine line;
  final int count;
  final VoidCallback turnOrder;
  final Widget Function({Key? key, List<Widget> header}) list;
}

/// A line of 离线缓存 an offline page plays through, as a list: a row per part in [playlist]'s order, then
/// 内容到底啦, in [frame]. A tap on a row is [onPlay]'s, ⋮ [onMore]'s (no ⋮ without it). It opens on the part
/// [playing], and brings it back in sight ([reveal]) when another part plays or the order turns. A turn is logged,
/// and a refused save says 设置失败，请稍后重试 as the line's page does.
class OfflineLineList extends StatefulWidget {
  const OfflineLineList({
    super.key,
    required this.library,
    required this.playlist,
    required this.playing,
    required this.status,
    required this.inks,
    required this.rowKey,
    required this.reveal,
    required this.frame,
    required this.onPlay,
    this.onMore,
    this.textRight = BiliMetrics.gutter,
    this.wrapRow,
  });

  final OfflineLibrary library;
  final SessionPlaylist playlist;

  /// The part on the player; its row is pink.
  final int? playing;

  /// The player's status: the bars move while it plays. Null before the page has its session.
  final ValueListenable<PlayerStatus>? status;
  final QueueRowInks inks;
  final Key Function(int cid) rowKey;
  final OfflineLineReveal reveal;
  final Widget Function(BuildContext context, OfflineLineView view) frame;
  final ValueChanged<OfflineLinePart> onPlay;
  final ValueChanged<OfflineLinePart>? onMore;

  /// Where the rows' text ends before their right edge.
  final double textRight;

  /// Row [index] in what draws it in, as landscape's panel fades its rows in.
  final Widget Function(int index, Widget row)? wrapRow;

  @override
  State<OfflineLineList> createState() => _OfflineLineListState();
}

class _OfflineLineListState extends State<OfflineLineList> {
  final _scroll = ScrollController();
  List<OfflineLinePart> _parts = const [];
  QueueOrder? _order;

  @override
  void initState() {
    super.initState();
    _order = widget.playlist.line?.order;
    widget.playlist.addListener(_playlistChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _revealPlaying());
  }

  @override
  void didUpdateWidget(OfflineLineList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.playlist, widget.playlist)) {
      oldWidget.playlist.removeListener(_playlistChanged);
      widget.playlist.addListener(_playlistChanged);
      _order = widget.playlist.line?.order;
    }
    // Picked elsewhere (the other orientation's list, the part before ending): brought in if it isn't.
    if (oldWidget.playing != widget.playing) WidgetsBinding.instance.addPostFrameCallback((_) => _revealPlaying());
  }

  @override
  void dispose() {
    widget.playlist.removeListener(_playlistChanged);
    _scroll.dispose();
    super.dispose();
  }

  void _playlistChanged() {
    final order = widget.playlist.line?.order;
    if (order == _order) return;
    _order = order;
    // A new order keeps the offset, which would leave the one playing anywhere.
    WidgetsBinding.instance.addPostFrameCallback((_) => _revealPlaying(turned: true));
  }

  void _revealPlaying({bool turned = false}) {
    if (!mounted || !_scroll.hasClients) return;
    final index = _parts.indexWhere((part) => part.cid == widget.playing);
    if (index >= 0) widget.reveal(_scroll.position, index, turned: turned);
  }

  Future<void> _turnOrder(SessionLine line) async {
    final next = nextQueueOrder(line.order);
    Logger.shared.info(LogCategory.ui, 'offline line order', {'page': 'play', 'order': next.name});
    try {
      await line.setOrder(next);
    } catch (_) {
      if (mounted) showToast(context, '设置失败，请稍后重试');
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.playlist,
    builder: (context, _) {
      final line = widget.playlist.line;
      if (line == null) return const SizedBox.shrink();
      return LibrarySelector<List<OfflineLinePart>>(
        library: widget.library,
        select: (library) => offlineLineParts(library, widget.playlist),
        equals: listEquals,
        builder: (context, parts) {
          _parts = parts;
          return widget.frame(
            context,
            OfflineLineView(
              line: line,
              count: parts.length,
              turnOrder: () => _turnOrder(line),
              list: ({key, header = const []}) => _list(context, parts, key: key, header: header),
            ),
          );
        },
      );
    },
  );

  Widget _list(BuildContext context, List<OfflineLinePart> parts, {Key? key, required List<Widget> header}) {
    final inks = widget.inks;
    return CustomScrollView(
      key: key,
      controller: _scroll,
      slivers: [
        ...header,
        SliverFixedExtentList(
          itemExtent: QueueTheme.rowExtent,
          delegate: SliverChildBuilderDelegate((context, index) {
            final part = parts[index];
            final onMore = widget.onMore;
            final row = OfflineLineRow(
              key: widget.rowKey(part.cid),
              part: part,
              playing: part.cid == widget.playing,
              divider: index > 0,
              inks: inks,
              textRight: widget.textRight,
              status: widget.status,
              onTap: () => widget.onPlay(part),
              onMore: onMore == null ? null : () => onMore(part),
            );
            return widget.wrapRow?.call(index, row) ?? row;
          }, childCount: parts.length),
        ),
        SliverToBoxAdapter(child: QueueEnd(ink: inks.footer)),
        SliverPadding(padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom)),
      ],
    );
  }
}
