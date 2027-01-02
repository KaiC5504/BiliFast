import 'package:bili_core/api.dart';
import 'package:test/test.dart';

import 'app_signer_test.dart' show makeClient;
import 'fake_http.dart';
import 'official_feed_test.dart' show dislikeCard, notInterested;
import 'report_api_test.dart' show report, tokenOf;
import 'space_api_test.dart' show seasonChip, seriesChip;
import 'ticket_call_test.dart' show phone;

const agent =
    'bili-universal/92301100 CFNetwork/1.0 Darwin/25.4.0 os/ios model/iPhone 15 Pro mobi_app/iphone '
    'build/92301100 osVer/26.4.1 network/2 channel/pink_overseas';

const source = PlaySource.related;

/// Every call the iPhone identity makes: its path, whether it leaves by the newer stack, and the call.
final calls = <(String, bool, Future<void> Function(BiliClient))>[
  ('/x/v2/feed/index', true, (client) => client.officialFeed(index: 0, flush: FeedFlush.cold)),
  ('/x/v2/view/like', true, (client) => client.officialLike(aid: 1, on: true, source: source)),
  ('/x/v2/space', true, (client) => client.ownSpace(mid: 7)),
  ('/x/v2/space', true, (client) => client.space(mid: 8)),
  ('/x/v2/space/archive/cursor', true, (client) => client.spaceVideos(mid: 8, order: SpaceOrder.latest)),
  ('/x/v2/space/season/videos', false, (client) => client.spaceChipVideos(mid: 8, chip: seasonChip)),
  ('/x/v2/space/series', false, (client) => client.spaceChipVideos(mid: 8, chip: seriesChip)),
  ('/x/v2/space/bangumi', false, (client) => client.spaceBangumi(mid: 7, page: 1)),
  ('/x/v2/view/coin/add', false, (client) => client.officialCoin(aid: 1, multiply: 1, alsoLike: false, source: source)),
  ('/x/v2/view/dislike', false, (client) => client.officialDislike(aid: 1, on: true)),
  ('/x/feed/dislike', false, (client) => client.feedDislike(dislikeCard(), notInterested)),
  ('/x/feed/dislike/cancel', false, (client) => client.feedDislikeCancel(dislikeCard(), notInterested)),
  ('/x/report/heartbeat/mobile', false, (client) => client.mobileHeartbeat(report())),
  (
    '/x/v2/history/report',
    false,
    (client) => client.historyReport(aid: 1, cid: 2, progress: 3, duration: 4, startTs: 5),
  ),
  ('/x/v2/feed/index/story', false, (client) => client.storyFeed(aid: 1, cid: 2, page: 1, entry: source)),
  ('/xlive/app-interface/v2/index/feed', false, (client) => client.liveFeed(page: 1)),
  (
    '/xlive/app-interface/v2/second/getList',
    false,
    (client) => client.liveArea(const LiveArea(id: 1, parentId: 2, name: ''), page: 1),
  ),
  ('/x/resource/show/skin', false, (client) => client.skin()),
  ('/x/passport-login/oauth2/refresh_token', false, (client) => client.renewAppToken()),
];

void main() {
  /// [call]'s one request, whatever its answer is taken for, from a phone that isn't the recorded one.
  Future<(HTTPRequest, Map<String, String>, BiliClient)> sentBy(Future<void> Function(BiliClient) call) async {
    final http = FakeHTTP()..answer = (_) => (200, '{"code":0,"message":"0","ttl":1}');
    final client = makeClient(http)
      ..appToken = tokenOf(OfficialIdentity.iphone)
      ..appBuvid = 'DEVICE'
      ..phoneFacts = phone;
    try {
      await call(client);
    } on BiliError {
      // An answer without data, which some calls refuse.
    }
    final request = http.requests.single;
    return (request, request.method == 'GET' ? http.query(request) : formFields(http.bodyText(request)), client);
  }

  test("every official call's headers and locale are its networking stack's", () async {
    for (final (path, newer, call) in calls) {
      final (request, fields, client) = await sentBy(call);
      expect(request.url.path, path);
      expect(request.headers, {
        'User-Agent': newer ? '$agent request_type/ktor' : agent,
        'Accept': path == '/x/v2/view/like' ? 'application/json' : '*/*',
        if (newer) ...{'engine': 'ignet_http', 'Accept-Charset': 'UTF-8'},
        if (request.method == 'POST')
          'Content-Type': newer
              ? 'application/x-www-form-urlencoded; charset=UTF-8'
              : 'application/x-www-form-urlencoded',
        'app-key': 'iphone',
        'env': 'prod',
        'buvid': 'DEVICE',
        'session_id': client.appSessionId,
      }, reason: path);
      expect(fields['s_locale'], newer ? 'en_GB' : 'zh-Hans_CN', reason: path);
      expect(fields['c_locale'], 'zh-Hans_CN', reason: path);
    }
  });

  test('推荐, 竖屏 and 直播 name the phone they are asked from', () async {
    const screen = '{"short_edge":"1179","long_edge":"2556"}';
    final (_, feed, _) = await sentBy((client) => client.officialFeed(index: 0, flush: FeedFlush.cold));
    expect((feed['device_name'], feed['player_extra_content']), ('iPhone 15 Pro', screen));
    final (_, story, _) = await sentBy((client) => client.storyFeed(aid: 1, cid: 2, page: 1, entry: source));
    expect(story['player_extra_content'], screen);
    final (_, live, _) = await sentBy((client) => client.liveFeed(page: 1));
    expect(live['device_name'], 'iPhone 15 Pro');
  });
}
