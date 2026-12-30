import 'package:flutter/widgets.dart';

import '../shared/theme.dart';
import '../video/player_session.dart';
import 'chrome_drawing.dart';
import 'landscape_chrome.dart' show fullScreenStrut, fullScreenText;
import 'portrait_controls.dart' show ChromeTap;
import 'seek_bar.dart';

/// What [ChapterLine] draws differently in the places it stands: the words in a box [box] tall, [inkDrop] lower in it
/// than the font puts them, the room [beforeDot] and [afterDot] adds round the · between them, and the ›.
final class ChapterLineLook {
  const ChapterLineLook._({
    required this.text,
    this.weight,
    required this.box,
    this.beforeDot,
    this.afterDot,
    this.inkDrop = 0,
    required this.chevron,
    required this.chevronGap,
    required this.chevronStroke,
  });

  const ChapterLineLook._pad(double text)
    : this._(
        text: text,
        box: PadFullScreenTheme.chapterBox,
        inkDrop: PadFullScreenTheme.chapterDrop,
        chevron: const Size(PadFullScreenTheme.chapterChevronWidth, PadFullScreenTheme.chapterChevronHeight),
        chevronGap: PadFullScreenTheme.chapterChevronGap,
        chevronStroke: PadFullScreenTheme.chapterChevronStroke,
      );

  /// The iPad's full screen (ipad/08), and its page's player.
  static const padFullScreen = ChapterLineLook._pad(PadFullScreenTheme.chapterText);
  static const padPage = ChapterLineLook._pad(PadInlineControlsTheme.chapterText);

  /// The iPhone's small player (277).
  static const phone = ChapterLineLook._(
    text: BiliMetrics.chapterLineFont,
    weight: BiliMetrics.chapterLineWeight,
    box: BiliMetrics.chapterLineBox,
    beforeDot: BiliMetrics.chapterLineBeforeDot,
    afterDot: BiliMetrics.chapterLineAfterDot,
    chevron: Size(BiliMetrics.chapterChevronWidth, BiliMetrics.chapterChevronHeight),
    chevronGap: BiliMetrics.chapterChevronGap,
    chevronStroke: BiliMetrics.chapterChevronStroke,
  );

  final double text;
  final FontWeight? weight;
  final double box;
  final double? beforeDot;
  final double? afterDot;
  final double inkDrop;
  final Size chevron;
  final double chevronGap;
  final double chevronStroke;
}

/// 章节 · the chapter playing ›, above the bar's left end (277, ipad/08), opening 章节's panel. Its target is as wide as
/// the words and a button's height, the words standing [drop] over its bottom; only a still tap is its own, a drag or a
/// hold from it the player's.
class ChapterLine extends StatelessWidget {
  const ChapterLine({
    super.key,
    required this.session,
    required this.repaint,
    required this.onTap,
    required this.look,
    this.drop = 0,
  });

  final PlayerSession session;
  final Listenable repaint;
  final VoidCallback onTap;
  final ChapterLineLook look;
  final double drop;

  @override
  Widget build(BuildContext context) {
    // The small player has no ambient text style of the full screen's.
    final style = fullScreenText.merge(
      TextStyle(color: BiliColors.onVideo, fontSize: look.text, fontWeight: look.weight, height: 1),
    );
    return ChromeTap(
      label: ChapterPanelTheme.title,
      square: false,
      shared: true,
      onTap: onTap,
      child: Container(
        height: BiliMetrics.chromeButton,
        padding: EdgeInsets.only(bottom: drop),
        child: Align(
          alignment: Alignment.bottomLeft,
          widthFactor: 1,
          child: SizedBox(
            height: look.box,
            child: ListenableBuilder(
              listenable: repaint,
              builder: (context, _) {
                final title = SeekBar.chapterTitle(session.chapters, session.position);
                return Transform.translate(
                  offset: Offset(0, look.inkDrop),
                  child: Row(
                    key: const ValueKey('chapter-words'),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text.rich(
                          TextSpan(
                            text: ChapterPanelTheme.title,
                            children: [
                              if (title != null) ...[
                                // Spacing goes after a letter: this space's stands before the ·.
                                TextSpan(
                                  text: ' ',
                                  style: TextStyle(letterSpacing: look.beforeDot),
                                ),
                                const TextSpan(text: '·'),
                                TextSpan(
                                  text: ' ',
                                  style: TextStyle(letterSpacing: look.afterDot),
                                ),
                                TextSpan(text: title),
                              ],
                            ],
                          ),
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                          style: style,
                          strutStyle: fullScreenStrut(style),
                        ),
                      ),
                      SizedBox(width: look.chevronGap),
                      CustomPaint(size: look.chevron, painter: _ChevronPainter(look.chevronStroke)),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// The chapter line's ›.
class _ChevronPainter extends CustomPainter {
  const _ChevronPainter(this.stroke);

  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final inset = stroke / 2;
    canvas.drawPath(
      Path()
        ..moveTo(inset, inset)
        ..lineTo(size.width - inset, size.height / 2)
        ..lineTo(inset, size.height - inset),
      chromeLine(BiliColors.onVideo, stroke),
    );
  }

  @override
  bool shouldRepaint(_ChevronPainter oldDelegate) => oldDelegate.stroke != stroke;
}
