import 'dart:async';

import 'package:bili_core/api.dart';
import 'package:bili_core/devlog.dart';
import 'package:bilifast/friends/fake_friends_api.dart';
import 'package:bilifast/friends/friends_model.dart';
import 'package:bilifast/friends/friends_route.dart';
import 'package:bilifast/space/fake_space_api.dart';
import 'package:bilifast/space/follow_book.dart';
import 'package:flutter_test/flutter_test.dart';

import 'friends_support.dart' show friend, friends, otherMid;

final class _Harness {
  _Harness(this.api, {this.mid = 12345, int owner = otherMid}) {
    model = FriendsModel(
      api: api,
      mid: () => mid,
      owner: owner,
      book: FollowBook(),
      toast: (_) {},
      requestLogin: () => logins++,
      logger: Logger(session: 'test')..add(sink),
    );
  }

  final FakeFriendsApi api;
  int? mid;
  final sink = MemorySink();
  int logins = 0;
  late final FriendsModel model;

  Iterable<String> get warnings => sink.events.map((event) => event.encode());
}

FakeFriendsApi _api(FakeLists lists) => FakeFriendsApi(listsOf: (mid) => mid == otherMid ? lists : null);

Future<void> _settle() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// Asks [tab]'s next page until the lane says there is none, as a list scrolled to its end does.
Future<void> _toTheEnd(FriendsModel model, FriendsTab tab) async {
  for (var i = 0; i < 20 && model.lane(tab).canLoadMore; i++) {
    model.loadMore(tab);
    await _settle();
  }
  expect(model.lane(tab).canLoadMore, isFalse);
}

const _expired = BiliError.api(code: -101, message: '账号未登录');

