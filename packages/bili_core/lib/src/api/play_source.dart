import 'feed_models.dart';
import 'search_models.dart';
import 'video_models.dart';

/// Where a video was opened from and the page it plays on, as the official app's watch reports, 点赞 and 投币 name them.
final class PlaySource {
  const PlaySource({
    required this.fromSpmid,
    this.from = '',
    this.trackId,
    this.flowData,
    this.spmid = videoPage,
    this.historySource,
  });

  /// A 推荐 card: the feed's own track id and flow data go back with every report of the play.
  PlaySource.recommend(FeedCard card)
    : this(fromSpmid: recommendPage, from: '7', trackId: card.trackId, flowData: card.flowData);

  /// A video of 竖屏's feed, entered from [entry]: the page 竖屏 was entered from stays the `from_spmid`, the item's
  /// own track data goes back, and the history report names the video 竖屏 was [entered] on apart from the ones
  /// swiped to.
  PlaySource.story({required PlaySource entry, required bool entered, String? trackId, String? flowData})
    : this(
        fromSpmid: entry.fromSpmid,
        from: 'default-value',
        trackId: trackId,
        flowData: flowData,
        spmid: verticalPage,
        historySource: entered ? 'story-single' : 'story-series',
      );

  /// 推荐's big card playing where it stands, which counts as a play of its own.
  PlaySource.recommendInline(FeedCard card)
    : this(
        fromSpmid: recommendPage,
        from: '76',
        trackId: card.trackId,
        flowData: card.flowData,
        spmid: recommendPage,
        historySource: 'tianma-inline',
      );

  /// 相关视频 under the video playing.
  static const related = PlaySource(fromSpmid: 'united.player-video-detail.relatedvideo.0', from: '2');

  /// [related] from [card], whose own track id goes back with the play when the list gave it one.
  factory PlaySource.relatedCard(VideoCard card) => card.trackId == null
      ? related
      : PlaySource(fromSpmid: related.fromSpmid, from: related.from, trackId: card.trackId);

  /// A search result. The official app names a video inside an ad row 6 instead.
  static const search = PlaySource(fromSpmid: 'search.search-result.0.0', from: '3');

  /// [search] from [video], whose answer's track id goes back with the play when it had one.
  factory PlaySource.searchResult(SearchVideo video) => video.trackId == null
      ? search
      : PlaySource(fromSpmid: search.fromSpmid, from: search.from, trackId: video.trackId);

  /// A space's videos.
  static const space = PlaySource(fromSpmid: 'main.space.0.0', from: '66');

  /// A space's 动态.
  static const spaceDynamic = PlaySource(fromSpmid: 'default-value', from: '6');

  /// The 动态 tab.
  static const dynamicTab = PlaySource(fromSpmid: 'dt.dt.video.0', from: '6');

  static const history = PlaySource(fromSpmid: 'main.my-history.0.0', from: '64');

  static const favourites = PlaySource(fromSpmid: 'playlist.playlist-detail.0.0', from: '6');

  /// 稍后再看.
  static const watchLater = PlaySource(fromSpmid: 'main.later-watch.0.0', from: '6');

  /// Opened from a place whose `from_spmid` hasn't been read from the official app.
  static const unknown = PlaySource(fromSpmid: '');

  static const recommendPage = 'tm.recommend.0.0';
  static const videoPage = 'united.player-video-detail.0.0';
  static const verticalPage = 'main.ugc-video-detail-vertical.0.0';

  final String fromSpmid;

  /// The official `from` code, '' when unknown.
  final String from;
  final String? trackId;

  /// The card's `report_flow_data`, sent back as it came.
  final String? flowData;

  /// The page the video plays on.
  final String spmid;

  /// Whether the iPhone app asks for the video and its streams by its own calls: it does on the video page alone, never
  /// for 竖屏 or 推荐's card in place, whose danmaku it asks for all the same.
  bool get onVideoPage => spmid == videoPage;

  /// The history report's `source`; null leaves it out, as the official app does for the video page.
  final String? historySource;
}
