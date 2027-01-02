import 'package:bili_core/api.dart' show VideoCard, VideoDetail;
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../app/form_factor.dart';
import '../../shared/theme.dart';
import '../collapsing_player.dart';
import '../pad/pad_page_layout.dart' show padSideways;
import '../page_details.dart';
import '../player_session.dart';
import '../queue/queue_sheet.dart' show QueueBarRoom;
import 'action_row.dart';
import 'collection_row.dart';
import 'part_strip.dart';
import 'related_list.dart';
import 'tag_chips.dart';
import 'title_block.dart';
import 'uploader_row.dart';

/// What 简介 shows of the session's video; the page stops taking it once it leaves.
@immutable
final class IntroContent {
  const IntroContent({
    this.detail,
    this.related = const [],
    this.relatedState = RelatedState.asking,
    this.onRetryRelated,
    this.onMoreRelated,
    this.episodes = const [],
    this.episodesAreParts = false,
    this.detailFailed = false,
    this.onRetryDetail,
  });

  IntroContent.of(PlayerSession session)
    : this(
        detail: session.detail,
        related: session.related,
        relatedState: session.relatedState,
        onRetryRelated: session.retryRelated,
        onMoreRelated: session.moreRelated,
        episodes: session.episodes,
        episodesAreParts: session.episodesAreParts,
        detailFailed: session.detailFailed,
        onRetryDetail: session.retryDetail,
      );

  final VideoDetail? detail;
  final List<VideoCard> related;

  /// The iPad's 推荐 card offers [onRetryRelated] when they failed and says so when there are none; 简介 shows no rows.
  final RelatedState relatedState;
  final VoidCallback? onRetryRelated;

  /// The reader nears the end of [related] ([RelatedEndListener]).
  final VoidCallback? onMoreRelated;
  final List<Episode> episodes;
  final bool episodesAreParts;

  /// The detail never came: 简介 offers 加载失败，点击重试, which calls [onRetryDetail].
  final bool detailFailed;
  final VoidCallback? onRetryDetail;

  @override
  bool operator ==(Object other) =>
      other is IntroContent &&
      other.detail == detail &&
      identical(other.related, related) &&
      other.relatedState == relatedState &&
      other.onRetryRelated == onRetryRelated &&
      other.onMoreRelated == onMoreRelated &&
      listEquals(other.episodes, episodes) &&
      other.episodesAreParts == episodesAreParts &&
      other.detailFailed == detailFailed &&
      other.onRetryDetail == onRetryDetail;

  @override
  int get hashCode => Object.hash(
    detail,
    identityHashCode(related),
    relatedState,
    onRetryRelated,
    onMoreRelated,
    Object.hashAll(episodes),
    episodesAreParts,
    detailFailed,
    onRetryDetail,
  );
}

/// 简介 (03, 18): [IntroHead] and the related videos, two across upright on the iPad. Nothing shows, and nothing spins,
/// until the video's detail arrives; then the column fades up into place. A detail that never came leaves
/// 加载失败，点击重试 in the middle instead. Its list scrolls with the page's primary scroll controller and starts
/// [PlayerReserve] below its top.
class IntroTab extends StatelessWidget {
  const IntroTab({
    super.key,
    required this.content,
    required this.details,
    required this.onSeek,
    required this.onOpenVideo,
    required this.onPlayEpisode,
    required this.onOpenEpisodes,
    required this.onOpenRelated,
    required this.onWatchLater,
  });

  final IntroContent content;
  final PageDetails details;
  final ValueChanged<double> onSeek;

  /// A BV or av id from the description.
  final ValueChanged<String> onOpenVideo;
  final ValueChanged<Episode> onPlayEpisode;

  /// The 选集 sheet.
  final VoidCallback onOpenEpisodes;
  final ValueChanged<VideoCard> onOpenRelated;
  final ValueChanged<VideoCard> onWatchLater;

  @override
  Widget build(BuildContext context) {
    final detail = content.detail;
    final bottom = MediaQuery.paddingOf(context).bottom + PageTheme.introBottom;
    return RelatedEndListener(
      onNear: detail == null || content.related.isEmpty ? null : content.onMoreRelated,
      child: CustomScrollView(
        key: const PageStorageKey('intro-scroll'),
        primary: true,
        slivers: [
          SliverToBoxAdapter(
            child: Builder(builder: (context) => SizedBox(height: PlayerReserve.of(context))),
          ),
          if (detail != null) ...[
            SliverToBoxAdapter(
              child: _Arrival(
                key: ValueKey(detail.bvid),
                child: IntroHead(
                  content: content,
                  details: details,
                  onSeek: onSeek,
                  onOpenVideo: onOpenVideo,
                  onPlayEpisode: onPlayEpisode,
                  onOpenEpisodes: onOpenEpisodes,
                ),
              ),
            ),
            RelatedSliver(cards: content.related, onOpen: onOpenRelated, onWatchLater: onWatchLater),
          ] else if (content.detailFailed && content.onRetryDetail != null)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(child: IntroRetryLine(onRetry: content.onRetryDetail!)),
            ),
          SliverToBoxAdapter(
            child: Builder(builder: (context) => SizedBox(height: QueueBarRoom.of(context))),
          ),
          SliverToBoxAdapter(child: SizedBox(height: bottom)),
          const ReserveRoom(),
        ],
      ),
    );
  }
}

