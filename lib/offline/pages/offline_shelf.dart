import 'package:flutter/foundation.dart';

import '../../video/queue/play_queue.dart' show QueueOrder;
import '../offline_library.dart';
import '../offline_models.dart';
import '../offline_prefs.dart';

/// One line of 已缓存视频: a part on its own, or a 收藏夹's, a 合集's or a multi-part video's finished parts under one row
/// (155).
@immutable
sealed class ShelfEntry {
  const ShelfEntry();

  /// Every part the line stands for, in its [LineOrder.forward] order whichever way its page is turned.
  List<int> get cids;

  /// Steady across rebuilds, for the row's key and the selection.
  String get key;
}

final class SingleEntry extends ShelfEntry {
  const SingleEntry(this.cid);

  final int cid;

  @override
  List<int> get cids => [cid];

  @override
  String get key => 'p$cid';

  @override
  bool operator ==(Object other) => other is SingleEntry && other.cid == cid;

  @override
  int get hashCode => cid.hashCode;
}

final class GroupEntry extends ShelfEntry {
  const GroupEntry({required this.group, required this.title, required this.cids});

  final ShelfGroup group;
  final String title;

  @override
  final List<int> cids;

  @override
  String get key => group.key;

  @override
  bool operator ==(Object other) =>
      other is GroupEntry && other.group == group && other.title == title && listEquals(other.cids, cids);

  @override
  int get hashCode => Object.hash(group, title, Object.hashAll(cids));
}

/// What a group gathers: the parts cached for a 收藏夹 by its id, a 合集 by its id, or a video's parts by its BV. A
/// part with a 收藏夹 is that folder's alone, whatever its 合集.
@immutable
final class ShelfGroup {
  const ShelfGroup.favourite(int this.favourite) : collection = null, bvid = null;
  const ShelfGroup.collection(int this.collection) : favourite = null, bvid = null;
  const ShelfGroup.video(String this.bvid) : favourite = null, collection = null;

  final int? favourite;
  final int? collection;
  final String? bvid;

  String get key => favourite != null ? 'f$favourite' : (collection != null ? 'c$collection' : 'v$bvid');

  /// A 收藏夹's line: newest favourite first, labelled 最新在前/最早在前, and following 收藏夹默认排序.
  bool get isFolder => favourite != null;

  bool holds(OfflineRequest request) {
    if (favourite != null) return request.favFolder?.id == favourite;
    if (request.favFolder != null) return false;
    if (collection != null) return request.collection?.id == collection;
    return request.collection == null && request.bvid == bvid;
  }

  @override
  bool operator ==(Object other) =>
      other is ShelfGroup && other.favourite == favourite && other.collection == collection && other.bvid == bvid;

  @override
  int get hashCode => Object.hash(favourite, collection, bvid);
}

/// The name a line goes by, from any of its parts: its 收藏夹's, else its 合集's, else its video's.
String lineTitle(OfflineRequest request) => request.favFolder?.title ?? request.collection?.title ?? request.title;

/// The line a finished part shows under: its 收藏夹, else its 合集, else its video when [finishedParts] of it are two or
/// more; null when it stands alone.
ShelfGroup? _lineOf(OfflineRequest request, int Function(String bvid) finishedParts) {
  if (request.favFolder case final folder?) return ShelfGroup.favourite(folder.id);
  if (request.collection case final collection?) return ShelfGroup.collection(collection.id);
  return finishedParts(request.bvid) > 1 ? ShelfGroup.video(request.bvid) : null;
}

/// The line finished part [cid] shows under in 已缓存视频, by [OfflineShelf.of]'s rules; null when it stands alone or
/// isn't finished.
ShelfGroup? shelfGroupOf(OfflineLibrary library, int cid) {
  final item = library.item(cid);
  if (item == null || !item.isDone) return null;
  return _lineOf(item.request, (bvid) {
    final video = ShelfGroup.video(bvid);
    return library.items.where((other) => other.isDone && video.holds(other.request)).length;
  });
}

/// The shape of 离线缓存: the unfinished parts in the order they were queued, and 已缓存视频's lines newest first. Equal
/// shelves draw the same rows, so progress alone never rebuilds the page.
@immutable
final class OfflineShelf {
  const OfflineShelf({required this.queued, required this.done});

  static const empty = OfflineShelf(queued: [], done: []);

  final List<int> queued;
  final List<ShelfEntry> done;

  bool get isEmpty => queued.isEmpty && done.isEmpty;

  /// A 收藏夹's parts share a line, and a 合集's outside any 收藏夹; so do two or more finished parts of one video
  /// outside both. A line sits where its newest part was added.
  static OfflineShelf of(OfflineLibrary library) {
    final items = library.items;
    final queued = [
      for (final item in items.reversed)
        if (!item.isDone) item.cid,
    ];
    final finished = [
      for (final item in items)
        if (item.isDone) item,
    ];
    final partsOf = <String, int>{};
    for (final item in finished) {
      final request = item.request;
      if (request.favFolder == null && request.collection == null) {
        partsOf.update(request.bvid, (n) => n + 1, ifAbsent: () => 1);
      }
    }
    final done = <ShelfEntry>[];
    final seen = <ShelfGroup>{};
    for (final item in finished) {
      final request = item.request;
      final group = _lineOf(request, (bvid) => partsOf[bvid] ?? 0);
      if (group == null) {
        done.add(SingleEntry(item.cid));
        continue;
      }
      if (!seen.add(group)) continue;
      done.add(
        GroupEntry(
          group: group,
          title: lineTitle(request),
          cids: [for (final part in groupParts(finished, group)) part.cid],
        ),
      );
    }
    return OfflineShelf(queued: queued, done: done);
  }

