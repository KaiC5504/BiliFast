import 'dart:async';
import 'dart:math' as math;

import 'package:bili_core/api.dart' show OfficialIdentity;
import 'package:bili_core/devlog.dart';
import 'package:bili_core/shared.dart';
import 'package:bilifast/account/app_auth.dart';
import 'package:bilifast/account/keychain_store.dart';
import 'package:bilifast/app/app_environment.dart';
import 'package:bilifast/app/app_scope.dart';
import 'package:bilifast/app/route_observer.dart';
import 'package:bilifast/app/swipe_back_route.dart';
import 'package:bilifast/home/feed_big_card.dart';
import 'package:bilifast/home/feed_dislike.dart';
import 'package:bilifast/home/feed_exposure.dart';
import 'package:bilifast/home/feed_inline_player.dart';
import 'package:bilifast/home/feed_model.dart';
import 'package:bilifast/home/home_page.dart';
import 'package:bilifast/home/main_shell.dart';
import 'package:bilifast/home/recent_store.dart';
import 'package:bilifast/playback/playback_controller.dart';
import 'package:bilifast/search/fake_search_api.dart';
import 'package:bilifast/search/search_page.dart';
import 'package:bilifast/video/fake_page_api.dart';
import 'package:bilifast/video/video_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app/fake_keychain.dart';
import '../playback/fakes.dart';
import '../support/fake_player.dart';
import '../support/look_alike.dart';
import 'fake_login_gate.dart';
import 'feed_exposure_test.dart' show RecordedExposure;
import 'feed_fakes.dart';

const _frame = Duration(milliseconds: 16);
const _big = 'BV1GJ411x7h7';

