import 'dart:math' as math;

import 'package:bili_core/api.dart';
import 'package:flutter/foundation.dart' show precisionErrorTolerance;
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../app/route_observer.dart';

/// What [FeedExposure] decided, as it decides it.
abstract interface class FeedExposureLog {
  /// Whether anything told now would be kept; while it is false nothing is measured.
  bool get on;

  void shown(FeedCard card, {required DateTime at, required bool firstScreen});
  void stayed(FeedCard card, {required DateTime start, required DateTime end});
  void tapped(FeedCard card, {required DateTime at});
  void refreshBar({required DateTime at, required bool tapped});
  void page(PageStay stay);

  /// The app is leaving the screen: what waits goes out now.
  void flush();
}

/// The iPhone app's events, into the client's [EventLog].
final class FeedEventLog implements FeedExposureLog {
  FeedEventLog(this._client);

  final BiliClient _client;

  @override
  bool get on => _client.eventLog?.on ?? false;

  @override
  void shown(FeedCard card, {required DateTime at, required bool firstScreen}) =>
      _client.eventLog?.add(FeedEvents.shown(card, at: at, firstScreen: firstScreen, phone: _client.phoneFacts));

  @override
  void stayed(FeedCard card, {required DateTime start, required DateTime end}) =>
      _client.eventLog?.add(FeedEvents.stayed(card, start: start, end: end));

  @override
  void tapped(FeedCard card, {required DateTime at}) =>
      _client.eventLog?.add(FeedEvents.tapped(card, at: at, phone: _client.phoneFacts));

  @override
  void refreshBar({required DateTime at, required bool tapped}) =>
      _client.eventLog?.add(FeedEvents.refreshBar(at: at, tapped: tapped));

  @override
  void page(PageStay stay) => _client.eventLog?.add(FeedEvents.page(stay));

  @override
  void flush() => _client.eventLog?.flush().ignore();
}

class _Stay {
  _Stay(this.card, this.start, this.look);

  final FeedCard card;
  final DateTime start;

  /// The last look that saw the card.
  int look;
}

/// Which of 推荐's cards were on screen and for how long, as the official iPhone app counts them: a card is shown once
/// for the life of the list, and each time it goes off a stay ends. Told by [FeedExposureWatch], which finds the cards;
/// each look is [beginLook], a [see] a card, [endLook].
class FeedExposure {
  FeedExposure({required this.log, DateTime Function()? now}) : _now = now ?? DateTime.now;

  /// The page events' ids a stay on 推荐 names as the page before it.
  static const videoPage = 'united.player-video-detail.0.0.pv';
  static const searchPage = 'search.search-discover.0.0.pv';

  /// The least of a card that must show for it to be on screen.
  static const share = 0.8;

  static const _shortest = Duration(milliseconds: 1);

  final FeedExposureLog log;
  final DateTime Function() _now;

  final _stays = <String, _Stay>{};
  final _shown = <String>{};

  DateTime? _entered;
  String _from = '';
  String _opened = '';

  /// The newest refresh's cards until the list is scrolled.
  List<FeedCard>? _first;
  bool _firstLooked = false;

  /// The cards standing there came with a login that is gone: none counts until a refresh.
  bool _lapsed = false;

  int _look = 0;
  int _seen = 0;
  final _newKeys = <String>[];
  final _newCards = <FeedCard>[];
  bool _bar = false;
  bool _barSeen = false;

  /// Whether anything is counted now.
  bool get on => log.on && !_lapsed;

  /// Whether 推荐 is on screen.
  bool get entered => _entered != null;

  /// A card by its own answer: the same video in a later one is a new card.
  static String keyOf(FeedCard card) => '${card.trackId ?? ''} ${card.mark?.param ?? ''}';

  void enter() {
    if (_entered != null) return;
    _entered = _now();
    _from = _opened;
    _opened = '';
  }

  /// A page with a name of its own opens: over 推荐, the next stay comes from it.
  void opens(String page) {
    if (entered) _opened = page;
  }

  /// A refresh's (or the first load's) cards take the top. Every stay ends with the list it was in; a card kept below
  /// starts a new one.
  void refreshed(List<FeedCard> cards) {
    if (entered && on) _endStays(_now());
    _lapsed = false;
    _first = cards;
    _firstLooked = false;
  }

  /// The login the cards came with is gone.
  void lapse() {
    leave();
    _lapsed = true;
  }

  /// The list was scrolled: a card that comes now is no first screen's.
  void scrolled() {
    if (_firstLooked || !on) _first = null;
  }

  void beginLook() {
    _look++;
    _seen = 0;
    _barSeen = false;
  }

