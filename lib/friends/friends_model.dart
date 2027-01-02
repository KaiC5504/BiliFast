import 'dart:async';

import 'package:bili_core/api.dart';
import 'package:bili_core/devlog.dart';
import 'package:flutter/foundation.dart';

import '../search/results/video_row.dart' show searchLogReason;
import '../space/follow_book.dart';
import '../video/actions/actions_model.dart' show ActionsModel;
import 'friends_api.dart';
import 'friends_route.dart';
import '../shared/request_failure.dart';

/// One of the page's lists, its rows so far, pages answered and the call out.
final class RelationLane {
  const RelationLane({
    this.users = const [],
    this.page = 0,
    this.total = 0,
    this.hasMore = true,
    this.loading = false,
    this.error,
    this.hidden = false,
    this.cut = false,
  });

  final List<RelationUser> users;

  /// Pages answered; the next asked is one more.
  final int page;

  /// The whole list's size as the first answer counted it (我的关注 14人).
  final int total;
  final bool hasMore;
  final bool loading;

  /// Why the last call failed, in the user's words.
  final String? error;

  /// The person keeps the list from others: Ta关闭了展示关注列表 (316).
  final bool hidden;

  /// Bilibili stopped giving rows before the list's end, as it does to others after about a hundred.
  final bool cut;

  bool get loaded => page > 0;
  bool get canLoadMore => loaded && hasMore && !loading && error == null;

  RelationLane copyWith({bool? loading, String? error}) => RelationLane(
    users: users,
    page: page,
    total: total,
    hasMore: hasMore,
    loading: loading ?? this.loading,
    error: error,
    hidden: hidden,
    cut: cut,
  );

  /// [answer] under the rows, without anyone already there (a follow between pages shifts them). A page that adds
  /// nobody ends the lane, so nothing asks on and on.
  RelationLane appended(RelationPage answer, int page) {
    final seen = {for (final user in users) user.mid};
    final added = [
      for (final user in answer.users)
        if (seen.add(user.mid)) user,
    ];
    return RelationLane(
      users: [...users, ...added],
      page: page,
      total: this.page == 0 ? answer.total : total,
      hasMore: answer.hasMore && added.isNotEmpty,
    );
  }

  /// [answer] as [appended], for another person's list: nobody on the first page of a list that counts someone is a
  /// hidden one, and nobody on a later page before the count is reached a [cut] one.
  RelationLane appendedOf(RelationPage answer, int page) {
    final next = appended(answer, page);
    if (next.users.length > users.length) return next;
    final total = answer.total > 0 ? answer.total : this.total;
    if (page == 1) return total > 0 ? hiddenList : next;
    return (page - 1) * answer.pageSize < total ? cutShort() : next;
  }

  RelationLane cutShort() => RelationLane(users: users, page: page, total: total, hasMore: false, cut: true);

  static const hiddenList = RelationLane(page: 1, hasMore: false, hidden: true);
}

/// 我的好友 (163-168): the followings in the chosen order and 搜索我的关注's results, the fans once their tab shows, and
/// 关注 changed from either. [FollowBook] outranks a list's answer, so a 关注 changed on a space shows here too.
///
/// With an [owner], that person's Ta的好友 (316-318): their followings beside 我们的共同关注, and their fans, as far as
/// they and Bilibili show them to the account.
///
/// The search goes once typing pauses for [searchPause], one call at a time: text that changes while one is out waits
/// for its answer, which is dropped, and then only the latest text goes. The text is never logged.
///
/// Nothing is asked until [mid] answers; [start] runs again once the account is known. A list answered -101 asks for
/// the login once and then asks Bilibili nothing more, since retrying an expired login only gets -101 again;
/// [loggedIn] starts over.
class FriendsModel extends ChangeNotifier {
  FriendsModel({
    required this._api,
    required this.mid,
    this.owner,
    required this._book,
    required this._toast,
    required this._requestLogin,
    this.searchPause = const Duration(milliseconds: 300),
    Logger? logger,
  }) : _logger = logger ?? Logger.shared;

