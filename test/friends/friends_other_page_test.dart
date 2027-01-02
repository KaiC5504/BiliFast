import 'dart:async';

import 'package:bili_core/api.dart';
import 'package:bilifast/friends/fake_friends_api.dart';
import 'package:bilifast/friends/friends_page.dart';
import 'package:bilifast/friends/friends_route.dart';
import 'package:bilifast/friends/friends_rows.dart';
import 'package:bilifast/shared/theme.dart';
import 'package:bilifast/space/space_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../home/fake_login_gate.dart';
import 'friends_support.dart';

const _account = 12345;

FakeFriendsApi _api(FakeLists lists, {List<FollowingUser> following = const [], List<FollowingUser> fans = const []}) =>
    FakeFriendsApi(following: following, fanList: fans, listsOf: (mid) => mid == otherMid ? lists : null);

RelationPill _pill(WidgetTester tester, int mid) => tester.widget<RelationPill>(byKey('friends-pill-$mid'));

ScrollPosition _list(WidgetTester tester, String key) =>
    tester.state<ScrollableState>(find.descendant(of: byKey(key), matching: find.byType(Scrollable)).first).position;

/// Scrolls [key]'s list to its end until nothing more loads.
Future<void> _toTheEnd(WidgetTester tester, String key) async {
  for (var i = 0; i < 12; i++) {
    final position = _list(tester, key);
    position.jumpTo(position.maxScrollExtent);
    await settle(tester, 4);
  }
}

