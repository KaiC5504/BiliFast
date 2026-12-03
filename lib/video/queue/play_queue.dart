import 'dart:math';

import 'package:flutter/foundation.dart';

/// What a [PlayQueue] was made from.
enum QueueKind { folder, watchLater }

/// The order a queue plays in. The official sheet has 正序 and 倒序 (296); 随机 is ours (GitHub issue 7).
enum QueueOrder {
  forward('正序'),
  reverse('倒序'),
  shuffle('随机');

  const QueueOrder(this.label);

  final String label;
}

/// A video in a queue, as its list gave it. [cid] is null where the list names no part (a 收藏夹's).
@immutable
final class QueueItem {
  const QueueItem({
    required this.bvid,
    required this.title,
    this.cid,
    this.cover = '',
    this.ownerName = '',
    this.duration,
    this.views,
    this.danmaku,
    this.progress,
  });

  final String bvid;
  final String title;
  final int? cid;
  final String cover;
  final String ownerName;

  /// Seconds.
  final int? duration;
  final int? views;
  final int? danmaku;

  /// Seconds watched, where the list says; -1 is watched to the end.
  final int? progress;

  @override
  bool operator ==(Object other) =>
      other is QueueItem &&
      other.bvid == bvid &&
      other.title == title &&
      other.cid == cid &&
      other.cover == cover &&
      other.ownerName == ownerName &&
      other.duration == duration &&
      other.views == views &&
      other.danmaku == danmaku &&
      other.progress == progress;

  @override
  int get hashCode => Object.hash(bvid, title, cid, cover, ownerName, duration, views, danmaku, progress);
}

typedef QueuePage = ({List<QueueItem> items, bool hasMore});

/// Page [page] (from 1) of the queue's list.
typedef QueueLoader = Future<QueuePage> Function(int page);

/// The list a video page plays through: a 收藏夹 or 稍后再看 (296-298, 303-305). The page opened from the list is
/// handed one on its route; its session plays the next video when one ends and keeps [playing], its sheet, folded
/// bar and landscape 选集 list [items] and turn [order]. It notifies on every change.
class PlayQueue extends ChangeNotifier {
  PlayQueue({
    required this.kind,
    required this.title,
    this.creator,
    this._total,
    List<QueueItem> items = const [],
    bool hasMore = false,
    QueueLoader? loader,
    int loadedPages = 1,
    this._playing,
    Random? random,
  }) : _source = List.of(items),
       _hasMore = hasMore && loader != null,
       _loader = loader,
       _pages = loadedPages,
       _random = random ?? Random();

  final QueueKind kind;

  /// The folder's name, or 稍后再看.
  final String title;

  /// The folder's owner (296's 创建者); null where the sheet names none.
  final String? creator;

  final QueueLoader? _loader;
  final Random _random;
  final List<QueueItem> _source;
  List<QueueItem>? _shuffled;
  final int? _total;
  bool _hasMore;
  int _pages;
  bool _loading = false;
  QueueOrder _order = QueueOrder.forward;
  String? _playing;

  /// The list's count as its source says, else what is loaded.
  int get total => _total ?? _source.length;

  /// In [order].
  List<QueueItem> get items => switch (_order) {
    QueueOrder.forward => List.unmodifiable(_source),
    QueueOrder.reverse => List.unmodifiable(_source.reversed),
    QueueOrder.shuffle => List.unmodifiable(_shuffled ??= List.of(_source)..shuffle(_random)),
  };

  QueueOrder get order => _order;

  void setOrder(QueueOrder order) {
    if (order == _order) return;
    _order = order;
    _shuffled = null;
    notifyListeners();
  }

  /// The bvid of the video playing.
  String? get playing => _playing;

  void setPlaying(String? bvid) {
    if (bvid == _playing) return;
    _playing = bvid;
    notifyListeners();
  }

  bool get hasMore => _hasMore;

  bool get loading => _loading;

  /// The next page of the list, added in source order; nothing while one is on its way or none is left.
  Future<void> loadMore() async {
    final loader = _loader;
    if (loader == null || !_hasMore || _loading) return;
    _loading = true;
    notifyListeners();
    try {
      final page = await loader(_pages + 1);
      _pages += 1;
      final known = {for (final item in _source) item.bvid};
      _source.addAll(page.items.where((item) => known.add(item.bvid)));
      _hasMore = page.hasMore;
      _shuffled = null;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  /// The video after the one playing in [order]; with [loop] the first follows the last. Null at the end, and when
  /// the one playing isn't in the list.
  QueueItem? next({bool loop = false}) => _step(1, loop: loop);

  QueueItem? previous({bool loop = false}) => _step(-1, loop: loop);

  QueueItem? _step(int by, {required bool loop}) {
    final list = items;
    final at = list.indexWhere((item) => item.bvid == _playing);
    if (at < 0 || list.isEmpty) return null;
    final to = at + by;
    if (to >= 0 && to < list.length) return list[to];
    if (!loop || list.length < 2) return null;
    return list[to % list.length];
  }
}
