import 'dart:async';
import 'dart:io' show gzip;
import 'dart:typed_data';

import 'package:bili_core/api.dart';
import 'package:bili_core/devlog.dart';
import 'package:bilifast/playback/playback_controller.dart';
import 'package:bilifast/player/bili_player.dart';
import 'package:bilifast/space/follow_book.dart';
import 'package:bilifast/space/space_follow.dart';
import 'package:bilifast/video/page_api.dart';
import 'package:bilifast/video/page_details_model.dart';
import 'package:bilifast/video/page_session.dart';
import 'package:bilifast/video/player_prefs.dart';
import 'package:bilifast/video/player_session.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../packages/bili_core/test/api/phone_view_answer.dart';
import '../playback/fakes.dart';
import '../support/fake_player.dart';

const _bv = PhoneViewAnswer.bvid;
const _relation = '/x/web-interface/archive/relation';
const _card = '/x/web-interface/card';
const _tags = '/x/web-interface/view/detail/tag';
const _related = '/x/web-interface/archive/related';

/// Every value is made up.
const _buvid = 'Y0000123456789ABCDEF0123456789ABCDEF';
const _fingerprintId = '00112233445566778899AABBCCDDEEFF202701020304050123456789ABCDEF0E';

(int, Uint8List) _answer(Uint8List message) {
  final body = gzip.encode(message);
  final frame = Uint8List(5 + body.length)
    ..[0] = 1
    ..setAll(5, body);
  ByteData.sublistView(frame).setUint32(1, body.length);
  return (200, frame);
}

/// A video page's models on one client, as the page has them.
final class _Page {
  _Page(this.http, {required PlaySource? source, bool phone = true}) {
    final logger = Logger(session: 'test')..add(logs);
    client = BiliClient(
      transport: http,
      cookies: CookieJar({...Canned.cookies, 'DedeUserID': '7'}),
      logger: Logger(session: 'test'),
    );
    if (phone) {
      client
        ..appBuvid = _buvid
        ..appToken = AppToken(
          accessToken: 'MADE-UP-ACCESS',
          refreshToken: 'MADE-UP-REFRESH',
          mid: 7,
          expiresAt: DateTime.utc(2099),
          identity: OfficialIdentity.iphone,
        );
      client.ticketStore = TicketStore(
        client,
        fingerprintId: _fingerprintId,
        saved: OfficialTicket(value: 'MADE-UP-TICKET', expiresAt: DateTime.utc(2099), mid: 7),
      );
    }
    controller = PlaybackController(
      client: client,
      engine: FakeEngine(),
      player: player,
      startTimer: FakeTimers().start,
      logger: Logger(session: 'test'),
    )..sourceOf = (_) => source;
    session = PagePlayerSession(
      controller: controller,
      client: client,
      open: (bvid, {cid, followed = false, source}) {
        sources.add(source);
        onOpen?.call(bvid, cid);
      },
      isVip: () => false,
      isLoggedIn: () => true,
      requestLogin: () {},
      prefs: PlayerPrefs.memory(),
      startTimer: FakeTimers().start,
      logger: logger,
    );
    details = VideoPageDetailsModel(
      session: session,
      api: ClientPageApi(client),
      isLoggedIn: () => true,
      accountMid: () => 7,
      requestLogin: () {},
      toast: (_) {},
      periodic: (_, _) => FakeTimer(Duration.zero, () {}),
      logger: Logger(session: 'test'),
    );
  }

  final CannedHttp http;
  final logs = MemorySink();
  final sources = <PlaySource?>[];
  final player = FakePlayer();
  void Function(String bvid, int? cid)? onOpen;
  late final BiliClient client;
  late final PlaybackController controller;
  late final PagePlayerSession session;
  late final VideoPageDetailsModel details;

  Future<void> open() async {
    unawaited(controller.openVideo(_bv));
    await settle();
  }

  /// The page's own calls, in order.
  List<String> get asked => [
    for (final path in http.paths)
      if (const {PhoneViewAnswer.method, Canned.signedViewPath, _relation, _card, _tags, _related}.contains(path)) path,
  ];