void main() {
  testWidgets('关注: 共同关注 without pills, then everyone with ＋ 关注, and no search, count or order', (tester) async {
    final api = _api(FakeLists(following: friends(12), shared: [for (var mid = 21; mid <= 25; mid++) friend(mid)]));
    await openFriendsPage(tester, api, owner: otherMid);
    expect(find.text('Ta的好友'), findsOneWidget);
    expect(find.text('我的好友'), findsNothing);
    expect(byKey('friends-search'), findsNothing);
    expect(byKey('friends-sort'), findsNothing);
    expect(byKey('friends-count'), findsNothing);

    expect(find.text('我们的共同关注'), findsOneWidget);
    for (final mid in [21, 22, 23]) {
      expect(byKey('friends-row-$mid'), findsOneWidget);
      expect(byKey('friends-pill-$mid'), findsNothing);
    }
    expect(byKey('friends-row-24'), findsNothing);
    expect(find.text('全部关注'), findsOneWidget);
    expect(_pill(tester, 1).kind, RelationPillKind.outlined);

    // Everything under the tab row scrolls together.
    final head = tester.getTopLeft(byKey('friends-row-21')).dy;
    await tester.drag(byKey('friends-row-1'), const Offset(0, -60));
    await settle(tester, 2);
    expect(tester.getTopLeft(byKey('friends-row-21')).dy, lessThan(head));
  });

  testWidgets('查看全部 shows when there are more than the three, and toasts', (tester) async {
    final semantics = tester.ensureSemantics();
    await openFriendsPage(
      tester,
      _api(FakeLists(following: friends(3), shared: friends(4))),
      owner: otherMid,
    );
    tester.semantics.tap(find.semantics.byLabel('查看全部'));
    await settle(tester, 2);
    expect(find.text('暂未开放'), findsOneWidget);
    await settle(tester, 60);
    semantics.dispose();
  });

  testWidgets('no more than the three: no 查看全部; nobody shared: no section, 全部关注 still over the rows', (tester) async {
    await openFriendsPage(
      tester,
      _api(FakeLists(following: friends(3), shared: friends(3))),
      owner: otherMid,
    );
    expect(byKey('friends-shared'), findsOneWidget);
    expect(byKey('friends-see-all'), findsNothing);
    await tester.tap(byKey('friends-back'));
    await settle(tester);

    await openFriendsPage(tester, _api(FakeLists(following: friends(3))), owner: otherMid);
    expect(byKey('friends-shared'), findsNothing);
    expect(byKey('friends-all'), findsOneWidget);
    expect(byKey('friends-row-3'), findsOneWidget);
  });

  testWidgets('共同关注 failing leaves the list up without its section', (tester) async {
    final api = _api(FakeLists(following: friends(3), shared: friends(3)))
      ..failures['shared'] = const BiliError.http(500);
    await openFriendsPage(tester, api, owner: otherMid);
    expect(byKey('friends-shared'), findsNothing);
    expect(byKey('friends-row-3'), findsOneWidget);
    expect(byKey('friends-retry-following'), findsNothing);
  });

  testWidgets('共同关注 answering after a scroll moves no row in view', (tester) async {
    final api = _api(FakeLists(following: friends(20), shared: [friend(21), friend(22), friend(23)]));
    final hold = api.holds['shared'] = Completer<void>();
    await openFriendsPage(tester, api, owner: otherMid);
    _list(tester, 'friends-following').jumpTo(700);
    await settle(tester, 2);
    final before = tester.getRect(byKey('friends-row-12'));
    hold.complete();
    await settle(tester, 4);
    expect(tester.getRect(byKey('friends-row-12')), before);

    _list(tester, 'friends-following').jumpTo(0);
    await settle(tester, 2);
    expect(byKey('friends-row-21'), findsOneWidget);
    expect(tester.getRect(byKey('friends-shared')).top, closeTo(FriendsTheme.tabRow + 54 + 2 / 3, 0.01));
  });

  testWidgets('粉丝: 共 N 个粉丝 scrolls with the rows, and is absent while loading, failed or empty', (tester) async {
    final api = _api(FakeLists(fans: friends(20), fansTotal: 803000));
    final hold = api.holds['fans'] = Completer<void>();
    await openFriendsPage(tester, api, owner: otherMid, tab: FriendsTab.fans);
    expect(find.byType(FansCountRow), findsNothing);
    hold.complete();
    api.holds.clear();
    await settle(tester);
    expect(find.text('80.3万'), findsOneWidget);
    expect(find.bySemanticsLabel('共80.3万个粉丝'), findsOneWidget);
    final top = tester.getTopLeft(find.byType(FansCountRow)).dy;
    await tester.drag(byKey('friends-row-3'), const Offset(0, -60));
    await settle(tester, 2);
    expect(tester.getTopLeft(find.byType(FansCountRow)).dy, lessThan(top));
    await tester.tap(byKey('friends-back'));
    await settle(tester);

    final failing = _api(const FakeLists())..failures['fans'] = const BiliError.http(500);
    await openFriendsPage(tester, failing, owner: otherMid, tab: FriendsTab.fans);
    expect(byKey('friends-retry-fans'), findsOneWidget);
    expect(find.byType(FansCountRow), findsNothing);
    failing.failures.clear();
    await tester.tap(byKey('friends-retry-fans'));
    await settle(tester);
    expect(byKey('friends-empty-fans'), findsOneWidget);
    expect(find.byType(FansCountRow), findsNothing);
  });

  testWidgets('＋ 关注 follows at once and turns grey; 互粉 only for a fan of the account', (tester) async {
    final api = _api(
      FakeLists(fans: [friend(1), friend(2), friend(3)]),
      following: [friend(2), friend(3)],
      fans: [friend(3)],
    );
    final services = await openFriendsPage(tester, api, owner: otherMid, tab: FriendsTab.fans);
    expect(_pill(tester, 1).kind, RelationPillKind.outlined);
    expect(_pill(tester, 2).kind, RelationPillKind.followed);
    expect(_pill(tester, 3).kind, RelationPillKind.mutual);

    await tester.tap(byKey('friends-pill-1'));
    await settle(tester, 2);
    expect(api.follows, [(mid: 1, on: true)]);
    expect(_pill(tester, 1).kind, RelationPillKind.followed);

    services.follows.changed(1, following: false);
    await settle(tester, 2);
    expect(_pill(tester, 1).kind, RelationPillKind.outlined, reason: 'a change made elsewhere outranks the answer');
    await settle(tester, 60);
  });

  testWidgets('the grey pill\'s sheet has only 取消关注 and 取消', (tester) async {
    final api = _api(FakeLists(following: friends(2)), following: [friend(1)]);
    await openFriendsPage(tester, api, owner: otherMid);
    await tester.tap(byKey('friends-pill-1'));
    await settle(tester);
    expect(byKey('friends-sheet'), findsOneWidget);
    expect(byKey('friends-sheet-groups'), findsNothing);
    expect(byKey('friends-sheet-cancel'), findsOneWidget);

    await tester.tap(byKey('friends-sheet-unfollow'));
    await settle(tester);
    expect(byKey('friends-sheet'), findsNothing);
    expect(api.follows, [(mid: 1, on: false)]);
    expect(_pill(tester, 1).kind, RelationPillKind.outlined);
    await settle(tester, 60);
  });

  testWidgets('the account itself in the list has no pill, and its name runs wider', (tester) async {
    final api = _api(
      FakeLists(
        fans: [
          friend(1, sign: '一' * 60),
          friend(_account, sign: '一' * 60),
        ],
      ),
    );
    await openFriendsPage(tester, api, owner: otherMid, tab: FriendsTab.fans);
    expect(byKey('friends-pill-1'), findsOneWidget);
    expect(byKey('friends-row-$_account'), findsOneWidget);
    expect(byKey('friends-pill-$_account'), findsNothing);
    expect(
      tester.getSize(byKey('friends-sign-$_account')).width,
      greaterThan(tester.getSize(byKey('friends-sign-1')).width + 50),
    );
  });

  testWidgets('a hidden list says so by tab, with no 重试; the other tab still opens', (tester) async {
    final api = _api(FakeLists(hidesFollowing: true, fans: friends(3)));
    await openFriendsPage(tester, api, owner: otherMid);
    expect(find.text('Ta关闭了展示关注列表'), findsOneWidget);
    expect(find.text('重试'), findsNothing);
    expect(byKey('friends-shared'), findsNothing);
    await tester.tap(byKey('friends-tab-fans'));
    await settle(tester);
    expect(byKey('friends-row-3'), findsOneWidget);
    await tester.tap(byKey('friends-tab-following'));
    await settle(tester);
    expect(callCount(api, 'followings'), 1);
    await tester.tap(byKey('friends-back'));
    await settle(tester);

    await openFriendsPage(tester, _api(const FakeLists(fansTotal: 9)), owner: otherMid, tab: FriendsTab.fans);
    expect(find.text('Ta关闭了展示粉丝列表'), findsOneWidget);
    expect(find.byType(FansCountRow), findsNothing);
  });

  testWidgets('a cut list ends with the line and asks no more; one that ends by itself has none', (tester) async {
    final api = _api(FakeLists(following: friends(60), followingTotal: 729, cap: 40, fans: friends(25)));
    await openFriendsPage(tester, api, owner: otherMid);
    await _toTheEnd(tester, 'friends-following');
    expect(find.text('受B站限制，仅展示部分关注'), findsOneWidget);
    expect(callCount(api, 'followings'), 3);

    await tester.tap(byKey('friends-tab-fans'));
    await settle(tester);
    await _toTheEnd(tester, 'friends-fans');
    expect(byKey('friends-row-25'), findsOneWidget);
    expect(byKey('friends-cut-fans'), findsNothing);
    expect(callCount(api, 'fans'), 2);
  });

  testWidgets('a cut 粉丝 list names 粉丝', (tester) async {
    final api = _api(FakeLists(fans: friends(20), fansTotal: 803000));
    await openFriendsPage(tester, api, owner: otherMid, tab: FriendsTab.fans);
    await _toTheEnd(tester, 'friends-fans');
    expect(find.text('受B站限制，仅展示部分粉丝'), findsOneWidget);
  });

  testWidgets('logged out or expired, 登录 names Ta的好友, and both calls\' -101 ask once', (tester) async {
    final gate = FakeLoginGate();
    final api = _api(FakeLists(following: friends(3)))
      ..failures['followings'] = const BiliError.api(code: -101, message: '')
      ..failures['shared'] = const BiliError.api(code: -101, message: '');
    await openFriendsPage(tester, api, owner: otherMid, loginGate: gate);
    expect(gate.requests, 1);
    expect(find.text('登录后查看Ta的好友'), findsOneWidget);

    api.failures.clear();
    gate.answer = true;
    await tester.tap(byKey('friends-login'));
    await settle(tester);
    expect(byKey('friends-row-3'), findsOneWidget);
    await tester.tap(byKey('friends-back'));
    await settle(tester);

    final asked = api.calls.length;
    await openFriendsPage(tester, api, owner: otherMid, loggedIn: false);
    expect(find.text('登录后查看Ta的好友'), findsOneWidget);
    expect(api.calls, hasLength(asked));
  });

  testWidgets('a row\'s space opens its own Ta的好友, one over the other', (tester) async {
    final services = await friendsServices();
    services.environment.useFakeAccount();
    await pumpFriendsApp(
      tester,
      services,
      Builder(
        builder: (context) => GestureDetector(
          key: const ValueKey('open'),
          behavior: HitTestBehavior.opaque,
          onTap: () => openFriends(context, owner: 800),
        ),
      ),
    );
    await tester.tap(byKey('open'));
    await settle(tester);
    await tester.tap(byKey('friends-shared-801'));
    await settle(tester, 20);
    expect(find.byType(SpacePage), findsOneWidget);
    await tester.tap(byKey('space-fans'));
    await settle(tester, 20);
    final pages = tester.widgetList<FriendsPage>(find.byType(FriendsPage, skipOffstage: false));
    expect(pages.map((page) => page.owner), [800, 801]);
    expect(pages.last.initialTab, FriendsTab.fans);
    expect(find.text('17.8万'), findsOneWidget);
    expect(byKey('friends-row-4000'), findsOneWidget);
  });
}
