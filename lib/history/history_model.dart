import 'package:bili_core/api.dart';
import 'package:bili_core/devlog.dart';
import 'package:bili_core/logic.dart' show TimeFormat;
import 'package:flutter/foundation.dart';

import '../home/feed_model.dart' show feedLogFields;
import '../shared/paging/paged_list.dart';
import '../video/page_api.dart';
import '../video/video_route.dart';

/// One day group of 历史记录: 今天, 昨天, or everything older under 更早 (the official 45-47).
@immutable
final class HistorySection {
  const HistorySection(this.title, this.items);

  final String title;
  final List<HistoryItem> items;
}

/// 历史记录: pages through the cursor, groups by day, and knows where each video resumes.
class HistoryModel implements Listenable {
  HistoryModel({
    required this.api,
    required bool Function() isLoggedIn,
    DateTime Function()? now,
    this.utcOffset,
    Logger? logger,
  }) : _now = now ?? DateTime.now,
       _logger = logger ?? Logger.shared {
    _list = PagedList<HistoryItem>(
      name: 'history',
      fetch: (after) async {
        final page = await api.history(after: after as HistoryCursor?);
        return PageChunk(page.items, next: page.next);
      },
      idOf: (item) => item.id,
      emptyPagesAllowed: 3,
      isLoggedIn: isLoggedIn,
      logger: _logger,
    );
  }

  static const today = '今天';
  static const yesterday = '昨天';
  static const earlier = '更早';
  static const deleteFailed = '删除失败，请稍后重试';

  final PageApi api;

  /// The calendar the days are counted in; null is the device's.
  final Duration? utcOffset;
  final DateTime Function() _now;
  final Logger _logger;
  late final PagedList<HistoryItem> _list;

  /// Bumped by [signOut], so a delete answering for the account that left changes nothing in the next one's list.
  int _signOuts = 0;
  bool _disposed = false;

  List<HistoryItem> get items => _list.items;

  /// A page is out: the first, the next or a pull's.
  bool get loading => switch (_list.phase) {
    PagedPhase.loadingFirst || PagedPhase.loadingMore => true,
    _ => _list.refreshing,
  };

  /// A pull to refresh is running; the rows already shown stay until it answers.
  bool get refreshing => _list.refreshing;

  /// Why the next page (or, with no rows, the first) failed; nothing asks again until [retry].
  String? get error => _list.error;
  bool get isEnd => _list.phase == PagedPhase.ended;

  /// Logged out, or Bilibili answered -101.
  bool get needsLogin => _list.phase == PagedPhase.needsLogin;

  bool get canLoadMore => _list.canLoadMore;

  List<HistorySection> get sections {
    final todayStart = _dayOf(_now());
    final yesterdayStart = todayStart.subtract(const Duration(days: 1));
    final groups = <String, List<HistoryItem>>{today: [], yesterday: [], earlier: []};
    for (final item in items) {
      final day = _dayOf(DateTime.fromMillisecondsSinceEpoch(item.viewAt * 1000, isUtc: true));
      final String title;
      if (!day.isBefore(todayStart)) {
        title = today;
      } else if (!day.isBefore(yesterdayStart)) {
        title = yesterday;
      } else {
        title = earlier;
      }
      groups[title]!.add(item);
    }
    return [
      for (final MapEntry(key: title, value: rows) in groups.entries)
        if (rows.isNotEmpty) HistorySection(title, rows),
    ];
  }

  /// The wall-clock day of [instant] at [utcOffset], as a UTC midnight.
  DateTime _dayOf(DateTime instant) {
    final wall = instant.toUtc().add(utcOffset ?? instant.toLocal().timeZoneOffset);
    return DateTime.utc(wall.year, wall.month, wall.day);
  }

  @override
  void addListener(VoidCallback listener) => _list.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => _list.removeListener(listener);

  /// The first page, unless logged out (then the page shows 登录后查看历史记录 without asking Bilibili).
  Future<void> start() => _list.start();

  Future<void> loadMore() => _list.loadMore();

  /// 重试 after a failed page: the first again with no rows, otherwise the next.
  Future<void> retry() => _list.retry();

  /// Starts over, as on pull to refresh and after logging in. The rows already shown stay until the first page
  /// answers; a failure then keeps them and comes back as words for a toast (null otherwise).
  Future<String?> reload() => _list.refresh();

  /// The account logged out: its rows go at once, a page still loading lands nowhere, and [needsLogin] holds until
  /// the next [reload].
  void signOut() {
    _signOuts++;
    _list.signOut();
  }

  /// Takes [item] off at once and deletes it on the server; if that fails the row comes back where it was and the
  /// words for a toast are returned (null on success). A -101 instead turns the page to its login state.
  Future<String?> delete(HistoryItem item) async {
    if (!items.any((row) => row.id == item.id)) return null;
    final putBack = _list.remove(item.id);
    final signOuts = _signOuts;
    try {
      await api.deleteHistory(item);
      return null;
    } catch (error) {
      _logger.warn(LogCategory.ui, 'history delete failed', feedLogFields(error));
      if (signOuts != _signOuts) return null;
      if (_disposed) return deleteFailed;
      if (error is BiliError && error.needsLogin) {
        signOut();
        return null;
      }
      putBack();
      return deleteFailed;
    }
  }

  void dispose() {
    _disposed = true;
    _list.dispose();
  }

  /// A finished video (progress -1) starts again from the beginning.
  static VideoRoute route(HistoryItem item) => VideoRoute(
    bvid: item.bvid,
    cid: item.cid == 0 ? null : item.cid,
    start: item.progress < 0 ? 0 : item.progress.toDouble(),
    title: item.title,
  );

  /// `00:02/07:27` on the cover (hours as `03:40:30`), or 已看完.
  static String progressLabel(HistoryItem item) =>
      item.progress < 0 ? '已看完' : '${_clock(item.progress)}/${_clock(item.duration)}';

  /// How much of the pink line under the cover is filled.
  static double progressFraction(HistoryItem item) {
    if (item.progress < 0) return 1;
    if (item.duration <= 0) return 0;
    return (item.progress / item.duration).clamp(0, 1).toDouble();
  }

  /// `2026年10月19日 03:02`, in every section.
  String timeLabel(HistoryItem item) => TimeFormat.publish(item.viewAt, utcOffset: utcOffset);

  /// The video's page on the web, for 分享.
  static Uri shareLink(HistoryItem item) => Uri.parse('https://www.bilibili.com/video/${item.bvid}');

  static String _clock(int seconds) {
    final total = seconds < 0 ? 0 : seconds;
    final h = total ~/ 3600, m = total % 3600 ~/ 60, s = total % 60;
    return h > 0 ? '${_two(h)}:${_two(m)}:${_two(s)}' : '${_two(m)}:${_two(s)}';
  }

  static String _two(int n) => n < 10 ? '0$n' : '$n';
}
