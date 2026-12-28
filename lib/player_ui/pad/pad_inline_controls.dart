import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../shared/theme.dart';

/// The APK's `biliplayer_ic_topbar_floatwindow` (a 22-unit vector): a screen open at its lower right, an arrow into
/// it and the small window filled. Drawn rather than taken as a bitmap: the extractor fills its stroked paths.
class FloatWindowPainter extends CustomPainter {
  const FloatWindowPainter();

  /// The ink's box in the viewport, strokes included.
  static const _ink = Rect.fromLTRB(1.0245, 3.051, 22, 20);

  @override
  void paint(Canvas canvas, Size size) {
    final scale = math.min(size.width / _ink.width, size.height / _ink.height);
    canvas
      ..save()
      ..translate(
        (size.width - _ink.width * scale) / 2 - _ink.left * scale,
        (size.height - _ink.height * scale) / 2 - _ink.top * scale,
      )
      ..scale(scale);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = BiliColors.onVideo;
    final screen = Path()
      ..moveTo(9.596, 18)
      ..lineTo(4.5245, 18)
      ..cubicTo(2.8677, 18, 1.5245, 16.6569, 1.5245, 15)
      ..lineTo(1.5245, 6.551)
      ..cubicTo(1.5245, 4.8942, 2.8677, 3.551, 4.5245, 3.551)
      ..lineTo(17, 3.551)
      ..cubicTo(18.6569, 3.551, 20, 4.8942, 20, 6.551)
      ..lineTo(20, 11.5666);
    final arrow = Path()
      ..moveTo(5.5065, 7.5085)
      ..lineTo(9.9328, 11.9511)
      ..moveTo(10.5215, 7.5085)
      ..lineTo(10.5215, 12.515)
      ..lineTo(5.5065, 12.515);
    canvas
      ..drawPath(screen, line)
      ..drawPath(arrow, line)
      ..drawRRect(
        RRect.fromRectAndRadius(const Rect.fromLTRB(12, 14, 22, 20), const Radius.circular(2)),
        Paint()..color = BiliColors.onVideo,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(FloatWindowPainter oldDelegate) => false;
}
