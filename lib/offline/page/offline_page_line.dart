import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../player/bili_player.dart' show PlayerStatus;
import '../../shared/theme.dart';
import '../../video/player_session.dart' show SessionPlaylist;
import '../offline_library.dart';
import '../offline_models.dart';
import '../pages/offline_selector.dart';
import '../pages/offline_shelf.dart' show shelfGroupOf;
import 'offline_folder_list.dart';
import 'offline_page_body.dart';

/// Under an offline page's player, the band ([OfflinePageLine.band]) and the list in the tabs' place
/// ([OfflinePageLine.list]), both by what the page plays through. A line of 离线缓存 ([SessionPlaylist.line]): the band
/// counts it and the list is [OfflineFolderList]. A part alone: the band counts every cached video and the list is
/// [OfflinePageList]. Before the page has its [playlist], part [cid]'s place in 离线缓存 tells them apart: a part alone
/// shows its count and list at once, while a line's band has no count and its list no rows.
class OfflinePageLine extends StatelessWidget {
  const OfflinePageLine.band({
    super.key,
    required this.library,
    required this.cid,
    required this.playlist,
    required Widget Function(int? count) this.band,
  }) : playing = null,
       status = null,
       onPlay = _none,
       onMore = _none;

  const OfflinePageLine.list({
    super.key,
    required this.library,
    required this.cid,
    required this.playlist,
    required this.playing,
    required this.status,
    required this.onPlay,
    required this.onMore,
  }) : band = null;

  static void _none(OfflineItem item) {}

  final OfflineLibrary library;

  /// The part the page opened on.
  final int? cid;

  /// Null before the page has its session.
  final SessionPlaylist? playlist;

  /// The band, given the count of what the list holds, or null, for no count, before the page knows it.
  final Widget Function(int? count)? band;

  /// The part on the player; its row is pink.
  final int? playing;
  final ValueListenable<PlayerStatus>? status;
  final ValueChanged<OfflineItem> onPlay;
  final ValueChanged<OfflineItem> onMore;

  @override
  Widget build(BuildContext context) {
    final playlist = this.playlist;
    return ListenableBuilder(
      listenable: Listenable.merge([?playlist]),
      builder: (context, _) {
        final cid = this.cid;
        final alone = playlist == null ? cid != null && shelfGroupOf(library, cid) == null : playlist.line == null;
        if (band case final band?) {
          if (alone) {
            return LibrarySelector<int>(
              library: library,
              select: (library) => offlinePageItems(library).length,
              builder: (context, count) => band(count),
            );
          }
          return band(playlist?.episodes.length);
        }
        if (alone) {
          return OfflinePageList(library: library, playing: playing, status: status, onPlay: onPlay, onMore: onMore);
        }
        if (playlist == null) return ColoredBox(color: BiliColors.card);
        return OfflineFolderList(
          library: library,
          playlist: playlist,
          playing: playing,
          status: status,
          onPlay: onPlay,
          onMore: onMore,
        );
      },
    );
  }
}
