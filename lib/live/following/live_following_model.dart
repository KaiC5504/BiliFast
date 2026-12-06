import 'dart:async';

import 'package:bili_core/api.dart';
import 'package:bili_core/devlog.dart';

import '../../shared/paging/paged_list.dart';
import '../live_api.dart';

/// 206's followed rooms live now, a page at a time, and the 人正在直播 count the answers give.
class LiveFollowingModel {
  LiveFollowingModel({required this._api, this._logger});

  final LiveApi _api;
  final Logger? _logger;

  late final list = PagedList<LiveCard>(
    name: 'live following',
    fetch: _page,
    idOf: (card) => card.roomId,
    logger: _logger,
  );

  /// 人正在直播's count: the answer's, else the rooms shown.
  int get total => _total > 0 ? _total : list.items.length;
  int _total = 0;

  /// Bumped by a refresh, so a page sent before it can't set the count.
  int _generation = 0;

  void start() => unawaited(list.start());

  /// Page 1 again in place of the list; with rooms on screen a failure comes back for a toast.
  Future<String?> refresh() {
    _generation += 1;
    return list.refresh();
  }

  void dispose() => list.dispose();

  Future<PageChunk<LiveCard>> _page(Object? after) async {
    final generation = _generation;
    final page = after as int? ?? 1;
    final answer = await _api.following(page: page);
    if (generation == _generation && (page == 1 || answer.total > 0)) _total = answer.total;
    return PageChunk(answer.cards, next: answer.hasMore ? page + 1 : null);
  }
}