/// 简介 without the related videos: the uploader, the title block, the action row once the actions exist, the parts or
/// the 合集, and the topic and BGM chips. Each section keeps its own gap above and its own gutters. On the iPad the title
/// comes first, all at the card's sizes. Empty until the detail arrives.
class IntroHead extends StatelessWidget {
  const IntroHead({
    super.key,
    required this.content,
    required this.details,
    required this.onSeek,
    required this.onOpenVideo,
    required this.onPlayEpisode,
    required this.onOpenEpisodes,
    this.trailing,
  });

  final IntroContent content;
  final PageDetails details;
  final ValueChanged<double> onSeek;
  final ValueChanged<String> onOpenVideo;
  final ValueChanged<Episode> onPlayEpisode;
  final VoidCallback onOpenEpisodes;

  /// Ends the uploader's row: the iPad's 点我发弹幕 sideways.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final detail = content.detail;
    if (detail == null) return const SizedBox.shrink();
    final pad = FormFactor.of(context).isPad;
    final column = ListenableBuilder(
      listenable: details,
      builder: (context, _) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: _sections(detail, pad: pad),
      ),
    );
    if (!pad) return column;
    return Padding(
      padding: EdgeInsets.only(
        top: padSideways(context) ? PadIslandTheme.infoTop : PadBodyTheme.uprightTop,
        bottom: PadBodyTheme.bottom,
      ),
      child: column,
    );
  }

  List<Widget> _sections(VideoDetail detail, {required bool pad}) {
    final actions = details.actions;
    final season = detail.season;
    final gutter = pad ? PadIslandTheme.infoInset : BiliMetrics.gutter;
    final uploader = UploaderRow(
      metrics: pad ? UploaderMetrics.pad : UploaderMetrics.phone,
      detail: detail,
      card: details.uploader,
      actions: actions,
      trailing: trailing,
    );
    final title = TitleBlock(
      metrics: pad ? TitleMetrics.pad : TitleMetrics.phone,
      detail: detail,
      online: details.online,
      tags: details.tags,
      onSeek: onSeek,
      onOpenVideo: onOpenVideo,
    );
    return [
      if (pad) ...[title, uploader] else ...[uploader, title],
      if (actions != null) ActionRow(actions: actions, metrics: pad ? ActionRowMetrics.pad : ActionRowMetrics.phone),
      if (content.episodesAreParts && content.episodes.isNotEmpty)
        PartStrip(parts: content.episodes, onChoose: onPlayEpisode, onOpenList: onOpenEpisodes, gutter: gutter)
      else if (season != null)
        CollectionRow(title: season.title, episodes: content.episodes, onOpen: onOpenEpisodes, gutter: gutter),
      TagChips(tags: details.tags, gutter: gutter),
    ];
  }
}

/// 加载失败，点击重试 where 简介 would be, for a detail that never came; the 竖屏 sheet's 简介 shows it too, and the iPad's
/// 推荐 card for its videos.
class IntroRetryLine extends StatelessWidget {
  const IntroRetryLine({super.key, required this.onRetry});

  final VoidCallback onRetry;

  /// The line's words, in [color].
  static TextStyle style(Color color) => TextStyle(
    fontFamily: BiliFonts.family,
    fontFamilyFallback: BiliFonts.fallback,
    fontSize: CommentListTheme.footerText,
    color: color,
    height: CommentListTheme.footerLine / CommentListTheme.footerText,
    leadingDistribution: TextLeadingDistribution.even,
    letterSpacing: 0,
  );

  @override
  Widget build(BuildContext context) => Semantics(
    key: const ValueKey('intro-retry'),
    button: true,
    label: '加载失败，点击重试',
    onTap: onRetry,
    excludeSemantics: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onRetry,
      child: Padding(
        padding: const EdgeInsets.all(CommentListTheme.footerPadding),
        child: Text.rich(
          TextSpan(
            children: [
              TextSpan(text: '加载失败，', style: style(CommentListTheme.retryInk)),
              TextSpan(text: '点击重试', style: style(CommentListTheme.retryAction)),
            ],
          ),
          textAlign: TextAlign.center,
        ),
      ),
    ),
  );
}

/// Fades the column in and lifts it the last few points, once per video, as the official page settles.
class _Arrival extends StatelessWidget {
  const _Arrival({super.key, required this.child});

  final Widget child;

  static const _duration = Duration(milliseconds: 280);

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: _duration,
      curve: Curves.easeOutCubic,
      child: child,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, (1 - t) * PageTheme.introRise), child: child),
      ),
    );
  }
}
