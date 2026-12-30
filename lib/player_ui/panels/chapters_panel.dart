import 'dart:math' as math;

import 'package:bili_core/api.dart' show Chapter;
import 'package:bili_core/logic.dart' show TimeFormat;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../shared/cover_placeholder.dart';
import '../../shared/remote_image.dart';
import '../../shared/theme.dart';
import '../../video/intro/collection_row.dart' show PlayingBars;
import '../../video/player_session.dart';
import '../chrome_drawing.dart';
import 'panel_parts.dart';

/// 章节 (273): 章节进度条's switch over a row per chapter, its frame, title and range, the one playing pink after the
/// moving bars. A tap seeks exactly to the chapter's start and closes. In the iPhone's landscape full screen it fills
/// the strip to the screen's edge ([PanelFrame.edge]), its rows ending at the safe area; they scroll under the header,
/// which stays ([PanelFrame.ownScroll]). On the iPad either way up in full screen, and on its page as the [light] sheet
/// on the card under the player. Under the iPhone's small player it is a light sheet too ([bare]): a ✕ in the switch's
/// place, and its rows to the screen's edge.
class ChaptersPanel extends StatefulWidget {
  const ChaptersPanel({super.key, required this.session, required this.close, this.light = false, this.bare = false})
    : assert(light || !bare);

  final PlayerSession session;
  final VoidCallback close;
  final bool light;
  final bool bare;

  /// The chapter holding [seconds]: the last one starting at or before it, so the last holds the end too.
  static int? playingIndex(List<Chapter> chapters, double seconds) {
    int? index;
    for (final (i, chapter) in chapters.indexed) {
      if (chapter.from > seconds) break;
      index = i;
    }
    return index;
  }

  static String range(Chapter chapter) => '${TimeFormat.clock(chapter.from)} - ${TimeFormat.clock(chapter.to)}';

  @override
  State<ChaptersPanel> createState() => _ChaptersPanelState();
}

class _ChaptersPanelState extends State<ChaptersPanel> {
  final _list = ScrollController();

  /// On the row playing as the panel opened, and kept there: moved with the mark, it would carry that row's
  /// elements, its picture's among them, to the next.
  final _openedRow = GlobalKey();
  int? _openedOn;
  int? _shownPlaying;

  @override
  void initState() {
    super.initState();
    _listen(widget.session);
    _openedOn = _playing;
    WidgetsBinding.instance.addPostFrameCallback((_) => _revealPlaying());
  }

  /// A playing row out of sight starts the list; one already in sight leaves it where it is.
  void _revealPlaying() {
    final row = _openedRow.currentContext?.findRenderObject();
    if (!mounted || row == null || !_list.hasClients) return;
    final viewport = RenderAbstractViewport.of(row);
    final position = _list.position;
    if (viewport.getOffsetToReveal(row, 1).offset <= position.pixels) return;
    position.jumpTo(math.min(viewport.getOffsetToReveal(row, 0).offset, position.maxScrollExtent));
  }