/// 推荐's counting on the real grid, with made-up official cards. Beside the tests' own words, [_Seen] follows the
/// cards' real rectangles frame by frame, and what was told must match it.
void main() {
  late FeedHttp http;
  late RecordedExposure log;
  late FakeAppAuth auth;
  late AppEnvironment environment;

  setUp(() {
    http = FeedHttp();
    auth = FakeAppAuth();
    FeedInlineChoices.reset();
    HomePage.feedMinimumRefresh = Duration.zero;
    HomePage.precacheCover = (context, url, size) async => true;
    HomePage.precacheBigCover = (context, url, size) async => true;
    final exposure = HomePage.feedExposure;
    addTearDown(() {
      HomePage.feedMinimumRefresh = FeedModel.minimumRefresh;
      HomePage.precacheCover = (context, url, size) async => false;
      HomePage.precacheBigCover = FeedBigCardView.precacheCover;
      HomePage.feedExposure = exposure;
      FeedInlineChoices.reset();
    });
  });

  /// [count] cards `BV1<prefix>0` on, all of one answer; the first answer's track id is `t1`.
  List<Map<String, Object?>> page(String prefix, int count, {String track = 't1'}) => [
    for (var i = 0; i < count; i++) officialItem('BV1$prefix$i', trackId: track),
  ];

  /// [inset] puts 首页 alone over a bar's row that high, as a dressed bar or the glass one has it. [pad] is the iPad,
  /// upright or on its side.
  Future<void> show(WidgetTester tester, {bool on = true, double? inset, Orientation? pad}) async {
    pad == null ? showAsPhone(tester) : showAsPad(tester, landscape: pad == Orientation.landscape);
    log = RecordedExposure(tester.binding.clock.now())..on = on;
    HomePage.feedExposure = (_) => FeedExposure(log: log, now: tester.binding.clock.now);
    final logger = Logger(session: 'test');
    environment = await AppEnvironment.load(
      keychain: FakeKeychain(const StoredCookies(Canned.cookies)),
      http: http,
      logger: logger,
    );
    environment.client.appToken = fakeAppToken;
    await environment.refreshAccount();
    final now = DateTime.fromMillisecondsSinceEpoch((Canned.deadline - 1000) * 1000);
    final playback = AppPlayback(
      () async => PlaybackController(
        client: environment.client,
        engine: FakeEngine(),
        player: FakePlayer(),
        clock: ManualClock(10000).clock,
        now: () => now,
        startTimer: FakeTimers().start,
        logger: logger,
      ),
    );
    addTearDown(playback.dispose);
    final services = AppServices(
      environment: environment,
      playback: playback,
      recents: await RecentStore.load(null, logger: logger),
      loginGate: FakeLoginGate(),
      pageApi: FakePageApi(),
      searchApi: FakeSearchApi(defaultWord: '词'),
      appAuth: auth,
    );
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [pageRoutes],
        builder: (context, child) => AppScope(services: services, child: child!),
        home: inset == null
            ? const MainShell()
            : Builder(
                builder: (context) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(padding: EdgeInsets.only(top: 62, bottom: inset)),
                  child: const HomePage(),
                ),
              ),
      ),
    );
  }

  Finder card(String bvid) => find.byKey(ValueKey('feed-card-$bvid'));
  final feed = find.byKey(const ValueKey('feed'));
  final divider = find.byKey(const ValueKey('feed-divider'));

  Future<void> frames(WidgetTester tester, [int count = 40, _Seen? seen]) async {
    for (var i = 0; i < count; i++) {
      await tester.pump(_frame);
      seen?.look();
    }
  }

  /// A drag at 1500 px/s, held still at the end so nothing flings, unless [fling].
  Future<void> drag(WidgetTester tester, double dy, {_Seen? seen, bool fling = false}) async {
    final gesture = await tester.startGesture(tester.getCenter(feed));
    final steps = (dy.abs() / 24).round();
    for (var i = 1; i <= steps; i++) {
      await gesture.moveBy(Offset(0, 24 * dy.sign), timeStamp: _frame * i);
      await tester.pump(_frame);
      seen?.look();
    }
    if (!fling) await gesture.moveBy(Offset.zero, timeStamp: _frame * steps + const Duration(milliseconds: 300));
    await gesture.up(timeStamp: _frame * steps + Duration(milliseconds: fling ? 16 : 400));
    await frames(tester, fling ? 200 : 40, seen);
  }

  Future<void> tapHome(WidgetTester tester) => tester.tap(find.byKey(const ValueKey('home-tab-home')));

  /// A refresh by 首页's tap that brings [fresh].
  Future<void> refresh(WidgetTester tester, List<Map<String, Object?>> fresh) async {
    http.officialPages[0] = fresh;
    await tapHome(tester);
    await frames(tester, 60);
  }

  Future<void> lifecycle(WidgetTester tester, List<AppLifecycleState> states) async {
    for (final state in states) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
  }

  const away = [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused];
  const back = [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed];

  /// Each stay after its card's show, over before the next of the same card, at least 1 ms, and each card shown once.
  void matched() {
    final shown = <String>[];
    final ended = <String, int>{};
    var stay = 0;
    for (final line in log.all) {
      final words = line.split(' ');
      if (words.first == 'show') shown.add(words[1]);
      if (words.first != 'stay') continue;
      final (:card, :start, :end) = log.stays[stay++];
      expect(shown, contains(card), reason: 'a stay with no show');
      expect(end, greaterThan(start));
      expect(start, greaterThanOrEqualTo(ended[card] ?? 0), reason: "$card's stays overlap");
      ended[card] = end;
    }
    expect(shown.toSet().length, shown.length, reason: 'shown twice');
    for (final (index, page) in log.pages.indexed) {
      if (index > 0) expect(page.start, greaterThan(log.pages[index - 1].end));
    }
  }

  tearDown(matched);

  List<String> cardsOf(List<String> lines, String word) => [
    for (final line in lines)
      if (line.startsWith('$word ')) line.split(' ')[1],
  ];

  /// 推荐 left for the background, so every stay under way is told.
  Future<void> leave(WidgetTester tester) async {
    await lifecycle(tester, away);
    addTearDown(() => lifecycle(tester, back));
  }

  testWidgets('the first load: each card standing there shown once as the first screen, and nothing below it', (
    tester,
  ) async {
    http.officialPages[0] = page('a', 20);
    await show(tester);
    final seen = _Seen(tester, 20, 'a');
    await frames(tester, 40, seen);
    expect(seen.ever, isNotEmpty);
    expect(seen.ever.length, lessThan(12), reason: 'some stay below the screen');
    expect(log.lines, unorderedEquals([for (final bvid in seen.ever) 'show $bvid first']));
  });

  for (final pad in Orientation.values) {
    testWidgets("the iPad's columns, ${pad.name}: shown and stayed as the cards really stood, and a tap told once", (
      tester,
    ) async {
      http.officialPages[0] = page('a', 40);
      await show(tester, pad: pad);
      final seen = _Seen(tester, 40, 'a');
      await frames(tester, 40, seen);
      final first = Set.of(seen.ever);
      expect(first.length, greaterThan(5));
      await drag(tester, -600, seen: seen);
      await drag(tester, 600, seen: seen);
      await tester.tap(card('BV1a0'));
      await frames(tester, 60);

      expect(seen.ever.length, greaterThan(first.length));
      expect(log.shownCards, seen.ever);
      expect(log.starting('show').where((line) => line.endsWith('first')), hasLength(first.length));
      final stays = <String, int>{};
      for (final stay in log.stays) {
        stays[stay.card] = (stays[stay.card] ?? 0) + 1;
      }
      expect(stays, seen.turns, reason: 'the video page over it ends them all');
      expect(log.starting('tap'), hasLength(1));
      expect(log.pages, hasLength(1));
    });
  }

  for (final inset in [null, 120.0]) {
    final where = inset == null ? '' : ", above a dressed bar's row";
    testWidgets('scrolled at 1500 px/s$where: shown when a frame really had 80% of it, a stay each time it went off', (
      tester,
    ) async {
      http.officialPages[0] = page('a', 20);
      await show(tester, inset: inset);
      final seen = _Seen(tester, 20, 'a', inset: inset ?? 0);
      await frames(tester, 40, seen);
      final first = Set.of(seen.ever);
      await drag(tester, -600, seen: seen);
      await drag(tester, 600, seen: seen);
      await drag(tester, -480, seen: seen, fling: true);
      await drag(tester, 480, seen: seen, fling: true);
      await leave(tester);

      expect(seen.ever.length, greaterThan(first.length));
      expect(log.shownCards, seen.ever);
      expect(log.starting('show').where((line) => line.endsWith('first')), hasLength(first.length));
      final stays = <String, int>{};
      for (final stay in log.stays) {
        stays[stay.card] = (stays[stay.card] ?? 0) + 1;
      }
      expect(stays, seen.turns, reason: 'as many stays as times it was on');
      expect(stays['BV1a0'], greaterThan(1), reason: 'it went off and came back');
    });
  }

  testWidgets('a card just under 80% on screen is not shown, just over it is', (tester) async {
    http.officialPages[0] = page('a', 20);
    await show(tester);
    await frames(tester);
    final scroll = tester
        .state<ScrollableState>(find.descendant(of: feed, matching: find.byType(Scrollable)).first)
        .position;
    // Past where the header folds, which would move the area under the card.
    scroll.jumpTo(300);
    await frames(tester);
    final area = tester.getRect(feed);
    final next = [for (var i = 0; i < 20; i++) 'BV1a$i'].firstWhere((bvid) => !log.shownCards.contains(bvid));
    double share() {
      final box = tester.getRect(find.byKey(ValueKey('feed-card-$next'), skipOffstage: false));
      return (area.bottom - box.top) / box.height;
    }

    expect(share(), lessThan(0.79));
    for (final (wanted, there) in [(0.79, false), (0.81, true)]) {
      scroll.jumpTo(scroll.pixels + (wanted - share()) * tester.getRect(card('BV1a4')).height);
      await tester.pump(_frame);
      expect(tester.getRect(feed), area);
      expect(share(), moreOrLessEquals(wanted, epsilon: 0.005));
      expect(log.shownCards.contains(next), there, reason: '$wanted');
    }
  });

  testWidgets("load more's cards are shown as they come, never as the first screen", (tester) async {
    http.officialPages[0] = page('a', 8);
    http.officialPages[1] = page('b', 8, track: 't2');
    await show(tester);
    await frames(tester);
    await drag(tester, -1200);
    expect(http.officialAsked, containsAllInOrder([0, 1]));
    expect(log.lines, contains('show BV1b0@t2'));
    expect(log.starting('show').where((line) => line.contains('@t2') && line.endsWith('first')), isEmpty);
    await leave(tester);
  });

  testWidgets("a refresh ends the old cards' stays at the swap and its own are the first screen; those kept under "
      '刚刚看到这里 are not shown again', (tester) async {
    http.officialPages[0] = page('a', 8);
    await show(tester);
    await frames(tester);
    final old = log.shownCards;
    log.take();
    await refresh(tester, page('n', 6, track: 't2'));
    final lines = log.take();
    expect(cardsOf(lines, 'stay'), unorderedEquals(old));
    expect(
      lines.lastIndexWhere((line) => line.startsWith('stay')),
      lessThan(lines.indexWhere((line) => line.startsWith('show'))),
      reason: 'the old ones first',
    );
    expect(cardsOf(lines, 'show'), isNotEmpty);
    expect(lines.where((line) => line.startsWith('show')), everyElement(endsWith('@t2 first')));
    expect(log.stays.map((stay) => stay.end).toSet(), hasLength(1), reason: 'all at the swap');

    await drag(tester, -700);
    final more = log.take();
    expect(more.where((line) => line == 'bar'), hasLength(1));
    for (final bvid in cardsOf(more, 'show')) {
      expect(old, isNot(contains(bvid)), reason: 'kept cards stay shown');
    }
    await leave(tester);
    expect(log.stays.map((stay) => stay.card), contains('BV1a0'));
    expect(log.stays.where((stay) => stay.card == 'BV1a0'), hasLength(2), reason: 'a second stay, under the bar');
  });

  testWidgets('a pull: the row the closing TV brings up is of the first screen too, and the swap ends the old stays', (
    tester,
  ) async {
    http.officialPages[0] = page('a', 20);
    await show(tester);
    await frames(tester);
    final atRest = log.shownCards.length;
    log.take();
    http.officialPages[0] = page('n', 20, track: 't2');
    await drag(tester, 480);
    await frames(tester, 60);
    final shows = log.starting('show');
    expect(shows, hasLength(atRest));
    expect(shows, everyElement(endsWith('@t2 first')));
    await leave(tester);
  });

  testWidgets('the same video in the next answer is shown again, as that answer\'s card', (tester) async {
    http.officialPages[0] = page('a', 8);
    await show(tester);
    await frames(tester);
    log.take();
    await refresh(tester, page('a', 8, track: 't2'));
    final lines = log.take();
    expect(lines, containsAll(['show BV1a0@t2 first']));
    expect(cardsOf(lines, 'stay'), contains('BV1a0'));
  });

  testWidgets('刚刚看到这里: told each time it comes on, and its tap', (tester) async {
    http.officialPages[0] = page('a', 20);
    await show(tester);
    await frames(tester);
    await refresh(tester, page('n', 2, track: 't2'));
    expect(log.lines.where((line) => line == 'bar'), hasLength(1));
    await drag(tester, -600);
    await drag(tester, 600);
    expect(log.lines.where((line) => line == 'bar'), hasLength(2));
    log.take();
    await tester.tap(divider);
    await tester.pump();
    expect(log.lines, contains('bar tap'));
    await frames(tester, 60);
  });

  testWidgets('a small card: one tap, then the stays and the page; back, new stays from the video page', (
    tester,
  ) async {
    http.officialPages[0] = page('a', 8);
    await show(tester);
    await frames(tester);
    final shown = log.shownCards;
    log.take();
    await tester.tap(card('BV1a0'));
    final left = log.take();
    expect(left.first, 'tap BV1a0');
    expect(cardsOf(left, 'tap'), hasLength(1));
    expect(cardsOf(left.sublist(1, left.length - 1), 'stay'), unorderedEquals(shown));
    expect(left.last, startsWith('page '));
    await frames(tester);
    expect(find.byType(VideoPage), findsOneWidget);
    expect(log.lines, isEmpty, reason: 'nothing under the page');

    await tester.tap(find.byKey(const ValueKey('video-back')));
    await tester.pump(_frame);
    final popped = tester.binding.clock.now().difference(log.epoch).inMilliseconds;
    expect(log.lines, isEmpty);
    await frames(tester, 60);
    await leave(tester);
    expect(log.pages.last.start, greaterThan(popped + 100), reason: 'once the page has slid off');
    final again = log.take();
    expect(cardsOf(again, 'show'), isEmpty, reason: 'never shown again');
    expect(cardsOf(again, 'stay'), unorderedEquals(shown));
    expect(log.pages.map((page) => page.from), ['', FeedExposure.videoPage]);
  });

  testWidgets('a big card is counted, and its tap told once', (tester) async {
    http.officialPages[0] = [officialItem(_big, goto: 'inline_av_v2', trackId: 't1'), ...page('a', 8)];
    await show(tester);
    await frames(tester);
    expect(find.byType(FeedBigCardView), findsOneWidget);
    expect(log.lines, contains('show $_big first'));
    log.take();
    await tester.tap(find.descendant(of: card(_big), matching: find.byKey(const ValueKey('big-card-open'))));
    expect(log.lines.first, 'tap $_big');
    expect(cardsOf(log.lines, 'tap'), hasLength(1));
    expect(cardsOf(log.lines, 'stay'), contains(_big));
    await frames(tester);
    expect(find.byType(VideoPage), findsOneWidget);
  });

  testWidgets('a cancelled edge swipe starts nothing; the one that goes through starts one stay a card', (
    tester,
  ) async {
    http.officialPages[0] = page('a', 8);
    await show(tester);
    await frames(tester);
    final shown = log.shownCards;
    await tester.tap(card('BV1a0'));
    await frames(tester);
    log.take();

    Future<void> swipe({required bool through}) async {
      final gesture = await tester.startGesture(const Offset(5, 600));
      for (var i = 1; i <= 10; i++) {
        await gesture.moveTo(Offset(5 + 25.0 * i, 600), timeStamp: _frame * i);
        await tester.pump(_frame);
      }
      if (!through) {
        for (var i = 9; i >= 1; i--) {
          await gesture.moveTo(Offset(5 + 25.0 * i, 600), timeStamp: _frame * (20 - i));
          await tester.pump(_frame);
        }
      }
      await gesture.up(timeStamp: _frame * (through ? 11 : 20));
      await frames(tester, 60);
    }

    await swipe(through: false);
    expect(find.byType(VideoPage), findsOneWidget);
    expect(log.lines, isEmpty);
    await swipe(through: true);
    expect(find.byType(VideoPage), findsNothing);
    await leave(tester);
    expect(cardsOf(log.lines, 'stay'), unorderedEquals(shown));
    expect(log.pages, hasLength(2));
    expect(log.pages.last.from, FeedExposure.videoPage);
  });

  testWidgets('搜索 leaves 推荐, and the next page event comes from it', (tester) async {
    http.officialPages[0] = page('a', 8);
    await show(tester);
    await frames(tester);
    await tester.tap(find.byKey(const ValueKey('home-search')));
    expect(log.pages, hasLength(1));
    await frames(tester);
    expect(find.byType(SearchPage), findsOneWidget);
    Navigator.of(tester.element(find.byType(SearchPage))).pop();
    await frames(tester, 60);
    await leave(tester);
    expect(log.pages.map((page) => page.from), ['', FeedExposure.searchPage]);
  });

  testWidgets('搜索 opened from 热门 is not the page before 推荐', (tester) async {
    http.officialPages[0] = page('a', 8);
    await show(tester);
    await frames(tester);
    final pager = find.byKey(const ValueKey('home-pages'));
    await tester.fling(pager, const Offset(-300, 0), 1000);
    await frames(tester, 60);
    await tester.tap(find.byKey(const ValueKey('home-search')));
    await frames(tester, 60);
    Navigator.of(tester.element(find.byType(SearchPage))).pop();
    await frames(tester, 60);
    await tester.fling(pager, const Offset(300, 0), 1000);
    await frames(tester, 60);
    await leave(tester);
    expect(log.pages.map((page) => page.from), ['', '']);
  });

  testWidgets('热门, 直播 and another bottom tab leave 推荐; back on it the cards stay anew, unshown', (tester) async {
    http.officialPages[0] = page('a', 8);
    await show(tester);
    await frames(tester);
    final shown = log.shownCards;
    final pager = find.byKey(const ValueKey('home-pages'));

    Future<void> trip(Future<void> Function() go, Future<void> Function() comeBack) async {
      log.take();
      await go();
      await frames(tester, 60);
      final left = log.take();
      expect(cardsOf(left, 'stay'), unorderedEquals(shown));
      expect(left.last, startsWith('page '));
      expect(left.where((line) => line.startsWith('page ')), hasLength(1));
      await comeBack();
      await frames(tester, 60);
      expect(log.take(), isEmpty, reason: 'nothing ended, nothing shown again');
    }

    await trip(
      () => tester.fling(pager, const Offset(-300, 0), 1000),
      () => tester.fling(pager, const Offset(300, 0), 1000),
    );
    await trip(
      () => tester.fling(pager, const Offset(300, 0), 1000),
      () => tester.fling(pager, const Offset(-300, 0), 1000),
    );
    await trip(() => tester.tap(find.byKey(const ValueKey('home-tab-mine'))), () => tapHome(tester));
    await leave(tester);
    expect(log.pages, hasLength(4));
    expect(log.pages.map((page) => page.from).toSet(), {''});
  });

  testWidgets('the background leaves 推荐 and sends what waits after it; inactive alone leaves nothing', (tester) async {
    http.officialPages[0] = page('a', 8);
    await show(tester);
    await frames(tester);
    final shown = log.shownCards;
    log.take();
    await lifecycle(tester, [AppLifecycleState.inactive]);
    await frames(tester, 10);
    await lifecycle(tester, [AppLifecycleState.resumed]);
    await frames(tester, 10);
    expect(log.take(), isEmpty);

    await lifecycle(tester, away);
    final left = log.take();
    expect(cardsOf(left, 'stay'), unorderedEquals(shown));
    expect(left[left.length - 2], startsWith('page '));
    expect(left.last, 'flush');
    await lifecycle(tester, back);
    await frames(tester, 10);
    expect(log.take(), isEmpty);
    await lifecycle(tester, away);
    expect(cardsOf(log.lines, 'stay'), unorderedEquals(shown));
    expect(log.stays.last.start, greaterThan(log.stays.first.end));
    await lifecycle(tester, back);
  });

  testWidgets('gone to the background from a video page: what waits is sent, and 推荐 is not back with the app', (
    tester,
  ) async {
    http.officialPages[0] = page('a', 8);
    await show(tester);
    await frames(tester);
    await tester.tap(card('BV1a0'));
    await frames(tester);
    log.take();
    await lifecycle(tester, away);
    await lifecycle(tester, back);
    await frames(tester);
    await lifecycle(tester, away);
    expect(log.lines, ['flush', 'flush']);
    await lifecycle(tester, back);
  });

  testWidgets("⋮'s sheet ends no stay, not even through the background; 不感兴趣 ends the card's, 撤销 starts a new one", (
    tester,
  ) async {
    http.officialPages[0] = page('a', 8);
    await show(tester);
    await frames(tester);
    final shown = log.shownCards;
    log.take();
    await tester.tap(find.descendant(of: card('BV1a0'), matching: find.byKey(const ValueKey('card-more'))));
    await frames(tester);
    final choice = find.byKey(const ValueKey('feed-more-dislike-video'));
    expect(choice, findsOneWidget);
    expect(log.lines, isEmpty);
    await lifecycle(tester, away);
    expect(cardsOf(log.take(), 'stay'), unorderedEquals(shown));
    await lifecycle(tester, back);
    await frames(tester, 5);
    await tester.tap(choice);
    await frames(tester);
    expect(find.byType(FeedDislikedCard), findsOneWidget);
    expect(cardsOf(log.take(), 'stay'), ['BV1a0'], reason: 'on since the app came back, under the sheet');
    await tester.tap(find.byKey(const ValueKey('feed-disliked-undo')));
    await frames(tester);
    expect(find.byType(FeedDislikedCard), findsNothing);
    expect(log.lines, isEmpty, reason: 'no new show');
    await leave(tester);
    expect(cardsOf(log.lines, 'stay'), unorderedEquals(shown));
  });

  testWidgets('a page over a sheet, which the route observer never reports, leaves 推荐 once it hides it; a half swipe '
      'back is no return, nor is the page gone with the sheet still up', (tester) async {
    http.officialPages[0] = page('a', 8);
    await show(tester);
    await frames(tester);
    await tester.tap(find.descendant(of: card('BV1a0'), matching: find.byKey(const ValueKey('card-more'))));
    await frames(tester);
    final shown = log.shownCards;
    final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
    navigator.push(SwipeBackPageRoute<void>(builder: (_) => const Scaffold(key: ValueKey('over')))).ignore();
    await frames(tester, 60);
    expect(log.pages, hasLength(1));
    log.take();

    final gesture = await tester.startGesture(const Offset(5, 600));
    for (var i = 1; i <= 4; i++) {
      await gesture.moveTo(Offset(5 + 10.0 * i, 600), timeStamp: _frame * i);
      await tester.pump(_frame);
    }
    expect(card('BV1a0'), findsOneWidget, reason: '推荐 shows behind the page');
    await gesture.moveTo(const Offset(45, 600), timeStamp: const Duration(milliseconds: 300));
    await gesture.up(timeStamp: const Duration(milliseconds: 400));
    await frames(tester, 60);
    expect(find.byKey(const ValueKey('over')), findsOneWidget);
    navigator.pop();
    await frames(tester, 60);
    await lifecycle(tester, away);
    expect(log.take(), ['flush']);
    await lifecycle(tester, back);

    navigator.pop();
    await frames(tester, 60);
    await leave(tester);
    expect(cardsOf(log.lines, 'stay'), unorderedEquals(shown));
  });

  testWidgets('with the log off nothing is told or looked for, through a scroll, a tap and the background', (
    tester,
  ) async {
    http.officialPages[0] = page('a', 20);
    await show(tester, on: false);
    await frames(tester);
    await drag(tester, -600);
    await drag(tester, 600);
    await lifecycle(tester, away);
    await lifecycle(tester, back);
    await frames(tester);
    await tester.tap(card('BV1a0'));
    await frames(tester);
    expect(log.lines, isEmpty);
  });

  testWidgets("the website's cards count for nothing: after a lost token the old stays end and no more come", (
    tester,
  ) async {
    http.officialPages[0] = page('a', 8);
    http.pages[1] = [for (var i = 0; i < 12; i++) feedItem('BV1w$i')];
    await show(tester);
    await frames(tester);
    final shown = log.shownCards;
    log.take();
    environment.client.appToken = null;
    auth
      ..authorized = false
      ..notifyListeners();
    await frames(tester, 60);
    expect(card('BV1w0'), findsOneWidget);
    await drag(tester, -300);
    await tester.tap(find.byWidgetPredicate((widget) => widget.key == const ValueKey('feed-card-BV1w4')));
    final lines = log.take();
    expect(cardsOf(lines, 'stay'), unorderedEquals(shown));
    expect(cardsOf(lines, 'show'), isEmpty);
    expect(cardsOf(lines, 'tap'), isEmpty);
    await frames(tester);
  });

  testWidgets("another account's token before the lost one's cards are gone: they count for nothing, and its own 推荐 "
      'takes their place', (tester) async {
    HomePage.feedMinimumRefresh = FeedModel.minimumRefresh;
    http.officialPages[0] = page('a', 8);
    http.pages[1] = [for (var i = 0; i < 12; i++) feedItem('BV1w$i')];
    await show(tester);
    await frames(tester);
    http.officialPages[0] = page('b', 8, track: 't2');
    log.take();
    environment.client.appToken = null;
    auth
      ..authorized = false
      ..notifyListeners();
    await frames(tester, 20);
    expect(card('BV1a0'), findsOneWidget, reason: "the website's answer waits out the shortest refresh");
    environment.client.appToken = fakeAppToken;
    auth
      ..authorized = true
      ..notifyListeners();
    await frames(tester, 40);
    final lost = log.take();
    expect(lost.last, startsWith('page '));
    expect(cardsOf(lost, 'show'), isEmpty);
    await frames(tester, 120);
    expect(card('BV1a0'), findsNothing);
    final shown = cardsOf(log.take(), 'show');
    expect(shown, isNotEmpty);
    expect(shown, everyElement(endsWith('@t2')));
    await leave(tester);
  });

  testWidgets("重新授权 to another app's token: the old app's cards count for nothing, and a refresh follows", (
    tester,
  ) async {
    HomePage.feedMinimumRefresh = FeedModel.minimumRefresh;
    auth = _MovedAuth();
    http.officialPages[0] = page('a', 8);
    await show(tester);
    await frames(tester);
    http.officialPages[0] = page('b', 8, track: 't2');
    log.take();
    (auth as _MovedAuth)
      ..identity = OfficialIdentity.iphone
      ..notifyListeners();
    expect(log.take().last, startsWith('page '));
    await tester.tap(card('BV1a0'));
    expect(log.take(), isEmpty);
    await frames(tester, 200);
    Navigator.of(tester.element(find.byType(VideoPage))).pop();
    await frames(tester, 60);
    final shown = cardsOf(log.take(), 'show');
    expect(shown, isNotEmpty);
    expect(shown, everyElement(endsWith('@t2')));
    await leave(tester);
  });

  testWidgets("the lost token's answer lands after it went: its cards count for nothing under the next one", (
    tester,
  ) async {
    HomePage.feedMinimumRefresh = FeedModel.minimumRefresh;
    http.officialPages[0] = page('a', 8);
    final answer = http.officialGates[0] = Completer<void>();
    await show(tester);
    await frames(tester, 5);
    auth
      ..authorized = false
      ..notifyListeners();
    answer.complete();
    await frames(tester);
    expect(card('BV1a0'), findsOneWidget);
    http.officialPages[0] = page('b', 8, track: 't2');
    auth
      ..authorized = true
      ..notifyListeners();
    log.take();
    await frames(tester, 20);
    await tester.tap(card('BV1a0'));
    expect(log.take(), isEmpty);
    await frames(tester, 200);
  });
}

