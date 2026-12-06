import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Asks for a list's next page once its end comes within [ahead] of the bottom (a screen when null): one ask at a
/// time, and only while [canAsk], which a list makes false while loading, at its end and after a failure, so a failed
/// page waits for 重试.
///
/// It reads the list's live position after the frame rather than a notification's copy: metrics notifications arrive
/// in a microtask, and a page answered just before one would be judged by the layout from before it landed.
class NearEnd {
  NearEnd({required this.canAsk, required this.ask, this.ahead});

  final bool Function() canAsk;
  final Future<void> Function() ask;

  /// How far below the screen the end may be when it asks; null is one screen.
  final double? ahead;

  /// The scroll view [listen] last heard from, whose position is the live one.
  ScrollableState? _scrollable;

  /// The position [check] was last given, for a list in a scroll view [listen] doesn't wrap.
  ScrollPosition? _position;

  bool _queued = false;
  bool _asking = false;
  bool _disposed = false;

  /// Watches [scrollView]: scrolling, and its content growing or shrinking without a scroll, as when a page arrives
  /// that still leaves the end on screen.
  Widget listen(Widget scrollView) => NotificationListener<ScrollMetricsNotification>(
    onNotification: (notification) {
      if (notification.depth == 0) _heard(notification.context);
      return false;
    },
    child: NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.depth == 0) _heard(notification.context);
        return false;
      },
      child: scrollView,
    ),
  );

  /// Checks after the next frame whether the end is in view, as when a list is unfolded or a tab switched to.
  /// [position] is the list's when it is a section of a scroll view that [listen] doesn't wrap.
  void check({ScrollPosition? position}) {
    if (position != null) _position = position;
    _soon();
  }

  void dispose() {
    _disposed = true;
    _scrollable = null;
    _position = null;
  }

  void _heard(BuildContext? context) {
    if (context?.findAncestorStateOfType<ScrollableState>() case final scrollable?) _scrollable = scrollable;
    _soon();
  }

  void _soon() {
    if (_queued || _disposed) return;
    _queued = true;
    SchedulerBinding.instance
      ..addPostFrameCallback((_) {
        _queued = false;
        _check();
      })
      ..ensureVisualUpdate();
  }

  ScrollPosition? get _live {
    if (_position case final position?) return position;
    final scrollable = _scrollable;
    return scrollable != null && scrollable.mounted ? scrollable.position : null;
  }

  void _check() {
    if (_asking || _disposed || !canAsk()) return;
    final position = _live;
    if (position == null ||
        !position.hasPixels ||
        !position.hasContentDimensions ||
        !position.hasViewportDimension ||
        position.extentAfter > (ahead ?? position.viewportDimension)) {
      return;
    }
    _asking = true;
    unawaited(ask().whenComplete(() => _asking = false));
  }
}
