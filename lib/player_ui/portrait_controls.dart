import 'dart:async';

import 'package:bili_core/logic.dart' show GestureMath, TimeFormat;
import 'package:flutter/widgets.dart';

import '../shared/theme.dart';
import '../video/player_session.dart';
import 'chapter_line.dart';
import 'panels/panel_controller.dart';
import 'player_notes_view.dart';
import 'player_ui.dart';
import 'seek_bar.dart';
import 'shared_touch.dart';

/// The small player's controls, filling the player (laid out as the official app's 15): back and ⋮ at the top; play,
/// the bar with the TV face, the time, 竖屏 and full screen at the bottom. An upright video's row ends at 竖屏, in full
/// screen's place, the bar taking the room (17), unless 竖屏模式设置 gives it the ordinary full screen. While they
/// are hidden the thin line runs along the bottom edge instead. A video with chapters names the one playing over the
/// bar, and the name opens their list (277). The player's notes stand over these rows either way, centred as 竖屏's
/// (307).
///
/// On the iPad's page ([pad]) the same rows are larger and set in from the player's rounded corners, which cut whatever
/// is drawn under them, and there is no 竖屏: the iPad hasn't one.
class PortraitControls extends StatefulWidget {
  const PortraitControls({super.key, required this.ui, this.pad = false});

  final PlayerUi ui;
  final bool pad;

  @override
  State<PortraitControls> createState() => _PortraitControlsState();
}

class _PortraitControlsState extends State<PortraitControls> {
  static const _fade = Duration(milliseconds: 220);

  late Listenable _bar;
  late Listenable _shown;