/// A token held as the Android app's until [identity] says otherwise.
class _MovedAuth extends FakeAppAuth {
  @override
  OfficialIdentity? identity = OfficialIdentity.android;
}

/// The cards whose real rectangles stand at 80% or more in the list's, looked at after each frame.
class _Seen {
  _Seen(this._tester, this._count, this._prefix, {this._inset = 0});

  final WidgetTester _tester;
  final int _count;
  final String _prefix;
  final double _inset;
  var _on = <String>{};
  final ever = <String>{};

  /// How many times each came on.
  final turns = <String, int>{};

  void look() {
    final list = find.byKey(const ValueKey('feed'));
    if (list.evaluate().isEmpty) return;
    final area = _tester.getRect(list);
    final on = <String>{};
    for (var i = 0; i < _count; i++) {
      final bvid = 'BV1$_prefix$i';
      final found = find.byKey(ValueKey('feed-card-$bvid'), skipOffstage: false);
      if (found.evaluate().isEmpty) continue;
      final box = _tester.getRect(found);
      final seen = math.min(box.bottom, area.bottom - _inset) - math.max(box.top, area.top);
      if (seen >= box.height * 0.8) on.add(bvid);
    }
    for (final bvid in on.difference(_on)) {
      turns[bvid] = (turns[bvid] ?? 0) + 1;
    }
    _on = on;
    ever.addAll(on);
  }
}
