import 'dart:async';

import 'package:bili_core/devlog.dart';
import 'package:flutter/foundation.dart';

/// A page of a list and where the next starts; [next] is null at the end.
final class PageChunk<T> {
  const PageChunk(this.items, {this.next});

  final List<T> items;
  final Object? next;
}

/// The page after [after] (null for the first).
typedef PageFetch<T> = Future<PageChunk<T>> Function(Object? after);

/// A page's calls, one after another: two lists on one page never have calls out at the same time.
class PagedCalls {
  Future<void> _last = Future<void>.value();

  Future<R> run<R>(Future<R> Function() call) {
    final result = _last.then((_) => call());
    _last = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }
}

/// Where a [PagedList] stands. A pull over rows on screen is [PagedList.refreshing] beside it, not a phase.
enum PagedPhase {
  /// Nothing asked yet.
  idle,

  /// The first page is out and no rows are on screen: the page's loading TV.
  loadingFirst,

  /// The first page failed: [PagedList.error] says why, and 重试 asks again.
  firstFailed,

  /// Logged out, or Bilibili answered -101: the page shows its 登录 and nothing asks until [PagedList.refresh].
  needsLogin,

  /// Rows on screen, more to come, nothing out.
  ready,

  /// The next page is out: the small spinner under the rows.
  loadingMore,

  /// The next page failed: [PagedList.error] says why; nothing asks again until 重试.
  moreFailed,

  /// No more pages. With no rows, the list is empty.
  ended,
}

/// One paged list: its rows, where the next page starts, and the call out.
///
/// It drops a row whose id is already listed; ends the list once [emptyPagesAllowed] pages in a row add nothing, so a
/// server answering the same page can't keep it asking; has one call out at a time; keeps the rows on screen through
/// a refresh until it answers; turns a -101 into [PagedPhase.needsLogin] rather than an error whose 重试 asks again;
/// drops an answer that lands after a refresh, a reset or a sign-out; and keeps a removed row out of every page that
/// answers after its removal. A failure is logged by its kind and code only.
///
/// A list gives it a fetch and an id and keeps only what is its own (sections, counts, its server calls) outside.
class PagedList<T> extends ChangeNotifier {
  PagedList({
    required this.name,
    required this.fetch,
    required this.idOf,
    this.calls,
    this.emptyPagesAllowed = 1,
    this.isLoggedIn,
    Logger? logger,
  }) : _logger = logger ?? Logger.shared;

  /// The list's name in the log.
  final String name;
  final PageFetch<T> fetch;

  /// A row's identity; rows with equal ids are one row.
  final Object Function(T item) idOf;

  /// Shared with the page's other lists, when they must not call at once.
  final PagedCalls? calls;

  /// Pages in a row that may add no new row before the list ends.
  final int emptyPagesAllowed;

  /// Checked before the first page and before a refresh from [PagedPhase.needsLogin]: false shows the 登录 without
  /// asking Bilibili. Null for a list that needs no login.
  final bool Function()? isLoggedIn;

  // ignore: unused_field
  final Logger _logger;

  List<T> get items => throw UnimplementedError();

  PagedPhase get phase => throw UnimplementedError();

  /// Why the last call failed, in the user's words; set in [PagedPhase.firstFailed] and [PagedPhase.moreFailed].
  String? get error => throw UnimplementedError();

  /// A pull is out while the rows stay on screen.
  bool get refreshing => throw UnimplementedError();

  /// The first page has answered.
  bool get loaded => throw UnimplementedError();

  /// [loadMore] would ask: [PagedPhase.ready] and no pull out.
  bool get canLoadMore => throw UnimplementedError();

  /// The first page, once.
  Future<void> start() => throw UnimplementedError();

  /// The next page, when [canLoadMore].
  Future<void> loadMore() => throw UnimplementedError();

  /// 重试: the first page again after [PagedPhase.firstFailed], the next after [PagedPhase.moreFailed].
  Future<void> retry() => throw UnimplementedError();

  /// The first page again, put in place of the rows once it answers; a page out meanwhile lands nowhere. With rows on
  /// screen a failure keeps them and comes back as words for a toast (null otherwise); with none, the list shows it.
  /// From [PagedPhase.needsLogin] it asks again, unless [isLoggedIn] says no.
  Future<String?> refresh() => throw UnimplementedError();

  /// Back to [PagedPhase.idle] with nothing kept, for another account.
  void reset() => throw UnimplementedError();

  /// The account left: its rows go at once, a page out lands nowhere, and [PagedPhase.needsLogin] holds until
  /// [refresh].
  void signOut() => throw UnimplementedError();

  /// Takes the row off at once and keeps it out of every page that answers later. The returned callback puts it back
  /// where it was, for a removal the server refused.
  VoidCallback remove(Object id) => throw UnimplementedError();

  void update(Object id, T Function(T item) change) => throw UnimplementedError();
}
