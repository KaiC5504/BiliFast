import 'package:bili_core/api.dart';
import 'package:test/test.dart';

const videoPage = 'united.player-video-detail.0.0';

void main() {
  // The values are docs/reference/official-iphone-calls.md's table ("Where a play comes from"), written out.
  test('each place names its from, from_spmid and spmid as the official app does', () {
    const card = FeedCard(
      aid: 1,
      bvid: 'BV1test00001',
      cid: 10,
      title: '',
      cover: '',
      duration: 1,
      views: 0,
      danmaku: 0,
      ownerName: '',
      ownerMid: 42,
      reason: null,
      isVertical: false,
      trackId: 'track-0001',
      flowData: '{"flow_card_type":"made-up"}',
    );
    final recommend = PlaySource.recommend(card);
    final table = <String, (PlaySource, String, String, String)>{
      'recommend': (recommend, '7', 'tm.recommend.0.0', videoPage),
      'recommendInline': (PlaySource.recommendInline(card), '76', 'tm.recommend.0.0', 'tm.recommend.0.0'),
      'related': (PlaySource.related, '2', 'united.player-video-detail.relatedvideo.0', videoPage),
      'search': (PlaySource.search, '3', 'search.search-result.0.0', videoPage),
      'space': (PlaySource.space, '66', 'main.space.0.0', videoPage),
      'spaceDynamic': (PlaySource.spaceDynamic, '6', 'default-value', videoPage),
      'dynamicTab': (PlaySource.dynamicTab, '6', 'dt.dt.video.0', videoPage),
      'history': (PlaySource.history, '64', 'main.my-history.0.0', videoPage),
      'favourites': (PlaySource.favourites, '6', 'playlist.playlist-detail.0.0', videoPage),
      'watchLater': (PlaySource.watchLater, '6', 'main.later-watch.0.0', videoPage),
      'story': (
        PlaySource.story(entry: recommend, entered: false),
        'default-value',
        'tm.recommend.0.0',
        'main.ugc-video-detail-vertical.0.0',
      ),
      'unknown': (PlaySource.unknown, '', '', videoPage),
    };
    for (final MapEntry(key: name, value: (source, from, fromSpmid, spmid)) in table.entries) {
      expect((source.from, source.fromSpmid, source.spmid), (from, fromSpmid, spmid), reason: name);
      expect(source.onVideoPage, !const {'recommendInline', 'story'}.contains(name), reason: name);
    }
    for (final source in [recommend, PlaySource.recommendInline(card)]) {
      expect((source.trackId, source.flowData), ('track-0001', '{"flow_card_type":"made-up"}'));
    }
  });

  test('a related card is played as 相关视频 with its own track id, which the source never shows', () {
    VideoCard card(String? trackId) => VideoCard(
      aid: 1,
      bvid: 'BV1test00001',
      cid: 10,
      title: '',
      cover: '',
      duration: 1,
      ownerMid: 42,
      ownerName: '',
      views: 0,
      danmaku: 0,
      likes: 0,
      trackId: trackId,
    );
    final source = PlaySource.relatedCard(card('track-0002'));
    expect((source.from, source.fromSpmid, source.spmid), ('2', PlaySource.related.fromSpmid, videoPage));
    expect((source.trackId, source.flowData), ('track-0002', null));
    expect('$source ${card('track-0002')}', isNot(contains('track-0002')));
    expect(PlaySource.relatedCard(card(null)), same(PlaySource.related));
  });

  test("a search result goes back with its answer's track id, which the source never shows", () {
    SearchVideo video(String? trackId) => SearchVideo(
      aid: 1,
      bvid: 'BV1test00001',
      title: HighlightedText.plain(''),
      author: '',
      mid: 42,
      cover: '',
      play: 0,
      danmaku: 0,
      duration: 1,
      published: null,
      trackId: trackId,
    );
    final source = PlaySource.searchResult(video('track-0003'));
    expect((source.from, source.fromSpmid, source.spmid), ('3', PlaySource.search.fromSpmid, videoPage));
    expect((source.trackId, source.flowData), ('track-0003', null));
    expect('$source ${video('track-0003')}', isNot(contains('track-0003')));
    expect(PlaySource.searchResult(video(null)), same(PlaySource.search));
  });

  test("竖屏's plays and the ones in place are not on the video page", () {
    expect([PlaySource.related, PlaySource.unknown].map((source) => source.onVideoPage), everyElement(isTrue));
    expect(PlaySource.story(entry: PlaySource.related, entered: true).onVideoPage, isFalse);
    expect(const PlaySource(fromSpmid: '', spmid: PlaySource.recommendPage).onVideoPage, isFalse);
  });

  test("only 竖屏's plays and the ones in place name a history source", () {
    expect(PlaySource.story(entry: PlaySource.search, entered: true).historySource, 'story-single');
    expect(PlaySource.story(entry: PlaySource.search, entered: false).historySource, 'story-series');
    expect(PlaySource.related.historySource, isNull);
  });
}
