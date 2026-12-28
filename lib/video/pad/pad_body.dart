import 'package:bili_core/api.dart' show VideoCard;
import 'package:flutter/widgets.dart';

import '../../danmaku/danmaku_session.dart';
import '../../shared/theme.dart';
import '../intro/action_row.dart';
import '../intro/collection_row.dart';
import '../intro/intro_tab.dart';
import '../intro/part_strip.dart';
import '../intro/related_list.dart';
import '../intro/tag_chips.dart';
import '../intro/title_block.dart';
import '../intro/uploader_row.dart';
import '../page_details.dart';
import '../page_session.dart' show PagePlayerSession;
import '../page_tabs.dart' show DanmakuMark;
import '../player_prefs.dart';
import '../player_session.dart';

/// The iPad's info card's insides, 简介 without the related videos: the iPhone's sections at the card's sizes, the
/// title first. Sideways 点我发弹幕 ends the uploader's row; upright the field is the switch's row's, and 推荐
/// follows under a hairline.
class PadIntroHead extends StatelessWidget {
  const PadIntroHead({
    super.key,
    required this.content,
    required this.details,
    required this.onSeek,
    required this.onOpenVideo,
    required this.onPlayEpisode,
    required this.onOpenEpisodes,
    this.player,
    this.danmaku,
  });

  final IntroContent content;
  final PageDetails details;
  final ValueChanged<double> onSeek;
  final ValueChanged<String> onOpenVideo;
  final ValueChanged<Episode> onPlayEpisode;
  final VoidCallback onOpenEpisodes;

  /// The page's session, for the 弹 toggle sideways; before it exists the toggle shows the saved switch.
  final PlayerSession? player;

  /// The page's danmaku, which 点我发弹幕 opens the send bar of.
  final DanmakuSession? danmaku;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final sideways = size.width > size.height;
    return ListenableBuilder(
      listenable: details,
      builder: (context, _) {
        final detail = content.detail;
        if (detail == null) return const SizedBox.shrink();
        final actions = details.actions;
        final season = detail.season;
        const gutter = PadIslandTheme.infoInset;
        return Padding(
          padding: EdgeInsets.only(
            top: sideways ? PadIslandTheme.infoTop : PadBodyTheme.uprightTop,
            bottom: PadBodyTheme.bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TitleBlock(
                metrics: TitleMetrics.pad,
                detail: detail,
                online: details.online,
                tags: details.tags,
                onSeek: onSeek,
                onOpenVideo: onOpenVideo,
              ),
              UploaderRow(
                metrics: UploaderMetrics.pad,
                detail: detail,
                card: details.uploader,
                actions: actions,
                trailing: sideways ? PadDanmakuEntry(player: player, danmaku: danmaku) : null,
              ),
              if (actions != null) ActionRow(actions: actions, metrics: ActionRowMetrics.pad),
              if (content.episodesAreParts && content.episodes.isNotEmpty)
                PartStrip(parts: content.episodes, onChoose: onPlayEpisode, onOpenList: onOpenEpisodes, gutter: gutter)
              else if (season != null)
                CollectionRow(title: season.title, episodes: content.episodes, onOpen: onOpenEpisodes, gutter: gutter),
              TagChips(tags: details.tags, gutter: gutter),
            ],
          ),
        );
      },
    );
  }
}

/// 推荐 in the iPad's right card sideways: one column on the primary scroll controller, or in the card's middle
/// 加载失败，点击重试, or that there is nothing.
class PadRelatedColumn extends StatelessWidget {
  const PadRelatedColumn({
    super.key,
    required this.cards,
    required this.onOpen,
    required this.onWatchLater,
    this.state = RelatedState.loaded,
    this.onRetry,
  });

  final List<VideoCard> cards;
  final RelatedState state;
  final VoidCallback? onRetry;
  final ValueChanged<VideoCard> onOpen;
  final ValueChanged<VideoCard> onWatchLater;

  @override
  Widget build(BuildContext context) => CustomScrollView(
    key: const PageStorageKey('pad-related'),
    primary: true,
    slivers: [
      if (cards.isNotEmpty) ...[
        RelatedSliver(cards: cards, onOpen: onOpen, onWatchLater: onWatchLater, column: true),
        SliverToBoxAdapter(child: SizedBox(height: MediaQuery.paddingOf(context).bottom + PageTheme.introBottom)),
      ] else if (_note case final note?)
        SliverFillRemaining(hasScrollBody: false, child: Center(child: note)),
    ],
  );

  Widget? get _note => switch ((state, onRetry)) {
    (RelatedState.failed, final retry?) => IntroRetryLine(onRetry: retry),
    (RelatedState.loaded, _) => Text(
      '这里还什么都没有呢～',
      key: const ValueKey('related-empty'),
      style: IntroRetryLine.style(CommentListTheme.footerInk),
    ),
    _ => null,
  };
}

