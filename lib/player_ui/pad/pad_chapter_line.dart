import 'package:flutter/widgets.dart';

import '../../shared/theme.dart';
import '../../video/player_session.dart';
import '../chrome_drawing.dart';
import '../landscape_chrome.dart' show fullScreenStrut, fullScreenText;
import '../portrait_controls.dart' show ChromeTap;
import '../seek_bar.dart';

/// 章节 · the chapter playing ›, above the bar's left end (08), opening 章节's panel. Its target is as wide as the words
/// and a button's height, the words standing [drop] over its bottom.
class PadChapterLine extends StatelessWidget {
  const PadChapterLine({
    super.key,
    required this.session,
    required this.repaint,
    required this.onTap,
    this.text = PadFullScreenTheme.chapterText,
    this.drop = 0,
  });

  final PlayerSession session;
  final Listenable repaint;
  final VoidCallback onTap;
  final double text;
  final double drop;

  @override
  Widget build(BuildContext context) {
    // The small player has no ambient text style of the full screen's.
    final style = fullScreenText.merge(TextStyle(color: BiliColors.onVideo, fontSize: text, height: 1));
    return ChromeTap(
      label: ChapterPanelTheme.title,
      square: false,
      onTap: onTap,
      child: Container(
        height: BiliMetrics.chromeButton,
        padding: EdgeInsets.only(bottom: drop),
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
    );
  }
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
