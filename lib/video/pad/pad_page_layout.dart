/// The iPad's video page frame in islands: sideways the player over the info card with 推荐 | 评论 in a card at the
/// right, upright the player over one card of 简介 | 评论. `video_page.dart` chooses these pieces when [FormFactor.of]
/// is the iPad and places them in its Stack.
library;

import 'dart:math' as math;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/widgets.dart';

import '../../app/form_factor.dart';
import '../../player_ui/portrait_controls.dart' show BackGlyph, ChromeTap, MoreDots;
import '../../shared/theme.dart';

/// The iPad's page laid out in two columns: the screen is wide. The iPhone is never sideways outside full screen, so it
/// is false there.
bool padSideways(BuildContext context) {
  if (!FormFactor.of(context).isPad) return false;
  final size = MediaQuery.sizeOf(context);
  return size.width > size.height;
}

/// Where the islands sit on a [screen], [PadIslandTheme.margin] from its edges and from each other: [sideways] in two
/// columns, else in one. The status bar doesn't move them, so a page back from full screen is in place whether or not
/// the bar is there yet.
@immutable
final class PadPageFrame {
  factory PadPageFrame(
    Size screen, {
    required bool sideways,
    required double playerHeight,
    required double pixelRatio,
    double? sideWidth,
  }) {
    const margin = PadIslandTheme.margin;
    final width = playerWidth(screen, sideways: sideways, sideWidth: sideWidth);
    final right = screen.width - margin;
    final bottom = screen.height - margin;
    final player = Rect.fromLTWH(
      sideways ? margin : (screen.width - width) / 2,
      PadIslandTheme.top,
      width,
      wholePixels(playerHeight, pixelRatio),
    );
    final under = Rect.fromLTRB(margin, player.bottom + margin, sideways ? player.right : right, bottom);
    return sideways
        ? PadPageFrame._(
            player: player,
            info: under,
            lists: Rect.fromLTRB(player.right + margin, PadIslandTheme.top, right, bottom),
          )
        : PadPageFrame._(player: player, info: null, lists: under);
  }

  const PadPageFrame._({required this.player, required this.info, required this.lists});

  final Rect player;

  /// The info card under the player; null in one column, where 简介 has it.
  final Rect? info;

  /// The card with the switch and the two lists.
  final Rect lists;

  /// The player ends on a whole pixel: a part of one leaves a dark line under it between its painted corners.
  static double wholePixels(double height, double pixelRatio) => (height * pixelRatio).round() / pixelRatio;

  /// How wide the lists' card is on this [screen] when [asked] to be so; null asks for the app's own width.
  static double sideWidthOn(Size screen, double? asked) => (asked ?? PadIslandTheme.sideWidth).clamp(
    PadIslandTheme.sideLeast,
    math.max(PadIslandTheme.sideLeast, screen.width * PadIslandTheme.sideShare),
  );

  /// In one column on a wide screen (a cached video's page) the player leaves the list room under it.
  static double playerWidth(Size screen, {required bool sideways, double? sideWidth}) {
    const margin = PadIslandTheme.margin;
    if (sideways) return math.max(0, screen.width - margin * 3 - sideWidthOn(screen, sideWidth));
    return math.max(
      0,
      math.min(screen.width - margin * 2, screen.height * PadPageTheme.playerShare * BiliMetrics.videoAspect),
    );
  }
}

/// The grip in the gap between the two columns: dragged sideways it moves their border, a double tap puts it back.
class PadSideGrip extends StatefulWidget {
  const PadSideGrip({super.key, required this.width, required this.onWidth, required this.onDone});

  /// The lists' card's width as it is.
  final double width;

  /// The width the finger asks for; null for the app's own.
  final ValueChanged<double?> onWidth;

  /// The width asked for last is the one to keep.
  final VoidCallback onDone;

  static const _step = 40.0;

  @override
  State<PadSideGrip> createState() => _PadSideGripState();
}

class _PadSideGripState extends State<PadSideGrip> {
  /// The width the drag started from and where the finger was; null while nothing holds the grip.
  (double, double)? _held;

  void _set(double? width) {
    widget.onWidth(width);
    widget.onDone();
  }

  void _letGo() {
    if (_held == null) return;
    setState(() => _held = null);
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final held = _held != null;
    return Semantics(
      container: true,
      slider: true,
      label: '侧栏宽度',
      value: '${widget.width.round()}',
      increasedValue: '${(widget.width + PadSideGrip._step).round()}',
      decreasedValue: '${(widget.width - PadSideGrip._step).round()}',
      onIncrease: () => _set(widget.width + PadSideGrip._step),
      onDecrease: () => _set(widget.width - PadSideGrip._step),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        dragStartBehavior: DragStartBehavior.down,
        onDoubleTap: () => _set(null),
        onHorizontalDragStart: (details) => setState(() => _held = (widget.width, details.globalPosition.dx)),
        onHorizontalDragUpdate: (details) {
          if (_held case (final width, final from)) {
            widget.onWidth((width + from - details.globalPosition.dx).roundToDouble());
          }
        },
        onHorizontalDragEnd: (_) => _letGo(),
        onHorizontalDragCancel: _letGo,
        child: Center(
          child: AnimatedContainer(
            duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : PadIslandTheme.gripGrow,
            width: PadIslandTheme.gripWidth,
            height: held ? PadIslandTheme.gripHeldHeight : PadIslandTheme.gripHeight,
            decoration: BoxDecoration(
              color: held ? PadIslandTheme.gripHeld : PadIslandTheme.grip,
              borderRadius: const BorderRadius.all(Radius.circular(PadIslandTheme.gripWidth / 2)),
            ),
          ),
        ),
      ),
    );
  }
}

