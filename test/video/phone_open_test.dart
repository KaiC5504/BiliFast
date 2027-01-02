import 'dart:async';
import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:typed_data';

import 'package:bili_core/api.dart' hide VideoPage;
import 'package:bili_core/devlog.dart';
import 'package:bili_core/shared.dart' show ManualClock;
import 'package:bili_core/src/danmaku/protobuf_reader.dart';
import 'package:bilifast/account/keychain_store.dart';
import 'package:bilifast/account/login_gate.dart';
import 'package:bilifast/app/app_environment.dart';
import 'package:bilifast/app/app_scope.dart';
import 'package:bilifast/device/device_controls.dart';
import 'package:bilifast/device/orientation.dart';
import 'package:bilifast/device/player_device.dart';
import 'package:bilifast/home/feed_inline_player.dart';
import 'package:bilifast/home/recent_store.dart';
import 'package:bilifast/playback/playback_controller.dart';
import 'package:bilifast/player/bili_player.dart';
import 'package:bilifast/player/playback_clock.dart';
import 'package:bilifast/video/page_api.dart';
import 'package:bilifast/video/page_details_model.dart';
import 'package:bilifast/video/page_playback.dart';
import 'package:bilifast/video/player_prefs.dart';
import 'package:bilifast/video/queue/play_queue.dart';
import 'package:bilifast/video/video_page.dart';
import 'package:bilifast/video/video_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../packages/bili_core/test/api/phone_view_answer.dart';
import '../app/fake_keychain.dart';
import '../playback/fakes.dart';
import '../support/fake_player.dart';

typedef _A = PhoneViewAnswer;

const _bv = _A.bvid;
final _next = avToBv(_nextAid);
const _nextAid = 90000001;

/// Every call an open can make, the iPhone app's in capitals.
const _names = {
  _A.method: 'VIEW',
  _play: 'PLAY',
  _danmaku: 'DANMAKU',
  _online: 'ONLINE',
  Canned.signedViewPath: 'view',
  Canned.viewPath: 'unsigned view',
  Canned.playUrlPath: 'play',
  Canned.segmentPath: 'danmaku',
  '/x/player/online/total': 'online',
  '/x/web-interface/archive/relation': 'relation',
  '/x/web-interface/card': 'card',
  '/x/web-interface/view/detail/tag': 'tags',
  '/x/web-interface/archive/related': 'related',
  '/x/player/wbi/v2': 'chapters',
};
const _play = '/bilibili.app.playerunite.v1.Player/PlayViewUnite';
const _danmaku = '/bilibili.community.service.dm.v1.DM/DmSegMobile';
const _online = '/bilibili.app.playeronline.v1.PlayerOnline/PlayerOnline';
const _official = [_A.method, _play, _danmaku, _online];

/// A good answer, which every test starts with.
const _phoneOpen = ['VIEW', 'ONLINE', 'chapters', 'PLAY', 'DANMAKU'];
const _webOpen = ['related', 'view', 'chapters', 'play', 'card', 'relation', 'tags', 'online', 'danmaku'];

(int, Uint8List) _framed(Uint8List message) {
  final body = gzip.encode(message);
  final frame = Uint8List(5 + body.length)
    ..[0] = 1
    ..setAll(5, body);
  ByteData.sublistView(frame).setUint32(1, body.length);
  return (200, frame);
}

/// 4K and 1080P in HEVC, left at 75 s.
Uint8List _streams() {
  String address(Object name) => 'https://upos-sz-mirrorcos.bilivideo.com/p/$name.m4s?deadline=${Canned.deadline}';
  return _A.message([
    (
      1,
      <(int, Object)>[
        (1, 120), (3, 312000), //
        for (final id in const [120, 80])
          (
            5,
            <(int, Object)>[
              (1, <(int, Object)>[(1, id), (3, '官方$id')]),
              (2, <(int, Object)>[(1, address(id)), (3, id * 1000), (4, 12), (10, 1920), (11, 1080)]),
            ],
          ),
        (6, <(int, Object)>[(1, 30280), (2, address('a')), (4, 320)]),
      ],
    ),
    (
      8,
      const <(int, Object)>[
        (1, <(int, Object)>[(1, 75), (2, _A.cid)]),
      ],
    ),
  ]);
}