  void see(String key, FeedCard card) {
    final stay = _stays[key];
    if (stay == null) {
      _newKeys.add(key);
      _newCards.add(card);
    } else if (stay.look != _look) {
      stay.look = _look;
      _seen++;
    }
  }

  void seeBar() => _barSeen = true;

  void endLook() {
    if (_seen != _stays.length || _newKeys.isNotEmpty || _barSeen != _bar) _settle(_now());
    if (_first != null && _stays.isNotEmpty) _firstLooked = true;
  }

  void _settle(DateTime at) {
    if (_seen != _stays.length) {
      _stays.removeWhere((_, stay) {
        if (stay.look == _look) return false;
        _end(stay, at);
        return true;
      });
    }
    final first = _first;
    for (final (index, key) in _newKeys.indexed) {
      if (_stays.containsKey(key)) continue;
      final card = _newCards[index];
      if (_shown.add(key)) {
        log.shown(card, at: at, firstScreen: first != null && first.any((other) => identical(other, card)));
      }
      _stays[key] = _Stay(card, at, _look);
    }
    _newKeys.clear();
    _newCards.clear();
    if (_barSeen != _bar) {
      _bar = _barSeen;
      if (_bar) log.refreshBar(at: at, tapped: false);
    }
  }

  void _endStays(DateTime at) {
    for (final stay in _stays.values) {
      _end(stay, at);
    }
    _stays.clear();
  }

  void _end(_Stay stay, DateTime at) => log.stayed(stay.card, start: stay.start, end: _after(stay.start, at));

  /// [at], or the shortest stay after [start] when the two are closer, or the phone's clock was set back.
  static DateTime _after(DateTime start, DateTime at) => at.difference(start) < _shortest ? start.add(_shortest) : at;

  void tapped(FeedCard card) {
    _opened = videoPage;
    if (on && card.mark != null) log.tapped(card, at: _now());
  }

  void barTapped() {
    if (on) log.refreshBar(at: _now(), tapped: true);
  }

  /// 推荐 is left: every stay ends, then the page's own.
  void leave() {
    final entered = _entered;
    if (entered == null) return;
    if (!on) return drop();
    final at = _now();
    _endStays(at);
    log.page(PageStay(start: entered, end: _after(entered, at), from: _from));
    drop();
  }

  /// Forgets the stays under way: the log went off.
  void drop() {
    if (_entered == null) return;
    _entered = null;
    _stays.clear();
    _bar = false;
  }
}

/// Looks for the cards that are on screen for a [FeedExposure], at most once a frame and only after one whose layout
/// moved something: a [FeedExposureProbe] in the list hears of it, and each [FeedExposureMark] mounted is then placed by
/// what the slivers already worked out. Nothing is looked for while the log is off.
///
/// 推荐 is left when a page goes over it, another tab shows or the app goes to the background; a menu, sheet or dialog
/// over it doesn't leave it. It is back once the page over it has slid all the way off.
class FeedExposureWatch with RouteAware, WidgetsBindingObserver {
  FeedExposureWatch(this.exposure) {
    WidgetsBinding.instance.addObserver(this);
    _foreground = _inFront(WidgetsBinding.instance.lifecycleState);
  }

  final FeedExposure exposure;

  /// How much of the list's bottom a dressed bar's row covers.
  double inset = 0;

  final _marks = <RenderFeedExposureMark>[];
  late final FrameCallback _callback = _frame;
  ModalRoute<dynamic>? _route;
  Animation<double>? _cover;
  bool _queued = false;
  bool _ticking = false;
  bool _foreground = true;

  /// A page went over 推荐 and isn't gone yet.
  bool _covered = false;
  bool _disposed = false;

  /// `inactive` alone (the notification centre, the app switcher's peek) keeps the app in front.
  static bool _inFront(AppLifecycleState? state) =>
      state == null || state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;

  /// The route 推荐 sits in.
  set route(ModalRoute<dynamic>? route) {
    if (identical(route, _route)) return;
    _unfollow();
    _route = route;
    if (route is PageRoute) pageRoutes.subscribe(this, route);
    _cover = route?.secondaryAnimation?..addStatusListener(_coverMoved);
  }

  void _unfollow() {
    pageRoutes.unsubscribe(this);
    _cover?.removeStatusListener(_coverMoved);
  }

  /// Built, with its tickers on while 推荐 is the tab shown and no opaque page hides it.
  void built({required bool ticking, required double inset}) {
    _ticking = ticking;
    this.inset = inset;
    lookSoon();
  }

  void _coverMoved(AnimationStatus status) {
    if (status.isDismissed) lookSoon();
  }

  @override
  void didPushNext() {
    _covered = true;
    exposure.leave();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = _inFront(state);
    if (foreground == _foreground) return;
    _foreground = foreground;
    if (foreground) return lookSoon();
    exposure.leave();
    if (exposure.log.on) exposure.log.flush();
  }

