import 'package:bili_core/api.dart' show FavVideo, WatchLaterItem;

import '../../favourites/favourites_api.dart';
import 'play_queue.dart';

/// A 收藏夹 as a queue (296). [loaded] is what its page already lists, pages 1 to [loadedPages] of the folder's
/// videos at [pageSize] a page (the page's own size, so the next page asked is the one after them); the rest come
/// from [api] as the sheet is scrolled.
PlayQueue folderQueue({
  required FavouritesApi api,
  required int folderId,
  required String title,
  required int total,
  required List<QueueItem> loaded,
  required bool hasMore,
  required String playing,
  String? creator,
  int loadedPages = 1,
  int pageSize = 20,
}) => PlayQueue(
  kind: QueueKind.folder,
  title: title,
  creator: creator,
  total: total,
  items: loaded,
  hasMore: hasMore,
  loadedPages: loadedPages,
  playing: playing,
  loader: (page) async {
    final answer = await api.folderVideos(folderId: folderId, page: page, pageSize: pageSize);
    return (
      items: [
        for (final video in answer.videos)
          if (!video.invalid) queueItemOfFav(video),
      ],
      hasMore: answer.hasMore,
    );
  },
);

/// 稍后再看 as a queue (304): the rows its page shows, in their order.
PlayQueue watchLaterQueue({required List<QueueItem> items, required String playing}) =>
    PlayQueue(kind: QueueKind.watchLater, title: '稍后再看', total: items.length, items: items, playing: playing);

QueueItem queueItemOfFav(FavVideo video) => QueueItem(
  bvid: video.bvid,
  title: video.title,
  cover: video.cover,
  ownerName: video.ownerName,
  duration: video.duration > 0 ? video.duration : null,
  views: video.play,
  danmaku: video.danmaku,
);

QueueItem queueItemOfWatchLater(WatchLaterItem item) => QueueItem(
  bvid: item.bvid,
  title: item.title,
  cid: item.cid > 0 ? item.cid : null,
  cover: item.cover,
  ownerName: item.ownerName,
  duration: item.duration > 0 ? item.duration : null,
  views: item.play,
  danmaku: item.danmaku,
  progress: item.progress,
);