/// The texts and numbers an official call sent, by field.
Map<int, Object> _sent(HTTPRequest request) {
  final reader = ProtobufReader(Uint8List.fromList(gzip.decode(Uint8List.sublistView(request.body!, 5))));
  return {
    for (var tag = reader.next(); tag != null; tag = reader.next())
      tag.field: tag.wireType == 0 ? reader.varint() : utf8.decode(reader.lengthDelimited(), allowMalformed: true),
  };
}

class _NoLogin implements LoginGate {
  @override
  Future<bool> request(BuildContext context) async => false;
}

/// An iPhone's app over [http]: the real client, playback, session and details, with a fake player and engine.
final class _Phone {
  _Phone._(this.http, this.services, this.players, this.engines, this.time);

  final CannedHttp http;
  final AppServices services;
  final List<FakePlayer> players;
  final List<FakeEngine> engines;
  final ManualClock time;

  static Future<_Phone> start({bool opensAsPhone = true}) async {
    final saved = PlayerPrefs.shared;
    PlayerPrefs.shared = PlayerPrefs.memory()..opensAsPhone = opensAsPhone;
    addTearDown(() => PlayerPrefs.shared = saved);
    final http = Canned.http()
      ..dataRoutes[_A.method] = _framed(_A.page())
      ..dataRoutes[_play] = _framed(_streams())
      ..dataRoutes[_danmaku] = _framed(danmakuSegmentBytes([(1000, '官方弹幕')]))
      ..dataRoutes[_online] = _framed(_A.message(const [(7, '53')]))
      ..dataRoutes[Canned.segmentPath] = (200, danmakuSegmentBytes([(1000, '网页弹幕')]))
      ..routes[Canned.signedViewPath] = (200, Canned.view.replaceAll('测试视频', '网页'))
      ..routes['/x/player/online/total'] = (200, '{"code":0,"data":{"total":"7"}}')
      ..routes['/x/player/wbi/v2'] = (200, '{"code":0,"data":{}}')
      ..routes['/x/web-interface/archive/relation'] = (200, '{"code":0,"data":{"coin":1}}')
      ..routes['/x/web-interface/card'] = (200, '{"code":0,"data":{"card":{"mid":"4242","name":"网页"},"follower":5}}')
      ..routes['/x/web-interface/view/detail/tag'] = (200, '{"code":0,"data":[{"tag_id":1,"tag_name":"网页"}]}')
      ..routes['/x/web-interface/archive/related'] = (
        200,
        '{"code":0,"data":[{"aid":9,"bvid":"BV1EF411e9oF","title":"网页"}]}',
      );
    final logger = Logger(session: 'test');
    final environment = await AppEnvironment.load(
      keychain: FakeKeychain(const StoredCookies({...Canned.cookies, 'DedeUserID': '7'})),
      http: http,
      logger: logger,
    );
    await environment.refreshAccount();
    final client = environment.client
      ..appBuvid = 'Y0000123456789ABCDEF0123456789ABCDEF'
      ..appToken = AppToken(
        accessToken: 'MADE-UP-ACCESS',
        refreshToken: 'MADE-UP-REFRESH',
        mid: 7,
        expiresAt: DateTime.utc(2099),
        identity: OfficialIdentity.iphone,
      );
    client.ticketStore = TicketStore(
      client,
      fingerprintId: '00112233445566778899AABBCCDDEEFF202701020304050123456789ABCDEF0E',
      saved: OfficialTicket(value: 'MADE-UP-TICKET', expiresAt: DateTime.utc(2099), mid: 7),
    );
    final now = DateTime.fromMillisecondsSinceEpoch((Canned.deadline - 1000) * 1000);
    final (players, engines, time) = (<FakePlayer>[], <FakeEngine>[], ManualClock(10000));
    final playback = AppPlayback(() async {
      players.add(FakePlayer());
      engines.add(FakeEngine());
      return PlaybackController(
        client: client,
        engine: engines.last,
        player: players.last,
        clock: time.clock,
        now: () => now,
        startTimer: FakeTimers().start,
        logger: logger,
      );
    });
    addTearDown(playback.dispose);
    final services = AppServices(
      environment: environment,
      playback: playback,
      recents: await RecentStore.load(null, logger: logger),
      device: PlayerDevice(orientation: OrientationController(), controls: NoDeviceControls()),
      loginGate: _NoLogin(),
      pageApi: ClientPageApi(client),
    );
    http.requests.clear();
    return _Phone._(http, services, players, engines, time);
  }

