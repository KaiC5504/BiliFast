import 'dart:async';
import 'dart:math' as math;

import 'package:bili_core/api.dart' show Chapter;
import 'package:bili_core/logic.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/widgets.dart';

import '../../shared/remote_image.dart';
import '../../shared/theme.dart';
import '../../shared/toast.dart';
import '../../video/actions/video_actions.dart';
import '../../video/player_session.dart';
import '../chrome_drawing.dart';
import '../landscape_chrome.dart';
import '../panels/panel_controller.dart';
import '../player_notes_view.dart';
import '../player_ui.dart';
import '../portrait_controls.dart';
import '../seek_bar.dart';
import '../seek_preview.dart';
import '../uploader_source.dart';
import 'held_top_inset.dart';
import 'pad_inline_controls.dart' show FloatWindowPainter;

/// The iPad's full-screen controls (ipad/08, 14, 18, recording 24), in either orientation, over the whole screen with
/// iOS's own status bar above: ‹, the title with N人正在看 and the uploader's chip under it, the iPhone's 点赞 评论 收藏
/// 投币 充电 分享 and ⋮; 截图 and the lock in tiles on the right edge; the chapter line, which opens 章节's panel, the
/// times either side of the bar, and the bottom row. Every icon the iPhone has too is the iPhone's,
/// [PadFullScreenTheme.glyphScale] larger. They slide in from their edges as the controls show and stand aside while a
/// panel is open. Holding the bar keeps them up (24) and shows the preview over the TV. Upright (no screenshot) the
/// same bars are laid out at the screen's width. As on the phone, the player's notes stand over the chapter line, the
/// controls up or not (274), the corner has N人正在看 while they are hidden (25), and the chapters run along the bottom
/// under their panel (273).
class PadFullScreenChrome extends StatelessWidget {
  const PadFullScreenChrome({super.key, required this.ui});

  final PlayerUi ui;

  @override
  Widget build(BuildContext context) {
    return HeldTopInset(
      child: ListenableBuilder(
        listenable: Listenable.merge([
          ui.chrome,
          ui.panels,
          ui.session,
          ui.orientation,
          ui.details,
          ui.overlay,
          ui.danmaku,
          ui.replyCount,
        ]),
        builder: (context, _) {
          final shown = ui.chrome.visible && ui.panels.value == null;
          final strip = OpenChapterStrip.showing(ui);
          final media = MediaQuery.of(context);
          final bar = _barRect(media.size, media.padding);
          return Stack(
            fit: StackFit.expand,
            children: [
              LandscapeCornerOnline(
                ui: ui,
                shown: (strip || !ui.chrome.visible && ui.panels.value == null) && ui.overlay?.value == null,
                lifted: strip,
              ),
              OpenChapterStrip(session: ui.session, open: strip),
              _controls(context, media.padding, shown),
              CornerNotes(
                notes: ui.session.notes,
                place:
                    PlayerNotesTheme.padFullScreen +
                    EdgeInsets.only(left: media.padding.left, right: media.padding.right, bottom: media.padding.bottom),
              ),
              SeekPreview(session: ui.session, shown: shown && ui.chrome.barHeld, padBar: bar),
            ],
          );
        },
      ),
    );
  }

  /// Where the bottom block puts the [FullScreenSeekBar], in the screen's space.
  static Rect _barRect(Size screen, EdgeInsets insets) {
    final bottom =
        screen.height -
        insets.bottom -
        PadFullScreenTheme.rowBottom -
        BiliMetrics.chromeButton -
        PadFullScreenTheme.rowToBar;
    return Rect.fromLTRB(
      insets.left + PadFullScreenTheme.barInset,
      bottom - BiliMetrics.barTouchHeight,
      screen.width - insets.right - PadFullScreenTheme.barInset,
      bottom,
    );
  }

