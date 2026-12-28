import 'package:flutter/widgets.dart';

import 'theme.dart';

/// A white rounded card on the iPad's grey page.
///
/// Its corners are clipped, or with [overVideo] painted over in the page's colour: a clip around a playing video would
/// mask the native view.
class PadIsland extends StatelessWidget {
  const PadIsland({super.key, required this.child, this.radius = PadIslandTheme.radius, this.overVideo = false});

  final Widget child;
  final double radius;
  final bool overVideo;

  @override
  Widget build(BuildContext context) {
    final corners = BorderRadius.circular(radius);
    return DecoratedBox(
      decoration: BoxDecoration(color: PadIslandTheme.card, borderRadius: corners, boxShadow: PadIslandTheme.shadow),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: corners,
          border: Border.all(color: PadIslandTheme.cardLine, width: PadIslandTheme.cardLineWidth),
        ),
        child: overVideo ? PadCorners(radius: radius, child: child) : ClipRRect(borderRadius: corners, child: child),
      ),
    );
  }
}

/// Rounds [child]'s box by painting the page's colour over its four corners, which clips nothing under them.
class PadCorners extends StatelessWidget {
  const PadCorners({super.key, required this.child, this.radius = PadIslandTheme.playerRadius});

  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context) => CustomPaint(
    foregroundPainter: radius <= 0 ? null : _CornersPainter(radius: radius, color: PadIslandTheme.page),
    child: child,
  );
}

class _CornersPainter extends CustomPainter {
  const _CornersPainter({required this.radius, required this.color});

  final double radius;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    // A point past the box: where it ends between two pixels, the child's half-covered edge would show as a line.
    final out = box.inflate(1);
    final reach = Size.square(radius + 1);
    final corners = Path()
      ..addRect(out.topLeft & reach)
      ..addRect(out.topRight - Offset(reach.width, 0) & reach)
      ..addRect(out.bottomLeft - Offset(0, reach.height) & reach)
      ..addRect(out.bottomRight - Offset(reach.width, reach.height) & reach);
    final rounded = Path()..addRRect(RRect.fromRectAndRadius(box, Radius.circular(radius)));
    canvas.drawPath(Path.combine(PathOperation.difference, corners, rounded), Paint()..color = color);
  }

  @override
  bool? hitTest(Offset position) => false;

  @override
  bool shouldRepaint(_CornersPainter old) => old.radius != radius || old.color != color;
}

/// One side of a [PadSwitch].
typedef PadSwitchSide = ({Key key, String label});

/// Two or more named lists sharing one card: a track whose pill slides to the chosen side, following [position] (0 on
/// the first) as [moves] fires, so a pager's drag carries it.
class PadSwitch extends StatelessWidget {
  const PadSwitch({
    super.key,
    required this.sides,
    required this.position,
    required this.moves,
    required this.onSelect,
  });

  final List<PadSwitchSide> sides;
  final double Function() position;
  final Listenable moves;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: PadIslandTheme.switchHeight,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: PadIslandTheme.switchTrack,
        borderRadius: BorderRadius.circular(PadIslandTheme.switchRadius),
      ),
      child: Padding(
        padding: const EdgeInsets.all(PadIslandTheme.switchPad),
        child: ListenableBuilder(
          listenable: moves,
          builder: (context, _) {
            final at = position().clamp(0.0, sides.length - 1.0);
            return Stack(
              fit: StackFit.expand,
              children: [
                Align(
                  alignment: Alignment(sides.length < 2 ? 0 : at / (sides.length - 1) * 2 - 1, 0),
                  child: FractionallySizedBox(
                    widthFactor: 1 / sides.length,
                    heightFactor: 1,
                    child: DecoratedBox(
                      key: const ValueKey('pad-switch-pill'),
                      decoration: BoxDecoration(
                        color: PadIslandTheme.switchPill,
                        borderRadius: BorderRadius.circular(PadIslandTheme.switchPillRadius),
                        boxShadow: const [PadIslandTheme.switchPillShadow],
                      ),
                    ),
                  ),
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [for (final (index, side) in sides.indexed) Expanded(child: _side(index, side, at))],
                ),
              ],
            );
          },
        ),
      ),
    ),
  );

  Widget _side(int index, PadSwitchSide side, double at) {
    final share = (1 - (at - index).abs()).clamp(0.0, 1.0);
    void select() => onSelect(index);
    return Semantics(
      key: side.key,
      button: true,
      selected: at.round() == index,
      label: side.label,
      onTap: select,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: select,
        child: Center(
          child: Text(
            side.label,
            maxLines: 1,
            softWrap: false,
            style: TextStyle(
              fontFamily: BiliFonts.family,
              fontSize: PadIslandTheme.switchText,
              fontWeight: share > 0.5 ? FontWeight.w600 : FontWeight.w500,
              color: Color.lerp(PadIslandTheme.switchInk, PadIslandTheme.switchChosenInk, share),
              height: 1.2,
              letterSpacing: 0,
            ),
          ),
        ),
      ),
    );
  }
}
