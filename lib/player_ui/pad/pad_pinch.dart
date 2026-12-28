import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import '../../device/orientation.dart';
import '../../shared/theme.dart';

/// Two fingers moving apart or together on the iPad's player, told once per pinch as soon as it is clear which. A lone
/// finger stays the other recognisers'; the second one landing takes both away from them.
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
    // A finger long at work keeps what it is doing, such as a seek, when another touches the screen.
    if (_at.length != 2 || _told || event.timeStamp - _firstDown > PadPinchTheme.together) return;
    _from = _distance;
    onStart?.call();
    resolve(GestureDisposition.accepted);
  }

  double get _distance {
    final [a, b, ...] = _at.values.toList();
    return (a - b).distance;
  }

  @override
  void handleEvent(PointerEvent event) {
    switch (event) {
      case PointerMoveEvent():
        _at[event.pointer] = event.position;
        final from = _from;
        if (from == null || _told) return;
        final moved = _distance - from;
        if (moved.abs() < math.max(PadPinchTheme.least, from * PadPinchTheme.share)) return;
        _told = true;
        onPinch?.call(apart: moved > 0);
      case PointerUpEvent() || PointerCancelEvent():
        _at.remove(event.pointer);
        if (_from == null) {
          resolvePointer(event.pointer, GestureDisposition.rejected);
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
