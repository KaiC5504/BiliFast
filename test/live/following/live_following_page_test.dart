import 'dart:async';

import 'package:bili_core/api.dart';
import 'package:bilifast/app/zoom_back_route.dart';
import 'package:bilifast/home/feed_model.dart' show FeedModel;
import 'package:bilifast/live/fake_live_api.dart';
import 'package:bilifast/live/following/live_following_page.dart';
import 'package:bilifast/live/room/live_room_page.dart';
import 'package:bilifast/shared/loading_tv.dart';
import 'package:bilifast/shared/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../home/fake_login_gate.dart';
import '../../home/live/live_support.dart';

void main() {
  final list = find.byKey(const ValueKey('live-following-list'));

  const expired = BiliError.api(code: -101, message: '账号未登录');
  final login = find.byKey(const ValueKey('live-following-login'));
  final retry = find.byKey(const ValueKey('live-following-retry'));

  /// 206 pushed over a page, as 查看全部 opens it; the login gate it asks.
  Future<FakeLoginGate> show(WidgetTester tester, FakeLiveApi api) async {
    final services = await liveServices(api: api);
    await pumpLive(
      tester,
      services,
      Builder(
        builder: (context) => Center(
          child: TextButton(
            key: const ValueKey('open'),
            onPressed: () =>
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => LiveFollowingPage(api: api))),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open')));
    await settle(tester, 20);
    return services.loginGate as FakeLoginGate;
  }

  /// Pulls the list down from its top far enough to refresh.
  Future<void> pull(WidgetTester tester) async {
    final gesture = await tester.startGesture(tester.getTopLeft(list) + const Offset(220, 300));
    for (var i = 0; i < 20; i++) {
      await gesture.moveBy(const Offset(0, 15));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await settle(tester, 20);
  }

  FakeLiveApi api({int total = 3, List<LiveCardPage>? pages}) => FakeLiveApi(
    followingPages: pages ?? [LiveCardPage(page: 1, cards: liveCards(3, from: 70), total: total)],
  );

  testWidgets('the title counts the rooms live; two to a row, 5.33 in, straight under the bar', (tester) async {
    final calls = api();
    final hold = calls.holds['following'] = Completer<void>();
    await show(tester, calls);
    expect(calls.calls, ['following page=1']);
    expect(find.byType(LoadingTvState), findsOneWidget);
    hold.complete();
    calls.holds.clear();
    await settle(tester);

    expect(find.text('3人正在直播'), findsOneWidget);
    final bar = tester.getRect(find.byKey(const ValueKey('live-following-bar')));
    final first = tester.getRect(find.byKey(const ValueKey('live-following-card-9070')));
    final second = tester.getRect(find.byKey(const ValueKey('live-following-card-9071')));
    final third = tester.getRect(find.byKey(const ValueKey('live-following-card-9072')));
    expect(first.top, moreOrLessEquals(bar.bottom));
    expect(first.left, moreOrLessEquals(LiveTabTheme.followingSide));
    expect(first.width, moreOrLessEquals(207.67, epsilon: 0.01));
    expect(second.top, first.top);
    expect(second.right, moreOrLessEquals(440 - LiveTabTheme.followingSide));
    expect(third.top, greaterThan(first.bottom));
    expect(first.height, moreOrLessEquals(129 + 176 / 3, epsilon: 0.2));
    expect(find.text('测试主播70'), findsOneWidget);
    expect(find.text('测试直播间 70'), findsOneWidget);
    expect(find.text('测试分区'), findsNWidgets(3), reason: 'the area on each cover');
  });

  testWidgets('全…注 says 暂未开放; ‹ goes back', (tester) async {
    await show(tester, api());
    await tester.tap(find.byKey(const ValueKey('live-following-filter')));
    await tester.pump();
    expect(find.text('暂未开放'), findsOneWidget);
    await toastGone(tester);
    await tester.tap(find.byKey(const ValueKey('live-following-back')));
    await settle(tester, 20);
    expect(find.byType(LiveFollowingPage), findsNothing);
  });

  testWidgets('a room opens zooming from its card', (tester) async {
    await show(tester, api());
    await tester.tap(find.byKey(const ValueKey('live-following-card-9071')));
    await settle(tester, 10);
    expect(tester.widget<LiveRoomPage>(find.byType(LiveRoomPage)).entry.roomId, 9071);
    expect(ModalRoute.of(tester.element(find.byType(LiveRoomPage))), isA<ZoomBackPageRoute<void>>());
  });

  testWidgets('pulled, page 1 again; near the end the next page once, then the end', (tester) async {
    final calls = api(
      pages: [
        LiveCardPage(page: 1, cards: liveCards(20, from: 100), total: 30, hasMore: true),
        LiveCardPage(page: 2, cards: liveCards(10, from: 120), hasMore: true),
      ],
    );
    await show(tester, calls);
    expect(find.text('30人正在直播'), findsOneWidget);

    final hold = calls.holds['following page=2'] = Completer<void>();
    await tester.drag(list, const Offset(0, -2000));
    await settle(tester);
    expect(calls.calls, ['following page=1', 'following page=2']);
    expect(find.byKey(const ValueKey('live-following-more')), findsOneWidget);
    hold.complete();
    await settle(tester);
    await tester.drag(list, const Offset(0, -4000));
    await settle(tester);
    expect(calls.calls, ['following page=1', 'following page=2', 'following page=3']);
    expect(find.text(FeedModel.endMessage), findsNothing);
    expect(find.byKey(const ValueKey('live-following-more')), findsNothing);

    await tester.drag(list, const Offset(0, 6000));
    await settle(tester);
    final gesture = await tester.startGesture(tester.getTopLeft(list) + const Offset(220, 300));
    for (var i = 0; i < 20; i++) {
      await gesture.moveBy(const Offset(0, 15));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await settle(tester, 20);
    expect(calls.calls.last, 'following page=1');
    expect(calls.calls.length, 4);
  });

  testWidgets('nobody live says so', (tester) async {
    await show(tester, api(pages: const []));
    expect(find.byKey(const ValueKey('live-following-empty')), findsOneWidget);
    expect(find.text('0人正在直播'), findsOneWidget);
  });

  testWidgets('a failure says why with 重试, which asks again', (tester) async {
    final failing = api();
    failing.failures['following'] = Exception('offline');
    await show(tester, failing);
    expect(find.byKey(const ValueKey('live-following-error')), findsOneWidget);
    failing.failures.clear();
    await tester.tap(find.byKey(const ValueKey('live-following-retry')));
    await settle(tester);
    expect(find.byKey(const ValueKey('live-following-card-9070')), findsOneWidget);
  });

  testWidgets('a -101 on the first page asks for 登录, never 重试; a login made shows the rooms', (tester) async {
    final calls = api();
    calls.failures['following'] = expired;
    final gate = await show(tester, calls);
    expect(find.byKey(const ValueKey('live-following-logged-out')), findsOneWidget);
    expect(find.text('登录后查看关注的直播'), findsOneWidget);
    expect(login, findsOneWidget);
    expect(retry, findsNothing);
    expect(find.byKey(const ValueKey('live-following-error')), findsNothing);
    expect(find.byType(LoadingTvState), findsNothing);
    expect(find.text('3人正在直播'), findsNothing);

    gate.answer = false;
    await tester.tap(login);
    await settle(tester);
    expect(gate.requests, 1);
    expect(calls.calls, ['following page=1'], reason: 'no login made, nothing asked');
    expect(login, findsOneWidget);

    calls.failures.clear();
    gate.answer = true;
    await tester.tap(login);
    await settle(tester);
    expect(gate.requests, 2);
    expect(calls.calls, ['following page=1', 'following page=1']);
    expect(find.byKey(const ValueKey('live-following-card-9070')), findsOneWidget);
    expect(find.text('3人正在直播'), findsOneWidget);
    expect(login, findsNothing);
  });

  testWidgets('a -101 on a later page takes the rooms off for 登录, never 重试', (tester) async {
    final calls = api(
      pages: [
        LiveCardPage(page: 1, cards: liveCards(20, from: 100), total: 30, hasMore: true),
        LiveCardPage(page: 2, cards: liveCards(10, from: 120), hasMore: true),
      ],
    );
    calls.failures['following page=2'] = expired;
    await show(tester, calls);
    await tester.drag(list, const Offset(0, -2000));
    await settle(tester);
    expect(calls.calls, ['following page=1', 'following page=2']);
    expect(find.byKey(const ValueKey('live-following-card-9100')), findsNothing);
    expect(find.byKey(const ValueKey('live-following-logged-out')), findsOneWidget);
    expect(login, findsOneWidget);
    expect(retry, findsNothing);
  });

  testWidgets("a later page without a count keeps the first page's", (tester) async {
    final calls = api(
      pages: [
        LiveCardPage(page: 1, cards: liveCards(20, from: 100), total: 30, hasMore: true),
        LiveCardPage(page: 2, cards: liveCards(10, from: 120)),
      ],
    );
    await show(tester, calls);
    await tester.drag(list, const Offset(0, -2000));
    await settle(tester);
    expect(calls.calls, ['following page=1', 'following page=2']);
    expect(find.text('30人正在直播'), findsOneWidget);
  });

  testWidgets('with no count in the answer, the rooms shown count', (tester) async {
    await show(tester, api(total: 0));
    expect(find.text('3人正在直播'), findsOneWidget);
  });

  testWidgets('a page sent before a pull never sets the count', (tester) async {
    final calls = api(
      pages: [
        LiveCardPage(page: 1, cards: liveCards(20, from: 100), total: 30, hasMore: true),
        LiveCardPage(page: 2, cards: liveCards(10, from: 120), total: 99, hasMore: true),
      ],
    );
    await show(tester, calls);
    final hold = calls.holds['following page=2'] = Completer<void>();
    await tester.drag(list, const Offset(0, -2000));
    await settle(tester);
    expect(calls.calls, ['following page=1', 'following page=2']);
    tester.state<ScrollableState>(find.descendant(of: list, matching: find.byType(Scrollable))).position.jumpTo(0);
    await settle(tester);

    calls.failures['following page=1'] = Exception('offline');
    await pull(tester);
    hold.complete();
    await settle(tester, 20);
    expect(calls.calls, ['following page=1', 'following page=2', 'following page=1']);
    expect(find.text('30人正在直播'), findsOneWidget);
    expect(find.byKey(const ValueKey('live-following-card-9120')), findsNothing);
    await toastGone(tester);
  });
}
