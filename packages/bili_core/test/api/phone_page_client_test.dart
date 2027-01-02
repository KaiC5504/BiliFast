import 'dart:async';
import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:typed_data';

import 'package:bili_core/api.dart';
import 'package:bili_core/devlog.dart';
import 'package:bili_core/src/api/phone_relation.dart' show PhoneRelation;
import 'package:test/test.dart';

import 'phone_view_answer.dart';
import 'ticket_call_test.dart' show buvid, fingerprintId;

typedef _A = PhoneViewAnswer;

const _view = '/x/web-interface/wbi/view';
const _relation = '/x/web-interface/archive/relation';
const _card = '/x/web-interface/card';
const _tags = '/x/web-interface/view/detail/tag';
const _related = '/x/web-interface/archive/related';
const _web = [_view, _relation, _card, _tags, _related];

/// The website's answers say 网页 or a number the iPhone app's don't, so a test can tell who answered.
const _answers = {
  _view: r'{"bvid":"BV1GJ411x7h7","aid":80433022,"title":"网页","owner":{"mid":4242},"pages":[]}',
  _relation: '{"coin":1}',
  _card: '{"card":{"mid":"4242","name":"网页"}}',
  _tags: '[{"tag_id":1,"tag_name":"网页"}]',
  _related: '[{"aid":9,"bvid":"BV1EF411e9oF","title":"网页"}]',
  '/x/web-interface/nav': r'{"wbi_img":{"img_url":"https://i0.hdslb.com/bfs/wbi/7cd084941338484aae1ad9425b84077c.png","sub_url":"https://i0.hdslb.com/bfs/wbi/4932caff0ff746eab6f01bf08b70ac45.png"}}',
  '/x/web-interface/archive/like/triple': '{"like":true}',
};

final class _Http implements HTTPTransport {
  final asked = <HTTPRequest>[];
  FutureOr<HTTPResponse> Function(HTTPRequest request)? phone;
  final holds = <String, Completer<void>>{};

  static HTTPResponse page(HTTPRequest request, {Uint8List? answer, int? cut}) {
    final message = gzip.encode(answer ?? _A.page());
    final body = Uint8List(5 + message.length)
      ..[0] = 1
      ..setAll(5, message);
    ByteData.sublistView(body).setUint32(1, message.length);
    return HTTPResponse(
      status: 200,
      headers: const {'grpc-status': '0'},
      body: cut == null ? body : Uint8List.sublistView(body, 0, cut),
      finalURL: request.url,
    );
  }

  static HTTPResponse status(HTTPRequest request, int status) =>
      HTTPResponse(status: status, headers: const {}, body: Uint8List(0), finalURL: request.url);

  /// The video page's calls, in order.
  List<String> get paths => [
    for (final request in asked)
      if (_web.contains(request.url.path) || request.url.path == _A.method) request.url.path,
  ];

  @override
  Future<HTTPResponse> send(HTTPRequest request) async {
    asked.add(request);
    final path = request.url.path;
    await holds[path]?.future;
    if (path == _A.method) return phone?.call(request) ?? page(request);
    if (path == '/${PhoneRelation.method}') return page(request, answer: Uint8List(0));
    return HTTPResponse(
      status: 200,
      headers: const {},
      body: utf8.encode('{"code":0,"message":"0","data":${_answers[path] ?? 'null'}}'),
      finalURL: request.url,
    );
  }
}

AppToken _token({OfficialIdentity identity = OfficialIdentity.iphone, String access = 'MADE-UP-ACCESS', int mid = 7}) =>
    AppToken(
      accessToken: access,
      refreshToken: 'MADE-UP-REFRESH',
      mid: mid,
      expiresAt: DateTime.utc(2099),
      identity: identity,
    );

