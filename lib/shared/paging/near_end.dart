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

  /// Watches [scrollView]: scrolling, and its content growing or shrinking without a scroll, as when a page arrives
  /// that still leaves the end on screen.
  Widget listen(Widget scrollView) => throw UnimplementedError();

  /// Checks after the next frame whether the end is in view, as when a list is unfolded or a tab switched to.
  void check() => throw UnimplementedError();

  void dispose() => throw UnimplementedError();
}