  @override
  void didUpdateWidget(ChaptersPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.session, widget.session)) return;
    _unlisten(oldWidget.session);
    _listen(widget.session);
  }

  @override
  void dispose() {
    _unlisten(widget.session);
    _list.dispose();
    super.dispose();
  }

  // The playhead moves ten times a second; only a chapter change redraws.
  void _listen(PlayerSession session) {
    session.readout.seconds.addListener(_moved);
    session.scrubbing.addListener(_moved);
  }

  void _unlisten(PlayerSession session) {
    session.readout.seconds.removeListener(_moved);
    session.scrubbing.removeListener(_moved);
  }

  int? get _playing => ChaptersPanel.playingIndex(widget.session.chapters, widget.session.position);

  void _moved() {
    if (mounted && _playing != _shownPlaying) setState(() {});
  }

  void _choose(Chapter chapter) {
    widget.session.commitSeek(chapter.from, precise: true);
    widget.close();
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final chapters = session.chapters;
    final playing = _shownPlaying = _playing;
    final insets = MediaQuery.paddingOf(context);
    final light = widget.light;
    final bare = widget.bare;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (bare)
          _BareHeader(close: widget.close)
        else
          _Header(on: session.chapterBar, light: light, toggle: () => session.setChapterBar(!session.chapterBar)),
        Expanded(
          child: SingleChildScrollView(
            controller: _list,
            padding: EdgeInsets.only(bottom: insets.bottom + BiliMetrics.panelBottom),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (index, chapter) in chapters.indexed)
                  PanelReveal(
                    key: index == _openedOn ? _openedRow : null,
                    order: index,
                    child: _ChapterRow(
                      chapter: chapter,
                      playing: index == playing,
                      divider: index > 0,
                      trailing: light ? BiliMetrics.gutter : insets.right,
                      light: light,
                      bare: bare,
                      onTap: () => _choose(chapter),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

Widget _label(String text, double size, Color color, {FontWeight? weight}) => SizedBox(
  height: ChapterPanelTheme.labelBox,
  child: Align(
    alignment: Alignment.centerLeft,
    widthFactor: 1,
    child: Text(
      text,
      maxLines: 1,
      style: TextStyle(fontSize: size, color: color, fontWeight: weight),
    ),
  ),
);

/// The iPhone's sheet's: 章节 at the left, a bare ✕ at the right, a hairline across the sheet under them.
class _BareHeader extends StatelessWidget {
  const _BareHeader({required this.close});

  final VoidCallback close;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: ChapterPanelTheme.sheetHeader,
    child: Stack(
      children: [
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: BiliMetrics.panelHairline,
          child: ColoredBox(color: ChapterPanelTheme.lightHairline),
        ),
        Positioned(
          left: ChapterPanelTheme.lead,
          top: ChapterPanelTheme.sheetHeaderCentre - ChapterPanelTheme.labelBox / 2,
          child: _label(
            ChapterPanelTheme.title,
            ChapterPanelTheme.sheetTitleText,
            ChapterPanelTheme.lightText,
            weight: ChapterPanelTheme.sheetTitleWeight,
          ),
        ),
        Positioned(
          right: ChapterPanelTheme.sheetCrossCentre - BiliMetrics.panelHitBox / 2,
          top: ChapterPanelTheme.sheetHeaderCentre - BiliMetrics.panelHitBox / 2,
          child: Semantics(
            button: true,
            label: '关闭',
            onTap: close,
            excludeSemantics: true,
            child: GestureDetector(
              key: const ValueKey('chapters-close'),
              behavior: HitTestBehavior.opaque,
              onTap: close,
              child: SizedBox.square(
                dimension: BiliMetrics.panelHitBox,
                child: Center(
                  child: CustomPaint(
                    size: const Size.square(ChapterPanelTheme.sheetCross),
                    painter: _CrossPainter(ChapterPanelTheme.sheetCrossInk),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

class _CrossPainter extends CustomPainter {
  const _CrossPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final box = (Offset.zero & size).deflate(ChapterPanelTheme.sheetCrossStroke / 2);
    final line = chromeLine(color, ChapterPanelTheme.sheetCrossStroke);
    canvas
      ..drawLine(box.topLeft, box.bottomRight, line)
      ..drawLine(box.topRight, box.bottomLeft, line);
  }

  @override
  bool shouldRepaint(_CrossPainter oldDelegate) => oldDelegate.color != color;
}

/// 章节 at the left; 章节进度条 and its switch at the right, the two one control.
class _Header extends StatelessWidget {
  const _Header({required this.on, required this.light, required this.toggle});

  final bool on;
  final bool light;
  final VoidCallback toggle;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: ChapterPanelTheme.listTop,
    child: Stack(
      children: [
        Positioned(
          left: ChapterPanelTheme.lead,
          top: ChapterPanelTheme.headerCentre - ChapterPanelTheme.labelBox / 2,
          child: light
              ? _label(ChapterPanelTheme.title, ChapterPanelTheme.lightTitleText, ChapterPanelTheme.lightText)
              : _label(ChapterPanelTheme.title, ChapterPanelTheme.titleText, BiliColors.panelText),
        ),
        Positioned(
          top: 0,
          bottom: 0,
          right: light ? BiliMetrics.gutter : ChapterPanelTheme.switchRight,
          child: Semantics(
            toggled: on,
            label: '章节进度条',
            onTap: toggle,
            excludeSemantics: true,
            child: GestureDetector(
              key: const ValueKey('chapter-bar-switch'),
              behavior: HitTestBehavior.opaque,
              onTap: toggle,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(
                      top: ChapterPanelTheme.headerCentre - ChapterPanelTheme.labelBox / 2,
                    ),
                    child: _label(
                      '章节进度条',
                      ChapterPanelTheme.barLabelText,
                      light ? ChapterPanelTheme.lightSecondary : BiliColors.panelSecondary,
                    ),
                  ),
                  const SizedBox(width: ChapterPanelTheme.switchGap),
                  Padding(
                    padding: const EdgeInsets.only(
                      top: ChapterPanelTheme.switchCentre - ChapterPanelTheme.switchHeight / 2,
                    ),
                    child: _ChapterSwitch(on: on, light: light),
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

/// 273's switch: larger than ⋮'s [PanelSwitch], its knob a pill.
class _ChapterSwitch extends StatelessWidget {
  const _ChapterSwitch({required this.on, required this.light});

  final bool on;
  final bool light;

  @override
  Widget build(BuildContext context) {
    const knobHeight = ChapterPanelTheme.switchHeight - 2 * ChapterPanelTheme.switchInset;
    final motion = MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 200);
    return AnimatedContainer(
      duration: motion,
      curve: Curves.easeOutCubic,
      width: ChapterPanelTheme.switchWidth,
      height: ChapterPanelTheme.switchHeight,
      padding: const EdgeInsets.all(ChapterPanelTheme.switchInset),
      decoration: BoxDecoration(
        color: switch (light) {
          true => on ? ChapterPanelTheme.lightPlaying : ChapterPanelTheme.lightSwitchOff,
          false => on ? ChapterPanelTheme.switchOn : ChapterPanelTheme.switchOff,
        },
        borderRadius: BorderRadius.circular(ChapterPanelTheme.switchHeight / 2),
      ),
      child: AnimatedAlign(
        duration: motion,
        curve: Curves.easeOutCubic,
        alignment: on ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          width: ChapterPanelTheme.switchKnobWidth,
          height: knobHeight,
          decoration: BoxDecoration(
            color: ChapterPanelTheme.switchKnob,
            borderRadius: BorderRadius.circular(knobHeight / 2),
          ),
        ),
      ),
    );
  }
}

class _ChapterRow extends StatelessWidget {
  const _ChapterRow({
    required this.chapter,
    required this.playing,
    required this.divider,
    required this.trailing,
    required this.light,
    required this.bare,
    required this.onTap,
  });

  final Chapter chapter;
  final bool playing;
  final bool divider;

  /// The room the row leaves at its right: the safe area's, or the light sheet's gutter. A [bare] row's hairline
  /// crosses it.
  final double trailing;
  final bool light;
  final bool bare;
  final VoidCallback onTap;

  static Widget _line(double centre, Widget child) => Positioned(
    left: 0,
    right: 0,
    top: centre - ChapterPanelTheme.lineBox / 2,
    height: ChapterPanelTheme.lineBox,
    child: Align(alignment: Alignment.centerLeft, child: child),
  );

  @override
  Widget build(BuildContext context) {
    final range = ChaptersPanel.range(chapter);
    final pink = light ? ChapterPanelTheme.lightPlaying : ChapterPanelTheme.playing;
    final ink = light ? ChapterPanelTheme.lightText : BiliColors.panelText;
    final title = Text(
      chapter.title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: ChapterPanelTheme.rowTitleText,
        fontWeight: bare && playing ? ChapterPanelTheme.sheetPlayingWeight : null,
        color: playing ? pink : ink,
      ),
    );
    return Semantics(
      button: true,
      selected: playing,
      label: chapter.title,
      value: range,
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          margin: EdgeInsets.only(left: ChapterPanelTheme.lead, right: bare ? 0 : trailing),
          padding: EdgeInsets.only(
            top: ChapterPanelTheme.rowTop,
            bottom: ChapterPanelTheme.rowBottom,
            right: bare ? trailing : 0,
          ),
          decoration: divider
              ? BoxDecoration(
                  border: Border(
                    top: BorderSide(
                      color: switch ((light, bare)) {
                        (_, true) => ChapterPanelTheme.sheetRowHairline,
                        (true, _) => ChapterPanelTheme.lightHairline,
                        _ => BiliColors.panelHairline,
                      },
                      width: BiliMetrics.panelHairline,
                    ),
                  ),
                )
              : null,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: ChapterPanelTheme.frameWidth,
                height: ChapterPanelTheme.frameHeight,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(ChapterPanelTheme.frameRadius),
                  child: RemoteImage(
                    chapter.image,
                    size: const Size(ChapterPanelTheme.frameWidth, ChapterPanelTheme.frameHeight),
                    placeholder: const CoverPlaceholder(),
                  ),
                ),
              ),
              const SizedBox(width: ChapterPanelTheme.textGap),
              Expanded(
                child: SizedBox(
                  height: ChapterPanelTheme.frameHeight,
                  child: Stack(
                    children: [
                      _line(
                        ChapterPanelTheme.rowTitleCentre,
                        playing
                            ? Row(
                                children: [
                                  const SizedBox(width: ChapterPanelTheme.barsLead),
                                  // The bars draw 30 frames a second, paused too; the rest of the panel draws none.
                                  RepaintBoundary(
                                    key: const ValueKey('chapter-bars'),
                                    child: Transform.translate(
                                      offset: const Offset(
                                        0,
                                        ChapterPanelTheme.barsCentre - ChapterPanelTheme.rowTitleCentre,
                                      ),
                                      child: PlayingBars(
                                        color: switch ((light, bare)) {
                                          (_, true) => ChapterPanelTheme.sheetBarsInk,
                                          (true, _) => pink,
                                          _ => ChapterPanelTheme.barsInk,
                                        },
                                        height: ChapterPanelTheme.barsHeight,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: ChapterPanelTheme.barsGap),
                                  Flexible(child: title),
                                ],
                              )
                            : title,
                      ),
                      _line(
                        ChapterPanelTheme.rangeCentre,
                        Text(
                          range,
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: ChapterPanelTheme.rangeText,
                            color: light ? ChapterPanelTheme.lightSecondary : BiliColors.panelSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