void main() {
  late _Http http;
  late MemorySink sink;
  late CookieJar cookies;
  late DateTime now;
  late BiliClient client;

  setUp(() {
    http = _Http();
    sink = MemorySink();
    now = DateTime.utc(2027, 1, 2, 12);
    cookies = CookieJar({'SESSDATA': 's', 'bili_jct': 'j', 'DedeUserID': '7', 'buvid3': 'b3', 'buvid4': 'b4'});
    client =
        BiliClient(
            transport: http,
            cookies: cookies,
            now: () => now,
            logger: Logger(session: 'test')..add(sink),
          )
          ..appBuvid = buvid
          ..appToken = _token();
    client.ticketStore = TicketStore(
      client,
      fingerprintId: fingerprintId,
      saved: OfficialTicket(value: 'MADE-UP-TICKET', expiresAt: DateTime.utc(2099), mid: 7),
    );
  });

  Future<VideoDetail> open({String bvid = _A.bvid, PlaySource? source = PlaySource.related}) =>
      client.videoDetail(bvid: bvid, source: source);
  Future<VideoRelation> relation() => client.relation(aid: _A.aid, bvid: _A.bvid);
  Future<UploaderCard> card({int? pageOf = _A.aid}) => client.uploaderCard(mid: _A.mid, pageOf: pageOf);
  Future<List<VideoTag>> tags({int cid = _A.cid}) => client.tags(bvid: _A.bvid, cid: cid);
  Future<List<VideoCard>> related() => client.related(bvid: _A.bvid);

  String logged() => [for (final event in sink.events) jsonEncode(event.toJson())].join('\n');

  test('one call answers the page: the video, then each of the other four once', () async {
    expect((await open()).title, '测试视频');
    expect((await relation()).coins, 2);
    expect((await card()).fans, 475000);
    expect((await tags()).single.name, '测试标签');
    expect((await related()).single.trackId, 'TRACK-0001');
    expect(http.paths, [_A.method]);

    expect((await relation()).coins, 1);
    expect((await card()).name, '网页');
    expect((await tags()).single.name, '网页');
    expect((await related()).single.title, '网页');
    expect(http.paths, [_A.method, _relation, _card, _tags, _related]);
  });

  test('the related list asked beside the video waits for it and is answered by it', () async {
    final hold = http.holds[_A.method] = Completer<void>();
    final detail = open();
    final cards = related();
    await pumpEventQueue();
    expect(http.paths, [_A.method]);
    hold.complete();
    expect((await cards).single.trackId, 'TRACK-0001');
    await detail;
    expect(http.paths, [_A.method]);
  });

  test('the iPhone app\'s related list says it is not the whole one; the website\'s is', () async {
    await open();
    expect((await client.websiteRelated(bvid: _A.bvid)).single.title, '网页');
    final short = await client.relatedVideos(bvid: _A.bvid);
    expect((short.cards.single.trackId, short.whole), ('TRACK-0001', false), reason: 'the other ask left it kept');
    final full = await client.relatedVideos(bvid: _A.bvid);
    expect((full.cards.single.title, full.whole), ('网页', true));
    expect(http.paths, [_A.method, _related, _related]);
  });

  test('the call names the play and is new each time; no id, track or address reaches the log', () async {
    await open();
    http.phone = (request) => _Http.status(request, 500);
    await open(source: PlaySource.relatedCard(_trackCard));
    final bodies = [
      for (final request in http.asked)
        if (request.url.path == _A.method)
          utf8.decode(gzip.decode(Uint8List.sublistView(request.body!, 5)), allowMalformed: true),
    ];
    expect(bodies.last, contains('TRACK-SENT'));
    final session = RegExp('[0-9a-f]{32}');
    expect(session.stringMatch(bodies.first), isNot(session.stringMatch(bodies.last)));
    await open(source: null);
    for (final secret in ['80433022', _A.bvid, 'TRACK', 'hdslb', 'MADE-UP']) {
      expect(logged(), isNot(contains(secret)));
    }
  });

  group('the website alone is asked, as before,', () {
    Future<void> page() async {
      final cards = related();
      expect((await open()).title, '网页');
      await Future.wait([card(), relation(), tags(), cards]);
    }

    for (final (name, change) in <(String, void Function())>[
      ('on an Android token', () => client.appToken = _token(identity: OfficialIdentity.android)),
      ('without a token', () => client.appToken = null),
      ('without a ticket store (the PC, the iPad)', () => client.ticketStore = null),
      ('with the switch off', () => client.opensAsPhone = false),
    ]) {
      test(name, () async {
        change();
        await page();
        expect(http.paths, [_related, _view, _card, _relation, _tags]);
      });
    }

    for (final (name, answer) in <(String, HTTPResponse Function(HTTPRequest request))>[
      ('once the call failed', (request) => _Http.status(request, 500)),
      ('once its answer was cut short', (request) => _Http.page(request, cut: 200)),
      ('once its answer made no sense', (request) => _Http.page(request, answer: Uint8List.fromList([255, 1]))),
      ('for a video the answer leaves to it', (request) => _Http.page(request, answer: _A.message(const [(8, 1)]))),
    ]) {
      test(name, () async {
        http.phone = answer;
        await page();
        expect(http.paths, [_related, _A.method, _view, _card, _relation, _tags]);
      });
    }
  });

  test('videos left to the website are no failures of the call; real ones end it after three', () async {
    http.phone = (request) => _Http.page(request, answer: _A.message(const [(8, 1)]));
    for (var i = 0; i < 5; i++) {
      await open();
    }
    expect(http.paths.where((path) => path == _A.method), hasLength(5));
    expect(logged(), allOf(contains('phone call left to the website'), contains('"why":"no page"')));
    http.phone = (request) => _Http.status(request, 500);
    for (var i = 0; i < 5; i++) {
      await open();
    }
    expect(http.paths.where((path) => path == _A.method), hasLength(8));
  });

  test('a refusal by risk control is followed by nothing, and ends the related list beside it', () async {
    http.phone = (request) => _Http.status(request, 412);
    final refused = throwsA(const BiliError.riskControl(412));
    await Future.wait([expectLater(open(), refused), expectLater(related(), refused)]);
    expect(http.paths, [_A.method]);
    expect((await related()).single.title, '网页', reason: 'tried again');
    expect(http.paths, [_A.method, _related]);
  });

  test(
    'what the answer leaves out about the account is the website\'s to say; an empty part says nothing was done',
    () async {
      final owner = [
        for (final field in _A.plainOwner)
          if (field.$1 != 7) field,
      ];
      http.phone = (request) => _Http.page(request, answer: _A.page(account: false, owner: owner));
      await open();
      expect((await relation()).coins, 1);
      expect((await card()).name, '网页');
      expect(http.paths, [_A.method, _relation, _card]);

      http
        ..asked.clear()
        ..phone = (request) => _Http.page(request, answer: _A.page(user: const []));
      await open();
      expect((await relation()).coins, 0);
      expect((await card()).following, isFalse);
      expect(http.paths, [_A.method]);
    },
  );

  group('what came with the page is not given out', () {
    Future<void> expectFresh() async {
      http.asked.clear();
      expect((await relation()).coins, 1);
      expect((await card()).name, '网页');
      expect(http.paths, [_relation, _card]);
    }

    test('after 30 seconds, but a moment before it is', () async {
      await open();
      now = now.add(const Duration(seconds: 29));
      expect((await tags()).single.name, '测试标签');
      now = now.add(const Duration(seconds: 1));
      await expectFresh();
    });

    test('when the clock went back', () async {
      await open();
      now = now.subtract(const Duration(minutes: 1));
      await expectFresh();
    });

    for (final (name, change) in <(String, Future<void> Function(BiliClient client))>[
      ('a like', (client) => client.like(aid: _A.aid, bvid: _A.bvid, on: true)),
      ('a coin', (client) => client.coin(aid: _A.aid, bvid: _A.bvid, multiply: 1, alsoLike: false)),
      ('三连', (client) => client.triple(aid: _A.aid, bvid: _A.bvid)),
      ('a favourite', (client) => client.updateFavourites(aid: _A.aid, add: [1], remove: [])),
      ('a follow', (client) => client.follow(mid: _A.mid, on: true)),
      (
        'a follow by the iPhone app\'s own call',
        (client) => client.follow(mid: _A.mid, on: true, source: PlaySource.related, cid: _A.cid, pageId: '0A1B2C3D'),
      ),
      (
        'a favourite by the iPhone app\'s own call',
        (client) => client.updateFavourites(aid: _A.aid, add: [1], remove: [], source: PlaySource.related),
      ),
      ('a 合集 followed', (client) => client.favSeason(seasonId: 1, on: true)),
      (
        'a write of the iPhone app\'s that failed',
        (client) => expectLater(client.changingPages<void>(() async => throw StateError('made up')), throwsStateError),
      ),
    ]) {
      test('after $name', () async {
        await open();
        await change(client);
        await expectFresh();
      });
    }

    test('when it was asked for before the change, or during it, and came after', () async {
      for (final during in [false, true]) {
        final hold = http.holds[_A.method] = Completer<void>();
        final write = Completer<void>();
        late Future<void> change;
        if (during) change = client.changingPages(() => write.future);
        final detail = open();
        if (!during) change = client.changingPages(() => write.future);
        hold.complete();
        await detail;
        write.complete();
        await change;
        await expectFresh();
      }
    });

    test('when it came after the website was asked instead', () async {
      final hold = http.holds[_A.method] = Completer<void>();
      // The wait for the iPhone app's answer is over at once.
      final detail = await runZoned(
        open,
        zoneSpecification: ZoneSpecification(
          createTimer: (self, parent, zone, duration, run) => parent.createTimer(zone, Duration.zero, run),
        ),
      );
      expect(detail.title, '网页');
      expect(http.paths, [_A.method, _view]);
      hold.complete();
      await pumpEventQueue();
      await expectFresh();
    });

    for (final (name, change) in <(String, void Function(BiliClient client))>[
      ('another login', (client) => client.cookies.set('SESSDATA', 'another')),
      ('a logout', (client) => client.cookies.set('SESSDATA', '')),
      ('a new app token', (client) => client.appToken = _token(access: 'ANOTHER')),
    ]) {
      test('after $name', () async {
        await open();
        change(client);
        await expectFresh();
      });
    }

    for (final (name, change) in <(String, void Function(BiliClient client))>[
      ('the switch is off', (client) => client.opensAsPhone = false),
      ('the phone names itself no more', (client) => client.appBuvid = null),
    ]) {
      test('once $name', () async {
        await open();
        change(client);
        await expectFresh();
        expect((await tags()).single.name, '网页');
        expect((await related()).single.title, '网页');
      });
    }

    test('when the website is logged in as somebody else', () async {
      client.appToken = _token(mid: 8);
      await open();
      await expectFresh();
    });

    test('to an ask for the uploader that is not the page\'s, nor for another uploader', () async {
      await open();
      expect((await card(pageOf: null)).name, '网页');
      await client.uploaderCard(mid: 1, pageOf: _A.aid);
      expect(http.paths, [_A.method, _card, _card]);
      expect((await card()).fans, 475000);
    });

    test('to another part\'s tags, whose music may differ', () async {
      http.phone = (request) =>
          _Http.page(request, answer: _A.page(parts: [_A.part(_A.cid, '第一集', 212), _A.part(12, '第二集', 100)]));
      await open();
      expect((await tags(cid: 12)).single.name, '网页');
      expect((await tags()).single.name, '测试标签');
    });

    test('when it came without a related video', () async {
      http.phone = (request) => _Http.page(request, answer: _A.page(related: [_A.relatedOther(5, 6)]));
      await open();
      expect((await related()).single.title, '网页');
    });

    test('once three other videos were opened', () async {
      http.phone = (request) {
        final body = utf8.decode(gzip.decode(Uint8List.sublistView(request.body!, 5)), allowMalformed: true);
        return _Http.page(request, answer: _A.page(aid: body.codeUnitAt(1)));
      };
      for (final aid in [1, 2, 3, 4]) {
        await open(bvid: avToBv(aid));
      }
      http.asked.clear();
      for (final aid in [1, 2, 3, 4]) {
        await client.relation(aid: aid, bvid: avToBv(aid));
      }
      expect(http.paths, [_relation], reason: 'the first one\'s alone');
    });
  });
}

const _trackCard = VideoCard(
  aid: 1,
  bvid: 'BV1test00001',
  cid: 1,
  title: '',
  cover: '',
  duration: 1,
  ownerMid: 1,
  ownerName: '',
  views: 0,
  danmaku: 0,
  likes: 0,
  trackId: 'TRACK-SENT',
);
