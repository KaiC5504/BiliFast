import 'dart:async';

import 'package:bili_core/api.dart';

import '../space/fake_space_api.dart';
import 'friends_api.dart';

/// Another person's made-up lists. The counts are the lists' own unless given; a hidden list answers Bilibili's code for
/// it, and past [cap] people a page comes empty while the count says more.
final class FakeLists {
  const FakeLists({
    this.following = const [],
    this.fans = const [],
    this.shared = const [],
    this.followingTotal,
    this.fansTotal,
    this.hidesFollowing = false,
    this.hidesFans = false,
    this.cap,
  });

  final List<FollowingUser> following;
  final List<FollowingUser> fans;
  final List<FollowingUser> shared;
  final int? followingTotal;
  final int? fansTotal;
  final bool hidesFollowing;
  final bool hidesFans;
  final int? cap;
}

/// Made-up answers for tests and `--fake-account` on the PC: no call leaves the machine. [following] is the account's
/// followings in 最近关注's order (最近访问 answers them reversed), [fanList] its fans; 关注 changes which of them the
/// lists say are followed; faces in [collectibleFaces] are 数字藏品. [calls] lists what was asked, in order (never a search's text); [failures] makes a call
/// throw, [holds] keeps it waiting. [listsOf] has another person's lists, whose calls read ` of=<mid>`.
class FakeFriendsApi implements FriendsApi {
  FakeFriendsApi({
    this.following = const [],
    this.fanList = const [],
    List<RelationTag>? groups,
    Map<int, Set<int>>? memberships,
    this.collectibleFaces = const {},
    this.pageSize = 20,
    this.listsOf,
  }) : groups = groups ?? defaultGroups,
       memberships = memberships ?? {},
       _followed = {for (final user in following) user.mid};

  /// The `--fake-account` demo: a page and a half of followings, some 大会员 and some verified, two with 数字藏品 faces,
  /// two following back; one fan not followed back. Everyone else has [_demoLists]. Faces are empty so nothing is
  /// fetched.
  factory FakeFriendsApi.demo() => FakeFriendsApi(
    listsOf: (mid) => mid == _demoAccount ? null : _demoLists(mid),
    following: [
      for (var i = 0; i < 28; i++)
        FollowingUser(
          mid: 800 + i,
          name: '演示好友$i',
          face: '',
          sign: i.isEven ? '演示签名：这一行写得长一些，长到放不下时末尾会变成省略号为止' : '',
          verify: DynamicVerify.values[i % DynamicVerify.values.length],
          vipPink: i % 3 == 0,
        ),
    ],
    fanList: const [
      FollowingUser(mid: 801, name: '演示好友1', face: ''),
      FollowingUser(mid: 803, name: '演示好友3', face: ''),
      FollowingUser(mid: 899, name: '演示粉丝', face: '', sign: '还没被回关'),
    ],
    memberships: {
      800: {RelationTag.special},
    },
    collectibleFaces: const {805, 806},
  );

  /// `AppEnvironment.useFakeAccount`'s.
  static const _demoAccount = 1;

  /// A demo person's lists: 共同关注 with more than the page shows, then strangers up to Bilibili's hundred, with someone
  /// followed (演示好友0), a 互粉 (演示好友1) and the account itself among them. Who hides what goes by [FakeSpaceApi]'s
  /// demo; [demoShortMid]'s lists end by themselves, without fans.
  static FakeLists _demoLists(int mid) {
    List<FollowingUser> strangers(int from, int count, String name) => [
      for (var i = 0; i < count; i++)
        FollowingUser(
          mid: from + i,
          name: '$name$i',
          face: '',
          sign: i.isOdd ? '演示签名：这一行写得长一些，长到放不下时末尾会变成省略号为止' : '',
          vipPink: i % 4 == 1,
        ),
    ];
    FollowingUser friend(int i) => FollowingUser(mid: 800 + i, name: '演示好友$i', face: '', sign: '共同关注的演示好友');
    const account = FollowingUser(mid: _demoAccount, name: '测试账号', face: '');
    if (mid == demoShortMid) return FakeLists(following: strangers(3000, 5, '演示关注'));
    return FakeLists(
      following: [friend(0), friend(1), account, ...strangers(3000, 140, '演示关注')],
      fans: [friend(1), friend(0), account, ...strangers(4000, 140, '演示路人')],
      shared: [for (var i = 0; i < 5; i++) friend(i)],
      fansTotal: 178000,
      hidesFollowing: mid == FakeSpaceApi.demoHidesFollowing,
      hidesFans: mid == FakeSpaceApi.demoHidesFans,
      cap: 100,
    );
  }

  static const demoShortMid = 804;

  static const defaultGroups = [
    RelationTag(id: RelationTag.special, name: '特别关注', count: 1, tip: '第一时间收到该分组下用户更新稿件的通知'),
    RelationTag(id: RelationTag.defaultGroup, name: '默认分组'),
  ];

