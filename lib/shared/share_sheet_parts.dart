import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../search/results/video_row.dart' show searchStyle;
import 'theme.dart';

/// A share sheet's target (热门's 217, the picture viewer's 104): its 44 icon at the top of a 66 wide slot, its name
/// centred under it.
class ShareSheetTarget extends StatelessWidget {
  const ShareSheetTarget({super.key, required this.label, required this.icon, required this.ink, required this.onTap});

  final String label;
  final Widget icon;
  final Color ink;
  final VoidCallback onTap;

  static const _line = HotListTheme.targetLine;
  static const height = HotListTheme.targetIcon / 2 + HotListTheme.targetLabelBelow + _line / 2;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    onTap: onTap,
    excludeSemantics: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: HotListTheme.targetWidth,
        height: height,
        child: Stack(
          children: [
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: HotListTheme.targetIcon,
              child: Center(child: icon),
            ),
            Positioned(
              left: -HotListTheme.targetsLeft,
              right: -HotListTheme.targetsLeft,
              top: HotListTheme.targetIcon / 2 + HotListTheme.targetLabelBelow - _line / 2,
              height: _line,
              child: Text(
                label,
                maxLines: 1,
                textAlign: TextAlign.center,
                style: searchStyle(HotListTheme.targetText, ink, line: _line),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// A share sheet's ×, centred in the box it is given.
class ShareSheetClose extends StatelessWidget {
  const ShareSheetClose({super.key, required this.ink, required this.onTap});

  final Color ink;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: '关闭',
    onTap: onTap,
    excludeSemantics: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: CustomPaint(painter: _ClosePainter(ink)),
    ),
  );
}

class _ClosePainter extends CustomPainter {
  const _ClosePainter(this.ink);

  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = HotListTheme.closeStroke;
    // Round caps reach past the ends along the diagonal; pulled in so the ink is the 12 square.
    const reach = HotListTheme.closeSize / 2 - stroke / 2 / math.sqrt2;
    final centre = size.center(Offset.zero);
    final paint = Paint()
      ..color = ink
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas
      ..drawLine(centre.translate(-reach, -reach), centre.translate(reach, reach), paint)
      ..drawLine(centre.translate(reach, -reach), centre.translate(-reach, reach), paint);
  }

  @override
  bool shouldRepaint(_ClosePainter oldDelegate) => oldDelegate.ink != ink;
}