  void dispose() {
    details.dispose();
    session.dispose();
    controller.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CannedHttp http;

  setUp(() {
    http = Canned.http()
      ..dataRoutes[PhoneViewAnswer.method] = _answer(PhoneViewAnswer.page())
      ..routes[_relation] = (200, '{"code":0,"data":{"coin":1}}')
      ..routes[_card] = (200, '{"code":0,"data":{"card":{"mid":"4242","name":"网页"},"follower":5}}')
      ..routes[_tags] = (200, '{"code":0,"data":[{"tag_id":1,"tag_name":"网页"}]}')
      ..routes[_related] = (200, '{"code":0,"data":[{"aid":9,"bvid":"BV1EF411e9oF","title":"网页"}]}');
  });

  _Page page({PlaySource? source = PlaySource.search, bool phone = true}) {
    final page = _Page(http, source: source, phone: phone);
    addTearDown(page.dispose);
    return page;
  }

  test('a page opened as the iPhone app does makes one call for the five things it shows', () async {
    final shown = page();
    await shown.open();
    expect(shown.asked, [PhoneViewAnswer.method]);
    expect(shown.session.detail?.title, '测试视频');
    expect(shown.details.uploader?.fans, 475000);
    expect(shown.details.tags.single.name, '测试标签');
    expect(shown.details.actions?.coins, 2);
    expect(shown.session.related.single.title, '相关视频一');

    shown.session.playRelated(shown.session.related.single);
    final source = shown.sources.single!;
    expect((source.from, source.fromSpmid), (PlaySource.related.from, PlaySource.related.fromSpmid));
    expect(source.trackId, 'TRACK-0001');
  });

  test('关注 on a space always asks for itself, even right after the page', () async {
    final shown = page();
    final follow = SpaceFollow(
      mid: PhoneViewAnswer.mid,
      api: ClientPageApi(shown.client),
      book: FollowBook(),
      isLoggedIn: () => true,
      requestLogin: () {},
      toast: (_) {},
    );
    addTearDown(follow.dispose);
    await shown.client.videoDetail(bvid: _bv, source: PlaySource.search);
    await follow.load();
    expect(shown.asked, [PhoneViewAnswer.method, _card]);
  });

  for (final (name, phone, source) in [
    ('where the iPhone app\'s calls can\'t be made', false, PlaySource.search),
    ('for a play from nowhere known', true, null),
  ]) {
    test('$name the website is asked for the five, each once', () async {
      final shown = page(phone: phone, source: source);
      await shown.open();
      expect(shown.asked, unorderedEquals([_related, Canned.signedViewPath, _card, _relation, _tags]));
      expect(shown.details.uploader?.fans, 5);
      expect(shown.session.related.single.title, '网页');
      shown.session.playRelated(shown.session.related.single);
      expect(shown.sources, [same(PlaySource.related)]);
    });
  }

  test('when the call fails the website is asked for the five, each once', () async {
    http.dataRoutes[PhoneViewAnswer.method] = (500, Uint8List(0));
    final shown = page();
    await shown.open();
    expect(
      shown.asked,
      allOf(
        hasLength(6),
        containsAll([PhoneViewAnswer.method, _related, Canned.signedViewPath, _card, _relation, _tags]),
      ),
    );
    expect(shown.session.related.single.title, '网页');
  });

  test('after a refused page 重试 asks the website for everything, the related list too', () async {
    http.dataRoutes[PhoneViewAnswer.method] = (412, Uint8List(0));
    // Out while the page asks for the list, as a real one is.
    final view = http.gates[PhoneViewAnswer.method] = Completer<void>();
    final shown = page();
    await shown.open();
    view.complete();
    await settle();
    expect(shown.asked, [PhoneViewAnswer.method]);
    expect(shown.session.relatedState, RelatedState.failed);
    shown.session
      ..active = false
      ..active = true;
    await settle();
    expect(shown.asked, [PhoneViewAnswer.method], reason: 'only the user asks again');

    await shown.open();
    expect(shown.asked.first, PhoneViewAnswer.method);
    expect(shown.asked.skip(1), unorderedEquals([_related, Canned.signedViewPath, _card, _relation, _tags]));
    expect(shown.session.relatedState, RelatedState.loaded);
    expect(shown.session.related.single.title, '网页');
  });

  group('a related list that failed', () {
    const parts =
        '{"code":0,"data":{"bvid":"$_bv","aid":${PhoneViewAnswer.aid},"title":"网页","owner":{"mid":4242},"pages":['
        '{"cid":1,"page":1,"part":"一","duration":60},{"cid":2,"page":2,"part":"二","duration":60}]}}';
    int asks() => http.to(_related).length;

    /// On the website's calls, playing P1.
    Future<_Page> failed((int, String) answer) async {
      http.routes[Canned.signedViewPath] = (200, parts);
      http.routes[_related] = answer;
      final shown = page(phone: false);
      unawaited(shown.controller.openVideo(_bv, cid: 1));
      await settle();
      expect((shown.session.relatedState, asks()), (RelatedState.failed, 1));
      return shown;
    }

    Future<void> playNext(_Page shown) async {
      shown.onOpen = (bvid, cid) => unawaited(shown.controller.openVideo(bvid, cid: cid));
      shown.player.emit(const StatusChanged(PlayerStatus.ended));
      await settle();
      expect(shown.controller.page?.cid, 2);
    }

    test('is left alone by a quality picked: the video isn\'t opened again', () async {
      final shown = await failed((500, ''));
      await shown.controller.setQuality(64);
      await settle();
      expect(asks(), 1);
    });

    test('is asked for again as 自动连播 goes on to the next part', () async {
      final shown = await failed((500, ''));
      await playNext(shown);
      expect(asks(), 2);
    });

    test('and was refused is not asked for again by 自动连播, only when the user opens the video', () async {
      final shown = await failed((200, '{"code":-352}'));
      await playNext(shown);
      expect(asks(), 1);
      unawaited(shown.controller.openVideo(_bv, cid: 1));
      await settle();
      expect(asks(), 2);
    });
  });

  test('a recent 合集 episode comes with the official words for its date, and the page stays one call', () async {
    http.dataRoutes[PhoneViewAnswer.method] = _answer(
      PhoneViewAnswer.page(
        modules: [
          PhoneViewAnswer.season([
            (
              '正片',
              [
                PhoneViewAnswer.episode(PhoneViewAnswer.aid, PhoneViewAnswer.cid, '第一集', '4小时前'),
                PhoneViewAnswer.episode(5, 55, '第二集', '3天前'),
                PhoneViewAnswer.episode(6, 66, '第三集', '2025年1月9日'),
                PhoneViewAnswer.episode(7, 77, '第四集', ''),
              ],
            ),
          ], total: 4),
        ],
      ),
    );
    final shown = page();
    await shown.open();
    expect(shown.asked, [PhoneViewAnswer.method]);
    final episodes = shown.session.episodes;
    expect([for (final episode in episodes) episode.dateText], [null, '3天前', null, null]);
    expect(episodes.first.pubdate, PhoneViewAnswer.pubdate);
    expect([for (final episode in episodes) episode.pubdate != null], [true, false, true, false]);
    expect(shown.session.next, episodes[1]);
  });

  test('episodes are equal only with the same date text', () {
    Episode of(String? text) => Episode(bvid: _bv, cid: 1, title: '', current: false, dateText: text);
    expect(of('3天前'), of('3天前'));
    expect(of('3天前').hashCode, of('3天前').hashCode);
    expect(of('3天前'), isNot(of(null)));
  });

  group('相关视频 past the iPhone app\'s short list', () {
    List<String> titles(_Page shown) => [for (final card in shown.session.related) card.title];
    int asks() => http.to(_related).length;

    setUp(() {
      http.dataRoutes[PhoneViewAnswer.method] = _answer(
        PhoneViewAnswer.page(
          related: [
            PhoneViewAnswer.relatedVideo(501, '官方一', trackId: 'TRACK-0001'),
            PhoneViewAnswer.relatedVideo(502, '官方二'),
          ],
        ),
      );
      String card(int aid, String title) => '{"aid":$aid,"bvid":"${avToBv(aid)}","title":"$title"}';
      http.routes[_related] = (
        200,
        '{"code":0,"data":[${[
          card(601, '网页一'), card(502, '重复'), card(PhoneViewAnswer.aid, '自己'), card(602, '网页二'), //
          card(601, '又一个'), card(603, '网页三'),
        ].join(',')}]}',
      );
    });

    test('joins its end once the reader gets there, asked for once, without doubles or the video itself', () async {
      final shown = page();
      await shown.open();
      expect(titles(shown), ['官方一', '官方二']);
      expect(asks(), 0, reason: 'nothing before the end is near');
      final first = shown.session.related.first;
      var told = 0;
      shown.session.addListener(() => told++);

      shown.session
        ..moreRelated()
        ..moreRelated();
      expect(shown.session.relatedState, RelatedState.loaded);
      expect((titles(shown).length, told), (2, 0), reason: 'the list just ends while they load');
      await settle();
      expect(titles(shown), ['官方一', '官方二', '网页一', '网页二', '网页三']);
      expect(shown.session.related.first, same(first));
      expect(told, 1);
      expect(asks(), 1);

      shown.session.moreRelated();
      await settle();
      expect(asks(), 1);
      final line = shown.logs.events.singleWhere((event) => event.msg == 'related more');
      expect(line.f['count']?.toJson(), 3);
    });

    test('that brought nothing new leaves the list as it is and isn\'t asked for again', () async {
      http.routes[_related] = (200, '{"code":0,"data":[]}');
      final shown = page();
      await shown.open();
      final list = shown.session.related;
      shown.session.moreRelated();
      await settle();
      shown.session.moreRelated();
      await settle();
      expect(shown.session.related, same(list));
      expect(asks(), 1);
    });

    test('that failed leaves the list as it is and is tried again twice, then no more', () async {
      final good = http.routes[_related]!;
      http.routes[_related] = (200, '{"code":-500,"message":"https://api.bilibili.com/secret"}');
      final shown = page();
      await shown.open();
      final list = shown.session.related;
      for (var i = 1; i <= 5; i++) {
        shown.session.moreRelated();
        await settle();
        expect(asks(), i < 3 ? i : 3);
        expect(shown.session.related, same(list));
        expect(shown.session.relatedState, RelatedState.loaded);
      }
      final lines = [
        for (final event in shown.logs.events)
          if (event.msg == 'related more failed') event.f.map((key, value) => MapEntry(key, value.toJson())),
      ];
      expect(lines, hasLength(3));
      expect((lines.first['error'], lines.first['code']), ('BiliAPIError', -500));
      expect('$lines', isNot(contains('http')));

      http.routes[_related] = good;
      shown.session.moreRelated();
      await settle();
      expect(asks(), 3);
    });

    for (final (name, refusal, requests) in [
      ('-352', (200, '{"code":-352}'), 1),
      ('-412', (200, '{"code":-412}'), 1),
      // The client itself sends a 412 once more, with fresh cookies.
      ('HTTP 412', (412, ''), 2),
    ]) {
      test('that was refused with $name is not asked for again', () async {
        final good = http.routes[_related]!;
        http.routes['/x/frontend/finger/spi'] = (200, '{"code":0,"data":{"b_3":"made-up","b_4":"made-up"}}');
        http.routes[_related] = refusal;
        final shown = page();
        await shown.open();
        final list = shown.session.related;
        shown.session.moreRelated();
        await settle();
        expect(asks(), requests);
        http.routes[_related] = good;
        for (var i = 0; i < 3; i++) {
          shown.session.moreRelated();
          await settle();
        }
        expect(asks(), requests);
        expect(shown.session.related, same(list));
        expect(shown.session.relatedState, RelatedState.loaded);
      });
    }

    test('arrives on the try after a failure', () async {
      final good = http.routes[_related]!;
      http.routes[_related] = (200, '{"code":-500}');
      final shown = page();
      await shown.open();
      shown.session.moreRelated();
      await settle();
      http.routes[_related] = good;
      shown.session.moreRelated();
      await settle();
      expect(titles(shown), hasLength(5));
    });

    test('is dropped when another video opened meanwhile, whose own can still be asked for', () async {
      final shown = page();
      await shown.open();
      final gate = http.gates[_related] = Completer<void>();
      shown.session.moreRelated();
      await settle();
      http.dataRoutes[PhoneViewAnswer.method] = _answer(
        PhoneViewAnswer.page(aid: 700, related: [PhoneViewAnswer.relatedVideo(701, '另一个的')]),
      );
      unawaited(shown.controller.openVideo(avToBv(700)));
      await settle();
      expect(titles(shown), ['另一个的']);
      gate.complete();
      await settle();
      expect(titles(shown), ['另一个的'], reason: 'the older video\'s are not its');
      http.gates.remove(_related);
      shown.session.moreRelated();
      await settle();
      expect(titles(shown), ['另一个的', '网页一', '重复', '自己', '网页二', '网页三']);
      expect(asks(), 2);
    });

    test('is never asked for where the list was the website\'s to begin with', () async {
      final shown = page(phone: false);
      await shown.open();
      expect(asks(), 1);
      final list = shown.session.related;
      shown.session.moreRelated();
      await settle();
      expect(asks(), 1);
      expect(shown.session.related, same(list));
    });

    test('is not asked for before there is a list', () async {
      final shown = page();
      shown.session.moreRelated();
      final gate = http.gates[PhoneViewAnswer.method] = Completer<void>();
      await shown.open();
      shown.session.moreRelated();
      await settle();
      expect(asks(), 0);
      gate.complete();
      await settle();
      expect(titles(shown), ['官方一', '官方二']);
    });
  });
}
