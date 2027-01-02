part of 'bili_client.dart';

/// Ads and live rooms share the list; only `goto == "av"` rows are videos.
FeedCard? _feedItem(Object? json) {
  final object = JsonObject.from(json);
  if (object.string('goto') != 'av') return null;
  return attempt(() => FeedCard.fromJson(json));
}

HistoryPage _historyPayload(Object? json) {
  final object = JsonObject.from(json);
  final rows = object.list('list') ?? const [];
  final cursor = object.nested('cursor');
  final max = cursor?.count('max') ?? 0;
  final viewAt = cursor?.count('view_at') ?? 0;
  // The last page answers with a zero cursor, and the server reads zeros as "from the top", so passing it back would loop.
  // Rows that failed to decode still count: the cursor must move past them.
  return HistoryPage(
    items: lossy(rows, HistoryItem.fromJson),
    next: rows.isEmpty || (max == 0 && viewAt == 0) ? null : HistoryCursor(max: max, viewAt: viewAt),
  );
}

extension BiliClientFeed on BiliClient {
  /// `index` is the 0-based page of the endless scroll; pull to refresh starts again at 0.
  Future<List<FeedCard>> recommendFeed({required int index}) async {
    final position = '$index';
    final query = {
      'fresh_type': '4',
      'ps': '12',
      'fresh_idx': position,
      'fresh_idx_1h': position,
      'brush': position,
      'feed_version': 'V8',
    };
    final cards = await _getIfPresent(
      '/x/web-interface/wbi/index/top/feed/rcmd',
      query: query,
      signed: true,
      decode: (json) => [for (final card in JsonObject.from(json).lossyList('item', _feedItem)) ?card],
    );
    return cards ?? [];
  }

  /// A page of the account's watched videos, the newest first; [after] is the last page's `HistoryPage.next`, whichever
  /// side that page came from.
  Future<HistoryPage> history({HistoryCursor? after}) {
    // The app's list goes on by the time alone, and without one would start again.
    if (after != null && after.viewAt <= 0) return _webHistory(after);
    return _phoneFirst('history', () => _phoneHistory(after), () => _webHistory(after));
  }

  /// Needs the login cookie. `type` filters to videos and `business` names the kind of cursor row, which is then always archive.
  Future<HistoryPage> _webHistory(HistoryCursor? after) async {
    final query = {
      'max': '${after?.max ?? 0}',
      'view_at': '${after?.viewAt ?? 0}',
      'business': 'archive',
      'type': 'archive',
      'ps': '20',
    };
    final payload = await _getIfPresent(
      '/x/web-interface/history/cursor',
      query: query,
      signed: false,
      decode: _historyPayload,
    );
    return payload ?? const HistoryPage(items: [], next: null);
  }

  /// Posts `kid=archive_<aid>` to /x/v2/history/delete with the csrf. A row decoded without an aid fails here
  /// instead of asking the server to delete `archive_0`.
  Future<void> deleteHistory({required int aid}) async {
    if (aid <= 0) throw const BiliError.decoding('history row without an aid');
    await postVoid('/x/v2/history/delete', form: {'kid': 'archive_$aid', 'jsonp': 'jsonp'});
  }
}
