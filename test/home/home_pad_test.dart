import 'dart:async';

import 'package:bilifast/home/avatar_page.dart';
import 'package:bilifast/home/feed_big_card.dart';
import 'package:bilifast/home/feed_card.dart';
import 'package:bilifast/home/feed_divider.dart';
import 'package:bilifast/home/home_header.dart';
import 'package:bilifast/home/home_page.dart';
import 'package:bilifast/home/hot/hot_row.dart';
import 'package:bilifast/home/live/live_tab.dart';
import 'package:bilifast/live/fake_live_api.dart';
import 'package:bilifast/search/search_page.dart';
import 'package:bilifast/shared/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'feed_fakes.dart';
import 'live/live_support.dart';
import 'pad/pad_sheet.dart';
import 'skin_fixtures.dart';

/// 首页 inside the iPad's sheet: the iPhone's tabs and pages under one row that never folds, in more columns.
void main() {
  late FeedHttp http;

  setUp(() {
    LivePlayers();
    http = FeedHttp()..pages[1] = [for (var i = 0; i < 30; i++) feedItem('BV1p$i')];
  });

  Rect rect(WidgetTester tester, String key) => tester.getRect(find.byKey(ValueKey(key)));
  Rect card(WidgetTester tester, String bvid) => rect(tester, 'feed-card-$bvid');
  double indicator(WidgetTester tester) => rect(tester, 'home-tab-indicator').center.dx;
  double label(WidgetTester tester, HomeTopTab tab) => rect(tester, tab.keyName).center.dx;

  for (final size in padScreens) {
    final columns = padSheet(size).width >= 900 ? 4 : 3;
    testWidgets('$size: $columns cards across, from the inset to the inset', (tester) async {
      await showPadHome(tester, http: http, size: size);
      final sheet = padSheet(size);
      final first = card(tester, 'BV1p0');
      expect(first.left, sheet.left + PadIslandTheme.feedInset);
      expect(first.top, sheet.top + PadHomeTheme.headHeight + PadHomeTheme.firstRow);
      expect(card(tester, 'BV1p1').left - first.right, moreOrLessEquals(PadIslandTheme.feedGutter));
      expect(
        card(tester, 'BV1p${columns - 1}').right,
        moreOrLessEquals(sheet.right - PadIslandTheme.feedInset, epsilon: 0.01),
      );
      final second = card(tester, 'BV1p$columns');
      expect(second.left, first.left);
      expect(second.top - first.bottom, moreOrLessEquals(PadIslandTheme.feedRowGap, epsilon: 0.01));
    });
  }

  testWidgets('one row: the tabs at the left, the search entry at the right, nothing else', (tester) async {
    for (final (size, width) in [(const Size(1194, 834), 300.0), (const Size(834, 1194), 230.0)]) {
      await showPadHome(tester, http: http, size: size);
      final sheet = padSheet(size);
      for (final tab in HomeTopTab.values) {
        expect(find.text(tab.label), findsOneWidget, reason: tab.label);
      }
      // 直播 at rest is drawn a little smaller about its middle.
      expect(rect(tester, 'home-tab-live').left, moreOrLessEquals(sheet.left + PadIslandTheme.feedInset, epsilon: 1.1));
      final field = rect(tester, 'home-search');
      expect(field.size, Size(width, 40));
      expect(field.right, sheet.right - PadIslandTheme.feedInset);
      for (final gone in ['home-avatar', 'home-scan', 'home-history', 'home-messages', 'home-header-search']) {
        expect(find.byKey(ValueKey(gone)), findsNothing, reason: gone);
      }
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('the row never folds, however far down the list is', (tester) async {
    await showPadHome(tester, http: http);
    final field = rect(tester, 'home-search');
    await tester.drag(find.byKey(const ValueKey('feed')), const Offset(0, -400));
    await settlePad(tester);
    expect(find.byKey(const ValueKey('feed-card-BV1p0')), findsNothing, reason: 'the list did scroll');
    expect(rect(tester, 'home-search'), field);
    expect(find.byKey(const ValueKey('home-header-search')), findsNothing);
  });

  testWidgets("a swipe and a tap turn 直播, 推荐 and 热门, the indicator with them; 动画 and 影视 aren't open", (tester) async {
    await showPadHome(tester, http: PadHomeHttp(http));
    expect(indicator(tester), moreOrLessEquals(label(tester, HomeTopTab.recommend), epsilon: 0.5));
    await tester.timedDrag(
      find.byKey(const ValueKey('home-pages')),
      const Offset(-700, 0),
      const Duration(milliseconds: 450),
    );
    await settlePad(tester);
    expect(find.byType(HotRow), findsWidgets);
    expect(indicator(tester), moreOrLessEquals(label(tester, HomeTopTab.hot), epsilon: 0.5));
    await tester.tap(find.byKey(ValueKey(HomeTopTab.live.keyName)));
    await settlePad(tester);
    expect(tester.widget<LiveTab>(find.byType(LiveTab)).active, isTrue);
    expect(indicator(tester), moreOrLessEquals(label(tester, HomeTopTab.live), epsilon: 0.5));
    for (final tab in [HomeTopTab.anime, HomeTopTab.film]) {
      await tester.tap(find.byKey(ValueKey(tab.keyName)));
      await tester.pump();
      expect(find.text('暂未开放'), findsOneWidget, reason: tab.label);
      await settlePad(tester, 60);
      expect(tester.widget<LiveTab>(find.byType(LiveTab)).active, isTrue, reason: 'still on 直播');
    }
  });

  testWidgets("首页's tap reloads the page on screen alone", (tester) async {
    final reloads = ValueNotifier(0);
    addTearDown(reloads.dispose);
    final live = FakeLiveApi(feedPages: [liveFeedPage()]);
    await showPadHome(tester, http: http, live: live, reloads: reloads);
    expect(http.asked, [1]);
    reloads.value++;
    await settlePad(tester, 60);
    expect(http.asked, [1, 1]);
    await tester.tap(find.byKey(ValueKey(HomeTopTab.live.keyName)));
    await settlePad(tester);
    final before = live.tabCalls.length;
    reloads.value++;
    await settlePad(tester, 40);
    expect(live.tabCalls.length, greaterThan(before));
    expect(http.asked, [1, 1], reason: '推荐 is left alone');
  });

  testWidgets("the rail's avatar opens the avatar's page, and the search entry 搜索", (tester) async {
    final taps = ValueNotifier(0);
    addTearDown(taps.dispose);
    await showPadHome(tester, http: http, avatarTaps: taps);
    expect(find.byType(AvatarPage), findsNothing);
    taps.value++;
    await settlePad(tester);
    expect(find.byType(AvatarPage), findsOneWidget);
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await settlePad(tester);
    await tester.tap(find.byKey(const ValueKey('home-search')));
    await settlePad(tester);
    expect(find.byType(SearchPage), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    taps.value++;
  });

  testWidgets('热门 has two rows across, 直播 the cards of 推荐, its middle card no wider than the cap', (tester) async {
    await showPadHome(tester, http: PadHomeHttp(http));
    final sheet = padSheet(const Size(1194, 834));
    await tester.tap(find.byKey(ValueKey(HomeTopTab.hot.keyName)));
    await settlePad(tester);
    final left = rect(tester, 'hot-BV1hot0');
    final right = rect(tester, 'hot-BV1hot1');
    expect((right.top, right.left), (left.top, left.right));
    expect(rect(tester, 'hot-BV1hot2').topLeft, left.bottomLeft);
    expect(left.left + HotListTheme.gutter, sheet.left + PadIslandTheme.feedInset);
    expect(left.height, moreOrLessEquals(HotRow.height(pad: true)));

    await tester.tap(find.byKey(ValueKey(HomeTopTab.live.keyName)));
    await settlePad(tester);
    final big = tester.getRect(find.byKey(const ValueKey('live-big-open-9100')).first);
    expect(big.width, PadHomeTheme.liveCardWidth);
    expect(big.center.dx, moreOrLessEquals(sheet.center.dx, epsilon: 0.5));
    final cards = [for (var i = 0; i < 4; i++) rect(tester, 'live-grid-${9000 + i}')];
    expect(cards.map((card) => card.top).toSet(), hasLength(1));
    expect(cards.first.left, sheet.left + PadIslandTheme.feedInset);
    expect(cards.last.right, moreOrLessEquals(sheet.right - PadIslandTheme.feedInset, epsilon: 0.01));
  });

  testWidgets("热门's plays keep the date where it fits and drop it whole where it doesn't", (tester) async {
    Finder plays(String words) => find.descendant(
      of: find.byKey(const ValueKey('hot-plays-BV1hot0')),
      matching: find.text(words, findRichText: true),
    );
    for (final (size, words) in [(const Size(834, 1194), '1.2万播放 · 3小时前'), (const Size(744, 1133), '1.2万播放')]) {
      await showPadHome(tester, http: PadHomeHttp(http), size: size);
      await tester.tap(find.byKey(ValueKey(HomeTopTab.hot.keyName)));
      await settlePad(tester);
      expect(plays(words), findsOneWidget, reason: '$size');
      await tester.pumpWidget(const SizedBox());
    }
  });

  for (final screen in padScreens) {
    testWidgets("the first page's skeleton fills the sheet at $screen, a bone where each card comes", (tester) async {
      http.gates[1] = Completer<void>();
      await showPadHome(tester, http: http, size: screen);
      final bones = find.byType(FeedCardSkeleton, skipOffstage: false);
      final first = tester.getRect(bones.first);
      expect(
        tester.getRect(bones.last).bottom + PadIslandTheme.feedRowGap,
        greaterThanOrEqualTo(padSheet(screen).bottom),
      );
      http.gates[1]!.complete();
      await settlePad(tester, 40);
      expect(bones, findsNothing);
      expect(card(tester, 'BV1p0'), first);
    });
  }

  testWidgets('刚刚看到这里 runs across between the new cards and the old, its ⟳ whole', (tester) async {
    final reloads = ValueNotifier(0);
    addTearDown(reloads.dispose);
    await showPadHome(tester, http: http, reloads: reloads);
    http.pages[1] = [for (var i = 0; i < 4; i++) feedItem('BV1n$i')];
    reloads.value++;
    await settlePad(tester, 80);
    final divider = tester.getRect(find.byType(FeedDivider));
    expect(divider.top, moreOrLessEquals(card(tester, 'BV1n0').bottom, epsilon: 0.01));
    expect(divider.bottom, moreOrLessEquals(card(tester, 'BV1p0').top, epsilon: 0.01));
    final sheet = padSheet(const Size(1194, 834));
    final words = tester.getRect(find.text(FeedDivider.label));
    final icon = find.descendant(of: find.byType(FeedDivider), matching: find.byType(Image));
    expect((words.left + tester.getRect(icon).right) / 2, moreOrLessEquals(sheet.center.dx, epsilon: 1));
    expectWhole(tester, icon);
  });

  testWidgets('a big card that reaches the iPad is drawn as an ordinary card', (tester) async {
    HomePage.feedPages = (index) async => index == 1 ? [bigCard('BV1big'), ...smalls('s', 7)] : const [];
    addTearDown(() => HomePage.feedPages = null);
    await showPadHome(tester, http: http);
    expect(find.byType(FeedBigCardView), findsNothing);
    expect(find.byType(FeedCardView), findsNWidgets(8));
    expect(card(tester, 'BV1s3').left, card(tester, 'BV1big').left, reason: 'it takes one slot of four');
  });

  testWidgets('turning the iPad lays 推荐 out again at once', (tester) async {
    await showPadHome(tester, http: http);
    expect(card(tester, 'BV1p3').top, card(tester, 'BV1p0').top);
    await showPadHome(tester, http: http, size: const Size(834, 1194));
    expect(card(tester, 'BV1p3').left, card(tester, 'BV1p0').left);
  });

  testWidgets("a 装扮 dresses the sheet's top behind the whole row, the status bar's style left to the page", (
    tester,
  ) async {
    final pictures = (await tester.runAsync(SkinPictures.draw))!;
    addTearDown(pictures.dispose);
    final skin = pictures.skin();
    await SkinPictures.load(tester, skin);
    await showPadHome(tester, http: http, skin: skin);
    final sheet = padSheet(const Size(1194, 834));
    expect(rect(tester, 'home-head-art'), Rect.fromLTWH(sheet.left, sheet.top, sheet.width, PadHomeTheme.headHeight));
    expect(find.byKey(const ValueKey('home-head-tab-art')), findsNothing);
    final field = tester.widget<Container>(find.byKey(const ValueKey('home-search-field')));
    expect((field.decoration! as ShapeDecoration).color, HomeTabBarTheme.headField);
    expect(tester.widget<Text>(find.byKey(const ValueKey('home-tab-recommend'))).style?.color, const Color(0xFFFFFFFF));
    final style = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
      find.descendant(of: find.byType(HomePage), matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>)).first,
    );
    expect(style.value, SystemUiOverlayStyle.dark, reason: "the bar is over the shell's light page");
  });
}
