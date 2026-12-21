import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../player/bili_player.dart' show PlayerStatus;
import '../../shared/theme.dart';
import '../../video/player_session.dart' show SessionPlaylist;
import '../../video/queue/queue_row.dart';
import '../../video/queue/queue_sheet.dart';
import '../offline_library.dart';
import '../offline_models.dart';
import 'offline_line_list.dart';

/// An offline page's list under its band while it plays through a line of 离线缓存 (a 收藏夹, a 合集 or a video in
/// parts), drawn as the queue's sheet (296) without what needs Bilibili or folds a sheet: the line's name pinned at the
/// top, its `N个视频` scrolling away and floating back as 305's count does, 选集 with the order control pinned under the
/// name, then a row per part in [playlist]'s order and 内容到底啦. A box too short to hold those over a row scrolls
/// them all with the rows. A tap plays the part, ⋮ opens its sheet (159). It opens on the part [playing], and brings
/// it back in sight when another part plays or the order turns.
class OfflineFolderList extends StatelessWidget {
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

  void _withItem(OfflineLinePart part, ValueChanged<OfflineItem> action) {
    if (library.item(part.cid) case final item?) action(item);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      // A row under the home indicator is out of sight.
      final pinned = constraints.maxHeight - MediaQuery.paddingOf(context).bottom >= QueueTheme.linePinnedRoom;
      final fill = QueueTheme.lineFill;
      return OfflineLineList(
        // The list moves in or out of the pinned frame when an iPad turns: a new one opens on the part playing.
        key: ValueKey(pinned),
        library: library,
        playlist: playlist,
        playing: playing,
        status: status,
        inks: QueueRowInks.sheet(),
        rowKey: (cid) => ValueKey('offline-line-row-$cid'),
        onPlay: (part) => _withItem(part, onPlay),
        onMore: (part) => _withItem(part, onMore),
        reveal: (position, index, {required turned}) => revealQueueRow(
          position,
          index,
          rowsStart:
              (pinned ? 0 : QueueTheme.lineTitleRowHeight) + QueueTheme.lineInfoHeight + QueueTheme.sectionHeight,
          pinned: pinned ? QueueTheme.sectionHeight : 0,
          fromTop: turned,
        ),
        frame: (context, view) {
          final count = _Count(count: view.count, fill: fill);
          final section = QueueSection(order: view.line.order, onOrder: view.turnOrder, fill: fill);
          const key = ValueKey('offline-line-list');
          return ColoredBox(
            key: const ValueKey('offline-line'),
            color: fill,
            child: pinned
                ? Stack(
                    children: [
                      Positioned(
                        left: 0,
                        right: 0,
                        top: QueueTheme.lineTitleRowHeight,
                        bottom: 0,
                        child: view.list(
                          key: key,
                          header: [
                            SliverFloatingHeader(snapMode: FloatingHeaderSnapMode.scroll, child: count),
                            PinnedHeaderSliver(child: section),
                          ],
                        ),
                      ),
                      Positioned(
                        left: 0,
                        right: 0,
                        top: 0,
                        height: QueueTheme.lineTitleRowHeight,
                        child: _Title(title: view.line.title),
                      ),
                    ],
                  )
                : view.list(
                    key: key,
                    header: [
                      SliverToBoxAdapter(
                        child: SizedBox(
                          height: QueueTheme.lineTitleRowHeight,
                          child: _Title(title: view.line.title),
                        ),
                      ),
                      SliverToBoxAdapter(child: count),
                      SliverToBoxAdapter(child: section),
                    ],
                  ),
          );
        },
      );
    },
  );
}

/// The line's name, where 296's sheet has a 收藏夹's, its row without the grabber or ⌄, which nothing here needs.
class _Title extends StatelessWidget {
  const _Title({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned(
        left: BiliMetrics.gutter,
        right: BiliMetrics.gutter,
        top: QueueTheme.lineTitleCentre,
        child: FractionalTranslation(translation: const Offset(0, -0.5), child: QueueTitleText(title)),
      ),
    ],
  );
}

/// `N个视频` alone, where 296 has a 收藏夹's count and 创建者.
class _Count extends StatelessWidget {
  const _Count({required this.count, required this.fill});

  final int count;
  final Color fill;

  @override
  Widget build(BuildContext context) => Container(
    key: const ValueKey('queue-sheet-info'),
    height: QueueTheme.lineInfoHeight,
    color: fill,
    child: Stack(
      children: [
        Positioned(
          left: BiliMetrics.gutter,
          top: QueueTheme.countCentre,
          child: FractionalTranslation(translation: const Offset(0, -0.5), child: QueueCountText(count)),
        ),
      ],
    ),
  );
}