  /// The calls of the opens since the last ask, in order.
  List<String> calls() {
    final calls = [for (final path in http.paths) ?_names[path]];
    http.requests.clear();
    return calls;
  }

  Map<int, Object> sent(String path) => _sent(http.to(path).last);

  void fail(Iterable<String> paths, int status) {
    for (final path in paths) {
      http.dataRoutes[path] = (status, Uint8List(0));
    }
  }

  Future<_Page> open(VideoRoute route, {Future<void> Function() settle = settle}) async {
    final playback = PagePlayback(
      services: services,
      route: route,
      createSession: pageSession,
      restorePage: (route) => VideoPage(route: route),
    )..start();
    while (playback.session == null) {
      await Future<void>.microtask(() {});
    }
    final details = VideoPageDetailsModel(
      session: playback.session!,
      api: services.pageApi,
      isLoggedIn: () => true,
      accountMid: () => 7,
      requestLogin: () {},
      toast: (_) {},
      periodic: (_, _) => FakeTimer(Duration.zero, () {}),
      logger: Logger(session: 'test'),
    );
    addTearDown(() {
      details.dispose();
      playback.close();
    });
    await settle();
    return _Page(playback, details);
  }

  /// The first frame, which asks for the danmaku.
  Future<void> plays([double at = 76]) async {
    players.last.emit(const StatusChanged(PlayerStatus.playing));
    time.advance(PlaybackClock.jumpSettleMs);
    players.last.emit(PositionChanged(seconds: at, hostMs: time.clock.nowMs(), rate: 1));
    await settle();
  }
}

final class _Page {
  _Page(this.playback, this.details);

  final PagePlayback playback;
  final VideoPageDetailsModel details;

  PlaybackController get controller => playback.controller!;