  final List<FollowingUser> following;
  final List<FollowingUser> fanList;
  final List<RelationTag> groups;
  final Map<int, Set<int>> memberships;
  final Set<int> collectibleFaces;
  final int pageSize;
  final FakeLists? Function(int mid)? listsOf;
  final Set<int> _followed;

  final calls = <String>[];
  final failures = <String, Object>{};
  final holds = <String, Completer<void>>{};

  /// 关注 and 取消关注 sent, in order.
  final follows = <({int mid, bool on})>[];

  /// 分组 saved, in order.
  final saved = <({int mid, Set<int> tags})>[];

  bool isFollowed(int mid) => _followed.contains(mid);

  Future<T> _answer<T>(String name, String call, T Function() answer) async {
    calls.add(call);
    if (holds[name] case final hold?) await hold.future;
    if (failures[name] case final failure?) throw failure;
    return answer();
  }

  RelationPage _listOf(List<FollowingUser> list, {required int page, int? total, int? cap}) {
    final shown = list.take(cap ?? list.length).toList();
    final count = total ?? list.length;
    final answer = _page([for (final user in shown) _related(user)], page);
    return RelationPage(
      users: answer.users,
      total: count,
      pageSize: pageSize,
      hasMore: answer.users.isNotEmpty && page * pageSize < count,
    );
  }

  /// Someone in another person's list, as they stand with the account.
  RelationUser _related(FollowingUser user) => RelationUser(
    user: user,
    attribute: !_followed.contains(user.mid)
        ? RelationUser.none
        : _isFan(user.mid)
        ? RelationUser.mutualValue
        : RelationUser.followed,
    collectibleFace: collectibleFaces.contains(user.mid),
  );

  static const _hidden = BiliError.api(code: 22115, message: '用户已设置隐私，无法查看');

  RelationPage _page(List<RelationUser> all, int page) {
    final start = (page - 1) * pageSize;
    final end = (start + pageSize).clamp(0, all.length);
    return RelationPage(
      users: start >= all.length ? const [] : all.sublist(start, end),
      total: all.length,
      pageSize: pageSize,
      hasMore: end < all.length,
    );
  }

  bool _isFan(int mid) => fanList.any((fan) => fan.mid == mid);

  RelationUser _followedUser(FollowingUser user) => RelationUser(
    user: user,
    attribute: _isFan(user.mid) ? RelationUser.mutualValue : RelationUser.followed,
    special: memberships[user.mid]?.contains(RelationTag.special) ?? false,
    collectibleFace: collectibleFaces.contains(user.mid),
  );

  List<RelationUser> get _followedUsers => [
    for (final user in following)
      if (_followed.contains(user.mid)) _followedUser(user),
  ];

  @override
  Future<RelationPage> followings(int mid, {required FollowingOrder order, required int page}) {
    final lists = listsOf?.call(mid);
    if (lists != null) {
      return _answer('followings', 'followings ${order.name} page=$page of=$mid', () {
        if (lists.hidesFollowing) throw _hidden;
        return _listOf(lists.following, page: page, total: lists.followingTotal, cap: lists.cap);
      });
    }
    return _answer('followings', 'followings ${order.name} page=$page', () {
      final users = _followedUsers;
      return _page(order == FollowingOrder.mostVisited ? users.reversed.toList() : users, page);
    });
  }

  @override
  Future<RelationPage> searchFollowings(int mid, String name, {required int page}) => _answer(
    'searchFollowings',
    'searchFollowings page=$page',
    () => _page([
      for (final user in _followedUsers)
        if (user.user.name.contains(name)) user,
    ], page),
  );

  @override
  Future<RelationPage> fans(int mid, {required int page}) {
    final lists = listsOf?.call(mid);
    if (lists != null) {
      return _answer('fans', 'fans page=$page of=$mid', () {
        if (lists.hidesFans) throw _hidden;
        return _listOf(lists.fans, page: page, total: lists.fansTotal, cap: lists.cap);
      });
    }
    return _answer('fans', 'fans page=$page', () => _page([for (final fan in fanList) _related(fan)], page));
  }

  @override
  Future<RelationPage> sharedFollowings(int mid, {required int page}) =>
      _answer('shared', 'shared page=$page of=$mid', () => _listOf(listsOf?.call(mid)?.shared ?? const [], page: page));

  @override
  Future<void> follow(int mid, {required bool on}) => _answer('follow', 'follow $mid $on', () {
    follows.add((mid: mid, on: on));
    if (on) {
      _followed.add(mid);
    } else {
      _followed.remove(mid);
      memberships.remove(mid);
    }
  });

  @override
  Future<List<RelationTag>> tags() => _answer('tags', 'tags', () => groups);

  @override
  Future<Set<int>> tagsOf(int mid) => _answer('tagsOf', 'tagsOf $mid', () => {...?memberships[mid]});

  @override
  Future<void> setTags(int mid, Set<int> tags) =>
      _answer('setTags', 'setTags $mid ${(tags.toList()..sort()).join(',')}', () {
        saved.add((mid: mid, tags: {...tags}));
        memberships[mid] = {...tags};
      });
}
