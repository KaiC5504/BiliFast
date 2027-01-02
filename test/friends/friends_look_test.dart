import 'dart:io';

import 'package:bili_core/api.dart';
import 'package:bilifast/friends/fake_friends_api.dart';
import 'package:bilifast/friends/friends_page.dart';
import 'package:bilifast/friends/friends_route.dart';
import 'package:bilifast/friends/friends_rows.dart';
import 'package:bilifast/shared/theme.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../dynamic/following/following_support.dart' show skinOf, violetSkin;
import '../support/look_alike.dart';
import '../support/stand_in_fonts.dart';
import 'friends_support.dart';

// Its own file: the stand-ins replace Roboto and the Cupertino families for every later test in the isolate.

const _p = DynamicVerify.personal;
const _o = DynamicVerify.organisation;

// Made-up people shaped like 163's rows: the same lengths and scripts, badges, pink names and long signs.
final _people = [
  friend(1, name: '测试小元补给屋', sign: '一个演示用的签名，写得足够长才能看到末尾被截断成省略号的样子吧'),
  friend(2, name: '演示dada', sign: '商务合作请联系演示：DemoTeamAB（备注公司+来意）谢谢', vipPink: true, verify: _p),
  friend(3, name: '测试的雀巢', sign: '没有ins 商务合作 加演示 DEMO888 某博@测试', vipPink: true, verify: _p),
  friend(4, name: '演示伦的弄笛者', sign: '致力于做出能让大家喜欢的作品，希望可以和大家一起慢慢变好', vipPink: true, verify: _p),
  friend(5, name: '测试粉蓝', sign: '谢谢演示员们的宠爱！！不定时更新小可爱们的日常', verify: _o),
  friend(6, name: '演示演示数字周边', sign: '数字周边和数字藏品就找我！演示演示（゜-゜）つ', vipPink: true, verify: _o),
  friend(7, name: '测试小姐姐', sign: '发布各种个性装扮的最新资讯，不定期掉落福利', verify: _o),
  friend(8, name: '演示演示拜年纪', sign: '「流光易逝，唯守岁长」', vipPink: true, verify: _o),
  friend(9, name: '测试星穹铁道', sign: '愿此行，终抵群星。', vipPink: true, verify: _o),
  for (var mid = 10; mid <= 14; mid++) friend(mid, name: '测试$mid', sign: '演示'),
];

// Made-up people shaped like 317's and 318's rows.
final _fans = [
  friend(21, name: 'demo_10000000001'),
  friend(22, name: '测试草', sign: '是个演示用的签名这样写'),
  friend(23, name: '测试娜塞思黑'),
  friend(24, name: '测林Demo', sign: '“演示的话已经说完，去年说的，今年还适用，再写长一些'),
  friend(25, name: 'demo_10000000002'),
  friend(26, name: '测帽子天使', sign: '演示演'),
  friend(27, name: 'MC_DemoTTT', sign: '成分极为复杂的演示员，双子座的women， cn再写长一些'),
  friend(28, name: '测筝与风5555'),
  friend(29, name: '测可猫demo', sign: '换成别人也许会这么作，但这是演示'),
  friend(30, name: '测试ho'),
];
final _shared = [
  friend(31, name: '测试的雀巢', sign: '没有ins 商务合作 加演示 DEMOTEST88 某博@测试的雀大巢 编辑部的演示', vipPink: true, verify: _p),
  friend(32, name: '测的影月月', sign: '攻略在合集观看！电视端建议手机投屏！商务邮注明来意 demobiz@example', vipPink: true, verify: _p),
  friend(33, name: '测试星穹铁道', sign: '愿此行，终抵群星。', vipPink: true, verify: _o),
  friend(34, name: '测试粉蓝'),
];
final _theirs = [
  friend(41, name: '测试冷知识', sign: '赛博演示员', vipPink: true),
  friend(42, name: '测瑾侯桑', sign: '更新游戏资讯、攻略、MMD的全能UP！每晚8点演示直播', vipPink: true),
  friend(43, name: '测拉拉Astral', sign: '直播通知群100000001，入群答案：3，主要更新演示', vipPink: true, verify: _p),
  friend(44, name: '测时瑜亮', sign: '非著名历史区、游戏区up主，QQ粉丝群10000演示', vipPink: true),
  friend(45, name: '测测不是二次元', sign: '邦布小剧场名画系列、二游MAD混剪、摄影、演示', vipPink: true),
  friend(46, name: '61号演示组'),
];

void _near(Rect actual, Rect expected) {
  for (final (a, b) in [
    (actual.left, expected.left),
    (actual.top, expected.top),
    (actual.right, expected.right),
    (actual.bottom, expected.bottom),
  ]) {
    expect(a, closeTo(b, 0.01), reason: '$actual against $expected');
  }
}

