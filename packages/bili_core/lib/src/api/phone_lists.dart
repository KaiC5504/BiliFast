import 'dart:typed_data';

import '../shared/protobuf_message.dart';
import '../shared/protobuf_writer.dart';
import 'action_models.dart';
import 'bvid.dart';
import 'fav_models.dart';
import 'feed_models.dart';
import 'json.dart';
import 'phone_call.dart';
import 'phone_facts.dart';
import 'phone_player_args.dart';

/// The iPhone app's 历史记录, its message and its answer.
abstract final class PhoneHistory {
  static const method = 'bilibili.app.interface.v1.History/CursorV2';

  /// The app's own, whatever the viewer's 清晰度.
  static const _quality = 116;

  /// A cursor's `maxTp` for videos.
  static const _videos = 3;

  /// 视频's first page, or the one after the row [after] names.
  static Uint8List request({required PhoneFacts phone, HistoryCursor? after}) => ProtobufWriter.of({
    1: after == null ? Uint8List(0) : ProtobufWriter.of({1: after.viewAt, 2: _videos}).data,
    2: 'archive',
    4: phonePlayerArgs(phone, quality: _quality),
  }).data;

  /// Throws [LeftToWebsite] for an answer that says there is more without saying where, and a `ProtobufError` for one
  /// that is no page. Neither quotes the answer.
  static HistoryPage read(Uint8List answer) {
    final reply = ProtobufMessage(answer);
    final rows = reply.messages(1);
    HistoryCursor? next;
    if (reply.integer(3) != 0) {
      // Every row counts, one left out below too: the cursor must move past it.
      final last = rows.lastOrNull;
      final viewAt = reply.message(2)?.number(1) ?? last?.integer(8) ?? 0;
      if (last == null || viewAt <= 0) throw const LeftToWebsite('no next page');
      next = HistoryCursor(max: _aid(last), viewAt: viewAt);
    }
    return HistoryPage(items: [for (final row in rows) ?_item(row)], next: next);
  }

  static int _aid(ProtobufMessage row) => row.number(9) ?? row.integer(10);

  /// Null for what isn't a video: a live room, a 番剧, an article, a course. One that is gone has no cid and no length,
  /// as the website has it.
  static HistoryItem? _item(ProtobufMessage row) {
    final video = row.message(1);
    final aid = _aid(row);
    if (video == null || aid <= 0) return null;
    final (bvid, part) = (video.text(11), video.text(9));
    return HistoryItem(
      aid: aid,
      bvid: bvid.isEmpty ? avToBv(aid) : bvid,
      cid: video.integer(7),
      title: row.text(6),
      cover: video.text(1),
      ownerName: video.text(4),
      ownerMid: video.integer(5),
      progress: video.integer(2),
      duration: video.integer(3),
      viewAt: row.integer(8),
      device: _devices[row.message(13)?.integer(1)] ?? 0,
      part: part.isEmpty ? null : part,
    );
  }

  /// The app's numbers in the website's ([HistoryItem.device]): phone, iPad, computer, TV, Android tablet. Its car and
  /// its other devices have none there.
  static const _devices = {1: 1, 2: 4, 3: 2, 4: 33, 7: 6};
}

/// The iPhone app's list of the account's own 收藏夹.
abstract final class PhoneFolders {
  static const path = '/x/v3/fav/tab/my_fav';

  /// How many of a folder's videos come with it.
  static const _previewed = 3;

  /// The answer's `data`. Throws [LeftToWebsite] unless it is every folder there is, each of them readable.
  static FavFolderListPage read(Object? json) {
    try {
      final data = JsonObject.from(json, 'folders');
      if (data.flag('has_more')) throw const LeftToWebsite('more folders');
      final rows = [for (final row in data.list('list') ?? const []) JsonObject.from(row, 'folder')];
      final count = data.count('count');
      if (rows.isEmpty || count > rows.length) throw const LeftToWebsite('folders missing');
      final folders = <FavFolder>[];
      final covers = <int, String>{};
      final previews = <int, List<FavVideo>>{};
      for (final row in rows) {
        // `fid` is the folder's id everywhere else; `id` is a part of it.
        final folder = FavFolder.fromJson({...row.map, 'id': row.required(row.integer('fid'), 'fid')});
        folders.add(folder);
        if (row.text('cover') case final cover? when cover.isNotEmpty) covers[folder.id] = cover;
        if (_preview(row, folder.count) case final videos?) previews[folder.id] = videos;
      }
      return FavFolderListPage(folders: folders, covers: covers, previews: previews, count: count, hasMore: false);
    } on DecodeError {
      throw const LeftToWebsite('unreadable folder');
    }
  }

  /// The newest videos of a folder of [count], known by their form: no public source names the key they come under.
  /// Null when they aren't as many as a folder's own page would begin with.
  static List<FavVideo>? _preview(JsonObject folder, int count) {
    if (count == 0) return const [];
    final videos = folder.map.values.whereType<List<Object?>>().where(
      (list) => list.isNotEmpty && list.every((item) => item is Map && item.containsKey('oid')),
    );
    final listed = videos.firstOrNull;
    if (listed == null || listed.length < (count < _previewed ? count : _previewed)) return null;
    return attempt(() => [for (final item in listed) ?FavVideo.fromPreview(item)]);
  }
}