  @override
  bool operator ==(Object other) =>
      other is OfflineShelf && listEquals(other.queued, queued) && listEquals(other.done, done);

  @override
  int get hashCode => Object.hash(Object.hashAll(queued), Object.hashAll(done));
}

/// The order [line]'s page lists and its offline page plays: the line's own, else a 收藏夹's 收藏夹默认排序; a 合集 or
/// a multi-part video starts in episode order.
LineOrder lineOrderOf(OfflinePrefs prefs, ShelfGroup line) =>
    prefs.lineOrder(line.key) ?? (line.isFolder ? prefs.folderOrder : LineOrder.forward);

extension LineOrderTurns on LineOrder {
  LineOrder get turned => this == LineOrder.forward ? LineOrder.reverse : LineOrder.forward;

  /// The same order as the play page's 正序/倒序.
  QueueOrder get queue => this == LineOrder.forward ? QueueOrder.forward : QueueOrder.reverse;

  /// 最新在前/最早在前 for a 收藏夹 ([folder]), 正序/倒序 for a 合集 or a video in parts.
  String label({required bool folder}) => switch ((this, folder)) {
    (LineOrder.forward, true) => '最新在前',
    (LineOrder.reverse, true) => '最早在前',
    (LineOrder.forward, false) => '正序',
    (LineOrder.reverse, false) => '倒序',
  };
}

/// The line order a play page's [order] keeps as the line's own; null for 随机, which lasts the page.
LineOrder? lineOrderFor(QueueOrder order) => switch (order) {
  QueueOrder.forward => LineOrder.forward,
  QueueOrder.reverse => LineOrder.reverse,
  QueueOrder.shuffle => null,
};

/// A group's finished parts as its page lists them and an offline page plays them on: a 合集's by episode when every
/// part kept its place, else as they were added (156); a video's by part; [LineOrder.reverse] turns either round. A
/// 收藏夹's newest favourite first ([LineOrder.reverse]: oldest), by when it was favourited or else when it was added,
/// those of one second by when they were added; each video's parts together in part order either way.
List<OfflineItem> groupParts(Iterable<OfflineItem> items, ShelfGroup group, {LineOrder order = LineOrder.forward}) {
  final parts = [
    for (final item in items)
      if (item.isDone && group.holds(item.request)) item,
  ];
  int added(OfflineItem a, OfflineItem b) => a.addedAt.compareTo(b.addedAt);
  if (group.isFolder) {
    // A video's parts share the earliest time any of them shows, and the earliest any was added, so they stay together.
    final when = <String, int>{};
    final firstAdded = <String, DateTime>{};
    for (final part in parts) {
      final bvid = part.request.bvid;
      final time = part.request.favFolder?.favouritedAt;
      final ms = time != null ? time * 1000 : part.addedAt.millisecondsSinceEpoch;
      when.update(bvid, (kept) => ms < kept ? ms : kept, ifAbsent: () => ms);
      firstAdded.update(
        bvid,
        (kept) => part.addedAt.isBefore(kept) ? part.addedAt : kept,
        ifAbsent: () => part.addedAt,
      );
    }
    // Favourites of one second (a sync's rows that came without a time, a batch add) were added going up 视频's list,
    // so the one added later is the newer.
    int video(String a, String b) {
      final time = when[a]!.compareTo(when[b]!);
      if (time != 0) return time;
      final first = firstAdded[a]!.compareTo(firstAdded[b]!);
      return first != 0 ? first : a.compareTo(b);
    }

    final newest = order == LineOrder.forward;
    parts.sort((a, b) {
      final byVideo = newest ? video(b.request.bvid, a.request.bvid) : video(a.request.bvid, b.request.bvid);
      if (byVideo != 0) return byVideo;
      final page = a.request.page.compareTo(b.request.page);
      return page != 0 ? page : added(a, b);
    });
    return parts;
  }
  if (group.bvid != null) {
    parts.sort((a, b) => a.request.page.compareTo(b.request.page));
  } else if (group.collection != null && parts.every((part) => part.request.collection?.index != null)) {
    // A multi-part video's parts share their episode's place.
    parts.sort((a, b) {
      final place = a.request.collection!.index!.compareTo(b.request.collection!.index!);
      if (place != 0) return place;
      final page = a.request.page.compareTo(b.request.page);
      return page != 0 ? page : added(a, b);
    });
  } else {
    parts.sort(added);
  }
  return order == LineOrder.reverse ? parts.reversed.toList() : parts;
}

/// What a line's page and an offline page's 选集 call a part of [line]: a multi-part video's part by its own name, else
/// P{n}; any other part by its video's title.
String partName(OfflineRequest request, ShelfGroup? line) {
  final part = request.partTitle;
  if (part == null && line?.bvid == null) return request.title;
  return part == null || part.isEmpty ? 'P${request.page}' : part;
}

/// The finished parts whose title, part title or uploader holds [query] (ignoring case), newest first.
List<int> searchFinished(OfflineLibrary library, String query) {
  final needle = query.trim().toLowerCase();
  if (needle.isEmpty) return const [];
  bool holds(String? text) => text != null && text.toLowerCase().contains(needle);
  return [
    for (final item in library.items)
      if (item.isDone && (holds(item.request.title) || holds(item.request.partTitle) || holds(item.request.ownerName)))
        item.cid,
  ];
}