  PlayerUi get _ui => widget.ui;
  PlayerSession get _session => widget.ui.session;
  _Sizes get _sizes => widget.pad ? _Sizes.pad : _Sizes.phone;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(PortraitControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.ui.session != _session ||
        oldWidget.ui.chrome != _ui.chrome ||
        oldWidget.ui.orientation != _ui.orientation) {
      _listen();
    }
  }

  void _listen() {
    final session = _session;
    _bar = Listenable.merge([session.readout.seconds, session.readout.buffered, session.scrubbing, session.duration]);
    // The orientation's begin reads 竖屏模式设置, which picks the row's last button.
    _shown = Listenable.merge([_ui.chrome, session, _ui.orientation]);
  }

  double _duration() => _session.duration.value;

  VoidCallback _tap(VoidCallback action) => () {
    _ui.chrome.show();
    action();
  };

  void _scrub(double seconds) {
    if (_duration() <= 0) return;
    _ui.chrome.show();
    _session.scrub(seconds);
  }

  void _hint(double seconds) {
    if (_duration() <= 0) return;
    _session.hint(seconds);
  }

  void _cancel() {
    _session.cancelScrub();
    _ui.chrome.show();
  }

  void _commit(double seconds) {
    _ui.chrome.show();
    if (_duration() <= 0) return;
    unawaited(_session.commitSeek(seconds));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _shown,
      builder: (context, _) {
        final visible = _ui.chrome.visible && !_session.ended;
        final sizes = _sizes;
        final chapters = _session.chapters.isNotEmpty;
        return Stack(
          fit: StackFit.expand,
          children: [
            Align(
              alignment: Alignment.bottomCenter,
              child: AnimatedOpacity(
                key: const ValueKey('portrait-hidden-line'),
                opacity: visible ? 0 : 1,
                duration: _fade,
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: sizes.lineInset),
                  child: HiddenProgressLine(position: () => _session.position, duration: _duration, repaint: _bar),
                ),
              ),
            ),
            IgnorePointer(
              ignoring: !visible,
              child: AnimatedOpacity(
                key: const ValueKey('portrait-controls'),
                opacity: visible ? 1 : 0,
                duration: _fade,
                curve: Curves.easeInOut,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _Shade(top: true, height: sizes.shade),
                    _Shade(top: false, height: sizes.shade),
                    Positioned(
                      left: sizes.side,
                      right: sizes.side,
                      top: sizes.edge,
                      child: _Rise(visible: visible, from: -BiliMetrics.chromeRise, child: _topRow()),
                    ),
                    Positioned(
                      left: sizes.side,
                      right: sizes.side,
                      bottom: sizes.edge,
                      child: _Rise(visible: visible, from: BiliMetrics.chromeRise, child: _bottomRow()),
                    ),
                    if (chapters)
                      Positioned(
                        left: sizes.chapterInset,
                        right: sizes.chapterInset,
                        bottom: sizes.edge + BiliMetrics.chromeButton,
                        child: _Rise(
                          visible: visible,
                          from: BiliMetrics.chromeRise,
                          child: Align(alignment: Alignment.centerLeft, heightFactor: 1, child: _chapterLine()),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            OverVideoNotes(session: _session, floor: chapters ? sizes.chapterNotesFloor : sizes.notesFloor),
          ],
        );
      },
    );
  }

  Widget _chapterLine() => ChapterLine(
    key: const ValueKey('portrait-chapters'),
    session: _session,
    repaint: _bar,
    onTap: _tap(() => _ui.panels.open(PlayerPanel.chapters)),
    look: _sizes.chapterLook,
  );

  Widget _topRow() {
    final scale = _sizes.glyphs;
    return Row(
      children: [
        ChromeTap(
          key: const ValueKey('video-back'),
          label: '返回',
          onTap: _tap(_ui.onBack),
          child: BackGlyph(width: BiliMetrics.backGlyphWidth * scale, height: BiliMetrics.backGlyphHeight * scale),
        ),
        const Spacer(),
        ChromeTap(
          key: const ValueKey('portrait-more'),
          label: '更多',
          onTap: _tap(() => _ui.panels.open(PlayerPanel.more)),
          child: MoreDots(dot: BiliMetrics.moreDot * scale, gap: BiliMetrics.moreDotGap * scale),
        ),
      ],
    );
  }

  Widget _bottomRow() {
    final sizes = _sizes;
    final scale = sizes.glyphs;
    final pad = widget.pad;
    final upright = !pad && _session.layoutVertical;
    // 竖屏模式设置 off, an upright video takes the ordinary full screen, and its row ends at 全屏 alone.
    final toVertical = upright && _ui.orientation.uprightTakesVertical;
    // An offline page's wide video has no 竖屏 (158); an upright one keeps it, its only way to full screen.
    final vertical = toVertical || (!pad && !upright && !_session.offline);
    return Row(
      children: [
        PlayPauseButton(
          key: const ValueKey('portrait-play'),
          session: _session,
          onTap: _tap(_session.togglePlay),
          glyphSize: const Size(BiliMetrics.playGlyphWidth, BiliMetrics.playGlyphHeight) * scale,
        ),
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(left: sizes.barLeading),
            child: SeekBar(
              key: const ValueKey('portrait-bar'),
              position: () => _session.position,
              duration: _duration,
              buffered: () => _session.readout.bufferedEnd(_session.position),
              repaint: _bar,
              chapters: _session.chapterBar ? _session.chapters : const [],
              namesChapters: false,
              marks: _session.barMarks,
              onScrub: _scrub,
              onCommit: _commit,
              onCancel: _cancel,
              onRest: _hint,
            ),
          ),
        ),
        IgnorePointer(
          child: Padding(
            padding: EdgeInsets.only(left: sizes.timeLeading, right: sizes.timeTrailing),
            child: ListenableBuilder(
              listenable: _bar,
              builder: (context, _) => Text(
                TimeFormat.pair(_session.position, _duration()),
                key: const ValueKey('portrait-time'),
                style: TextStyle(
                  color: BiliColors.onVideo,
                  fontSize: sizes.time,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
                maxLines: 1,
              ),
            ),
          ),
        ),
        if (vertical)
          ChromeTap(
            key: const ValueKey('portrait-vertical'),
            label: '竖屏',
            onTap: _tap(_ui.orientation.enterVertical),
            child: _VerticalGlyph(badgeX: toVertical ? BiliMetrics.badgeEdgeOffsetX : BiliMetrics.badgeOffsetX),
          ),
        if (!toVertical)
          Padding(
            padding: EdgeInsets.only(left: vertical ? BiliMetrics.fullScreenGap : 0),
            child: ChromeTap(
              key: const ValueKey('portrait-fullscreen'),
              label: '全屏',
              // The video's own full screen: until its shape is in, the row is a wide video's and the press waits. The
              // iPad's is one for every video.
              onTap: _tap(pad ? _ui.orientation.enterLandscape : _ui.orientation.enterFullScreen),
              child: CustomPaint(
                size: Size.square(BiliMetrics.fullScreenGlyph * scale),
                painter: const FullScreenPainter(),
              ),
            ),
          ),
      ],
    );
  }
}