void main() {
  test('another person\'s lists are asked with their mid, once the account is known', () async {
    final harness = _Harness(_api(FakeLists(following: friends(3), fans: friends(2))), mid: null);
    final model = harness.model..start();
    model.showFans();
    await _settle();
    expect(harness.api.calls, isEmpty);

    harness.mid = 12345;
    model.start();
    await _settle();
    expect(harness.api.calls, ['followings recent page=1 of=4242', 'shared page=1 of=4242', 'fans page=1 of=4242']);
    expect(model.own, isFalse);
  });

  test('another account logged in with no logout between starts the lists over', () async {
    final harness = _Harness(_api(FakeLists(following: friends(9), shared: friends(3))));
    final model = harness.model..start();
    await _settle();
    harness.api.calls.clear();

    model.start();
    expect(harness.api.calls, isEmpty, reason: 'the same account keeps what it has');

    harness.mid = 200;
    model.start();
    expect([...model.following.users, ...model.shared], isEmpty);
    await _settle();
    expect(harness.api.calls, ['followings recent page=1 of=4242', 'shared page=1 of=4242']);
    expect(model.following.users, hasLength(9));
  });

  test('the account\'s own mid as the owner is its own list, with no 共同关注 asked', () async {
    final harness = _Harness(FakeFriendsApi(following: friends(3)), owner: 12345);
    harness.model.start();
    await _settle();
    expect(harness.model.own, isTrue);
    expect(harness.api.calls, ['followings recent page=1']);
  });

  group('我们的共同关注', () {
    test('is asked once, and shows three at most once 关注 has loaded', () async {
      final api = _api(FakeLists(following: friends(45), shared: friends(5)));
      final hold = api.holds['followings'] = Completer<void>();
      final model = _Harness(api).model..start();
      await _settle();
      expect(model.shared, isEmpty);
      hold.complete();
      await _settle();
      expect(model.shared.map((user) => user.mid), [1, 2, 3]);
      expect(model.moreShared, isTrue);

      await _toTheEnd(model, FriendsTab.following);
      expect(api.calls.where((call) => call.startsWith('shared')), hasLength(1));
    });

    test('three in all leaves nothing more to see; nobody, no section', () async {
      final three = _Harness(_api(FakeLists(following: friends(9), shared: friends(3)))).model..start();
      final none = _Harness(_api(FakeLists(following: friends(9)))).model..start();
      await _settle();
      expect((three.shared.length, three.moreShared), (3, false));
      expect(none.shared, isEmpty);
    });

    test('failing leaves the list as it is, logged by its code alone', () async {
      final api = _api(FakeLists(following: friends(3), shared: friends(3)))
        ..failures['shared'] = const BiliError.api(code: -400, message: '演示原因');
      final harness = _Harness(api);
      harness.model.start();
      await _settle();
      expect(harness.model.following.users, hasLength(3));
      expect(harness.model.following.error, isNull);
      expect(harness.model.shared, isEmpty);
      expect(harness.logins, 0);
      expect(harness.warnings.single, allOf(contains('friends shared failed'), contains('api -400')));
      expect(harness.warnings.single, isNot(anyOf(contains('演示原因'), contains('$otherMid'))));
    });

    test('answering after the account left shows nothing', () async {
      final api = _api(FakeLists(following: friends(9), shared: friends(3)));
      final hold = api.holds['shared'] = Completer<void>();
      final harness = _Harness(api);
      final model = harness.model..start();
      await _settle();

      model.signOut();
      api.holds.remove('shared');
      api.failures['shared'] = const BiliError.api(code: -400, message: '');
      model.start();
      await _settle();
      expect(model.following.users, hasLength(9));
      api.failures.clear();
      hold.complete();
      await _settle();
      expect(model.shared, isEmpty);
    });

    test('goes with the account, before the next one is answered', () async {
      final api = _api(FakeLists(following: friends(9), shared: friends(3)));
      final model = _Harness(api).model..start();
      await _settle();
      expect(model.shared, hasLength(3));

      model.signOut();
      final hold = api.holds['shared'] = Completer<void>();
      model.start();
      await _settle();
      expect(model.following.users, hasLength(9));
      expect(model.shared, isEmpty);
      hold.complete();
      await _settle();
      expect(model.shared, hasLength(3));
    });

    test('failing after the page closed asks for no login and logs nothing', () async {
      final api = _api(FakeLists(following: friends(3)))..failures['shared'] = _expired;
      final hold = api.holds['shared'] = Completer<void>();
      final harness = _Harness(api);
      harness.model.start();
      await _settle();
      harness.model.dispose();
      hold.complete();
      await _settle();
      expect(harness.logins, 0);
      expect(harness.warnings, isEmpty);
    });

    test('-101 from both calls asks for the login once', () async {
      final api = _api(FakeLists(following: friends(3)))
        ..failures['shared'] = _expired
        ..failures['followings'] = _expired;
      final harness = _Harness(api);
      harness.model.start();
      await _settle();
      expect(harness.logins, 1);
      expect(harness.model.needsLogin, isTrue);

      api.failures.clear();
      harness.model.loggedIn();
      await _settle();
      expect(harness.model.needsLogin, isFalse);
      expect(harness.model.following.users, hasLength(3));
      expect(harness.logins, 1);
    });

    test('-101 from it alone asks for the login too', () async {
      final api = _api(FakeLists(following: friends(3)))..failures['shared'] = _expired;
      final harness = _Harness(api);
      harness.model.start();
      await _settle();
      expect((harness.logins, harness.model.needsLogin), (1, true));
    });
  });

  group('a hidden list', () {
    for (final code in [22115, 22118]) {
      for (final tab in FriendsTab.values) {
        test('$code on the first page of ${tab.name}', () async {
          final api = _api(const FakeLists())
            ..failures[tab == FriendsTab.fans ? 'fans' : 'followings'] = BiliError.api(code: code, message: '');
          final model = _Harness(api).model..start();
          model.showFans();
          await _settle();
          expect(model.lane(tab).hidden, isTrue);
          expect(model.lane(tab).error, isNull);

          final asked = api.calls.length;
          model
            ..showFans()
            ..loadMore(tab)
            ..retry(tab);
          await _settle();
          expect(api.calls, hasLength(asked));
        });
      }
    }

    test('nobody although the total counts someone; nobody and none counted is only empty', () async {
      final model = _Harness(_api(const FakeLists(followingTotal: 729))).model..start();
      model.showFans();
      await _settle();
      expect(model.following.hidden, isTrue);
      expect(model.fans.hidden, isFalse);
      expect(model.fans.loaded, isTrue);
    });

    test('any other code is a failure to retry', () async {
      final api = _api(const FakeLists())..failures['followings'] = const BiliError.api(code: -500, message: '');
      final model = _Harness(api).model..start();
      await _settle();
      expect(model.following.hidden, isFalse);
      expect(model.following.error, isNotNull);
    });

    test('the account\'s own lists read neither the codes nor the total so', () async {
      final api = FakeFriendsApi()..failures['followings'] = const BiliError.api(code: 22115, message: '');
      final model = _Harness(api, owner: 12345).model..start();
      await _settle();
      expect(model.following.hidden, isFalse);
      expect(model.following.error, isNotNull);
    });
  });

  group('a list Bilibili cuts', () {
    test('by an empty page before the total ends there and says so', () async {
      final api = _api(FakeLists(fans: friends(140), fansTotal: 803000, cap: 100));
      final model = _Harness(api).model..start();
      model.showFans();
      await _settle();
      await _toTheEnd(model, FriendsTab.fans);
      expect(model.fans.users, hasLength(100));
      expect(model.fans.cut, isTrue);
      expect(model.fans.total, 803000);
      expect(model.fans.error, isNull);
      expect(api.calls.where((call) => call.startsWith('fans')), hasLength(6));
    });

    test('by 22007 does the same, without an error', () async {
      final api = _api(FakeLists(following: friends(45)));
      final model = _Harness(api).model..start();
      await _settle();
      api.failures['followings'] = const BiliError.api(code: 22007, message: '');
      await _toTheEnd(model, FriendsTab.following);
      expect(model.following.users, hasLength(20));
      expect(model.following.cut, isTrue);
      expect(model.following.error, isNull);
      expect(api.calls.where((call) => call.startsWith('followings')), hasLength(2));
    });

    test('a list that ends by itself is not cut', () async {
      for (final count in [5, 40, 45]) {
        final model = _Harness(_api(FakeLists(following: friends(count)))).model..start();
        await _settle();
        await _toTheEnd(model, FriendsTab.following);
        expect(model.following.users, hasLength(count));
        expect(model.following.cut, isFalse, reason: '$count');
      }
    });

    test('nor is one whose last rows left between pages', () {
      final lane = RelationLane(users: [for (final user in friends(40)) RelationUser(user: user)], page: 2, total: 41);
      expect(lane.appendedOf(const RelationPage(users: [], total: 40), 3).cut, isFalse);
      expect(lane.appendedOf(const RelationPage(users: [], total: 41), 3).cut, isTrue);
    });

    test('the account\'s own list ends without the line', () {
      final lane = RelationLane(users: [RelationUser(user: friend(1))], page: 1, total: 729);
      expect(lane.appended(const RelationPage(users: [], total: 729), 2).cut, isFalse);
    });
  });

  test('the demo has each state: a cut list, hidden 关注, hidden 粉丝 and a short one', () async {
    Future<FriendsModel> open(int owner) async {
      final model = _Harness(FakeFriendsApi.demo(), mid: 1, owner: owner).model..start();
      model.showFans();
      await _settle();
      return model;
    }

    final normal = await open(800);
    expect((normal.shared.length, normal.moreShared), (3, true));
    await _toTheEnd(normal, FriendsTab.following);
    expect((normal.following.users.length, normal.following.cut), (100, true));
    final followed = normal.following.users.where(normal.isFollowing);
    expect(followed.map((user) => user.mutual), [false, true]);
    expect(normal.following.users.where(normal.isSelf), hasLength(1));

    final hidesFollowing = await open(FakeSpaceApi.demoHidesFollowing);
    expect((hidesFollowing.following.hidden, hidesFollowing.fans.hidden), (true, false));
    final hidesFans = await open(FakeSpaceApi.demoHidesFans);
    expect((hidesFans.following.hidden, hidesFans.fans.hidden), (false, true));
    final short = await open(FakeFriendsApi.demoShortMid);
    expect((short.following.users.length, short.following.cut), (5, false));
    expect((short.fans.users.length, short.fans.hidden), (0, false));
  });
}
