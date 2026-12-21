import 'package:flutter/widgets.dart';

import 'theme.dart';

typedef _T = CountSortRowTheme;

/// Which way the sort glyph's arrow points: up as 我的关注 always has it (163, 164) and as a line turned round (304),
/// down as a line in its own order (296).
enum SortArrow { up, down }

/// A [count] at the left and, at the right, the order's [label] after its sort glyph (163, 164). A tap on the right
/// [CountSortRowTheme.target] calls [onTap]. While not [enabled] the order is greyed and takes no tap, and VoiceOver
/// reads it dimmed with nothing to press.
class CountSortRow extends StatelessWidget {
  const CountSortRow({
    super.key,
    required this.count,
    required this.arrow,
    required this.label,
    required this.onTap,
    this.enabled = true,
    required this.keyPrefix,
  });

  /// Its line centred where the row's count sits, stopping short of the order's tap target.
  final Widget count;
  final SortArrow arrow;
  final String label;
  final VoidCallback onTap;
  final bool enabled;

  /// Keys the order's tap target, its glyph (`-up` or `-down`) and its words (`-label`).
  final String keyPrefix;

  @override
  Widget build(BuildContext context) {
    final ink = enabled ? _T.sortInk : WatchLaterTheme.greyOff;
    final style = TextStyle(
      fontFamily: BiliFonts.family,
      fontFamilyFallback: BiliFonts.fallback,
      fontSize: _T.sortText,
      fontWeight: FontWeight.w400,
      color: ink,
      height: _T.sortLine / _T.sortText,
      leadingDistribution: TextLeadingDistribution.even,
      letterSpacing: 0,
      decoration: TextDecoration.none,
    );
    final tap = enabled ? onTap : null;
    return SizedBox(
      height: _T.height,
      child: Stack(
        children: [
          Positioned(
            left: _T.inset,
            right: _T.target,
            top: _T.countCentre - _T.countLine / 2,
            height: _T.countLine,
            child: count,
          ),
          Positioned(
            right: 0,
            top: 0,
            bottom: 0,
            width: _T.target,
            child: Semantics(
              button: true,
              enabled: enabled,
              label: '排序方式，$label',
              onTap: tap,
              excludeSemantics: true,
              child: GestureDetector(
                key: ValueKey(keyPrefix),
                behavior: HitTestBehavior.opaque,
                onTap: tap,
                child: Stack(
                  children: [
                    Positioned(
                      right: _T.inset,
                      top: _T.sortCentre - _T.sortLine / 2,
                      height: _T.sortLine,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _SortGlyph(arrow: arrow, ink: ink, key: ValueKey('$keyPrefix-${arrow.name}')),
                          const SizedBox(width: _T.glyphGap),
                          Text(
                            label,
                            key: ValueKey('$keyPrefix-label'),
                            style: style,
                            strutStyle: BiliFonts.strut(style),
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The APK's sort glyph, drawn from its own pixels so it lands where 164's does; [SortArrow.down] turns the arrow over
/// in its place and leaves the lines as they are.
class _SortGlyph extends StatelessWidget {
  const _SortGlyph({super.key, required this.arrow, required this.ink});

  final SortArrow arrow;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    Widget glyph() => Image.asset(
      _T.glyphAsset,
      width: _T.glyphWidth,
      height: _T.glyphHeight,
      color: ink,
      excludeFromSemantics: true,
    );
    if (arrow == SortArrow.up) return glyph();
    const arrowBox = Rect.fromLTRB(_T.glyphArrowLeft, _T.glyphArrowTop, _T.glyphWidth, _T.glyphHeight);
    return SizedBox(
      width: _T.glyphWidth,
      height: _T.glyphHeight,
      child: Stack(
        children: [
          ClipPath(clipper: const _Clip(arrowBox, inside: false), child: glyph()),
          ClipPath(
            clipper: const _Clip(arrowBox, inside: true),
            child: Transform.flip(
              flipY: true,
              origin: Offset(0, arrowBox.center.dy - _T.glyphHeight / 2),
              child: glyph(),
            ),
          ),
        ],
      ),
    );
  }
}

class _Clip extends CustomClipper<Path> {
  const _Clip(this.box, {required this.inside});

  final Rect box;
  final bool inside;

  @override
  Path getClip(Size size) => inside
      ? (Path()..addRect(box))
      : (Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(Offset.zero & size)
          ..addRect(box));

  @override
  bool shouldReclip(_Clip oldClipper) => oldClipper.box != box || oldClipper.inside != inside;
}
