import 'dart:async';
import 'dart:convert';

import 'package:bili_core/api.dart'
    show AppToken, BiliNetworkError, HTTPRequest, OfficialIdentity, PlaySource, VideoCard, VideoCodec;
import 'package:bili_core/devlog.dart';
import 'package:bili_core/engine.dart' show PlaybackMode;
import 'package:bili_core/shared.dart' show ManualClock;
import 'package:bilifast/account/keychain_store.dart';
import 'package:bilifast/account/login_gate.dart';
import 'package:bilifast/app/app_environment.dart';
import 'package:bilifast/app/app_scope.dart';
import 'package:bilifast/app/route_observer.dart';
import 'package:bilifast/app/swipe_back_route.dart';
import 'package:bilifast/comments/comments_tab.dart';
import 'package:bilifast/device/device_controls.dart';
import 'package:bilifast/device/orientation.dart';
import 'package:bilifast/device/player_device.dart';
import 'package:bilifast/home/feed_inline_player.dart';
import 'package:bilifast/home/recent_store.dart';
import 'package:bilifast/playback/playback_controller.dart';
import 'package:bilifast/player/bili_player.dart';
import 'package:bilifast/player/playback_clock.dart';
import 'package:bilifast/settings/autoplay_policy.dart';
import 'package:bilifast/video/fake_page_api.dart';
import 'package:bilifast/video/intro/intro_tab.dart';
import 'package:bilifast/video/page_details.dart';
import 'package:bilifast/video/page_playback.dart';
import 'package:bilifast/video/player_prefs.dart';
import 'package:bilifast/video/player_session.dart';
import 'package:bilifast/video/story/story_list.dart';
import 'package:bilifast/video/video_page.dart';
import 'package:bilifast/video/video_route.dart';
import 'package:bilifast/video/watch_reporter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app/fake_keychain.dart';
import '../comments/comment_fixtures.dart' as reply;
import '../playback/fakes.dart';
import '../playback/phone_streams.dart';
import '../support/fake_player.dart';
import '../support/fake_video_actions.dart';

const mobilePath = '/x/report/heartbeat/mobile';
const historyPath = '/x/v2/history/report';
const webPath = '/x/click-interface/web/heartbeat';
const ok = '{"code":0,"message":"0","ttl":1}';
const bv = 'BV1GJ411x7h7';
const other = 'BV1xx411c7mD';
const p1 = 137649199;
const p2 = 137649200;

const recommended = PlaySource(
  fromSpmid: 'tm.recommend.0.0',
  from: '7',
  trackId: 'TRACK.1.2.3',
  flowData: '{"flow_card_type":"av"}',
);

/// The other video, as the signed view answers for it.
final otherView = Canned.view.replaceAll(bv, other).replaceAll('80433022', '80433023');

class _NoLogin implements LoginGate {
  @override
  Future<bool> request(BuildContext context) async => false;
}