/// 我的好友 as an iPhone 17 Pro Max draws it, under the system font and a skin's bar, against 163, 165, 166, 167 and
/// Ta的好友's 316, 317 and 318 (px / 3). With BILIFAST_SHOTS naming a folder outside the repo, the 3× shots are saved there for
/// tools/screen_diff.py.
void main() {
  Future<void> show(WidgetTester tester, {FriendsTab tab = FriendsTab.following, FakeLists? of}) async {
    final saved = BiliFonts.family;
    addTearDown(() => BiliFonts.family = saved);
    final services = await friendsServices();
    BiliFonts.family = BiliFonts.system;
    await tester.runAsync(loadSystemFontStandIns);
    showAsPhone(tester);
    await pumpFriendsApp(
      tester,
      services,
      FriendsPage(
        initialTab: tab,
        owner: of == null ? null : 4242,
        api: FakeFriendsApi(following: _people, collectibleFaces: const {6, 7, 8}, listsOf: (_) => of),
        skin: skinOf(violetSkin),
      ),
      sized: false,
    );
    await settle(tester);
    // The default faces and the empty picture are assets, decoded off the test's clock.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await settle(tester);
  }

  Future<void> shoot(WidgetTester tester, String name) async {
    final shots = Platform.environment['BILIFAST_SHOTS'];
    if (shots != null) await saveShot(tester, find.byKey(const ValueKey('shot')), '$shots/$name.png');
  }

  testWidgets('163: the bar, the tabs, the field, the count and the rows', (tester) async {
    await show(tester);
    await shoot(tester, '163-friends-following-ours');

    expect(tester.getRect(byKey('friends-bar')), const Rect.fromLTRB(0, 0, 440, 116));
    _near(tester.getRect(byKey('friends-underline')), const Rect.fromLTRB(128, 154, 156, 156));
    _near(tester.getRect(byKey('friends-search')), const Rect.fromLTRB(12, 163, 428, 193));
    // 164's sort glyph: its ink 6 before 最近关注's.
    _near(tester.getRect(byKey('friends-sort-up')), const Rect.fromLTRB(354, 213.33, 366.67, 222.67));
    _near(tester.getRect(byKey('friends-row-1')), const Rect.fromLTRB(0, 232, 440, 310));
    expect(tester.getRect(byKey('friends-row-2')).top, closeTo(310, 0.01));
    _near(tester.getRect(byKey('friends-pill-1')), const Rect.fromLTRB(356, 253.67, 428, 277.67));
    _near(tester.getRect(byKey('friends-verified-2')), const Rect.fromLTRB(44.5, 357.5, 61.5, 374.5));
    // 163's 数字藏品 faces: the ◇ level with the bolt, centred 16 left of it.
    _near(tester.getRect(byKey('friends-collectible-6')), const Rect.fromLTRB(28.5, 669.5, 45.5, 686.5));
    _near(tester.getRect(byKey('friends-verified-6')), const Rect.fromLTRB(44.5, 669.5, 61.5, 686.5));
    expect(byKey('friends-collectible-5'), findsNothing);
  });

  testWidgets('165: 粉丝 with nobody', (tester) async {
    await show(tester, tab: FriendsTab.fans);
    await shoot(tester, '165-friends-fans-empty-ours');
    final picture = find.descendant(of: byKey('friends-empty-fans'), matching: find.byType(Image));
    expect(tester.getRect(picture).top, closeTo(286, 0.01));
  });

  testWidgets('166 and 167: the sheets', (tester) async {
    await show(tester);
    await tester.tap(byKey('friends-pill-1'));
    await settle(tester);
    await shoot(tester, '166-friends-followed-sheet-ours');
    expect(tester.getRect(byKey('friends-sheet')).top, closeTo(956 - 157.67, 0.01));

    await tester.tap(byKey('friends-sheet-groups'));
    await settle(tester);
    await shoot(tester, '167-friends-set-group-sheet-ours');
    expect(tester.getRect(byKey('friends-groups')).top, 956 - FriendsTheme.groupSheet);
  });

  testWidgets('316: a hidden 关注', (tester) async {
    await show(tester, of: const FakeLists(hidesFollowing: true));
    await shoot(tester, '316-friends-other-following-hidden-ours');
    final hidden = byKey('friends-hidden-following');
    expect(
      tester.getRect(find.descendant(of: hidden, matching: find.byType(Image))).topLeft,
      within(distance: 0.01, from: const Offset(150, 286)),
    );
    expect(tester.getCenter(find.text('Ta关闭了展示关注列表')).dy, closeTo(474.17, 0.01));
  });

  testWidgets('317: another person\'s 粉丝', (tester) async {
    await show(
      tester,
      tab: FriendsTab.fans,
      of: FakeLists(fans: _fans, fansTotal: 803000),
    );
    await shoot(tester, '317-friends-other-fans-ours');
    expect(tester.getRect(find.byType(FansCountRow)).bottom, closeTo(196, 0.01));
    expect(tester.getRect(byKey('friends-fans-count')).left, closeTo(32, 0.5));
    _near(tester.getRect(byKey('friends-row-21')), const Rect.fromLTRB(0, 196, 440, 274));
    _near(tester.getRect(byKey('friends-pill-21')), const Rect.fromLTRB(356, 217.67, 428, 241.67));
    expect(tester.getRect(byKey('friends-row-30')).top, closeTo(898, 0.01));
  });

  testWidgets('318: another person\'s 关注 under 我们的共同关注', (tester) async {
    await show(
      tester,
      of: FakeLists(following: _theirs, shared: _shared),
    );
    await shoot(tester, '318-friends-other-following-ours');
    _near(tester.getRect(byKey('friends-shared')), const Rect.fromLTRB(0, 156, 440, 208));
    _near(tester.getRect(byKey('friends-shared-31')), const Rect.fromLTRB(0, 208, 440, 286));
    _near(tester.getRect(byKey('friends-all')), const Rect.fromLTRB(0, 442, 440, 492));
    _near(tester.getRect(byKey('friends-row-41')), const Rect.fromLTRB(0, 492, 440, 570));
    _near(tester.getRect(byKey('friends-see-all')), const Rect.fromLTRB(344, 166, 440, 208));
  });
}