  Widget _controls(BuildContext context, EdgeInsets insets, bool shown) {
    return IgnorePointer(
      key: const ValueKey('pad-chrome'),
      ignoring: !shown,
      child: DefaultTextStyle(
        style: fullScreenText,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ChromeSlide(
              shown: shown,
              from: Offset.zero,
              child: Column(
                children: [
                  _Shade(height: insets.top + PadFullScreenTheme.topShade, solid: insets.top, fromTop: true),
                  const Spacer(),
                  _Shade(
                    height: insets.bottom + PadFullScreenTheme.bottomShadeSolid + PadFullScreenTheme.bottomShade,
                    solid: insets.bottom + PadFullScreenTheme.bottomShadeSolid,
                    fromTop: false,
                  ),
                ],
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: ChromeSlide(shown: shown, from: const Offset(0, -BiliMetrics.chromeSlide), child: _topRow(insets)),
            ),
            Positioned(
              left: insets.left + PadFullScreenTheme.titleLeft,
              top: insets.top + PadFullScreenTheme.onlineCentre - PadFullScreenTheme.onlineHeight / 2,
              height: PadFullScreenTheme.onlineHeight,
              child: ChromeSlide(
                shown: shown,
                from: const Offset(0, -BiliMetrics.chromeSlide),
                child: switch (ui.details) {
                  final details? => LandscapeOnline(
                    key: const ValueKey('pad-online'),
                    online: details.online,
                    color: PadFullScreenTheme.online,
                    iconColor: PadFullScreenTheme.onlineIcon,
                  ),
                  null => const SizedBox.shrink(),
                },
              ),
            ),
            Positioned(
              left: insets.left + PadFullScreenTheme.chipLeft,
              top: insets.top + PadFullScreenTheme.chipCentre - PadFullScreenTheme.chipHeight / 2,
              child: ChromeSlide(
                shown: shown,
                from: const Offset(0, -BiliMetrics.chromeSlide),
                child: _UploaderChip(ui: ui, touch: _touch),
              ),
            ),
            Positioned(
              right: insets.right + PadFullScreenTheme.tileRight,
              top: 0,
              bottom: 0,
              child: Center(
                child: Transform.translate(
                  offset: const Offset(0, -PadFullScreenTheme.tilesLift),
                  child: ChromeSlide(
                    shown: shown,
                    from: const Offset(BiliMetrics.chromeSlide, 0),
                    child: _tiles(context),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: ChromeSlide(
                shown: shown,
                from: const Offset(0, BiliMetrics.chromeSlide),
                child: _bottomBlock(context, insets),
              ),
            ),
          ],
        ),
      ),
    );
  }

  VoidCallback _touch(VoidCallback action) => () {
    ui.chrome.show();
    action();
  };

  Widget _topRow(EdgeInsets insets) {
    const titleStyle = TextStyle(
      color: BiliColors.onVideo,
      fontSize: PadFullScreenTheme.titleText,
      fontWeight: FontWeight.w500,
    );
    return Padding(
      padding: EdgeInsets.only(
        left: insets.left + PadFullScreenTheme.backLeft,
        right: insets.right + PadFullScreenTheme.moreRight,
        top: insets.top + PadFullScreenTheme.topRowTop,
      ),
      child: SizedBox(
        height: BiliMetrics.chromeButton,
        child: Row(
          children: [
            ChromeTap(
              key: const ValueKey('pad-back'),
              label: '返回',
              onTap: ui.onBack,
              child: const _Larger(BackGlyph()),
            ),
            const SizedBox(
              width: PadFullScreenTheme.titleLeft - PadFullScreenTheme.backLeft - BiliMetrics.chromeButton,
            ),
            Expanded(
              child: Transform.translate(
                offset: const Offset(0, PadFullScreenTheme.titleDrop),
                child: Text(
                  ui.session.title,
                  key: const ValueKey('pad-title'),
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: titleStyle,
                  strutStyle: fullScreenStrut(titleStyle),
                ),
              ),
            ),
            const SizedBox(width: PadFullScreenTheme.titleGap),
            SizedBox(
              width: (BiliMetrics.chromeButton + PadFullScreenTheme.actionGap) * 6,
              child: ChromeTopActions(
                ui: ui,
                touch: _touch,
                id: 'pad',
                scale: PadFullScreenTheme.glyphScale,
                gap: PadFullScreenTheme.actionGap,
              ),
            ),
            ChromeTap(
              key: const ValueKey('pad-more'),
              label: '更多',
              onTap: _touch(() => ui.panels.open(PlayerPanel.more)),
              child: const _Larger(MoreDots()),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tiles(BuildContext context) {
    final locked = ui.orientation.locked;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (ui.session.canCaptureFrame) ...[
          _Tile(
            key: const ValueKey('pad-capture'),
            label: '截图',
            onTap: _touch(() => unawaited(_capture(context))),
            child: const _Larger(
              CustomPaint(
                size: Size(BiliMetrics.chromeCameraWidth, BiliMetrics.chromeCameraHeight),
                painter: CameraPainter(),
              ),
            ),
          ),
          const SizedBox(height: PadFullScreenTheme.tileGap),
        ],
        _Tile(
          key: const ValueKey('pad-lock'),
          label: locked ? '解锁屏幕方向' : '锁定屏幕方向',
          onTap: _touch(ui.orientation.toggleLock),
          child: AnimatedSwitcher(
            duration: chromeMotion(context),
            transitionBuilder: (child, animation) => ScaleTransition(scale: animation, child: child),
            child: _Larger(
              key: ValueKey(locked),
              CustomPaint(
                size: const Size(BiliMetrics.chromeLockWidth, BiliMetrics.chromeLockHeight),
                painter: LockPainter(locked: locked),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _capture(BuildContext context) async {
    final message = (await ui.session.captureFrame()).message;
    if (context.mounted) showToast(context, message);
  }

  Future<void> _pictureInPicture(BuildContext context) async {
    final message = await ui.session.startPictureInPicture();
    if (message != null && context.mounted) showToast(context, message);
  }

  Widget _bottomBlock(BuildContext context, EdgeInsets insets) {
    final session = ui.session;
    final bar = FullScreenSeekBar.repaintOf(ui);
    const timeStyle = TextStyle(
      color: BiliColors.onVideo,
      fontSize: PadFullScreenTheme.timeText,
      height: 1,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    Widget dropped(Widget time) =>
        Transform.translate(offset: const Offset(0, PadFullScreenTheme.timeDrop), child: time);
    return Padding(
      padding: EdgeInsets.only(
        left: insets.left,
        right: insets.right,
        bottom: insets.bottom + PadFullScreenTheme.rowBottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (session.chapters.isEmpty)
            const SizedBox(height: PadFullScreenTheme.chapterBox + PadFullScreenTheme.barToChapter)
          else
            _ChapterLine(session: session, repaint: bar, onTap: _touch(() => ui.panels.open(PlayerPanel.chapters))),
          SizedBox(
            height: BiliMetrics.barTouchHeight,
            child: Stack(
              children: [
                Positioned(
                  left: PadFullScreenTheme.timeInset,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: ListenableBuilder(
                      listenable: bar,
                      builder: (context, _) => dropped(
                        Text(
                          TimeFormat.clock(session.position),
                          key: const ValueKey('pad-time'),
                          maxLines: 1,
                          style: timeStyle,
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: PadFullScreenTheme.barInset,
                  right: PadFullScreenTheme.barInset,
                  top: 0,
                  bottom: 0,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      FullScreenSeekBar(
                        key: const ValueKey('pad-bar'),
                        ui: ui,
                        repaint: bar,
                        preview: true,
                        chapters: false,
                      ),
                      if (session.chapterBar && session.chapters.isNotEmpty)
                        Positioned.fill(
                          key: const ValueKey('pad-chapter-ticks'),
                          child: IgnorePointer(
                            child: CustomPaint(
                              painter: _TickPainter(
                                chapters: session.chapters,
                                duration: () => session.duration.value,
                                repaint: session.duration,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Positioned(
                  right: PadFullScreenTheme.timeInset,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: ValueListenableBuilder(
                      valueListenable: session.duration,
                      builder: (context, duration, _) => dropped(
                        Text(
                          TimeFormat.clock(duration),
                          key: const ValueKey('pad-duration'),
                          maxLines: 1,
                          style: timeStyle,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: PadFullScreenTheme.rowToBar),
          SizedBox(height: BiliMetrics.chromeButton, child: _bottomRow(context)),
        ],
      ),
    );
  }

  Widget _bottomRow(BuildContext context) {
    final session = ui.session;
    final previous = _previousEpisode(session);
    final next = ChromeNextButton.of(ui, _touch, scale: PadFullScreenTheme.glyphScale);
    final danmaku = ui.danmaku;
    return _BottomRow(
      children: [
        _Spaced(
          0,
          _GlyphButton(
            key: const ValueKey('pad-prev'),
            label: '上一个',
            onTap: previous == null ? null : _touch(() => session.playEpisode(previous)),
            keepUp: ui.chrome.show,
            // The iPhone's ⏭, pointing back.
            child: Transform.flip(flipX: true, child: const _Larger(ChromeNextGlyph())),
          ),
        ),
        _Spaced(
          PadFullScreenTheme.prevToPlay,
          PlayPauseButton(
            key: const ValueKey('pad-play'),
            session: session,
            onTap: _touch(session.togglePlay),
            glyphSize: const Size(PadFullScreenTheme.playWidth, PadFullScreenTheme.playHeight),
            glyphShift: PadFullScreenTheme.playShift,
            cornerRadius: PadFullScreenTheme.playCorner,
            pauseBar: PadFullScreenTheme.pauseBar,
            pauseGap: PadFullScreenTheme.pauseGap,
            pauseHeight: BiliMetrics.chromePauseShare,
          ),
        ),
        if (next != null)
          _Spaced(PadFullScreenTheme.playToNext, KeyedSubtree(key: const ValueKey('next'), child: next)),
        _Spaced(
          PadFullScreenTheme.playToDanmaku,
          ChromeTap(
            key: const ValueKey('pad-danmaku'),
            label: session.danmakuOn ? '关闭弹幕' : '开启弹幕',
            onTap: _touch(() => session.setDanmakuOn(!session.danmakuOn)),
            child: _Larger(DanmakuGlyph(on: session.danmakuOn)),
          ),
        ),
        // As on the phone (34), danmaku off closes the row up behind the toggle.
        if (danmaku != null && session.danmakuOn) ...[
          _Spaced(
            PadFullScreenTheme.danmakuToSettings,
            ChromeTap(
              key: const ValueKey('pad-danmaku-settings'),
              label: '弹幕设置',
              onTap: _touch(() => ui.panels.open(PlayerPanel.danmakuSettings)),
              child: const _Larger(DanmakuSettingsGlyph()),
            ),
          ),
          _Spaced.stretching(
            PadFullScreenTheme.settingsToField,
            Align(
              key: const ValueKey('field'),
              alignment: Alignment.centerLeft,
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: PadFullScreenTheme.fieldMost),
                child: _DanmakuField(
                  closed: danmaku.closed,
                  onTap: danmaku.closed ? ui.chrome.show : _touch(danmaku.openSend),
                ),
              ),
            ),
            least: PadFullScreenTheme.fieldLeast,
          ),
        ] else
          const _Spaced.stretching(0, SizedBox(key: ValueKey('space'))),
        if (session.episodes.isNotEmpty)
          _Spaced(
            PadFullScreenTheme.fieldToSpeed,
            _TextButton(
              key: const ValueKey('pad-episodes'),
              label: '选集',
              text: '选集',
              onTap: _touch(() => ui.panels.open(PlayerPanel.episodes)),
            ),
          ),
        _Spaced(
          session.episodes.isEmpty ? PadFullScreenTheme.fieldToSpeed : PadFullScreenTheme.speedToQuality,
          _TextButton(
            key: const ValueKey('pad-speed'),
            label: '倍速',
            text: speedLabel(session.rate),
            onTap: _touch(() => ui.panels.open(PlayerPanel.speed)),
          ),
        ),
        if (session.hiResOffered)
          _Spaced(
            PadFullScreenTheme.speedToQuality,
            ChromeHiResButton(
              key: const ValueKey('pad-hi-res'),
              session: session,
              touch: _touch,
              fontSize: PadFullScreenTheme.labelText,
              tagTop: BiliMetrics.chromeButton / 2 - PadFullScreenTheme.tagRise - BiliMetrics.chromeTagHeight / 2,
              tagOverhang: PadFullScreenTheme.tagOverhang - BiliMetrics.chromeTaggedPad,
            ),
          ),
        _Spaced(
          PadFullScreenTheme.speedToQuality,
          _TextButton(
            key: const ValueKey('pad-quality'),
            label: '清晰度',
            text: QualityNames.short(
              qn: session.playingQuality,
              serverText: session.qualityName(session.playingQuality),
            ),
            tag: QualityNames.tag(session.playingQuality),
            onTap: _touch(() => ui.panels.open(PlayerPanel.quality)),
          ),
        ),
        _Spaced(
          PadFullScreenTheme.qualityToPip,
          _GlyphButton(
            key: const ValueKey('pad-pip'),
            label: '小窗播放',
            onTap: session.pictureInPictureSupported ? _touch(() => unawaited(_pictureInPicture(context))) : null,
            keepUp: ui.chrome.show,
            child: const CustomPaint(
              size: Size(PadFullScreenTheme.pipWidth, PadFullScreenTheme.pipHeight),
              painter: FloatWindowPainter(),
            ),
          ),
        ),
        _Spaced(
          PadFullScreenTheme.pipToExit,
          ChromeTap(
            key: const ValueKey('pad-exit'),
            label: '退出全屏',
            onTap: ui.onBack,
            child: const CustomPaint(size: Size.square(PadFullScreenTheme.exitBox), painter: _ExitPainter()),
          ),
        ),
      ],
    );
  }
}

/// A control of the [_BottomRow], [gap] after the one before it. Its key names it there.
class _Spaced {
  const _Spaced(this.gap, this.child) : stretches = false, least = 0;

  /// Takes the row's spare width, the other gaps giving way before it gets less than [least].
  const _Spaced.stretching(this.gap, this.child, {this.least = 0}) : stretches = true;

  final double gap;
  final Widget child;
  final bool stretches;
  final double least;
}

/// The bottom row between [PadFullScreenTheme.prevLeft] and [PadFullScreenTheme.exitRight], its gaps as measured while
/// they fit; where they don't (744 pt upright with everything showing), all of them are the same share smaller.
class _BottomRow extends StatelessWidget {
  const _BottomRow({required this.children});

  final List<_Spaced> children;

  @override
  Widget build(BuildContext context) => CustomMultiChildLayout(
    delegate: _RowLayout([
      for (final spaced in children)
        (id: spaced.child.key!, gap: spaced.gap, stretches: spaced.stretches, least: spaced.least),
    ]),
    children: [for (final spaced in children) LayoutId(id: spaced.child.key!, child: spaced.child)],
  );
}

typedef _Place = ({Key id, double gap, bool stretches, double least});

class _RowLayout extends MultiChildLayoutDelegate {
  _RowLayout(this.places);

  final List<_Place> places;

  @override
  void performLayout(Size size) {
    var room = size.width - PadFullScreenTheme.prevLeft - PadFullScreenTheme.exitRight;
    var gaps = 0.0, least = 0.0;
    final sizes = <Key, Size>{};
    for (final place in places) {
      gaps += place.gap;
      least += place.least;
      if (place.stretches) continue;
      final child = sizes[place.id] = layoutChild(place.id, BoxConstraints.loose(size));
      room -= child.width;
    }
    final share = gaps == 0 ? 0.0 : ((room - least) / gaps).clamp(0.0, 1.0);
    final spare = math.max(room - gaps * share, 0.0);
    var x = PadFullScreenTheme.prevLeft;
    for (final place in places) {
      x += place.gap * share;
      final child =
          sizes[place.id] ??
          layoutChild(place.id, BoxConstraints.tightFor(width: spare).enforce(BoxConstraints.loose(size)));
      positionChild(place.id, Offset(x, (size.height - child.height) / 2));
      x += child.width;
    }
  }

  @override
  bool shouldRelayout(_RowLayout oldDelegate) => !listEquals(oldDelegate.places, places);
}

/// The part or 合集 episode before the one playing, for ⏮; null at the first or without any.
Episode? _previousEpisode(PlayerSession session) {
  final episodes = session.episodes;
  final index = episodes.indexWhere((episode) => episode.current);
  return index > 0 ? episodes[index - 1] : null;
}

/// Black at the safe area's edge, clearing to nothing over [height].
class _Shade extends StatelessWidget {
  const _Shade({required this.height, required this.solid, required this.fromTop});

  final double height;
  final double solid;
  final bool fromTop;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: SizedBox(
      height: height,
      width: double.infinity,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: fromTop ? Alignment.topCenter : Alignment.bottomCenter,
            end: fromTop ? Alignment.bottomCenter : Alignment.topCenter,
            colors: const [BiliColors.videoBackground, BiliColors.videoBackground, BiliColors.chromeShadeClear],
            stops: [0, height > 0 ? solid / height : 0, 1],
          ),
        ),
      ),
    ),
  );
}

/// One of the iPhone's glyphs at the iPad's size, its lines with it.
class _Larger extends StatelessWidget {
  const _Larger(this.glyph, {super.key});

  final Widget glyph;

  @override
  Widget build(BuildContext context) => Transform.scale(scale: PadFullScreenTheme.glyphScale, child: glyph);
}

/// A glyph button that may have nothing to do: then it stays, faded, and a tap on it only keeps the controls up.
class _GlyphButton extends StatelessWidget {
  const _GlyphButton({super.key, required this.label, required this.onTap, required this.keepUp, required this.child});

  final String label;
  final VoidCallback? onTap;
  final VoidCallback keepUp;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final onTap = this.onTap;
    if (onTap != null) return ChromeTap(label: label, onTap: onTap, child: child);
    return Semantics(
      button: true,
      enabled: false,
      label: label,
      excludeSemantics: true,
      onTap: keepUp,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: keepUp,
        child: SizedBox.square(
          dimension: BiliMetrics.chromeButton,
          child: Center(
            child: Opacity(opacity: PadFullScreenTheme.offOpacity, child: child),
          ),
        ),
      ),
    );
  }
}

/// The field that opens the send bar, at the left of the room it is given; with the uploader's danmaku closed it reads UP主已关闭弹幕 and opens nothing.
class _DanmakuField extends StatelessWidget {
  const _DanmakuField({required this.closed, required this.onTap});

  final bool closed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = closed ? 'UP主已关闭弹幕' : '发个友善的弹幕见证当下';
    const style = TextStyle(color: PadFullScreenTheme.fieldInk, fontSize: PadFullScreenTheme.fieldText, height: 1);
    return Semantics(
      key: const ValueKey('pad-danmaku-field'),
      button: !closed,
      label: text,
      onTap: closed ? null : onTap,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          height: BiliMetrics.chromeButton,
          child: Center(
            child: Container(
              height: PadFullScreenTheme.fieldHeight,
              padding: const EdgeInsets.symmetric(horizontal: PadFullScreenTheme.fieldInset),
              alignment: Alignment.centerLeft,
              decoration: BoxDecoration(
                color: PadFullScreenTheme.fieldFill,
                borderRadius: BorderRadius.circular(PadFullScreenTheme.fieldHeight / 2),
              ),
              child: Text(
                text,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.clip,
                style: style,
                strutStyle: fullScreenStrut(style),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A 15 pt label on the bottom row, as tall as the glyph buttons; [tag] sits over its top right (1080P's 高码率).
class _TextButton extends StatelessWidget {
  const _TextButton({super.key, required this.label, required this.text, required this.onTap, this.tag});

  final String label;
  final String text;
  final VoidCallback onTap;
  final String? tag;

  @override
  Widget build(BuildContext context) {
    final tag = this.tag;
    final button = SizedBox(
      height: BiliMetrics.chromeButton,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: PadFullScreenTheme.textPad),
        child: Center(
          widthFactor: 1,
          child: Text(
            text,
            maxLines: 1,
            softWrap: false,
            style: const TextStyle(color: BiliColors.onVideo, fontSize: PadFullScreenTheme.labelText),
          ),
        ),
      ),
    );
    return ChromeTap(
      label: label,
      square: false,
      onTap: onTap,
      child: tag == null
          ? button
          : Stack(
              clipBehavior: Clip.none,
              children: [
                button,
                Positioned(
                  top: BiliMetrics.chromeButton / 2 - PadFullScreenTheme.tagRise - BiliMetrics.chromeTagHeight / 2,
                  right: PadFullScreenTheme.textPad - PadFullScreenTheme.tagOverhang,
                  child: QualityTag(tag, key: const ValueKey('pad-quality-tag')),
                ),
              ],
            ),
    );
  }
}

/// 截图 and the lock: a translucent tile, the whole of it the target.
class _Tile extends StatelessWidget {
  const _Tile({super.key, required this.label, required this.onTap, required this.child});

  final String label;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => ChromeTap(
    label: label,
    square: false,
    onTap: onTap,
    child: Container(
      width: PadFullScreenTheme.tile,
      height: PadFullScreenTheme.tile,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: PadFullScreenTheme.tileFill,
        borderRadius: BorderRadius.circular(PadFullScreenTheme.tileRadius),
      ),
      child: child,
    ),
  );
}

/// The avatar and + 关注 in their capsule (18, 24); 已关注 is grey in the same place. Nothing until the face arrives.
class _UploaderChip extends StatelessWidget {
  const _UploaderChip({required this.ui, required this.touch});

  final PlayerUi ui;
  final ChromeTouch touch;

  @override
  Widget build(BuildContext context) {
    final owner = uploaderOf(ui.session.detail?.owner, ui.details?.uploader, ui.session.video?.owner);
    final face = owner?.face;
    if (face == null) return const SizedBox(height: PadFullScreenTheme.chipHeight);
    final actions = ui.details?.actions;
    return Container(
      key: const ValueKey('pad-uploader'),
      height: PadFullScreenTheme.chipHeight,
      decoration: BoxDecoration(
        color: PadFullScreenTheme.chipFill,
        borderRadius: BorderRadius.circular(PadFullScreenTheme.chipHeight / 2),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(width: PadFullScreenTheme.chipInset),
          ClipOval(
            key: const ValueKey('pad-avatar'),
            child: SizedBox.square(
              dimension: PadFullScreenTheme.avatar,
              child: RemoteImage.avatar(face, size: const Size.square(PadFullScreenTheme.avatar)),
            ),
          ),
          if (actions != null)
            _Follow(actions: actions, touch: touch)
          else
            const SizedBox(width: PadFullScreenTheme.followTrailing),
        ],
      ),
    );
  }
}

class _Follow extends StatelessWidget {
  const _Follow({required this.actions, required this.touch});

  final VideoActions actions;
  final ChromeTouch touch;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: actions,
    builder: (context, _) {
      final following = actions.following;
      final style = TextStyle(
        color: following ? LandscapeActionTheme.followed : BiliColors.onVideo,
        fontSize: PadFullScreenTheme.followText,
        height: 1,
      );
      return ChromeTap(
        key: const ValueKey('pad-follow'),
        label: following ? '已关注' : '关注',
        square: false,
        onTap: touch(actions.tapFollow),
        child: SizedBox(
          height: PadFullScreenTheme.chipHeight,
          child: Padding(
            padding: const EdgeInsets.only(left: PadFullScreenTheme.plusLead, right: PadFullScreenTheme.followTrailing),
            child: AnimatedSwitcher(
              duration: chromeMotion(context),
              layoutBuilder: (current, previous) =>
                  Stack(alignment: Alignment.centerLeft, children: [...previous, ?current]),
              child: Row(
                key: ValueKey(following),
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!following) ...[
                    const CustomPaint(
                      size: Size.square(PadFullScreenTheme.plus),
                      painter: FollowPlusPainter(color: BiliColors.onVideo, stroke: PadFullScreenTheme.plusStroke),
                    ),
                    const SizedBox(width: PadFullScreenTheme.plusGap),
                  ],
                  Transform.translate(
                    offset: const Offset(0, PadFullScreenTheme.followDrop),
                    child: Text(
                      following ? '已关注' : '关注',
                      maxLines: 1,
                      softWrap: false,
                      style: style,
                      strutStyle: fullScreenStrut(style),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// 章节 · the chapter playing ›, above the bar's left end (08), opening 章节's panel. Its target is as wide as the words,
/// and reaches down to the bar and up to a button's height.
class _ChapterLine extends StatelessWidget {
  const _ChapterLine({required this.session, required this.repaint, required this.onTap});

  final PlayerSession session;
  final Listenable repaint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(color: BiliColors.onVideo, fontSize: PadFullScreenTheme.chapterText, height: 1);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: PadFullScreenTheme.chapterLeft),
      child: ChromeTap(
        key: const ValueKey('pad-chapters'),
        label: '章节',
        square: false,
        onTap: onTap,
        child: Container(
          height: BiliMetrics.chromeButton,
          padding: const EdgeInsets.only(bottom: PadFullScreenTheme.barToChapter),
          child: Align(
            alignment: Alignment.bottomLeft,
            widthFactor: 1,
            child: SizedBox(
              height: PadFullScreenTheme.chapterBox,
              child: ListenableBuilder(
                listenable: repaint,
                builder: (context, _) {
                  final title = SeekBar.chapterTitle(session.chapters, session.position);
                  return Transform.translate(
                    offset: const Offset(0, PadFullScreenTheme.chapterDrop),
                    child: Row(
                      key: const ValueKey('pad-chapter'),
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            [ChapterPanelTheme.title, ?title].join(' · '),
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: style,
                            strutStyle: fullScreenStrut(style),
                          ),
                        ),
                        const SizedBox(width: PadFullScreenTheme.chapterChevronGap),
                        const CustomPaint(
                          size: Size(PadFullScreenTheme.chapterChevronWidth, PadFullScreenTheme.chapterChevronHeight),
                          painter: _ChevronPainter(),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A dark tick where each chapter starts, at the bar's own places (the bar's own ticks are off on the iPad, with its
/// title over the thumb).
class _TickPainter extends CustomPainter {
  _TickPainter({required this.chapters, required this.duration, required Listenable repaint}) : super(repaint: repaint);

  final List<Chapter> chapters;
  final double Function() duration;

  @override
  void paint(Canvas canvas, Size size) {
    final duration = this.duration();
    if (duration <= 0) return;
    const thumb = BiliMetrics.thumbWidth;
    const bar = BiliMetrics.barHeight;
    final travel = math.max(size.width - thumb, 1.0);
    final paint = Paint()..color = BiliColors.chromeTick;
    for (final chapter in chapters) {
      if (chapter.from <= 0 || chapter.from >= duration) continue;
      final x = travel * chapter.from / duration + thumb / 2;
      canvas.drawRect(Rect.fromLTWH(x - bar / 2, (size.height - bar) / 2, bar, bar), paint);
    }
  }

  @override
  bool shouldRepaint(_TickPainter oldDelegate) => oldDelegate.chapters != chapters || oldDelegate.duration != duration;
}

/// The chapter line's ›.
class _ChevronPainter extends CustomPainter {
  const _ChevronPainter();

  @override
  void paint(Canvas canvas, Size size) {
    const inset = PadFullScreenTheme.chapterChevronStroke / 2;
    canvas.drawPath(
      Path()
        ..moveTo(inset, inset)
        ..lineTo(size.width - inset, size.height / 2)
        ..lineTo(inset, size.height - inset),
      chromeLine(BiliColors.onVideo, PadFullScreenTheme.chapterChevronStroke),
    );
  }

  @override
  bool shouldRepaint(_ChevronPainter oldDelegate) => false;
}

/// 08's 退出全屏: a bracket at the top left with its elbow pointing in, and one at the bottom right.
class _ExitPainter extends CustomPainter {
  const _ExitPainter();

  @override
  void paint(Canvas canvas, Size size) {
    const e = PadFullScreenTheme.exitElbow;
    final w = size.width, h = size.height;
    canvas.drawPath(
      Path()
        ..moveTo(0, e)
        ..lineTo(e, e)
        ..lineTo(e, 0)
        ..moveTo(w - e, h)
        ..lineTo(w - e, h - e)
        ..lineTo(w, h - e),
      chromeLine(BiliColors.onVideo, PadFullScreenTheme.glyphStroke),
    );
  }

  @override
  bool shouldRepaint(_ExitPainter oldDelegate) => false;
}