/// Over the shrinking player: the pink deepens as the player goes, ▶ 立即播放 fading in where the bar will
/// be, ‹ and ⋮ joining it once it is the bar. Any other tap on it brings the player back and plays.
class PadPlayerBar extends StatelessWidget {
  const PadPlayerBar({
    super.key,
    required this.progress,
    required this.onResume,
    required this.onBack,
    required this.onMore,
  });

  /// 0 where the pause's shrink started, 1 once it is the bar.
  final double progress;
  final VoidCallback onResume;
  final VoidCallback onBack;
  final VoidCallback onMore;

  static const _rowHeight = PadPageTheme.barRowCentre * 2;

  @override
  Widget build(BuildContext context) {
    final barred = progress >= 1;
    final fade = MediaQuery.disableAnimationsOf(context) ? Duration.zero : CollapseTheme.controlsFade;
    return Stack(
      fit: StackFit.expand,
      children: [
        Semantics(
          key: const ValueKey('collapse-resume'),
          button: true,
          label: '立即播放',
          onTap: onResume,
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onResume,
            child: ColoredBox(color: PadPageTheme.barFill.withValues(alpha: progress.clamp(0.0, 1.0))),
          ),
        ),
        Positioned(
          key: const ValueKey('collapse-label'),
          left: 0,
          right: 0,
          top: 0,
          height: _rowHeight,
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: Opacity(
                opacity: math.min(1, progress * CollapseTheme.labelFade),
                child: const Center(child: _Label()),
              ),
            ),
          ),
        ),
        Positioned(
          left: PadPageTheme.backLeft + CollapseTheme.backGlyphWidth / 2 - BiliMetrics.chromeButton / 2,
          top: 0,
          height: _rowHeight,
          child: _Corner(
            shown: barred,
            fade: fade,
            child: ChromeTap(
              key: const ValueKey('collapse-back'),
              label: '返回',
              onTap: onBack,
              child: const BackGlyph(
                width: CollapseTheme.backGlyphWidth,
                height: CollapseTheme.backGlyphHeight,
                shadow: false,
              ),
            ),
          ),
        ),
        Positioned(
          right: PadPageTheme.moreRight + BiliMetrics.moreDot / 2 - BiliMetrics.chromeButton / 2,
          top: 0,
          height: _rowHeight,
          child: _Corner(
            shown: barred,
            fade: fade,
            child: ChromeTap(
              key: const ValueKey('collapse-more'),
              label: '更多',
              onTap: onMore,
              child: const MoreDots(shadow: false),
            ),
          ),
        ),
      ],
    );
  }
}

class _Label extends StatelessWidget {
  const _Label();

  /// The APK's `ic_upper_tv_play`, already in the app for 动态's TV mark.
  static const _playMark = 'assets/images/dynamic/ic_upper_tv_play.png';

  /// The APK's mark is 70% white; the bar draws it solid.
  static const _opaque = ColorFilter.matrix([
    0, 0, 0, 0, 255, //
    0, 0, 0, 0, 255, //
    0, 0, 0, 0, 255, //
    0, 0, 0, 1 / 0.7, 0,
  ]);

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      const ColorFiltered(
        colorFilter: _opaque,
        child: Image(
          image: AssetImage(_playMark),
          width: PadPageTheme.playGlyphWidth,
          height: PadPageTheme.playGlyphHeight,
          fit: BoxFit.fill,
        ),
      ),
      const SizedBox(width: PadPageTheme.labelGap),
      Text(
        '立即播放',
        maxLines: 1,
        softWrap: false,
        style: TextStyle(
          fontFamily: BiliFonts.family,
          fontSize: PadPageTheme.labelText,
          color: PadPageTheme.label,
          height: 1.2,
          letterSpacing: 0,
        ),
      ),
    ],
  );
}

class _Corner extends StatelessWidget {
  const _Corner({required this.shown, required this.fade, required this.child});

  final bool shown;
  final Duration fade;
  final Widget child;

  @override
  Widget build(BuildContext context) => Center(
    child: AnimatedOpacity(
      opacity: shown ? 1 : 0,
      duration: fade,
      curve: Curves.easeOut,
      child: IgnorePointer(
        ignoring: !shown,
        child: ExcludeSemantics(excluding: !shown, child: child),
      ),
    ),
  );
}