  final FriendsApi _api;

  /// The account's, read as each call goes out; null while the account is unknown or logged out.
  final int? Function() mid;

  /// Whose lists these are; null for the account's own.
  final int? owner;
  final FollowBook _book;
  final void Function(String message) _toast;
  final VoidCallback _requestLogin;
  final Duration searchPause;
  final Logger _logger;

  /// How many of 我们的共同关注 the page shows.
  static const sharedShown = 3;

  /// The codes a person's hidden 关注 and 粉丝 answer, and the one past the rows Bilibili gives others.
  static const _hiddenCodes = {22115, 22118};
  static const _cutCode = 22007;

  FollowingOrder _order = FollowingOrder.recent;
  RelationLane _following = const RelationLane();
  RelationLane _results = const RelationLane();
  RelationLane _fans = const RelationLane();
  RelationPage? _shared;
  bool _started = false;

  /// The account the lists were asked for: another one sees other people as followed, and shares others.
  int? _startedFor;
  bool _fansWanted = false;
  bool _needsLogin = false;
  bool _disposed = false;

  /// Bumped when a list must start again (the order changed, the account left), so an answer for the old one is
  /// dropped.
  int _followingRound = 0;
  int _fansRound = 0;

  String _typed = '';
  String _query = '';
  Timer? _pauseTimer;
  bool _searchOut = false;
  bool _searchAgain = false;

  /// 关注 changes still out, by mid: what the row shows meanwhile.
  final _pending = <int, bool>{};
  List<RelationTag>? _groups;

  FollowingOrder get order => _order;
  RelationLane get following => _following;
  RelationLane get results => _results;
  RelationLane get fans => _fans;

  /// The lists are the account's own.
  bool get own => owner == null || owner == mid();

  /// The first of 我们的共同关注, none until 关注 has loaded with someone in it.
  List<RelationUser> get shared =>
      _following.users.isEmpty ? const [] : _shared?.users.take(sharedShown).toList() ?? const [];

  /// 我们的共同关注 has more than [shared].
  bool get moreShared => (_shared?.total ?? 0) > shared.length;

  /// The logged-in account in another person's list, which can't follow itself.
  bool isSelf(RelationUser user) => !own && user.mid == mid();

  /// A list answered that the login has expired.
  bool get needsLogin => _needsLogin;

  /// A search is showing: the field had text and its pause has passed.
  bool get searching => _query.isNotEmpty;

  /// The list [tab] shows.
  RelationLane lane(FriendsTab tab) => switch (tab) {
    FriendsTab.following => searching ? _results : _following,
    FriendsTab.fans => _fans,
  };

  bool isFollowing(RelationUser user) => _pending[user.mid] ?? _book.following(user.mid) ?? user.following;

  /// A 关注 change for [user] is out.
  bool isBusy(RelationUser user) => _pending.containsKey(user.mid);

  /// The followings, another person's with 我们的共同关注, any search typed meanwhile and the fans if their tab has shown,
  /// once there is a mid; again after [signOut], or when the account is another than the lists were asked for.
  void start() {
    final account = mid();
    if (_disposed || account == null) return;
    if (_started && account != _startedFor) signOut();
    if (_started) return;
    _started = true;
    _startedFor = account;
    unawaited(_loadFollowing());
    if (!own) unawaited(_loadShared());
    if (_fansWanted) unawaited(_loadFans());
    if (_typed.isNotEmpty) _askSearch();
  }

  /// 粉丝 showed: its first page, once.
  void showFans() {
    if (_disposed) return;
    _fansWanted = true;
    if (_started && !_fans.loaded && !_fans.loading && _fans.error == null) unawaited(_loadFans());
  }

  /// The account left: everything shown goes, and the next [start] begins again. The field's text stays.
  void signOut() {
    if (_disposed || !_started) return;
    _started = false;
    _needsLogin = false;
    _followingRound++;
    _fansRound++;
    _following = const RelationLane();
    _results = const RelationLane();
    _fans = const RelationLane();
    _shared = null;
    _query = '';
    _searchAgain = false;
    _pending.clear();
    _groups = null;
    _notify();
  }

