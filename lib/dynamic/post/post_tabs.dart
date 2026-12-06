import 'package:bili_core/logic.dart' show CountFormat;
import 'package:flutter/widgets.dart';

import '../../shared/theme.dart';
import 'post_author.dart';

/// The post page's two lists.
enum PostTab { comments, reactions }

/// 评论 N and 赞和转发 N over the post's lists (132, 140, 306), under the bar once the post has scrolled away (134):
/// [chosen] pink over its underline, the other grey.
class PostTabs extends StatelessWidget {
  const PostTabs({
    super.key,
    required this.comments,
    required this.reactions,
    required this.chosen,
    required this.onComments,
    required this.onReactions,
  });

  final int comments;
  final int reactions;
  final PostTab chosen;
  final VoidCallback onComments;
  final VoidCallback onReactions;

  static String label(String name, int count) => count > 0 ? '$name ${CountFormat.short(count)}' : name;

  @override
  Widget build(BuildContext context) {
    const half = DynamicPostTheme.tabSpacing / 2;
    return ColoredBox(
      color: DynamicPostTheme.page,
      child: SizedBox(
        height: DynamicPostTheme.tabsHeight,
        child: Stack(
          children: [
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: DynamicPostTheme.tabHairline,
              child: ColoredBox(color: DynamicPostTheme.tabRule),
            ),
            Positioned(
              left: DynamicPostTheme.tabFirst - half,
              top: 0,
              bottom: 0,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Tab(
                    key: const ValueKey('post-tab-comments'),
                    label: label('评论', comments),
                    chosen: chosen == PostTab.comments,
                    onTap: onComments,
                  ),
                  _Tab(
                    key: const ValueKey('post-tab-reactions'),
                    label: label('赞和转发', reactions),
                    chosen: chosen == PostTab.reactions,
                    onTap: onReactions,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({super.key, required this.label, required this.chosen, required this.onTap});

  final String label;
  final bool chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const half = DynamicPostTheme.tabSpacing / 2;
    final style = postStyle(DynamicPostTheme.tabText, chosen ? DynamicPostTheme.tabChosen : DynamicPostTheme.tabInk);
    return Semantics(
      button: true,
      selected: chosen,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: half),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Text(label, maxLines: 1, softWrap: false, style: style),
              if (chosen)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: DynamicPostTheme.tabHairline,
                  height: DynamicPostTheme.tabUnderline,
                  child: ColoredBox(key: const ValueKey('post-tab-underline'), color: DynamicPostTheme.tabChosen),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
