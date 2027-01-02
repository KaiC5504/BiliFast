import 'dart:async';
import 'dart:io' show SocketException;
import 'dart:typed_data';

import 'package:bili_core/api.dart';
import 'package:bili_core/devlog.dart';
import 'package:bili_core/src/api/phone_call.dart' show LeftToWebsite;
import 'package:bili_core/src/api/phone_lists.dart' show PhoneHistory;
import 'package:bili_core/src/api/phone_search.dart';
import 'package:bili_core/src/danmaku/protobuf_reader.dart' show ProtobufError;
import 'package:bili_core/src/shared/protobuf_message.dart';
import 'package:test/test.dart';

import 'fake_http.dart';
import 'phone_search_answer.dart';
import 'search_fixtures.dart';

typedef _A = PhoneSearchAnswer;

const _all = '/x/web-interface/wbi/search/all/v2';
const _default = '/x/web-interface/wbi/search/default';
const _hot = '/x/v2/search/trending/ranking';
const _discovery = '/x/v2/search/recommend';

void main() {
  group('the message', () {
    ProtobufMessage request({String? after, String? fromTrackId, Duration offset = const Duration(hours: 8)}) =>
        ProtobufMessage(
          PhoneSearch.request(
            keyword: '测试',
            phone: PhoneFacts.recorded,
            offset: offset,
            after: after,
            fromTrackId: fromTrackId,
          ),
        );

    test("a typed word's first page: the word, the hours from UTC, 20 rows and the player, and nothing unknown", () {
      final message = request();
      expect((message.text(1), message.number(8)), ('测试', 8));
      final paging = message.message(10)!;
      expect([paging.number(1), paging.texts(2)], [20, isEmpty]);
      final player = message.message(11)!;
      expect((player.number(1), player.number(3), player.number(5), player.number(7)), (116, 17364, 1, 1));
      expect([for (final edge in player.messages(8)) edge.text(1)], ['short_edge', 'long_edge']);
      for (final field in [2, 3, 4, 5, 6, 7, 9, 12, 20]) {
        expect([message.number(field), message.texts(field)], [null, isEmpty], reason: '$field');
      }
    });

    test("a later page hands the mark back, and the grey word's track goes as from_trackid", () {
      final message = request(after: 'MARK-1', fromTrackId: 'WORD-TRACK');
      expect(message.message(10)!.text(2), 'MARK-1');
      final [pair] = message.messages(12);
      expect((pair.text(1), pair.text(2)), ('from_trackid', 'WORD-TRACK'));
    });

    test('west of UTC the hours are negative, and at UTC they are left out', () {
      expect(request(offset: const Duration(hours: -5)).number(8), -5);
      expect(request(offset: Duration.zero).number(8), isNull);
    });
  });

  group('the answer', () {
    test('keeps the video rows, each with what a row draws and its track', () {
      final page = PhoneSearch.read(
        _A.page([_A.other(23), _A.video(101), _A.other(25), _A.other(52), _A.video(102), _A.other(42)], next: 'MARK-1'),
        page: 1,
      );
      expect([for (final video in page.items) video.aid], [101, 102]);
      expect((page.page, page.next, page.hasMore), (1, 'MARK-1', true));
      final video = page.items.first;
      expect(
        video,
        SearchVideo(
          aid: 101,
          bvid: avToBv(101),
          title: const HighlightedText([
            HighlightRun('第101个'),
            HighlightRun('测试', highlighted: true),
            HighlightRun('&视频'),
          ]),
          author: '测试UP',
          mid: 4242,
          face: 'https://i0.hdslb.com/bfs/face/made-up.jpg',
          cover: 'https://i0.hdslb.com/bfs/archive/101.jpg',
          play: 12000,
          danmaku: 34,
          duration: 3723,
          published: DateTime.fromMillisecondsSinceEpoch(1760000000 * 1000),
          trackId: 'TRACK-A',
        ),
      );
    });

    test("a row without a track of its own takes the answer's", () {
      final page = PhoneSearch.read(_A.page([_A.video(101, track: '')], track: 'TRACK-B'), page: 1);
      expect(page.items.single.trackId, 'TRACK-B');
    });

    test('rows without a video are an empty page that still says whether more follow', () {
      for (final next in ['MARK-1', '']) {
        final page = PhoneSearch.read(_A.page([_A.other(25)], next: next), page: 1);
        expect([page.items, page.hasMore], [isEmpty, next.isNotEmpty]);
      }
    });

    test('a mark that comes back unchanged ends the search', () {
      final same = PhoneSearch.read(_A.page([_A.other(25)], next: 'MARK-1'), page: 2, after: 'MARK-1');
      expect(same.hasMore, isFalse);
    });

    test('a page without a row, and videos that can\'t be read, are no answer', () {
      expect(() => PhoneSearch.read(_A.page([]), page: 1), throwsA(isA<LeftToWebsite>()));
      expect(
        () => PhoneSearch.read(_A.page([], next: 'MARK-2'), page: 2, after: 'MARK-1'),
        throwsA(isA<LeftToWebsite>()),
      );
      expect(() => PhoneSearch.read(_A.page([_A.video(0)]), page: 1), throwsA(isA<DecodeError>()));
      expect(() => PhoneSearch.read(Uint8List.fromList([0xFF, 0xFF]), page: 1), throwsA(isA<ProtobufError>()));
    });
  });

  late FakeHTTP http;
  late MemorySink log;
  late BiliClient client;

  setUp(() {
    http = FakeHTTP();
    log = MemorySink();
    client = _A.client(http, log: log);
    http.routes[_all] = (200, _A.webVideos([201, 202]));
    http.routes[_default] = (200, SearchFixtures.defaultWord);
    http.routes[_hot] = (200, SearchFixtures.trending);
    http.routes[_discovery] = (200, SearchFixtures.recommend);
  });

  group('the grey word', () {
    test('comes with its track, asked as at launch, without the website or its cookies', () async {
      http.dataRoutes[_A.defaultPath] = _A.framed(_A.word);
      expect(
        await client.searchDefaultWord(),
        const SearchDefaultWord(keyword: '默认词', showName: '默认词 ·2小时前更新', trackId: 'WORD-TRACK'),
      );
      expect(_A.asked(http), ['WORD']);
      final message = _A.sent(http.requests.single);
      expect((message.number(1), message.number(2), message.text(5)), (1, 2, 'tm'));
    });

    test("is the website's, its cookies first, when the iPhone app's has none or fails", () async {
      http.dataRoutes[_A.defaultPath] = _A.framed(Uint8List.fromList([0x28, 1]));
      const web = SearchDefaultWord(keyword: '测试默认词全名', showName: '测试默认词');
      expect(await client.searchDefaultWord(), web);
      expect(_A.asked(http), ['WORD', 'cookies', 'word']);
      http.dataRoutes[_A.defaultPath] = (500, Uint8List(0));
      expect(await client.searchDefaultWord(), web);
    });
  });

  group('热搜 and 搜索发现', () {
    test('come from one answer', () async {
      http.routes[_A.squarePath] = (200, _A.square());
      final words = client.searchHomeWords();
      expect(await words.hot, const [
        HotWord(keyword: '热一', showName: '热一展示', icon: 'https://i0.hdslb.com/hot.png'),
        HotWord(keyword: '热二', showName: '热二'),
      ]);
      expect(await words.discovery, const [DiscoveryWord(keyword: '发现一', showName: '发现一', suffix: '昨天更新')]);
      expect(_A.asked(http), ['SQUARE']);
      final request = http.requests.single;
      final query = http.query(request);
      expect(request.url.host, 'app.bilibili.com');
      expect(
        [
          for (final name in const ['from', 'show', 'limit', 'query', 'avid', 'teenagers_age', 'mobi_app']) query[name],
        ],
        ['0', '0', '10', '', '', '16', 'iphone'],
      );
      expect(query['access_key'], 'MADE-UP-ACCESS');
      expect(query, contains('sign'));
    });

    test('a part the answer lacks is asked for on its own', () async {
      http.routes[_A.squarePath] = (200, _A.square(discovery: ''));
      final words = client.searchHomeWords();
      expect((await words.hot).first.keyword, '热一');
      expect((await words.discovery).first.keyword, '发现词一');
      expect(_A.asked(http), ['SQUARE', 'discovery']);
    });

    test('a part the answer lacks is not asked for once risk control has refused another call', () async {
      http.routes[_A.squarePath] = (200, _A.square(discovery: ''));
      final gate = http.gates[_A.squarePath] = Completer<void>();
      final words = client.searchHomeWords();
      await pumpEventQueue();
      http.dataRoutes['/${PhoneHistory.method}'] = (412, Uint8List(0));
      await expectLater(client.history(), throwsA(isA<BiliRiskControlError>()));
      gate.complete();
      await Future.wait([
        expectLater(words.hot, completion(hasLength(2))),
        expectLater(words.discovery, throwsA(isA<BiliRiskControlError>())),
      ]);
      expect(_A.asked(http), isNot(contains('discovery')));
    });

    test("an answer without words, or none, leaves both to the website's calls, each failing on its own", () async {
      for (final answer in [(200, _A.square(hot: '', discovery: '')), (200, '{"code":-400}'), (500, '')]) {
        http
          ..requests.clear()
          ..routes[_A.squarePath] = answer
          ..routes[_hot] = (502, '');
        final words = client.searchHomeWords();
        await Future.wait([
          expectLater(words.hot, throwsA(const BiliError.http(502))),
          expectLater(words.discovery, completion(hasLength(3))),
        ]);
        expect(_A.asked(http), ['SQUARE', 'hot', 'discovery']);
      }
    });

    test('openings without a network are not held against the call', () async {
      http.answer = (_) => throw const SocketException('made up');
      for (var i = 0; i < 4; i++) {
        final words = client.searchHomeWords();
        await Future.wait([
          expectLater(words.hot, throwsA(isA<BiliNetworkError>())),
          expectLater(words.discovery, throwsA(isA<BiliNetworkError>())),
        ]);
      }
      http
        ..answer = null
        ..requests.clear()
        ..routes[_A.squarePath] = (200, _A.square());
      await client.searchHomeWords().hot;
      expect(_A.asked(http), ['SQUARE']);
    });

    test('a refusal by risk control asks nothing in its place', () async {
      http.routes[_A.squarePath] = (200, '{"code":-352,"message":"风控校验失败"}');
      final words = client.searchHomeWords();
      await Future.wait([
        expectLater(words.hot, throwsA(const BiliError.riskControl(-352))),
        expectLater(words.discovery, throwsA(const BiliError.riskControl(-352))),
      ]);
      expect(_A.asked(http), ['SQUARE']);
    });

    test('without the iPhone app\'s token the website\'s two calls are made, as ever', () async {
      final android = _A.client(http, identity: OfficialIdentity.android);
      final words = android.searchHomeWords();
      expect(((await words.hot).length, (await words.discovery).length), (10, 3));
      expect(_A.asked(http), ['hot', 'discovery']);
    });
  });

  group('综合', () {
    test("a page after one of the website's is never asked of the iPhone app", () async {
      await client.searchAll(keyword: '测试', page: 2);
      expect(_A.asked(http), ['cookies', 'all']);
    });

    for (final (name, answer) in [
      ('an HTTP error', (500, Uint8List(0))),
      ('a first page without rows', _A.framed(_A.page([]))),
      ('an answer that is no message', _A.framed(Uint8List.fromList([0xFF, 0xFF]))),
    ]) {
      test("$name is followed by the website's page, whose cookies it gets first", () async {
        http.dataRoutes[_A.searchPath] = answer;
        final page = await client.searchAll(keyword: '测试');
        expect([for (final video in page.items) video.aid], [201, 202]);
        expect((page.next, page.hasMore), (null, true));
        expect(_A.asked(http), ['SEARCH', 'cookies', 'all']);
      });
    }

    test("the website's searches aren't sent without their cookies", () async {
      http.routes[_A.spiPath] = (503, '');
      for (final call in <Future<Object?> Function()>[
        () => client.searchAll(keyword: '测试', page: 2),
        () => client.searchVideos(keyword: '测试'),
        () => client.searchUsers(keyword: '测试'),
      ]) {
        await expectLater(call(), throwsA(const BiliError.http(503)));
      }
      expect(_A.asked(http), ['cookies', 'cookies', 'cookies']);
    });
  });

  test('no word, track or mark is in a log line', () async {
    http.dataRoutes[_A.defaultPath] = _A.framed(_A.word);
    http.dataRoutes[_A.searchPath] = _A.framed(_A.page([_A.video(101)], next: 'MARK-1'));
    http.routes[_A.squarePath] = (200, _A.square());
    final word = await client.searchDefaultWord();
    final words = client.searchHomeWords();
    await (words.hot, words.discovery).wait;
    await client.searchAll(keyword: '默认词', fromTrackId: word!.trackId);
    http.dataRoutes[_A.searchPath] = (500, Uint8List(0));
    await client.searchAll(keyword: '默认词', page: 2, after: 'MARK-1');
    final lines = [for (final event in log.events) event.encode()].join('\n');
    expect(lines, contains('phone call failed'));
    for (final secret in ['默认词', Uri.encodeComponent('默认词'), 'TRACK', 'MARK', '热一', '发现一', 'MADE-UP']) {
      expect(lines, isNot(contains(secret)));
    }
    expect('$word', isNot(contains('TRACK')));
  });
}