  /// A login came back: lists a -101 stopped begin again.
  void loggedIn() {
    if (_disposed) return;
    if (_needsLogin) signOut();
    start();
  }

  /// 最近关注 ⇄ 最近访问, reloading the list from its first page.
  void toggleOrder() {
    if (_disposed) return;
    _order = _order == FollowingOrder.mostVisited ? FollowingOrder.recent : FollowingOrder.mostVisited;
    _followingRound++;
    _following = const RelationLane();
    _notify();
    if (_started) unawaited(_loadFollowing());
  }

  Future<void> _loadFollowing() async {
    final mid = this.mid();
    if (mid == null || _needsLogin || _following.loading) return;
    final round = _followingRound;
    final order = _order;
    final page = _following.page + 1;
    _following = _following.copyWith(loading: true);
    _notify();
    try {
      final answer = await _api.followings(owner ?? mid, order: order, page: page);
      if (_disposed || round != _followingRound) return;
      _following = own ? _following.appended(answer, page) : _following.appendedOf(answer, page);
    } catch (error) {
      if (_disposed || round != _followingRound) return;
      _logger.warn(LogCategory.ui, 'friends following failed', {
        'order': order.name,
        'page': page,
        'error': searchLogReason(error),
      });
      _following = _withheld(_following, error, page) ?? _following.copyWith(loading: false, error: _failure(error));
    }
    _notify();
  }

  Future<void> _loadShared() async {
    final round = _followingRound;
    try {
      final answer = await _api.sharedFollowings(owner!, page: 1);
      if (_disposed || round != _followingRound) return;
      _shared = answer;
    } catch (error) {
      if (_disposed || round != _followingRound) return;
      _logger.warn(LogCategory.ui, 'friends shared failed', {'error': searchLogReason(error)});
      _failure(error);
    }
    _notify();
  }

  /// What another person's [lane] becomes when [error] is Bilibili keeping the list, or the rest of it, back.
  RelationLane? _withheld(RelationLane lane, Object error, int page) => switch (error) {
    _ when own => null,
    BiliAPIError(:final code) when page == 1 && _hiddenCodes.contains(code) => RelationLane.hiddenList,
    BiliAPIError(code: _cutCode) when page > 1 => lane.cutShort(),
    _ => null,
  };

  Future<void> _loadFans() async {
    final mid = this.mid();
    if (mid == null || _needsLogin || _fans.loading) return;
    final round = _fansRound;
    final page = _fans.page + 1;
    _fans = _fans.copyWith(loading: true);
    _notify();
    try {
      final answer = await _api.fans(owner ?? mid, page: page);
      if (_disposed || round != _fansRound) return;
      _fans = own ? _fans.appended(answer, page) : _fans.appendedOf(answer, page);
    } catch (error) {
      if (_disposed || round != _fansRound) return;
      _logger.warn(LogCategory.ui, 'friends fans failed', {'page': page, 'error': searchLogReason(error)});
      _fans = _withheld(_fans, error, page) ?? _fans.copyWith(loading: false, error: _failure(error));
    }
    _notify();
  }

  /// The field's text changed: empty shows the list again at once, anything else searches once typing pauses.
  void textChanged(String text) {
    if (_disposed) return;
    _pauseTimer?.cancel();
    _pauseTimer = null;
    final term = text.trim();
    _typed = term;
    if (term.isEmpty) {
      _searchAgain = false;
      if (_query.isEmpty) return;
      _query = '';
      _results = const RelationLane();
      _notify();
      return;
    }
    if (term == _query) return;
    _pauseTimer = Timer(searchPause, _askSearch);
  }

  /// The keyboard's 搜索: no need to wait for the pause.
  void submit() {
    if (_disposed || _typed.isEmpty) return;
    _pauseTimer?.cancel();
    _pauseTimer = null;
    if (_typed != _query) _askSearch();
  }