/// What [PortraitControls] lays out differently on the iPhone and the iPad.
final class _Sizes {
  const _Sizes._({
    required this.side,
    required this.edge,
    required this.glyphs,
    required this.shade,
    required this.barLeading,
    required this.timeLeading,
    required this.timeTrailing,
    required this.time,
    required this.lineInset,
    required this.notesFloor,
    required this.chapterInset,
    required this.chapterLook,
    required this.chapterNotesFloor,
  });

  static const phone = _Sizes._(
    side: BiliMetrics.chromeEdge,
    edge: 0,
    glyphs: 1,
    shade: BiliMetrics.chromeShadeHeight,
    barLeading: BiliMetrics.chromeEdge,
    timeLeading: BiliMetrics.chromeTimeLeading,
    timeTrailing: BiliMetrics.chromeTimeTrailing,
    time: BiliMetrics.chromeTimeFont,
    lineInset: 0,
    notesFloor: CentredNoteTheme.smallRows,
    chapterInset: BiliMetrics.chapterLineInset,
    chapterLook: ChapterLineLook.phone,
    chapterNotesFloor: CentredNoteTheme.smallChapterRows,
  );

  static const pad = _Sizes._(
    side: PadInlineControlsTheme.side,
    edge: PadInlineControlsTheme.edge,
    glyphs: PadInlineControlsTheme.glyphScale,
    shade: PadInlineControlsTheme.shadeHeight,
    barLeading: PadInlineControlsTheme.barLeading,
    timeLeading: PadInlineControlsTheme.timeLeading,
    timeTrailing: PadInlineControlsTheme.timeTrailing,
    time: PadInlineControlsTheme.timeFont,
    lineInset: PadIslandTheme.playerRadius,
    notesFloor: CentredNoteTheme.padInlineRows,
    chapterInset: PadInlineControlsTheme.chapterInset,
    chapterLook: ChapterLineLook.padPage,
    chapterNotesFloor: CentredNoteTheme.padInlineChapterRows,
  );

  /// The rows from the player's sides, and from its top and bottom.
  final double side;
  final double edge;

  /// The glyphs against the iPhone's.
  final double glyphs;
  final double shade;
  final double barLeading;
  final double timeLeading;
  final double timeTrailing;
  final double time;

  /// The hidden line's ends from the player's sides.
  final double lineInset;
  final double notesFloor;

  /// The chapter line from the player's sides, on the bottom row, and the notes' floor over it.
  final double chapterInset;
  final ChapterLineLook chapterLook;
  final double chapterNotesFloor;
}

/// Slides a row in from [from] (a share of its height) as it fades.
class _Rise extends StatelessWidget {
  const _Rise({required this.visible, required this.from, required this.child});

  final bool visible;
  final double from;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSlide(
    offset: visible ? Offset.zero : Offset(0, from),
    duration: _PortraitControlsState._fade,
    curve: visible ? Curves.easeOutCubic : Curves.easeIn,
    child: child,
  );
}

class _Shade extends StatelessWidget {
  const _Shade({required this.top, required this.height});

  final bool top;
  final double height;

  @override
  Widget build(BuildContext context) => Positioned(
    left: 0,
    right: 0,
    top: top ? 0 : null,
    bottom: top ? null : 0,
    height: height,
    child: IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: top
                ? const [BiliColors.chromeShade, BiliColors.chromeShadeClear]
                : const [BiliColors.chromeShadeClear, BiliColors.chromeShade],
          ),
        ),
      ),
    ),
  );
}

/// A control over the video: a 44-point target that dips under the finger and springs back.
class ChromeTap extends StatefulWidget {
  const ChromeTap({
    super.key,
    required this.label,
    required this.onTap,
    required this.child,
    this.square = true,
    this.shared = false,
  });

  final String label;
  final VoidCallback onTap;
  final Widget child;

  /// Centres [child] in a [BiliMetrics.chromeButton] square; off, the child sizes itself.
  final bool square;

  /// Leaves the drags and holds that start on it to the player's gestures under it ([SharedTouch]).
  final bool shared;

  @override
  State<ChromeTap> createState() => _ChromeTapState();
}

class _ChromeTapState extends State<ChromeTap> {
  bool _pressed = false;
  Offset _down = Offset.zero;

  void _press(bool pressed) {
    if (mounted && _pressed != pressed) setState(() => _pressed = pressed);
  }