  /// Who answered each thing on screen: 官方 or 网页, and '' for one that isn't there.
  Future<String> answered() async {
    await controller.danmaku.settle();
    final session = playback.session!;
    String who(Object? shown, Object phone) => shown == null ? '-' : (shown == phone ? 'P' : 'w');
    return [
      who(session.detail?.title, '测试视频'),
      who(session.detail?.stat.view, 123456),
      who(details.actions?.coins, 2),
      who(details.uploader?.fans, 475000),
      who(details.tags.firstOrNull?.name, '测试标签'),
      who(session.related.firstOrNull?.title, '相关视频一'),
      who(controller.qualities.firstOrNull?.id, 120),
      who(details.online.value, '53'),
      who(controller.danmaku.recent(90000).firstOrNull?.content, '官方弹幕'),
    ].join();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const route = VideoRoute(bvid: _bv, source: PlaySource.search);

  test('an open asks the iPhone app\'s four calls, each once, and the page shows their answers alone', () async {
    final phone = await _Phone.start();
    final page = await phone.open(route);
    await phone.plays();
    expect(await page.answered(), 'PPPPPPPPP');
    expect(phone.players.single.loaded!.startSeconds, 75, reason: 'the account\'s own place');
    expect(phone.engines.single.prepared.single.choice.video.located, isFalse);

    final view = phone.sent(_A.method);
    expect(
      (view[1], view[3], view[4], view[5]),
      (_A.aid, PlaySource.search.from, PlaySource.videoPage, PlaySource.search.fromSpmid),
    );
    final play = phone.sent(_play);
    expect((play[2], play[3]), (PlaySource.videoPage, PlaySource.search.fromSpmid));
    expect(phone.sent(_danmaku)[10], PlaySource.videoPage);
    expect(phone.calls(), _phoneOpen);
  });

  test('a card that names its part has the streams asked beside the page, still once', () async {
    final phone = await _Phone.start();
    final page = await phone.open(const VideoRoute(bvid: _bv, cidHint: _A.cid, source: PlaySource.search));
    await phone.plays();
    expect(await page.answered(), 'PPPPPPPPP');
    expect(phone.calls(), ['PLAY', 'VIEW', 'ONLINE', 'chapters', 'DANMAKU']);
    expect(phone.engines.single.prepared, hasLength(1));
  });

  test('a view handed in (a link in 简介 or a comment) asks the page\'s call for the rest', () async {
    final phone = await _Phone.start();
    final view = VideoView.fromJson((jsonDecode(Canned.view) as Map<String, Object?>)['data']);
    final page = await phone.open(VideoRoute(bvid: _bv, cid: _A.cid, view: view));
    await phone.plays();
    expect(await page.answered(), 'PPPPPPPPP');
    expect(phone.calls(), _phoneOpen);
  });

  for (final (name, failing, shown, calls) in [
    (
      'the page\'s',
      [_A.method],
      'wwwwwwPPP',
      [
        'VIEW', 'view', 'related', 'chapters', 'PLAY', 'card', 'relation', 'tags', 'ONLINE', 'DANMAKU', //
      ],
    ),
    ('the streams\'', [_play], 'PPPPPPwPP', ['VIEW', 'chapters', 'PLAY', 'play', 'ONLINE', 'DANMAKU']),
    ('the danmaku\'s', [_danmaku], 'PPPPPPPPw', [..._phoneOpen, 'danmaku']),
    ('the watchers\'', [_online], 'PPPPPPPwP', ['VIEW', 'chapters', 'PLAY', 'ONLINE', 'online', 'DANMAKU']),
    (
      'every',
      _official,
      'wwwwwwwww',
      [
        'VIEW', 'view', 'related', 'chapters', 'PLAY', 'play', 'card', 'relation', 'tags', //
        'ONLINE', 'online', 'DANMAKU', 'danmaku',
      ],
    ),
  ]) {
    test('$name call failing leaves the website\'s in its place, each once', () async {
      final phone = await _Phone.start();
      phone.fail(failing, 500);
      final page = await phone.open(route);
      await phone.plays();
      expect(await page.answered(), shown);
      expect(phone.calls(), unorderedEquals(calls));
      expect(page.controller.error, isNull);
    });
  }

  test('with the switch left off the website is asked from launch, each call once', () async {
    final phone = await _Phone.start(opensAsPhone: false);
    final page = await phone.open(route);
    await phone.plays();
    expect(await page.answered(), 'wwwwwwwww');
    expect(phone.calls(), unorderedEquals(_webOpen));
  });

  for (final (name, refused) in [('the page\'s', _A.method), ('the streams\'', _play)]) {
    test('risk control on $name call is followed by no other of the video\'s, and 重试 is the website\'s', () async {
      final phone = await _Phone.start();
      phone.fail([refused], 412);
      final page = await phone.open(route);
      final calls = phone.calls();
      expect(calls.skip(calls.indexOf(_names[refused]!)), isNot(anyElement(anyOf('view', 'unsigned view', 'play'))));
      page.playback.retry();
      await settle();
      await phone.plays();
      expect(phone.calls(), isNot(contains(_names[refused])));
      expect(page.controller.error, isNull);
    });
  }

  for (final cidHint in [null, _A.cid]) {
    final first = cidHint == null ? 'VIEW' : 'PLAY';
    testWidgets('a server that says nothing costs an open 4 s once, from $first on', (tester) async {
      final phone = await _Phone.start();
      for (final path in _official) {
        phone.http.errors[path] = StateError('never answers');
        phone.http.gates[path] = Completer<void>();
      }
      final page = await phone.open(
        VideoRoute(bvid: _bv, cidHint: cidHint, source: PlaySource.search),
        settle: () => tester.pump(const Duration(milliseconds: 3900)),
      );
      expect(phone.calls(), cidHint == null ? ['VIEW'] : ['PLAY', 'VIEW']);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      final after = phone.calls();
      expect(after, containsAll(['view', 'related', 'play']));
      expect(after, isNot(anyElement(isIn(_phoneOpen.where((call) => call != 'chapters')))));
      expect(page.controller.error, isNull);
    });
  }

  test('another part asks for its own streams, danmaku, tags and watchers, and for no page', () async {
    final phone = await _Phone.start();
    phone.http.dataRoutes[_A.method] = _framed(_A.page(parts: [_A.part(_A.cid, '第一集', 212), _A.part(12, '第二集', 100)]));
    final page = await phone.open(route);
    await phone.plays();
    phone.calls();
    page.playback.openOnPage(_bv, cid: 12);
    await settle();
    await phone.plays(5);
    expect(phone.sent(_danmaku)[2], 12);
    expect(phone.sent(_play)[3], PlaySource.search.fromSpmid);
    expect(phone.calls(), unorderedEquals(['tags', 'ONLINE', 'chapters', 'PLAY', 'DANMAKU']));
  });

  test('a queue\'s next video is opened as the iPhone app does, naming its list', () async {
    final phone = await _Phone.start();
    final queue = PlayQueue(
      kind: QueueKind.watchLater,
      title: '稍后再看',
      items: [
        const QueueItem(bvid: _bv, title: '一'),
        QueueItem(bvid: _next, title: '二'),
      ],
      playing: _bv,
    );
    final page = await phone.open(VideoRoute(bvid: _bv, source: PlaySource.watchLater, queue: queue));
    await phone.plays();
    phone.calls();
    phone.http.dataRoutes[_A.method] = _framed(_A.page(aid: _nextAid));
    page.playback.session!.playQueued(queue.items.last);
    await settle();
    await phone.plays();
    expect(phone.sent(_A.method)[5], PlaySource.watchLater.fromSpmid);
    expect(phone.calls(), unorderedEquals(_phoneOpen));
  });

  test('a related video sends the track its list gave it', () async {
    final phone = await _Phone.start();
    final page = await phone.open(route);
    phone.calls();
    phone.http.dataRoutes[_A.method] = _framed(_A.page(aid: _nextAid));
    page.playback.session!.playRelated(page.playback.session!.related.single);
    await settle();
    final view = phone.sent(_A.method);
    expect((view[3], view[5], view[8]), (PlaySource.related.from, PlaySource.related.fromSpmid, 'TRACK-0001'));
  });

  test('后台连播 into a related video sends its track too', () async {
    final phone = await _Phone.start();
    final binding = TestWidgetsFlutterBinding.instance;
    final page = await phone.open(route);
    await phone.plays();
    addTearDown(() => binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    phone.calls();
    phone.http.dataRoutes[_A.method] = _framed(_A.page(aid: _nextAid));
    phone.players.last.emit(const StatusChanged(PlayerStatus.ended));
    await settle();
    expect(page.playback.bvid, _next);
    final view = phone.sent(_A.method);
    expect((view[3], view[5], view[8]), (PlaySource.related.from, PlaySource.related.fromSpmid, 'TRACK-0001'));
  });

  test('a page opened again within 30 s asks its own page call, and shows nothing of the first\'s', () async {
    final phone = await _Phone.start();
    (await phone.open(route)).playback.close();
    await settle();
    phone.calls();
    phone.http.dataRoutes[_A.method] = _framed(_A.page(user: const [(3, 1)]));
    final again = await phone.open(const VideoRoute(bvid: _bv, source: PlaySource.history));
    await phone.plays();
    expect(again.details.actions?.coins, 1);
    expect(phone.calls(), _phoneOpen);
  });

  for (final (name, write) in <(String, Future<void> Function(PageApi api))>[
    ('点赞', (api) => api.like(aid: _A.aid, bvid: _bv, on: true, source: PlaySource.search)),
    ('点踩', (api) => api.dislike(aid: _A.aid, on: true)),
  ]) {
    test('$name sent the iPhone app\'s way leaves nothing of an older page answer', () async {
      final phone = await _Phone.start();
      for (final path in const ['/x/v2/view/like', '/x/v2/view/dislike']) {
        phone.http.routes[path] = (200, '{"code":0,"data":{}}');
      }
      await phone.services.environment.client.videoDetail(bvid: _bv, source: PlaySource.search);
      await write(phone.services.pageApi);
      expect((await phone.services.pageApi.relation(aid: _A.aid, bvid: _bv)).coins, 1);
      expect(phone.calls(), ['VIEW', 'relation']);
    });
  }

  for (final (name, source) in [
    (
      '推荐\'s big card',
      const PlaySource(fromSpmid: PlaySource.recommendPage, from: '76', spmid: PlaySource.recommendPage),
    ),
    ('动态\'s card, which names no source', null),
  ]) {
    test(
      '$name, playing in place, asks the iPhone app\'s way for ${source == null ? 'nothing' : 'its danmaku alone'}',
      () async {
        final phone = await _Phone.start();
        final card = FeedInlinePlayback(
          services: phone.services,
          video: const InlineVideo(bvid: _bv, cid: _A.cid),
          startAt: () => 0,
          released: (_) {},
          source: source == null ? null : () => source,
        );
        addTearDown(card.dispose);
        card.play();
        await settle();
        await phone.plays();
        if (source != null) expect(phone.sent(_danmaku)[10], PlaySource.recommendPage);
        final calls = phone.calls();
        expect(calls.where((call) => call == 'view' || call == 'play'), unorderedEquals(['view', 'play']));
        expect(calls.where(const {'VIEW', 'PLAY', 'DANMAKU', 'ONLINE', 'danmaku'}.contains), [
          source == null ? 'danmaku' : 'DANMAKU',
        ]);
      },
    );
  }

  for (final ahead in [false, true]) {
    test('竖屏\'s next video plays the website\'s streams, asked once, with the iPhone app\'s danmaku'
        '${ahead ? ', loaded ahead too' : ''}', () async {
      final phone = await _Phone.start();
      final page = await phone.open(route);
      await phone.plays();
      phone.http.routes[Canned.signedViewPath] = (
        200,
        '{"code":0,"data":{"bvid":"$_next","aid":$_nextAid,"title":"二","owner":{"mid":1},"pages":[{"cid":5,"page":1,"part":"","duration":100}]}}',
      );
      final detail = await phone.services.environment.client.videoDetail(bvid: _next, source: null);
      expect(detail.bvid, _next);
      phone.calls();
      if (ahead) await page.playback.warmNext(_next, detail: detail);
      page.playback.openOnPage(
        _next,
        source: const PlaySource(fromSpmid: '', spmid: PlaySource.verticalPage),
        detail: detail,
      );
      await settle();
      await phone.plays(1);
      expect(phone.sent(_danmaku)[10], PlaySource.verticalPage);
      expect(phone.engines.single.promoted, hasLength(ahead ? 1 : 0), reason: 'what was loaded ahead is what plays');
      expect(phone.engines.single.prepared, hasLength(2));
      expect(phone.calls().where(const {'VIEW', 'PLAY', 'DANMAKU', 'view', 'play', 'danmaku'}.contains), [
        'play',
        'DANMAKU',
      ]);
    });
  }
}
