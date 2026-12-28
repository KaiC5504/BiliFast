import 'dart:math' as math;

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
        decoration: _cardLine(corners),
        child: overVideo ? PadCorners(radius: radius, child: child) : ClipRRect(borderRadius: corners, child: child),
      ),
    );
  }
}

BoxDecoration _cardLine(BorderRadius corners) => BoxDecoration(
  borderRadius: corners,
  border: Border.all(color: PadIslandTheme.cardLine, width: PadIslandTheme.cardLineWidth),
);

/// Where a sheet over one of the page's cards goes: [rect] in the page's layer, [corners] where the card is rounded. It
/// stands [PadIslandTheme.margin] over the screen's bottom.
@immutable
final class PadCardSlot {
  const PadCardSlot(this.rect, {this.corners = const BorderRadius.all(Radius.circular(PadIslandTheme.radius))});

  final Rect rect;
  final BorderRadius corners;

  @override
  bool operator ==(Object other) => other is PadCardSlot && other.rect == rect && other.corners == corners;

  @override
  int get hashCode => Object.hash(rect, corners);
}

/// [child], a sheet moving over the card at [slot]: cut to the card's corners, under the card's line, with the card's
/// insets.
class PadCardSheet extends StatelessWidget {
  const PadCardSheet({super.key, required this.slot, required this.child});

  final PadCardSlot slot;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      ClipRRect(
        borderRadius: slot.corners,
        child: PadCardInsets(child: child),
      ),
      // Over the sheet and deaf: beside the sheet, or once it is leaving, a touch goes on to what is under the card.
      Positioned.fill(
        child: IgnorePointer(child: DecoratedBox(decoration: _cardLine(slot.corners))),
      ),
    ],
  );
}

/// [child], what an input brings up over a card's bottom: [lift] over the screen's, cut to the card's corners there under
/// its line, and square on the screen's bottom while a keyboard holds it.
class PadCardFoot extends StatelessWidget {
  const PadCardFoot({super.key, required this.lift, required this.child});

  final double lift;
  final Widget child;

  /// How far over the screen's bottom [card] holds it; a keyboard on its way up takes it over.
  static double liftOf(BuildContext context, Rect card) =>
      math.max(0, MediaQuery.sizeOf(context).height - card.bottom - MediaQuery.viewInsetsOf(context).bottom);

  @override
  Widget build(BuildContext context) {
    final corners = BorderRadius.vertical(bottom: Radius.circular(lift > 0 ? PadIslandTheme.radius : 0));
    final line = BorderSide(color: PadIslandTheme.cardLine, width: PadIslandTheme.cardLineWidth);
    return ClipRRect(
      borderRadius: corners,
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          child,
          if (lift > 0)
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: corners,
                    border: Border(left: line, right: line, bottom: line),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The safe area inside a card, which ends [PadIslandTheme.margin] over the screen's bottom and starts under its top.
/// Read in a build of its own, so a keyboard's slide rebuilds this and what depends on the insets, not the page around
/// it.
class PadCardInsets extends StatelessWidget {
  const PadCardInsets({super.key, required this.child});

  final Widget child;

  /// What of the screen's [insets] is left inside a card.
  static EdgeInsets inside(EdgeInsets insets) =>
      insets.copyWith(top: 0, bottom: math.max(0, insets.bottom - PadIslandTheme.margin));

  /// Where the card round [context] is on the screen; null outside one.
  static Rect? cardOf(BuildContext context) {
    Rect? card;
    context.visitAncestorElements((element) {
      if (element.widget is! PadCardInsets) return true;
      final box = element.renderObject! as RenderBox;
      card = box.localToGlobal(Offset.zero) & box.size;
      return false;
    });
    return card;
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(padding: inside(media.padding), viewPadding: inside(media.viewPadding)),
      child: child,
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