  void lookSoon() {
    if (_queued || _disposed) return;
    if (!exposure.on) return exposure.drop();
    _queued = true;
    SchedulerBinding.instance
      ..addPostFrameCallback(_callback)
      ..ensureVisualUpdate();
  }

  void _frame(Duration _) {
    _queued = false;
    if (!_disposed) _lookNow();
  }

  void _lookNow() {
    if (!exposure.on) return exposure.drop();
    if (!_ticking || !_foreground) {
      // Under a page the observer doesn't report (one over a sheet), 推荐 is hidden all the same.
      if (!_ticking && !(_route?.isCurrent ?? true)) _covered = true;
      return exposure.leave();
    }
    if (!exposure.entered) {
      if (_covered && !(_route?.isCurrent ?? true)) return;
      if (!(_cover?.isDismissed ?? true)) return;
      _covered = false;
      exposure.enter();
    }
    exposure.beginLook();
    for (var index = 0; index < _marks.length; index++) {
      final mark = _marks[index];
      if (!mark._counts || !mark._onScreen(inset)) continue;
      if (mark._card case final card?) {
        exposure.see(mark._key, card);
      } else {
        exposure.seeBar();
      }
    }
    exposure.endLook();
  }

  void dispose() {
    _disposed = true;
    _unfollow();
    WidgetsBinding.instance.removeObserver(this);
  }
}

/// A card of 推荐's, or 刚刚看到这里 with no [card], for [watch] to find. It is placed by the
/// list's layout, so a card still rising or fading in already stands where it will rest.
class FeedExposureMark extends SingleChildRenderObjectWidget {
  const FeedExposureMark({super.key, required this.watch, this.card, this.counts = true, required super.child});

  final FeedExposureWatch watch;
  final FeedCard? card;

  /// False while there is nothing to count: a card turned over by 不感兴趣.
  final bool counts;

  bool get _counted => counts && (card == null || card!.mark != null);

  @override
  RenderFeedExposureMark createRenderObject(BuildContext context) =>
      RenderFeedExposureMark(watch).._set(card, counts: _counted);

  @override
  void updateRenderObject(BuildContext context, RenderFeedExposureMark renderObject) =>
      renderObject._set(card, counts: _counted);
}

class RenderFeedExposureMark extends RenderProxyBox {
  RenderFeedExposureMark(this._watch);

  final FeedExposureWatch _watch;
  FeedCard? _card;
  bool _counts = false;
  late String _key;

  void _set(FeedCard? card, {required bool counts}) {
    _counts = counts;
    if (identical(card, _card)) return;
    _card = card;
    if (card != null) _key = FeedExposure.keyOf(card);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _watch._marks.add(this);
  }

  @override
  void detach() {
    _watch._marks.remove(this);
    super.detach();
  }

  /// Whether [FeedExposure.share] of it is inside the list's viewport, above [inset]. Only the height matters: the
  /// cards are as wide as the list, and a page sliding over it moves them both.
  bool _onScreen(double inset) {
    if (!hasSize || size.height <= 0) return false;
    RenderObject node = this;
    var parent = node.parent;
    while (parent is RenderBox) {
      node = parent;
      parent = node.parent;
    }
    if (parent is! RenderSliver) return false;
    var top = -parent.constraints.scrollOffset;
    if (node.parentData case final SliverMultiBoxAdaptorParentData placed) {
      final offset = placed.layoutOffset;
      if (placed.keptAlive || offset == null) return false;
      top += offset;
    }
    RenderObject sliver = parent;
    while (sliver is RenderSliver) {
      final placed = sliver.parentData;
      if (placed is! SliverPhysicalParentData) return false;
      top += placed.paintOffset.dy;
      final above = sliver.parent;
      if (above == null) return false;
      sliver = above;
    }
    if (sliver is! RenderBox || !sliver.hasSize) return false;
    final seen = math.min(top + size.height, sliver.size.height - inset) - math.max(top, 0.0);
    return seen >= size.height * FeedExposure.share - precisionErrorTolerance;
  }
}

/// Takes no room right above 推荐's cards, where anything that moves them (a scroll, a pull, the header's fold, a banner)
/// lays it out again, and then asks [watch] to look.
class FeedExposureProbe extends LeafRenderObjectWidget {
  const FeedExposureProbe({super.key, required this.watch});

  final FeedExposureWatch watch;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderFeedExposureProbe(watch);
}

class _RenderFeedExposureProbe extends RenderSliver {
  _RenderFeedExposureProbe(this._watch);

  final FeedExposureWatch _watch;

  @override
  void performLayout() {
    geometry = SliverGeometry.zero;
    _watch.lookSoon();
  }
}
