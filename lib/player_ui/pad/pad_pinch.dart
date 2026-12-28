import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import '../../device/orientation.dart';
import '../../shared/theme.dart';

/// Fingers moving apart or together on the iPad's player, told once per pinch as soon as it is clear which. A lone
/// finger stays the other recognisers'; the second one landing takes both away from them, and any that joins later.
class PadPinchRecognizer extends OneSequenceGestureRecognizer {
  PadPinchRecognizer({super.debugOwner});

  /// A second finger landed on [PadPinchTheme.together] of the first: whatever the first had begun ends.
  VoidCallback? onStart;

  /// [apart] once the fingers have spread, false once they have closed.
  void Function({required bool apart})? onPinch;

  final _at = <int, Offset>{};
  Duration _firstDown = Duration.zero;
  double? _from;
  bool _told = false;

  @override
  String get debugDescription => 'player pinch';

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    if (_at.isEmpty) _firstDown = event.timeStamp;
    _at[event.pointer] = event.position;
    if (_from != null || _told) {
      resolvePointer(event.pointer, GestureDisposition.accepted);
      if (_from != null) _from = _spread;
      return;
    }
    // A finger long at work keeps what it is doing, such as a seek, when another touches the screen.
    if (_at.length != 2 || event.timeStamp - _firstDown > PadPinchTheme.together) return;
    _from = _spread;
    onStart?.call();
    resolve(GestureDisposition.accepted);
  }

  /// How far apart the fingers are: twice their mean distance from their middle, for two the distance between them.
  double get _spread {
    final middle = _at.values.reduce((a, b) => a + b) / _at.length.toDouble();
    return 2 * _at.values.fold(0.0, (sum, at) => sum + (at - middle).distance) / _at.length;
  }

  @override
  void handleEvent(PointerEvent event) {
    switch (event) {
      case PointerMoveEvent():
        _at[event.pointer] = event.position;
        final from = _from;
        if (from == null || _told) return;
        final moved = _spread - from;
        if (moved.abs() < math.max(PadPinchTheme.least, from * PadPinchTheme.share)) return;
        _told = true;
        onPinch?.call(apart: moved > 0);
      case PointerUpEvent() || PointerCancelEvent():
        _at.remove(event.pointer);
        if (_from == null) {
          resolvePointer(event.pointer, GestureDisposition.rejected);
        } else if (_at.length > 1) {
          _from = _spread;
        } else {
          _from = null;
          _told = true;
        }
        stopTrackingPointer(event.pointer);
      default:
        break;
    }
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _at.clear();
    _from = null;
    _told = false;
  }
}

/// [PadPinchRecognizer] set to grow the small player to full screen and shrink it back.
GestureRecognizerFactory padFullScreenPinch(
  OrientationController orientation, {
  Object? owner,
  VoidCallback? onStart,
}) => GestureRecognizerFactoryWithHandlers<PadPinchRecognizer>(
  () => PadPinchRecognizer(debugOwner: owner),
  (recognizer) => recognizer
    ..onStart = onStart
    ..onPinch = ({required apart}) {
      if (apart == orientation.presentation.fullScreen) return;
      apart ? orientation.enterLandscape() : orientation.exitToInline();
    },
);

/// The pinch over a [child] that has no gesture layer under it, such as the end screen.
class PadPinchArea extends StatelessWidget {
  const PadPinchArea({super.key, required this.orientation, required this.child});

  final OrientationController orientation;
  final Widget child;

  @override
  Widget build(BuildContext context) => RawGestureDetector(
    behavior: HitTestBehavior.translucent,
    gestures: {PadPinchRecognizer: padFullScreenPinch(orientation, owner: this)},
    child: child,
  );
}