/// The page's 点我发弹幕 and 弹 toggle, following the session's switch and the send bar: at the end of the uploader's row
/// sideways, of the switch's row upright.
class PadDanmakuEntry extends StatelessWidget {
  const PadDanmakuEntry({super.key, required this.player, required this.danmaku});

  /// Null before it exists: the toggle then shows the saved switch.
  final PlayerSession? player;
  final DanmakuSession? danmaku;

  @override
  Widget build(BuildContext context) {
    final player = this.player;
    final danmaku = this.danmaku;
    final still = MediaQuery.disableAnimationsOf(context);
    return ListenableBuilder(
      listenable: Listenable.merge([?player, ?danmaku, ?danmaku?.sendOpen]),
      builder: (context, _) {
        final closed = danmaku?.closed ?? false;
        return PadDanmakuCapsule(
          on: player?.danmakuOn ?? PagePlayerSession.danmakuAtStart(PlayerPrefs.shared),
          onToggle: player == null ? null : () => player.setDanmakuOn(!player.danmakuOn),
          onSend: closed ? null : () => danmaku?.openSend(),
          text: closed ? 'UP主已关闭弹幕' : ((danmaku?.sendOpen.value ?? false) ? '弹幕输入中' : '点我发弹幕'),
          duration: still ? Duration.zero : const Duration(milliseconds: 250),
        );
      },
    );
  }
}

/// The iPad's 点我发弹幕 joined to the 弹 toggle, or the toggle alone in a grey capsule while danmaku is off, as the
/// iPhone's tab row does it.
class PadDanmakuCapsule extends StatelessWidget {
  const PadDanmakuCapsule({
    super.key,
    required this.on,
    required this.onToggle,
    required this.onSend,
    required this.text,
    required this.duration,
  });

  final bool on;
  final VoidCallback? onToggle;

  /// Null while the uploader has danmaku closed.
  final VoidCallback? onSend;
  final String text;
  final Duration duration;

  static const _curve = Curves.easeOutCubic;
  static const _fieldWidth = PadBodyTheme.capsuleWidth - PadBodyTheme.capsuleToggle;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    key: const ValueKey('pad-danmaku-capsule'),
    duration: duration,
    curve: _curve,
    width: on ? PadBodyTheme.capsuleWidth : PadBodyTheme.capsuleToggle,
    height: PadBodyTheme.capsuleHeight,
    clipBehavior: Clip.antiAlias,
    decoration: ShapeDecoration(color: PageTheme.chipFill, shape: const StadiumBorder()),
    foregroundDecoration: ShapeDecoration(
      shape: StadiumBorder(
        side: BorderSide(color: BiliColors.divider, width: PadBodyTheme.capsuleBorder),
      ),
    ),
    child: Row(
      children: [
        Expanded(child: _field()),
        _toggle(),
      ],
    ),
  );

  Widget _field() {
    final style = TextStyle(
      fontFamily: BiliFonts.family,
      fontSize: PadBodyTheme.capsuleText,
      color: BiliColors.secondaryText,
      height: 1.2,
      letterSpacing: 0,
    );
    return ClipRect(
      child: OverflowBox(
        minWidth: _fieldWidth,
        maxWidth: _fieldWidth,
        alignment: Alignment.centerRight,
        child: AnimatedOpacity(
          opacity: on ? 1 : 0,
          duration: duration,
          child: ExcludeSemantics(
            excluding: !on,
            child: Semantics(
              key: const ValueKey('danmaku-send'),
              button: onSend != null,
              label: text,
              onTap: on ? onSend : null,
              excludeSemantics: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: on ? onSend : null,
                child: Padding(
                  padding: const EdgeInsets.only(left: PadBodyTheme.capsuleTextLead),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: AnimatedSwitcher(
                      duration: duration,
                      child: Text(
                        text,
                        key: ValueKey(text),
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.clip,
                        style: style,
                        strutStyle: BiliFonts.strut(style),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _toggle() => AnimatedContainer(
    duration: duration,
    curve: _curve,
    width: PadBodyTheme.capsuleToggle,
    color: on ? BiliColors.card : PageTheme.chipFill,
    child: Semantics(
      key: const ValueKey('danmaku-toggle'),
      button: true,
      toggled: on,
      label: on ? '关闭弹幕' : '开启弹幕',
      onTap: onToggle,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onToggle,
        child: Center(
          child: AnimatedSwitcher(
            duration: duration,
            child: DanmakuMark(key: ValueKey(on), on: on),
          ),
        ),
      ),
    ),
  );
}