  @override
  Widget build(BuildContext context) {
    final child = widget.square
        ? SizedBox.square(
            dimension: BiliMetrics.chromeButton,
            child: Center(child: widget.child),
          )
        : widget.child;
    final detector = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _press(true),
      onTapUp: (_) => _press(false),
      onTapCancel: () => _press(false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _pressed ? BiliMetrics.chromePressedScale : 1,
        duration: Duration(milliseconds: _pressed ? 90 : 260),
        curve: _pressed ? Curves.easeOut : Curves.elasticOut,
        child: child,
      ),
    );
    // excludeSemantics drops the detector's own tap action, so the node carries it: VoiceOver, Voice Control and
    // the Windows test driver press buttons through it.
    return Semantics(
      button: true,
      label: widget.label,
      onTap: widget.onTap,
      excludeSemantics: true,
      child: widget.shared ? _shared(detector) : detector,
    );
  }

  /// Against the player's gestures a tap down is told only 100 ms in, or at the lift, too late for a quick tap's dip:
  /// the finger itself dips it, until it has moved far enough to be a drag.
  Widget _shared(Widget detector) => SharedTouch(
    child: Listener(
      onPointerDown: (event) {
        _down = event.position;
        _press(true);
      },
      onPointerMove: (event) {
        if ((event.position - _down).distance >= GestureMath.axisLockDistance) _press(false);
      },
      onPointerUp: (_) => _press(false),
      onPointerCancel: (_) => _press(false),
      child: detector,
    ),
  );
}

/// The thin back chevron, shadowed so it holds over bright frames.
class BackGlyph extends StatelessWidget {
  const BackGlyph({
    super.key,
    this.width = BiliMetrics.backGlyphWidth,
    this.height = BiliMetrics.backGlyphHeight,
    this.color = BiliColors.onVideo,
    this.shadow = true,
  });

  final double width;
  final double height;
  final Color color;
  final bool shadow;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size(width, height),
    painter: _BackPainter(color: color, shadow: shadow),
  );
}

class _BackPainter extends CustomPainter {
  const _BackPainter({required this.color, required this.shadow});

  final Color color;
  final bool shadow;

  @override
  void paint(Canvas canvas, Size size) {
    const inset = BiliMetrics.backGlyphStroke / 2;
    final path = Path()
      ..moveTo(size.width - inset, inset)
      ..lineTo(inset, size.height / 2)
      ..lineTo(size.width - inset, size.height - inset);
    Paint stroke(Color color) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = BiliMetrics.backGlyphStroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color;
    if (shadow) {
      canvas.drawPath(
        path,
        stroke(BiliColors.chromeShade)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, BiliMetrics.videoBackShadow / 2),
      );
    }
    canvas.drawPath(path, stroke(color));
  }

  @override
  bool shouldRepaint(_BackPainter oldDelegate) => oldDelegate.color != color || oldDelegate.shadow != shadow;
}

class MoreDots extends StatelessWidget {
  const MoreDots({
    super.key,
    this.color = BiliColors.onVideo,
    this.shadow = true,
    this.dot = BiliMetrics.moreDot,
    this.gap = BiliMetrics.moreDotGap,
  });

  final Color color;
  final bool shadow;
  final double dot;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final circle = DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        boxShadow: shadow
            ? const [BoxShadow(color: BiliColors.chromeShade, blurRadius: BiliMetrics.videoBackShadow / 2)]
            : null,
      ),
      child: SizedBox.square(dimension: dot),
    );
    return Column(mainAxisSize: MainAxisSize.min, spacing: gap, children: [circle, circle, circle]);
  }
}

/// Play and pause, the triangle folding into the two bars and back.
class PlayPauseButton extends StatefulWidget {
  const PlayPauseButton({
    super.key,
    required this.session,
    required this.onTap,
    this.glyphSize = const Size(BiliMetrics.playGlyphWidth, BiliMetrics.playGlyphHeight),
    this.glyphShift = 0,
    this.cornerRadius,
    this.pauseBar,
    this.pauseGap,
    this.pauseHeight = 1,
  });

  final PlayerSession session;
  final VoidCallback onTap;
  final Size glyphSize;

  /// Moves the glyph right of the button's centre without moving the button.
  final double glyphShift;

  /// See [PlayPausePainter].
  final double? cornerRadius;
  final double? pauseBar;
  final double? pauseGap;
  final double pauseHeight;