/// Where a page was opened from reaches the official watch reports of its video: from the route to the playback, and
/// from the page that takes 推荐's card over.
void main() {
  late CannedHttp http;
  late AppEnvironment environment;
  late AppServices services;
  late ManualClock time;
  late List<FakePlayer> players;
  late List<FakeEngine> engines;

  /// The playurl calls: where each said its play came from, null for the website's, and the quality.
  List<(String?, int)> streams() => [
    for (final request in http.requests)
      if (request.url.path == PhoneStreams.path)
        (PhoneStreams.asked(request).fromSpmid, PhoneStreams.asked(request).quality)
      else if (request.url.path == Canned.playUrlPath)
        (null, int.parse(request.url.queryParameters['qn']!)),
  ];

  setUp(() {
    http = Canned.http()
      ..routes[mobilePath] = (200, ok)
      ..routes[historyPath] = (200, ok)
      ..routes[webPath] = (200, ok);
    players = [];
    engines = [];
    final savedPrefs = PlayerPrefs.shared;
    final savedPolicy = AutoplayPolicy.shared;
    PlayerPrefs.shared = PlayerPrefs.memory();
    AutoplayPolicy.shared = AutoplayPolicy.fixed();
    addTearDown(() {
      PlayerPrefs.shared = savedPrefs;
      AutoplayPolicy.shared = savedPolicy;
    });
  });

  PageDetails fakeDetails({
    required PlayerSession session,
    required AppServices services,
    required void Function(String message) toast,
    required VoidCallback requestLogin,
    required Listenable logins,
    required PlaySource Function() playSource,
  }) => FakePageDetails();

  Widget page(VideoRoute route, {PageDetailsFactory? details, List<VideoRoute>? opened}) => VideoPage(
    route: route,
    createSession: pageSession,
    createDetails: details ?? fakeDetails,
    openPage: (context, route) async => opened?.add(route),
  );

  Future<void> host(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(440, 956)
      ..devicePixelRatio = 1
      ..padding = const FakeViewPadding(top: 62, bottom: 34)
      ..viewPadding = const FakeViewPadding(top: 62, bottom: 34);
    addTearDown(tester.view.reset);
    final logger = Logger(session: 'test');
    environment = await AppEnvironment.load(
      keychain: FakeKeychain(const StoredCookies(Canned.cookies)),
      http: http,
      logger: logger,
    );
    await environment.refreshAccount();
    environment.client.appToken = AppToken(
      accessToken: 'ACCESS',
      refreshToken: 'REFRESH',
      mid: 7,
      expiresAt: DateTime.utc(2027, 4, 1),
      identity: OfficialIdentity.iphone,
    );
    final now = DateTime.fromMillisecondsSinceEpoch((Canned.deadline - 1000) * 1000);
    time = ManualClock(10000);
    final playback = AppPlayback(() async {
      final player = FakePlayer();
      players.add(player);
      final engine = FakeEngine();
      engines.add(engine);
      return PlaybackController(
        client: environment.client,
        engine: engine,
        player: player,
        clock: time.clock,
        now: () => now,
        startTimer: FakeTimers().start,
        logger: logger,
      );
    });
    addTearDown(playback.dispose);
    services = AppServices(
      environment: environment,
      playback: playback,
      recents: await RecentStore.load(null, logger: logger),
      device: PlayerDevice(orientation: OrientationController(), controls: NoDeviceControls()),
      loginGate: _NoLogin(),
      pageApi: FakePageApi(),
    );
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: services.navigator,
        navigatorObservers: [pageRoutes],
        builder: (context, child) => AppScope(services: services, child: child!),
        home: const SizedBox(),
      ),
    );
  }

  /// The client makes the iPhone app's calls, and the one for the streams is answered.
  void answersAsPhone() {
    asPhone(environment.client);
    http.dataRoutes[PhoneStreams.path] = PhoneStreams.answer(PhoneStreams.info({120: 12, 80: 12}));
  }

  Future<void> frames(WidgetTester tester, [int n = 10]) async {
    for (var i = 0; i < n; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> plays(WidgetTester tester, FakePlayer player, double seconds) async {
    player.emit(const StatusChanged(PlayerStatus.playing));
    time.advance(PlaybackClock.jumpSettleMs);
    player.emit(PositionChanged(seconds: seconds, hostMs: time.clock.nowMs(), rate: 1));
    await frames(tester, 2);
  }

  Map<String, String> form(HTTPRequest request) => Uri.splitQueryString(utf8.decode(request.body!));

  /// The start reports sent so far.
  List<Map<String, String>> starts() => [
    for (final request in http.to(mobilePath))
      if (form(request)['start_ts'] == '0') form(request),
  ];
  List<Map<String, String>> ends() => [
    for (final request in http.to(mobilePath))
      if (form(request)['start_ts'] != '0') form(request),
  ];

  void expectRecommended(Map<String, String> beat) {
    expect(beat['from'], '7');
    expect(beat['from_spmid'], 'tm.recommend.0.0');
    expect(beat['track_id'], 'TRACK.1.2.3');
    expect(beat['report_flow_data'], '{"flow_card_type":"av"}');
  }

  void expectUnknown(Map<String, String> beat) {
    expect(beat['from'], '');
    expect(beat['from_spmid'], '');
    expect(beat['track_id'], '');
    expect(beat.containsKey('report_flow_data'), isFalse);
  }

  testWidgets('a page\'s reports name where its route says it was opened from; a route that says nothing, nothing', (
    tester,
  ) async {
    await host(tester);
    final navigator = services.navigator.currentState!;
    unawaited(
      navigator.push(
        SwipeBackPageRoute<void>(
          builder: (_) => page(const VideoRoute(bvid: bv, cid: p1, start: 0, source: recommended)),
        ),
      ),
    );
    await frames(tester, 20);
    await plays(tester, players.single, 8);
    expectRecommended(starts().single);
    unawaited(navigator.maybePop());
    await frames(tester, 20);
    expectRecommended(ends().single);
    expect(ends().single['session'], starts().single['session']);
    expect(http.to(historyPath), hasLength(1));
    expect(http.to(webPath), isEmpty);

    unawaited(
      navigator.push(
        SwipeBackPageRoute<void>(
          builder: (_) => page(const VideoRoute(bvid: bv, cid: p1, start: 0)),
        ),
      ),
    );
    await frames(tester, 20);
    await plays(tester, players.last, 8);
    expectUnknown(starts().last);
    unawaited(navigator.maybePop());
    await frames(tester, 20);
  });

  testWidgets(
    'a card playing in place asks the website for its streams; the page that takes it over as the card\'s own '
    'page',
    (tester) async {
      await host(tester);
      answersAsPhone();
      const inPlace = PlaySource(fromSpmid: 'tm.recommend.0.0', from: '76', spmid: 'tm.recommend.0.0');
      final card = FeedInlinePlayback(
        services: services,
        video: const InlineVideo(bvid: bv, cid: p1),
        source: () => inPlace,
        startAt: () => 0,
        released: (_) {},
      );
      addTearDown(card.dispose);
      card.play();
      await frames(tester, 10);
      await plays(tester, players.single, 5);
      final controller = card.controller!;
      expect(streams(), [(null, 120)]);
      expect(http.to(Canned.signedViewPath), hasLength(1));
      expect(controller.sourceOf!(bv), same(inPlace), reason: 'its danmaku is the iPhone app\'s to give');

      final inline = card.handOver()!;
      unawaited(
        services.navigator.currentState!.push(
          SwipeBackPageRoute<void>(
            builder: (_) => page(VideoRoute(bvid: bv, playback: inline, source: recommended)),
          ),
        ),
      );
      await frames(tester, 20);
      expect(streams(), hasLength(1), reason: 'the page goes on with what plays');
      expect(http.to(Canned.signedViewPath), hasLength(1));
      expect(controller.sourceOf!(bv), same(recommended));
      expect(controller.sourceOf!(other), isNull, reason: 'the page\'s source is its own video\'s');
      unawaited(controller.setQuality(80));
      await frames(tester, 2);
      expect(streams(), [(null, 120), ('tm.recommend.0.0', 80)]);
      unawaited(services.navigator.currentState!.maybePop());
      await frames(tester, 20);
    },
  );

  testWidgets('a related card opened as a page of its own carries the track its list gave it', (tester) async {
    await host(tester);
    final opened = <VideoRoute>[];
    unawaited(
      services.navigator.currentState!.push(
        SwipeBackPageRoute<void>(
          builder: (_) => page(
            const VideoRoute(bvid: bv, cid: p1, start: 0, source: recommended),
            opened: opened,
          ),
        ),
      ),
    );
    await frames(tester, 20);
    final list = tester.widget<IntroTab>(find.byType(IntroTab));
    for (final trackId in ['TRACK-0002', null]) {
      list.onOpenRelated(
        VideoCard(
          aid: 2,
          bvid: other,
          cid: 3,
          title: '',
          cover: '',
          duration: 1,
          ownerMid: 2,
          ownerName: '',
          views: 0,
          danmaku: 0,
          likes: 0,
          trackId: trackId,
        ),
      );
    }
    expect(
      [for (final route in opened) (route.bvid, route.source.from, route.source.trackId)],
      [(other, '2', 'TRACK-0002'), (other, '2', null)],
      reason: 'never the page\'s own',
    );
    unawaited(services.navigator.currentState!.maybePop());
    await frames(tester, 20);
  });

  testWidgets('the saved quality, codec and mode are the first open\'s: one playurl call, whose answer plays', (
    tester,
  ) async {
    await host(tester);
    answersAsPhone();
    final navigator = services.navigator.currentState!;
    final prefs = PlayerPrefs.shared
      ..quality = 80
      ..codec = VideoCodec.av1;
    for (final btr in [true, false]) {
      prefs.btr = btr;
      http.requests.clear();
      unawaited(
        navigator.push(
          SwipeBackPageRoute<void>(
            builder: (_) => page(const VideoRoute(bvid: bv, cidHint: p1, source: recommended)),
          ),
        ),
      );
      await frames(tester, 20);
      expect(streams(), [(null, 80)], reason: 'btr: $btr');
      final prepared = engines.last.prepared.single;
      expect(prepared.choice.video.codecid, VideoCodec.av1.codecid);
      expect(prepared.mode, btr ? PlaybackMode.btr : PlaybackMode.direct);
      expect(players.last.loaded, isNotNull);
      unawaited(navigator.maybePop());
      await frames(tester, 20);
    }
  });

  testWidgets('a saved Hi-Res is the first open\'s too, for 大会员 only, and never a card\'s', (tester) async {
    await host(tester);
    PlayerPrefs.shared.hiRes = true;
    final atOpen = <bool>[];
    PagePlayback started({bool inline = false}) {
      final playback = PagePlayback(
        services: services,
        route: const VideoRoute(bvid: bv, cidHint: p1),
        // Made right after the open went out, and setting Hi-Res itself.
        createSession:
            ({
              required controller,
              required services,
              required open,
              required onSeeked,
              required requestLogin,
              required willPlay,
            }) {
              atOpen.add(controller.hiRes);
              return pageSession(
                controller: controller,
                services: services,
                open: open,
                onSeeked: onSeeked,
                requestLogin: requestLogin,
                willPlay: willPlay,
              );
            },
        restorePage: (_) => const SizedBox(),
        inline: inline,
      )..start();
      addTearDown(playback.close);
      return playback;
    }

    final vip = started();
    await frames(tester, 5);
    final card = started(inline: true);
    await frames(tester, 5);
    expect(atOpen, [true, false]);
    expect(vip.controller!.hiRes, isTrue);
    expect(card.controller!.hiRes, isFalse);
  });

  testWidgets(
    'a card given no source (动态\'s) reports nothing while it plays inline; the page that takes it over does',
    (tester) async {
      await host(tester);
      final card = FeedInlinePlayback(
        services: services,
        video: const InlineVideo(bvid: bv, cid: p1),
        startAt: () => 0,
        released: (_) {},
      );
      addTearDown(card.dispose);
      card.play();
      await frames(tester, 10);
      final player = players.single;
      await plays(tester, player, 5);
      expect(http.to(mobilePath), isEmpty);
      expect(http.to(webPath), isEmpty);

      final navigator = services.navigator.currentState!;
      final inline = card.handOver()!;
      unawaited(
        navigator.push(
          SwipeBackPageRoute<void>(
            builder: (_) => page(VideoRoute(bvid: bv, playback: inline, source: recommended)),
          ),
        ),
      );
      await frames(tester, 20);
      await plays(tester, player, 6);
      expectRecommended(starts().single);
      unawaited(navigator.maybePop());
      await frames(tester, 20);
      expectRecommended(ends().single);
      expect(http.to(webPath), isEmpty);
    },
  );

  group('推荐\'s card, its inline plays reported', () {
    const inlineSource = PlaySource(
      fromSpmid: 'tm.recommend.0.0',
      from: '76',
      trackId: 'TRACK.1.2.3',
      flowData: '{"flow_card_type":"av"}',
      spmid: 'tm.recommend.0.0',
      historySource: 'tianma-inline',
    );

    Future<FeedInlinePlayback> inlineCard(WidgetTester tester) async {
      final card = FeedInlinePlayback(
        services: services,
        video: const InlineVideo(bvid: bv, cid: p1),
        source: () => inlineSource,
        startAt: () => 0,
        released: (_) {},
      )..play();
      addTearDown(card.dispose);
      await frames(tester, 10);
      return card;
    }

    /// Plays on from [from] in steps the clock allows.
    Future<void> playsOn(WidgetTester tester, double from) async {
      for (final step in [0.0, 0.8, 1.6]) {
        await plays(tester, players.last, from + step);
      }
    }

    /// The official reports in order, by what each says it is.
    List<String> order() => [
      for (final request in http.requests)
        if (request.url.path == mobilePath)
          '${form(request)['from']} ${form(request)['start_ts'] == '0' ? 'start' : 'end'}'
        else if (request.url.path == historyPath)
          'history ${form(request)['source'] ?? ''}'.trim(),
    ];

    AppToken token(OfficialIdentity identity) => AppToken(
      accessToken: 'ACCESS',
      refreshToken: 'REFRESH',
      mid: 7,
      expiresAt: DateTime.utc(2027, 4, 1),
      identity: identity,
    );

    void opens(PagePlayback inline) => unawaited(
      services.navigator.currentState!.push(
        SwipeBackPageRoute<void>(
          builder: (_) => page(VideoRoute(bvid: bv, playback: inline, source: recommended)),
        ),
      ),
    );

    testWidgets('a page taking it over: the card\'s end and place, then the page\'s start, and its own end', (
      tester,
    ) async {
      await host(tester);
      final card = await inlineCard(tester);
      expect(order(), isEmpty, reason: 'nothing while it loads');
      await playsOn(tester, 0);
      expect(order(), ['76 start']);
      final gate = http.gates[historyPath] = Completer<void>();
      opens(card.handOver()!);
      await frames(tester, 20);
      await playsOn(tester, 2);
      expect(order(), ['76 start', '76 end', 'history tianma-inline'], reason: 'the page waits for its answer');
      gate.complete();
      await frames(tester, 2);
      expect(order(), ['76 start', '76 end', 'history tianma-inline', '7 start']);
      unawaited(services.navigator.currentState!.maybePop());
      await frames(tester, 20);
      expect(order(), ['76 start', '76 end', 'history tianma-inline', '7 start', '7 end', 'history']);
      expectRecommended(ends().last);
      expect(ends().first['list_play_time'], '2');
      expect(ends().last['auto_play'], '0');
      expect(ends().last['session'], isNot(ends().first['session']));
      expect(http.to(webPath), isEmpty);
    });

    testWidgets('paused and played again, two plays; taken over while paused, the card adds none', (tester) async {
      await host(tester);
      final card = await inlineCard(tester);
      await playsOn(tester, 0);
      card.pause();
      players.single.emit(const StatusChanged(PlayerStatus.paused));
      await frames(tester, 2);
      const one = ['76 start', '76 end', 'history tianma-inline'];
      expect(order(), one);
      card.play();
      await playsOn(tester, 1.6);
      card.pause();
      players.single.emit(const StatusChanged(PlayerStatus.paused));
      await frames(tester, 2);
      expect(order(), [...one, ...one]);
      expect(starts().map((beat) => beat['session']).toSet(), hasLength(2));

      opens(card.handOver()!);
      await frames(tester, 20);
      await playsOn(tester, 3.2);
      expect(order(), [...one, ...one, '7 start']);
      unawaited(services.navigator.currentState!.maybePop());
      await frames(tester, 20);
    });

    testWidgets('let go, its play ends; stopped before the player came, or with nothing played, nothing goes out', (
      tester,
    ) async {
      await host(tester);
      final card = await inlineCard(tester);
      await playsOn(tester, 0);
      card.release();
      await frames(tester, 4);
      expect(order(), ['76 start', '76 end', 'history tianma-inline']);

      http.requests.clear();
      card
        ..play()
        ..pause();
      await frames(tester, 10);
      await playsOn(tester, 0);
      card.release();
      await frames(tester, 4);
      expect(order(), isEmpty, reason: 'held when its player came');

      card.play();
      await frames(tester, 10);
      players.last.emit(const StatusChanged(PlayerStatus.playing));
      await frames(tester, 2);
      card.release();
      await frames(tester, 4);
      expect(order(), isEmpty, reason: 'nothing of it was played');
    });

    testWidgets('a lap ends the play and the loop reports nothing; the page that takes it over starts its own', (
      tester,
    ) async {
      await host(tester);
      final card = await inlineCard(tester);
      await playsOn(tester, 0);
      players.single.emit(const StatusChanged(PlayerStatus.ended));
      await frames(tester, 2);
      expect(card.laps, 1);
      await playsOn(tester, 0);
      const one = ['76 start', '76 end', 'history tianma-inline'];
      expect(order(), one);
      expect(form(http.to(historyPath).single)['progress'], '-1');
      opens(card.handOver()!);
      await frames(tester, 20);
      await playsOn(tester, 2);
      expect(order(), [...one, '7 start']);
      unawaited(services.navigator.currentState!.maybePop());
      await frames(tester, 20);
    });

    testWidgets('the app\'s own 最近打开 hears nothing of it', (tester) async {
      await host(tester);
      services.recents.add(
        const RecentVideo(bvid: bv, cid: p1, title: '视频', part: '', page: 1, pageCount: 1, progress: 5),
      );
      final card = await inlineCard(tester);
      await playsOn(tester, 0);
      card.pause();
      await frames(tester, 2);
      expect(order(), hasLength(3));
      card.release();
      await frames(tester, 2);
      expect(services.recents.items.singleWhere((item) => item.bvid == bv && item.cid == p1).progress, 5);
    });

    for (final (name, prepare) in <(String, void Function())>[
      ('an Android token', () => environment.client.appToken = token(OfficialIdentity.android)),
      ('no token', () => environment.client.appToken = null),
      ('the fake account', () => environment.useFakeAccount()),
    ]) {
      testWidgets('silent under $name, and nothing is kept for later', (tester) async {
        await host(tester);
        prepare();
        final card = await inlineCard(tester);
        await playsOn(tester, 0);
        card.pause();
        await frames(tester, 2);
        card.release();
        await frames(tester, 4);
        expect(order(), isEmpty);
        expect(http.to(webPath), isEmpty);
        expect(services.historyOutbox.plays, isEmpty);
        expect(services.historyOutbox.reports, isEmpty);
      });
    }

    testWidgets('silent while logged out', (tester) async {
      await host(tester);
      http.routes[Canned.navPath] = (200, Canned.navLoggedOut);
      await environment.refreshAccount();
      expect(WatchReporter.canReport(environment), isFalse);
      final card = await inlineCard(tester);
      await playsOn(tester, 0);
      card.release();
      await frames(tester, 4);
      expect(order(), isEmpty);
      expect(http.to(webPath), isEmpty);
    });

    testWidgets('an end that gets no answer waits in the app\'s own outbox', (tester) async {
      await host(tester);
      final card = await inlineCard(tester);
      await playsOn(tester, 0);
      http.errors[mobilePath] = const BiliNetworkError('SocketException');
      card.release();
      await frames(tester, 4);
      final kept = services.historyOutbox.plays.single;
      expect(kept.report.inline, isTrue);
      expect(kept.report.source.historySource, 'tianma-inline');
    });
  });

  group('the page\'s own 👍', () {
    late PageDetails details;
    PageDetails realDetails({
      required PlayerSession session,
      required AppServices services,
      required void Function(String message) toast,
      required VoidCallback requestLogin,
      required Listenable logins,
      required PlaySource Function() playSource,
    }) => details = pageDetails(
      session: session,
      services: services,
      toast: toast,
      requestLogin: requestLogin,
      logins: logins,
      playSource: playSource,
    );
    List<PlaySource> sources() => (services.pageApi as FakePageApi).sources;

    Future<PagePlayback> opened(WidgetTester tester) async {
      await host(tester);
      final playback = PagePlayback(
        services: services,
        route: const VideoRoute(bvid: bv, cid: p1, start: 0, source: recommended),
        createSession: pageSession,
        restorePage: page,
      )..start();
      await frames(tester, 10);
      unawaited(
        services.navigator.currentState!.push(
          SwipeBackPageRoute<void>(
            builder: (_) => page(
              VideoRoute(bvid: bv, playback: playback, source: recommended),
              details: realDetails,
            ),
          ),
        ),
      );
      await frames(tester, 20);
      await plays(tester, players.single, 3);
      return playback;
    }

    Future<void> close(WidgetTester tester) async {
      unawaited(services.navigator.currentState!.maybePop());
      await frames(tester, 20);
      await tester.pumpWidget(const SizedBox());
    }

    testWidgets('names the source of the play under way', (tester) async {
      await opened(tester);
      await tester.tap(find.byKey(const ValueKey('action-like')));
      await frames(tester, 2);
      expect(sources(), [same(recommended)]);
      await close(tester);
    });

    testWidgets('while the next video loads, the actions are still the old video\'s, and a like names its source', (
      tester,
    ) async {
      final playback = await opened(tester);
      http
        ..routes[Canned.viewPath] = (200, otherView)
        ..routes[Canned.signedViewPath] = (200, otherView);
      final gates = [http.gates[Canned.viewPath] = Completer(), http.gates[Canned.signedViewPath] = Completer()];
      playback.openOnPage(other, source: PlaySource.related);
      await frames(tester, 4);
      await details.actions!.toggleLike();
      await frames(tester, 2);
      expect(sources(), [same(recommended)]);
      // Another part of it picked before its details are in.
      playback.openOnPage(other, cid: p2);
      await frames(tester, 2);
      expect(playback.source, same(recommended));

      for (final gate in gates) {
        gate.complete();
      }
      await frames(tester, 10);
      await details.actions!.toggleLike();
      await frames(tester, 2);
      expect(sources(), [same(recommended), same(PlaySource.related)]);

      // A reload empties the details for a moment; the actions are this video's all along.
      http.gates[Canned.viewPath] = http.gates[Canned.signedViewPath] = Completer();
      playback.retry();
      await tester.pump();
      expect(playback.source, same(PlaySource.related));
      http.gates[Canned.viewPath]!.complete();
      await frames(tester, 10);
      await close(tester);
    });

    testWidgets('a comment\'s names the play its video is in, and none while another video loads', (tester) async {
      final playback = await opened(tester);
      final comment = reply.comment(5005);
      (services.pageApi as FakePageApi).commentList = [comment];
      await tester.tap(find.byKey(const ValueKey('tab-comments')));
      await frames(tester, 20);
      final model = tester.widget<CommentsTab>(find.byType(CommentsTab)).model;
      await model.toggleLike(comment);
      await frames(tester, 2);
      expect(sources(), [same(recommended)]);

      http
        ..routes[Canned.viewPath] = (200, otherView)
        ..routes[Canned.signedViewPath] = (200, otherView);
      final gates = [http.gates[Canned.viewPath] = Completer(), http.gates[Canned.signedViewPath] = Completer()];
      playback.openOnPage(other, source: PlaySource.related);
      await frames(tester, 4);
      await model.toggleLike(comment);
      await frames(tester, 2);
      expect(sources(), hasLength(1));
      expect((services.pageApi as FakePageApi).calls.where((call) => call.startsWith('likeComment')), hasLength(2));

      for (final gate in gates) {
        gate.complete();
      }
      await frames(tester, 10);
      await close(tester);
    });
  });

  testWidgets('another part of the video keeps the source, another video opened on the page has none; an open that '
      'followed on its own says auto_play 99', (tester) async {
    await host(tester);
    final playback = PagePlayback(
      services: services,
      route: const VideoRoute(bvid: bv, cid: p1, start: 0, source: recommended),
      createSession: pageSession,
      restorePage: page,
    )..start();
    await frames(tester, 10);
    final player = players.single;
    await plays(tester, player, 3);
    expect(playback.restartRoute.source, same(recommended));

    playback.openOnPage(bv, cid: p2);
    await frames(tester, 10);
    await plays(tester, player, 3);
    expect(starts().map((beat) => beat['cid']), ['$p1', '$p2']);
    expect(ends().single['cid'], '$p1', reason: 'the open before it ended there');
    starts().forEach(expectRecommended);
    expect(starts().map((beat) => beat['auto_play']), ['0', '0']);

    http
      ..routes[Canned.viewPath] = (200, otherView)
      ..routes[Canned.signedViewPath] = (200, otherView);
    playback.openOnPage(other, followed: true);
    await frames(tester, 10);
    await plays(tester, player, 3);
    final last = starts().last;
    expect(last['aid'], '80433023');
    expectUnknown(last);
    expect(last['auto_play'], '99');
    expect(identical(playback.restartRoute.source, PlaySource.unknown), isTrue);

    playback.close();
    await frames(tester, 4);
    expect(ends(), hasLength(3));
    expectUnknown(ends().last);
    expect(ends().last['auto_play'], '99');
  });

  group('竖屏', () {
    const relatedPath = '/x/web-interface/archive/related';
    const related =
        '{"code":0,"message":"0","ttl":1,"data":[{"bvid":"$other","aid":80433023,"cid":0,"title":"另一个视频",'
        '"pic":"","duration":100,"owner":{"mid":2,"name":"B"},"stat":{"view":1,"danmaku":0,"like":0}}]}';

    PagePlayback started() => PagePlayback(
      services: services,
      route: const VideoRoute(bvid: bv, cid: p1, start: 0, source: recommended),
      createSession: pageSession,
      restorePage: page,
    )..start();

    testWidgets('the feed\'s first entry is the video playing, at the part playing', (tester) async {
      await host(tester);
      final playback = started();
      await frames(tester, 10);
      expect(playback.storyEntry!.cid, p1);
      playback.openOnPage(bv, cid: p2);
      await frames(tester, 10);
      expect(playback.storyEntry!.cid, p2);
      final story = playback.beginStory();
      expect(identical(playback.beginStory(), story), isTrue);
      expect(story.current!.bvid, bv);
      expect(story.current!.cid, p2);
      playback.close();
      await frames(tester, 4);
      expect(playback.story, isNull);
    });

    testWidgets('the official feed only under an iPhone token with reports allowed', (tester) async {
      await host(tester);
      final playback = started();
      await frames(tester, 10);
      expect((playback.beginStory() as StoryList).official, isTrue);
      playback.endStory();

      environment.client.appToken = AppToken(
        accessToken: 'ACCESS',
        refreshToken: 'REFRESH',
        mid: 7,
        expiresAt: DateTime.utc(2027, 4, 1),
        identity: OfficialIdentity.android,
      );
      expect((playback.beginStory() as StoryList).official, isFalse);
      playback.endStory();

      environment.client.appToken = null;
      expect((playback.beginStory() as StoryList).official, isFalse);
      playback
        ..endStory()
        ..close();
      await frames(tester, 4);
    });

    void serves(String view) => http
      ..routes[Canned.viewPath] = (200, view)
      ..routes[Canned.signedViewPath] = (200, view);

    List<String?> places() => [for (final request in http.to(historyPath)) form(request)['source']];

    /// What a play of the entered video reports from 竖屏 on.
    void expectEnteredInVertical(Map<String, String> beat) {
      expect(beat['aid'], '80433022');
      expect(beat['spmid'], 'main.ugc-video-detail-vertical.0.0');
      expect(beat['from'], 'default-value');
      expect(beat['from_spmid'], 'tm.recommend.0.0');
      expect(beat['track_id'], 'TRACK.1.2.3');
      expect(beat['report_flow_data'], '{"flow_card_type":"av"}');
      expect(beat['auto_play'], '0');
    }

    testWidgets('the official feed failing hands over to the related list; the video swiped to reports as the '
        'official app\'s (99, story-series), and so does the entered video swiped back to (0, story-single)', (
      tester,
    ) async {
      await host(tester);
      http.routes[relatedPath] = (200, related);
      final playback = started();
      await frames(tester, 10);
      final player = players.single;
      await plays(tester, player, 3);
      final story = playback.beginStory();
      await frames(tester, 4);
      expect([for (final entry in story.entries) entry.bvid], [bv, other]);
      expect(http.to('/x/v2/feed/index/story'), hasLength(1), reason: 'asked once, answered 404');

      serves(otherView);
      expect(story.moveNext(), isTrue);
      await frames(tester, 10);
      await plays(tester, player, 3);
      expect(playback.bvid, other);
      final start = starts().last;
      expect(start['aid'], '80433023');
      expect(start['spmid'], 'main.ugc-video-detail-vertical.0.0');
      expect(start['from'], 'default-value');
      expect(start['from_spmid'], 'tm.recommend.0.0');
      expect(start['track_id'], '');
      expect(start['auto_play'], '99');

      final enteredEnd = ends().single;
      expectRecommended(enteredEnd);
      expect(enteredEnd['spmid'], 'united.player-video-detail.0.0', reason: 'its first play keeps how it began');
      expect(enteredEnd['auto_play'], '0');
      expect(places(), [null]);

      serves(Canned.view);
      expect(story.movePrevious(), isTrue);
      await frames(tester, 10);
      await plays(tester, player, 3);
      expect(playback.bvid, bv);
      expectEnteredInVertical(starts().last);
      expect(ends().last['aid'], '80433023');
      expect(ends().last['auto_play'], '99');
      expect(places(), [null, 'story-series']);

      playback.close();
      await frames(tester, 4);
      expectEnteredInVertical(ends().last);
      expect(places(), [null, 'story-series', 'story-single']);
    });

    testWidgets('from 竖屏 on, a new play of the entered video (a reload) reports as 竖屏\'s entered video; the play '
        'under way keeps how it began', (tester) async {
      await host(tester);
      final playback = started();
      await frames(tester, 10);
      final player = players.single;
      await plays(tester, player, 3);
      playback.beginStory();
      playback.retry();
      await frames(tester, 10);
      await plays(tester, player, 3);
      expect(starts(), hasLength(2));
      expect(starts().first['spmid'], 'united.player-video-detail.0.0');
      expectRecommended(ends().single);
      expect(ends().single['spmid'], 'united.player-video-detail.0.0');
      expectEnteredInVertical(starts().last);
      expect(places(), [null]);
      playback.close();
      await frames(tester, 4);
      expect(places(), [null, 'story-single']);
    });

    testWidgets('竖屏 left while the video swiped to still loads: the actions are the entered video\'s, and name its own '
        'source again', (tester) async {
      await host(tester);
      http.routes[relatedPath] = (200, related);
      final playback = started();
      await frames(tester, 10);
      await plays(tester, players.single, 3);
      final story = playback.beginStory();
      await frames(tester, 4);
      serves(otherView);
      final gate = http.gates[Canned.viewPath] = http.gates[Canned.signedViewPath] = Completer();
      expect(story.moveNext(), isTrue);
      await frames(tester, 4);
      expect(playback.source.spmid, PlaySource.verticalPage);
      playback.endStory();
      expect(playback.source, same(recommended));

      gate.complete();
      await frames(tester, 10);
      expect(playback.source.spmid, PlaySource.videoPage);
      expect(playback.source, isNot(same(recommended)));
      playback.close();
      await frames(tester, 4);
    });

    testWidgets('ending 竖屏 on the entered video gives it back its own source; on a video swiped to, the video page\'s '
        'labels with where 竖屏 was entered from, so a part from 选集 and the page brought back report no 竖屏', (
      tester,
    ) async {
      await host(tester);
      http.routes[relatedPath] = (200, related);
      final playback = started();
      await frames(tester, 10);
      final player = players.single;
      await plays(tester, player, 3);
      playback
        ..beginStory()
        ..endStory();
      expect(identical(playback.restartRoute.source, recommended), isTrue);
      playback.retry();
      await frames(tester, 10);
      await plays(tester, player, 3);
      expectRecommended(starts().last);
      expect(starts().last['spmid'], 'united.player-video-detail.0.0');

      final story = playback.beginStory();
      await frames(tester, 4);
      serves(otherView);
      expect(story.moveNext(), isTrue);
      await frames(tester, 10);
      await plays(tester, player, 3);
      playback.endStory();
      expect(playback.bvid, other);
      final source = playback.restartRoute.source;
      expect(source.spmid, PlaySource.videoPage);
      expect(source.historySource, isNull);
      expect(source.fromSpmid, 'tm.recommend.0.0');
      expect(source.from, '7');
      expect(source.trackId, isNull, reason: 'a related video has no track data of its own');

      playback.openOnPage(other, cid: p2);
      await frames(tester, 10);
      await plays(tester, player, 3);
      final part = starts().last;
      expect(part['cid'], '$p2');
      expect(part['spmid'], 'united.player-video-detail.0.0');
      expect(part['from'], '7');
      expect(part['from_spmid'], 'tm.recommend.0.0');
      playback.close();
      await frames(tester, 4);
      expect(places().last, isNull);
    });

    testWidgets("a page brought back goes back to its route's related list only when it left from 竖屏, on a video "
        'still in the list, placed on that video', (tester) async {
      VideoCard card(String bvid) => VideoCard(
        aid: 2,
        bvid: bvid,
        cid: 30,
        title: '相关视频',
        cover: '',
        duration: 60,
        ownerMid: 4,
        ownerName: 'UP',
        views: 1,
        danmaku: 1,
        likes: 1,
      );
      await host(tester);
      final story = RelatedStory(cards: [card(bv), card(other)], index: 1);
      serves(otherView);
      final playback = PagePlayback(
        services: services,
        route: VideoRoute(bvid: other, start: 0, relatedStory: story),
        createSession: pageSession,
        restorePage: page,
      )..start();
      await frames(tester, 10);

      final detailPage = Object();
      playback
        ..attach(detailPage, requestLogin: () {})
        ..detach(detailPage)
        ..letGo(detailPage);
      expect(playback.restartRoute.relatedStory, isNull, reason: 'left from 详情页');

      final storyPage = Object();
      playback
        ..attach(storyPage, requestLogin: () {})
        ..detach(storyPage, inStory: true)
        ..letGo(storyPage);
      expect(playback.restartRoute.relatedStory, same(story), reason: 'its dispose after leaving keeps it');

      serves(Canned.view);
      playback.openOnPage(bv, followed: true);
      await frames(tester, 10);
      final moved = playback.restartRoute.relatedStory!;
      expect(moved.cards, same(story.cards));
      expect(moved.index, 0, reason: 'followed on to another video of the list');

      const outside = 'BV1Q541167Qg';
      serves(Canned.view.replaceAll(bv, outside).replaceAll('80433022', '80433024'));
      playback.openOnPage(outside, followed: true);
      await frames(tester, 10);
      expect(playback.restartRoute.relatedStory, isNull, reason: '自动连播 went past the list');
      playback.close();
      await frames(tester, 4);
    });

    testWidgets(
      "the next video's details asked ahead save its open the view call, on the entry's part, and its arrival "
      'says so',
      (tester) async {
        await host(tester);
        final logs = MemorySink();
        Logger.shared.add(logs);
        addTearDown(() => Logger.shared.remove(logs));
        http.routes[relatedPath] = (200, related.replaceFirst('"cid":0', '"cid":$p2'));
        final playback = started();
        await frames(tester, 10);
        final player = players.single;
        await plays(tester, player, 3);
        int views() => http.to(Canned.signedViewPath).length + http.to(Canned.viewPath).length;
        final before = views();
        serves(otherView);
        final story = playback.beginStory();
        await frames(tester, 4);
        expect(story.next?.bvid, other);
        expect(views(), before + 1, reason: 'asked once, ahead');

        expect(story.moveNext(), isTrue);
        await frames(tester, 10);
        expect(views(), before + 1, reason: 'the open asked no view of its own');
        final controller = playback.controller!;
        expect(controller.detail?.bvid, other);
        expect(controller.page?.cid, p2, reason: "the entry's part, not the first");
        await plays(tester, player, 3);
        expect(starts().last['aid'], '80433023');
        final arrival = logs.events.where((event) => event.msg == 'story arrival').single;
        expect(arrival.f['prefetched']?.toJson(), isTrue);
        playback.close();
        await frames(tester, 4);
      },
    );

    /// The video playing holds 17 s ahead of its playhead at 3 s.
    Future<void> comfortable(WidgetTester tester, FakePlayer player) async {
      player.emit(const BufferedChanged([(start: 0, end: 20)]));
      await frames(tester, 4);
    }

    testWidgets('on the phone the next video loads ahead once the one playing holds enough; swiped to, it asks '
        'Bilibili nothing more and plays the source loaded ahead', (tester) async {
      await host(tester);
      http.routes[relatedPath] = (200, related.replaceFirst('"cid":0', '"cid":$p2'));
      final playback = started();
      await frames(tester, 10);
      final player = players.single;
      final engine = engines.single;
      await plays(tester, player, 3);
      serves(otherView);
      final story = playback.beginStory();
      await frames(tester, 4);
      expect(story.next?.bvid, other);
      expect(engine.warmed, isEmpty, reason: 'not before the video playing holds enough');

      await comfortable(tester, player);
      expect(engine.warmed, hasLength(1));
      expect(http.to(Canned.playUrlPath).last.url.queryParameters['cid'], '$p2');
      int asked() => http.to(Canned.playUrlPath).length + http.to(Canned.signedViewPath).length;
      final before = asked();
      final warmToken = 'tok${engine.prepared.length}';

      expect(story.moveNext(), isTrue);
      await frames(tester, 10);
      expect(asked(), before, reason: 'no view, no playurl');
      expect(engine.promoted.single.token, warmToken);
      expect(player.loaded?.master, FakeEngine.masterOf(warmToken));
      expect(playback.controller!.page?.cid, p2);
      playback.close();
      await frames(tester, 4);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('what was loaded ahead goes when the page is covered and when 竖屏 ends', (tester) async {
      await host(tester);
      http.routes[relatedPath] = (200, related.replaceFirst('"cid":0', '"cid":$p2'));
      final playback = started();
      await frames(tester, 10);
      final player = players.single;
      final engine = engines.single;
      await plays(tester, player, 3);
      serves(otherView);
      playback.beginStory();
      await frames(tester, 4);
      await comfortable(tester, player);
      expect(engine.warmed, hasLength(1));
      playback.cover();
      expect(engine.released, contains('tok${engine.prepared.length}'));
      playback.show(resuming: true);

      // 竖屏 entered again is a new feed, which loads the next video ahead once more.
      playback
        ..endStory()
        ..beginStory();
      await frames(tester, 4);
      expect(engine.warmed, hasLength(2));
      playback.endStory();
      expect(engine.released, contains('tok${engine.prepared.length}'));
      playback.close();
      await frames(tester, 4);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('a page covered when the next video could load ahead loads it once shown again', (tester) async {
      await host(tester);
      http.routes[relatedPath] = (200, related.replaceFirst('"cid":0', '"cid":$p2'));
      final playback = started();
      await frames(tester, 10);
      final player = players.single;
      final engine = engines.single;
      await plays(tester, player, 3);
      serves(otherView);
      playback.beginStory();
      await frames(tester, 4);
      playback.cover();
      await comfortable(tester, player);
      expect(engine.warmed, isEmpty, reason: 'nothing loads ahead under another page');

      playback.show(resuming: true);
      await frames(tester, 4);
      expect(engine.warmed, hasLength(1));
      playback.show(resuming: true);
      await frames(tester, 4);
      expect(engine.warmed, hasLength(1));
      playback.close();
      await frames(tester, 4);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('off the phone nothing is loaded ahead', (tester) async {
      await host(tester);
      http.routes[relatedPath] = (200, related.replaceFirst('"cid":0', '"cid":$p2'));
      final playback = started();
      await frames(tester, 10);
      await plays(tester, players.single, 3);
      serves(otherView);
      playback.beginStory();
      await frames(tester, 4);
      await comfortable(tester, players.single);
      expect(engines.single.warmed, isEmpty);
      playback.close();
      await frames(tester, 4);
    });

    testWidgets('a video the page opens itself while the feed is kept (选集, 自动连播 in landscape) starts the feed over '
        'from it', (tester) async {
      await host(tester);
      http.routes[relatedPath] = (200, related);
      final playback = started();
      await frames(tester, 10);
      await plays(tester, players.single, 3);
      final story = playback.beginStory();
      await frames(tester, 4);
      expect(story.current!.bvid, bv);
      serves(otherView);
      playback.openOnPage(other, followed: true);
      await frames(tester, 10);
      expect(story.index, 0);
      expect([for (final entry in story.entries) entry.bvid], [other]);
      expect(story.current!.source.historySource, 'story-single');
      expect(story.current!.source.fromSpmid, 'tm.recommend.0.0', reason: 'where 竖屏 was entered from');
      expect(story.previous, isNull);
      playback.close();
      await frames(tester, 4);
    });

    testWidgets('risk control on the feed stops it for the playback\'s life: going into 竖屏 again asks nothing', (
      tester,
    ) async {
      await host(tester);
      http.routes[relatedPath] = (200, '{"code":-352,"message":"风控校验失败","ttl":1}');
      final playback = started();
      await frames(tester, 10);
      int feedCalls() => http.to('/x/v2/feed/index/story').length + http.to(relatedPath).length;
      playback.beginStory();
      await frames(tester, 4);
      expect(playback.storyHalted, isTrue);
      final asked = feedCalls();
      playback
        ..endStory()
        ..beginStory().wantMore();
      await frames(tester, 4);
      expect(feedCalls(), asked);
      playback.close();
      await frames(tester, 4);
    });
  });
}
