import 'dart:async';

import 'package:bili_core/logic.dart' show TimeFormat;
import 'package:flutter/widgets.dart';

import '../shared/action_glyphs.dart';
import '../shared/remote_image.dart';
import '../shared/theme.dart';
import '../video/actions/video_actions.dart';
import 'landscape_chrome.dart';
import 'panels/panel_controller.dart';
import 'player_notes_view.dart';
import 'player_ui.dart';
import 'portrait_controls.dart';
import 'seek_preview.dart';
import 'uploader_source.dart';

/// An upright video's full screen with 竖屏模式设置 off: landscape's controls laid out on the upright screen. Back, the
/// title, 点赞, 分享 and ⋮ with N人正在看 under them; at the bottom the uploader's chip, play with ⏭ and the time, the bar,
/// then the danmaku row and the quality. They come and go as landscape's do, all but the bar fading for the seek
/// preview.
class UprightChrome extends StatelessWidget {
  const UprightChrome({super.key, required this.ui});

  final PlayerUi ui;

  static const _timeStyle = TextStyle(
    color: BiliColors.onVideo,
    fontSize: BiliMetrics.chromeTimeFont,
    height: 1,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static const _titleStyle = TextStyle(
    color: BiliColors.onVideo,
    fontSize: BiliMetrics.chromeTitleText,
    fontWeight: FontWeight.w500,
  );

  static const _fromTop = Offset(0, -BiliMetrics.chromeSlide);
  static const _fromBottom = Offset(0, BiliMetrics.chromeSlide);

  @override
  Widget build(BuildContext context) {
    final insets = MediaQuery.paddingOf(context);
    return ListenableBuilder(
      listenable: Listenable.merge([ui.chrome, ui.panels, ui.session, ui.details, ui.danmaku]),
      builder: (context, _) {
        final shown = ui.chrome.visible && ui.panels.value == null;
        final aside = shown && !ui.chrome.barHeld;
        final row = insets.bottom + UprightChromeTheme.rowCentre;
        const chipTop =
            UprightChromeTheme.rowCentre + UprightChromeTheme.uploaderLift + LandscapeActionTheme.uploaderHeight / 2;
        return Stack(
          fit: StackFit.expand,
          children: [
            IgnorePointer(
              key: const ValueKey('upright-chrome'),
              ignoring: !shown,
              child: DefaultTextStyle(
                style: fullScreenText,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ChromeSlide(
                      shown: aside,
                      from: Offset.zero,
                      child: const Column(
                        children: [
                          ChromeShade(height: UprightChromeTheme.topShade, fromTop: true),
                          Spacer(),
                          ChromeShade(height: UprightChromeTheme.bottomShade, fromTop: false),
                        ],
                      ),
                    ),
                    Positioned(
                      left: BiliMetrics.landscapeEdge,
                      right: 0,
                      top: insets.top,
                      child: ChromeSlide(shown: aside, from: _fromTop, child: _top()),
                    ),
                    _line(
                      centre: row + UprightChromeTheme.uploaderLift,
                      height: LandscapeActionTheme.uploaderHeight,
                      child: ChromeSlide(shown: aside, from: _fromBottom, child: _uploader()),
                    ),
                    _line(
                      centre: row + UprightChromeTheme.playLift,
                      height: BiliMetrics.chromeButton,
                      child: ChromeSlide(shown: aside, from: _fromBottom, child: _playRow()),
                    ),
                    _line(
                      centre: row + UprightChromeTheme.barLift,
                      height: BiliMetrics.barTouchHeight,
                      child: ChromeSlide(
                        shown: shown,
                        from: _fromBottom,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: UprightChromeTheme.barInset),
                          child: FullScreenSeekBar(
                            key: const ValueKey('upright-bar'),
                            ui: ui,
                            repaint: FullScreenSeekBar.repaintOf(ui),
                            preview: true,
                          ),
                        ),
                      ),
                    ),
                    _line(
                      centre: row,
                      height: BiliMetrics.chromeButton,
                      child: ChromeSlide(shown: aside, from: _fromBottom, child: _bottomRow()),
                    ),
                  ],
                ),
              ),
            ),
            OverVideoNotes(session: ui.session, floor: insets.bottom + chipTop + UprightChromeTheme.notesGap),
            SeekPreview(session: ui.session, shown: shown && ui.chrome.barHeld, upright: true),
          ],
        );
      },
    );
  }

  /// A full-width line centred [centre] above the screen's bottom.
  static Widget _line({required double centre, required double height, required Widget child}) =>
      Positioned(left: 0, right: 0, bottom: centre - height / 2, height: height, child: child);

  VoidCallback _touch(VoidCallback action) => () {
    ui.chrome.show();
    action();
  };

  Widget _top() {
    final details = ui.details;
    final actions = details?.actions;
    return Stack(
      children: [
        Row(
          children: [
            ChromeTap(key: const ValueKey('upright-back'), label: '返回', onTap: ui.onBack, child: const BackGlyph()),
            const SizedBox(width: LandscapeActionTheme.titleInset),
            Expanded(
              child: IgnorePointer(
                child: Text(
                  ui.session.title,
                  key: const ValueKey('upright-title'),
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: _titleStyle,
                  strutStyle: fullScreenStrut(_titleStyle),
                ),
              ),
            ),
            if (actions != null) ListenableBuilder(listenable: actions, builder: (context, _) => _actions(actions)),
            ChromeTap(
              key: const ValueKey('upright-more'),
              label: '更多',
              onTap: _touch(() => ui.panels.open(PlayerPanel.more)),
              child: const MoreDots(),
            ),
          ],
        ),
        if (details != null)
          Padding(
            padding: const EdgeInsets.only(
              left: BiliMetrics.chromeButton + UprightChromeTheme.onlineInset,
              top: UprightChromeTheme.onlineTop,
            ),
            child: SizedBox(
              height: LandscapeActionTheme.onlineHeight,
              child: LandscapeOnline(online: details.online),
            ),
          ),
      ],
    );
  }

  Widget _actions(VideoActions actions) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      ChromeTopAction(
        key: const ValueKey('upright-like'),
        label: actions.liked ? '取消点赞' : '点赞',
        glyph: ActionGlyph.like,
        active: actions.liked,
        count: actions.likeCount,
        onTap: _touch(() => unawaited(actions.toggleLike())),
      ),
      const SizedBox(width: LandscapeActionTheme.buttonGap),
      ChromeTopAction(
        key: const ValueKey('upright-share'),
        label: '分享',
        glyph: ActionGlyph.share,
        onTap: _touch(() => actions.ask(ActionPrompt.share)),
      ),
      const SizedBox(width: LandscapeActionTheme.buttonGap),
    ],
  );

  /// The avatar and + 关注, with no name.
  Widget _uploader() {
    final session = ui.session;
    final details = ui.details;
    final face = uploaderOf(session.detail?.owner, details?.uploader, session.video?.owner)?.face;
    final actions = details?.actions;
    if (face == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(left: UprightChromeTheme.uploaderInset),
      child: Align(
        alignment: Alignment.centerLeft,
        child: UploaderChip(
          key: const ValueKey('upright-uploader'),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(width: LandscapeActionTheme.chipInset),
              IgnorePointer(
                child: ClipOval(
                  key: const ValueKey('upright-avatar'),
                  child: SizedBox.square(
                    dimension: LandscapeActionTheme.avatar,
                    child: RemoteImage.avatar(face, size: const Size.square(LandscapeActionTheme.avatar)),
                  ),
                ),
              ),
              if (actions != null)
                ChromeFollow(actions: actions, touch: _touch, divided: false)
              else
                const SizedBox(width: LandscapeActionTheme.chipInset),
            ],
          ),
        ),
      ),
    );
  }

  Widget _playRow() {
    final session = ui.session;
    final next = ChromeNextButton.of(ui, _touch);
    return Row(
      children: [
        const SizedBox(width: UprightChromeTheme.playLead),
        PlayPauseButton(
          key: const ValueKey('upright-play'),
          session: session,
          onTap: _touch(session.togglePlay),
          glyphSize: const Size(BiliMetrics.chromePlayWidth, BiliMetrics.chromePlayHeight),
          cornerRadius: BiliMetrics.chromePlayCorner,
          pauseBar: BiliMetrics.chromePauseBar,
          pauseGap: BiliMetrics.chromePauseGap,
          pauseHeight: BiliMetrics.chromePauseShare,
        ),
        if (next != null) ...[const SizedBox(width: UprightChromeTheme.nextGap), next],
        const SizedBox(width: UprightChromeTheme.timeGap),
        IgnorePointer(
          child: ListenableBuilder(
            listenable: FullScreenSeekBar.repaintOf(ui),
            builder: (context, _) => Text(
              TimeFormat.pair(session.position, session.duration.value),
              key: const ValueKey('upright-time'),
              style: _timeStyle,
              maxLines: 1,
            ),
          ),
        ),
      ],
    );
  }

  Widget _bottomRow() {
    final session = ui.session;
    final danmaku = ui.danmaku;
    return Row(
      children: [
        ChromeTap(
          key: const ValueKey('upright-danmaku'),
          label: session.danmakuOn ? '关闭弹幕' : '开启弹幕',
          onTap: _touch(() => session.setDanmakuOn(!session.danmakuOn)),
          child: DanmakuGlyph(on: session.danmakuOn),
        ),
        const SizedBox(width: UprightChromeTheme.fieldGap),
        Expanded(
          child: danmaku != null && session.danmakuOn
              ? ChromeDanmakuField(
                  closed: danmaku.closed,
                  onTap: danmaku.closed ? ui.chrome.show : _touch(danmaku.openSend),
                )
              : const SizedBox.shrink(),
        ),
        const SizedBox(width: UprightChromeTheme.qualityGap),
        ChromeTextButton.quality(
          key: const ValueKey('upright-quality'),
          session: session,
          tagOverhang: UprightChromeTheme.tagOverhang,
          onTap: _touch(() => ui.panels.open(PlayerPanel.quality)),
        ),
        const SizedBox(width: UprightChromeTheme.rowTrailing),
      ],
    );
  }
}