  @override
  State<PlayPauseButton> createState() => _PlayPauseButtonState();
}

class _PlayPauseButtonState extends State<PlayPauseButton> with SingleTickerProviderStateMixin {
  late final _morph = AnimationController(vsync: this, duration: const Duration(milliseconds: 220));
  late final _curve = CurvedAnimation(parent: _morph, curve: Curves.easeInOutCubic);
  late Listenable _source;

  bool get _playing => widget.session.readout.wantsPlay && !widget.session.ended;

  @override
  void initState() {
    super.initState();
    _morph.value = _playing ? 1 : 0;
    _subscribe();
  }

  @override
  void didUpdateWidget(PlayPauseButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session != widget.session) {
      _source.removeListener(_changed);
      _subscribe();
      _changed();
    }
  }

  @override
  void dispose() {
    _source.removeListener(_changed);
    _curve.dispose();
    _morph.dispose();
    super.dispose();
  }

  void _subscribe() {
    _source = Listenable.merge([widget.session.readout.status, widget.session]);
    _source.addListener(_changed);
  }

  void _changed() {
    final target = _playing ? 1.0 : 0.0;
    if (_morph.value == target && !_morph.isAnimating) return;
    _morph.animateTo(target);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return ChromeTap(
      label: _playing ? '暂停' : '播放',
      onTap: widget.onTap,
      child: Transform.translate(
        offset: Offset(widget.glyphShift, 0),
        child: CustomPaint(
          size: widget.glyphSize,
          painter: PlayPausePainter(
            _curve,
            cornerRadius: widget.cornerRadius,
            pauseBar: widget.pauseBar,
            pauseGap: widget.pauseGap,
            pauseHeight: widget.pauseHeight,
          ),
        ),
      ),
    );
  }
}

/// A play triangle at 0 and pause bars at 1: each half of the triangle becomes one bar.
///
/// Without [cornerRadius], a thin stroke of the same colour rounds the corners outside the outline, as SF Symbols'
/// play.fill has them on the small player. With it, the corners are rounded inside the outline, as 04's larger glyph
/// has them. [pauseBar] and [pauseGap] default to the small player's, scaled to the glyph's width; [pauseHeight] is the
/// bars' share of its height.
class PlayPausePainter extends CustomPainter {
  PlayPausePainter(
    this.progress, {
    this.color = BiliColors.onVideo,
    this.cornerRadius,
    this.pauseBar,
    this.pauseGap,
    this.pauseHeight = 1,
  }) : super(repaint: progress);

  final Animation<double> progress;
  final Color color;
  final double? cornerRadius;
  final double? pauseBar;
  final double? pauseGap;
  final double pauseHeight;

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress.value;
    final w = size.width, h = size.height;
    final r = cornerRadius;
    final bar = pauseBar ?? BiliMetrics.pauseBarWidth * w / BiliMetrics.playGlyphWidth;
    final gap = pauseGap ?? BiliMetrics.pauseBarGap * w / BiliMetrics.playGlyphWidth;
    final left = (w - bar * 2 - gap) / 2;
    final right = left + bar + gap;
    final top = h * (1 - pauseHeight) / 2, bottom = h - top;
    List<Offset> pause(double x) {
      final rect = Rect.fromLTRB(x, top, x + bar, bottom).deflate(r ?? 0);
      return [rect.topLeft, rect.topRight, rect.bottomRight, rect.bottomLeft];
    }