  void _askSearch() {
    _pauseTimer = null;
    if (_disposed || _typed.isEmpty || !_started || _needsLogin) return;
    if (_searchOut) {
      _searchAgain = true;
      return;
    }
    _query = _typed;
    _results = const RelationLane();
    _notify();
    unawaited(_search());
  }

  Future<void> _search() async {
    final mid = this.mid();
    if (mid == null || _needsLogin || _searchOut) return;
    final query = _query;
    final page = _results.page + 1;
    _searchOut = true;
    _results = _results.copyWith(loading: true);
    _notify();
    // An answer for text that has changed since, or a search cleared, is dropped.
    bool current() => !_disposed && query == _query && !(_searchAgain && _typed.isNotEmpty && _typed != query);
    try {
      final answer = await _api.searchFollowings(mid, query, page: page);
      if (current()) {
        _results = _results.appended(answer, page);
        _notify();
      }
    } catch (error) {
      if (current()) {
        _logger.warn(LogCategory.ui, 'friends search failed', {'page': page, 'error': searchLogReason(error)});
        _results = _results.copyWith(loading: false, error: _failure(error));
        _notify();
      }
    } finally {
      _searchOut = false;
      if (!_disposed && _searchAgain) {
        _searchAgain = false;
        if (_typed.isNotEmpty && _typed != _query) _askSearch();
      }
    }
  }

  /// What a lane shows for a failed call; null for -101, which hands over to the login instead.
  String? _failure(Object error) {
    if (error is! BiliError || !error.needsLogin) return requestFailureMessage(error);
    if (!_needsLogin) {
      _needsLogin = true;
      _requestLogin();
    }
    return null;
  }

  /// [tab]'s next page, once its last answered; nothing while one is out, after a failure or at the end.
  void loadMore(FriendsTab tab) {
    if (_disposed || _needsLogin || !lane(tab).canLoadMore) return;
    switch (tab) {
      case FriendsTab.fans:
        unawaited(_loadFans());
      case FriendsTab.following when searching:
        if (!_searchOut) unawaited(_search());
      case FriendsTab.following:
        unawaited(_loadFollowing());
    }
  }

  /// Asks again for what failed in [tab]: its first page or its next.
  void retry(FriendsTab tab) {
    final shown = lane(tab);
    if (_disposed || _needsLogin || mid() == null || shown.error == null || shown.loading) return;
    switch (tab) {
      case FriendsTab.fans:
        _fans = _fans.copyWith();
        unawaited(_loadFans());
      case FriendsTab.following when searching:
        if (_searchOut) return;
        _results = _results.copyWith();
        unawaited(_search());
      case FriendsTab.following:
        _following = _following.copyWith();
        unawaited(_loadFollowing());
    }
  }

  /// 关注 (the pink pill) or 取消关注 (166). The row shows the change at once and takes it back if Bilibili refuses;
  /// one call per person at a time. Accepted, it goes to [FollowBook] for every page.
  Future<void> setFollowing(RelationUser user, {required bool on}) async {
    final mid = user.mid;
    if (_disposed || _pending.containsKey(mid)) return;
    _pending[mid] = on;
    _notify();
    try {
      await _api.follow(mid, on: on);
      _book.changed(mid, following: on);
      if (!_disposed) _toast(on ? '关注成功' : '取消关注成功');
    } catch (error) {
      _logger.warn(LogCategory.api, 'friends follow failed', {'on': on, 'error': searchLogReason(error)});
      if (_disposed) return;
      if (error is BiliError && error.needsLogin) {
        _requestLogin();
      } else {
        _toast(ActionsModel.failureMessage(error));
      }
    } finally {
      _pending.remove(mid);
      _notify();
    }
  }

  /// The account's 分组, asked once a page and kept; a failure is asked again next time.
  Future<List<RelationTag>> groups() async => _groups ??= await _api.tags();

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _pauseTimer?.cancel();
    _pauseTimer = null;
    super.dispose();
  }
}