    var playLeft = [Offset.zero, Offset(w / 2, h / 4), Offset(w / 2, h * 3 / 4), Offset(0, h)];
    var playRight = [Offset(w / 2, h / 4), Offset(w, h / 2), Offset(w, h / 2), Offset(w / 2, h * 3 / 4)];
    if (r != null) {
      // Shrinking the triangle towards its incentre moves every edge in by r; a stroke of 2r then gives back the
      // full outline with corners of radius r.
      final inward = _towardIncentre(size, r);
      playLeft = playLeft.map(inward).toList();
      playRight = playRight.map(inward).toList();
    }
    final fill = Paint()..color = color;
    final round = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = r == null ? BiliMetrics.playGlyphRounding : r * 2
      ..strokeJoin = StrokeJoin.round;
    for (final (from, to) in [(playLeft, pause(left)), (playRight, pause(right))]) {
      final points = [for (var i = 0; i < 4; i++) Offset.lerp(from[i], to[i], t)!];
      final path = Path()..addPolygon(r == null ? _inset(points, size) : points, true);
      canvas
        ..drawPath(path, fill)
        ..drawPath(path, round);
    }
  }

  static Offset Function(Offset) _towardIncentre(Size size, double r) {
    final a = Offset.zero, b = Offset(0, size.height), c = Offset(size.width, size.height / 2);
    final ab = (a - b).distance, bc = (b - c).distance, ca = (c - a).distance;
    final perimeter = ab + bc + ca;
    final centre = (a * bc + b * ca + c * ab) / perimeter;
    final inradius = size.width * size.height / perimeter;
    return (p) => centre + (p - centre) * ((inradius - r) / inradius);
  }

  /// Pulls the outline in by half the rounding stroke so the glyph keeps its measured size.
  static List<Offset> _inset(List<Offset> points, Size size) {
    const half = BiliMetrics.playGlyphRounding / 2;
    return [for (final p in points) Offset(p.dx.clamp(half, size.width - half), p.dy.clamp(half, size.height - half))];
  }

  @override
  bool shouldRepaint(PlayPausePainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.color != color ||
      oldDelegate.cornerRadius != cornerRadius ||
      oldDelegate.pauseBar != pauseBar ||
      oldDelegate.pauseGap != pauseGap ||
      oldDelegate.pauseHeight != pauseHeight;
}

/// The 竖屏 button: four corner brackets with a small 竖屏 pill above to the right, its centre [badgeX] right of theirs.
class _VerticalGlyph extends StatelessWidget {
  const _VerticalGlyph({required this.badgeX});

  final double badgeX;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: BiliMetrics.chromeButton,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          const CustomPaint(
            size: Size(BiliMetrics.cornersGlyphWidth, BiliMetrics.cornersGlyphHeight),
            painter: CornersPainter(),
          ),
          Transform.translate(
            offset: Offset(badgeX, BiliMetrics.badgeOffsetY),
            child: Container(
              height: BiliMetrics.badgeHeight,
              padding: const EdgeInsets.symmetric(horizontal: BiliMetrics.badgePadding),
              decoration: BoxDecoration(
                color: BiliColors.badgeFill,
                borderRadius: BorderRadius.circular(BiliMetrics.badgeHeight / 2),
                border: Border.all(color: BiliColors.badgeBorder, width: BiliMetrics.badgeBorderWidth),
              ),
              child: const Center(
                widthFactor: 1,
                child: Text(
                  '竖屏',
                  maxLines: 1,
                  softWrap: false,
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(color: BiliColors.badgeText, fontSize: BiliMetrics.badgeFont, height: 1),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Paint _glyphStroke() => Paint()
  ..style = PaintingStyle.stroke
  ..strokeWidth = BiliMetrics.chromeGlyphStroke
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round
  ..color = BiliColors.onVideo;

/// Four corner brackets; [inward] puts their elbows in from the corners with the arms pointing back to the edges.
class CornersPainter extends CustomPainter {
  const CornersPainter({this.inward = false});

  final bool inward;

  @override
  void paint(Canvas canvas, Size size) {
    final arm = size.shortestSide * 0.3;
    final path = Path();
    for (final (x, y, sx, sy) in [
      (0.0, 0.0, 1.0, 1.0),
      (size.width, 0.0, -1.0, 1.0),
      (0.0, size.height, 1.0, -1.0),
      (size.width, size.height, -1.0, -1.0),
    ]) {
      final ex = x + sx * arm, ey = y + sy * arm;
      final elbow = inward ? Offset(ex, ey) : Offset(x, y);
      path
        ..moveTo(x, ey)
        ..lineTo(elbow.dx, elbow.dy)
        ..lineTo(ex, y);
    }
    canvas.drawPath(path, _glyphStroke());
  }

  @override
  bool shouldRepaint(CornersPainter oldDelegate) => oldDelegate.inward != inward;
}

/// A top-left and a bottom-right bracket.
class FullScreenPainter extends CustomPainter {
  const FullScreenPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final arm = size.width * 0.56;
    final path = Path()
      ..moveTo(0, arm)
      ..lineTo(0, 0)
      ..lineTo(arm, 0)
      ..moveTo(size.width, size.height - arm)
      ..lineTo(size.width, size.height)
      ..lineTo(size.width - arm, size.height);
    canvas.drawPath(path, _glyphStroke());
  }

  @override
  bool shouldRepaint(FullScreenPainter oldDelegate) => false;
}
