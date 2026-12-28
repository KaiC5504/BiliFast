import 'dart:io';
import 'dart:ui' as ui;

import 'package:bili_core/api.dart';
import 'package:bilifast/history/history_glyphs.dart';
import 'package:bilifast/home/feed_card.dart';
import 'package:bilifast/home/feed_dislike_glyphs.dart';
import 'package:bilifast/home/feed_divider.dart';
import 'package:bilifast/home/feed_model.dart';
import 'package:bilifast/home/hot/hot_row.dart';
import 'package:bilifast/home/live/live_cards.dart';
import 'package:bilifast/live/fake_live_api.dart';
import 'package:bilifast/search/search_glyphs.dart';
import 'package:bilifast/shared/cover_placeholder.dart';
import 'package:bilifast/shared/remote_image.dart';
import 'package:bilifast/shared/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/look_alike.dart';
import '../feed_fakes.dart';
import '../live/live_support.dart';
import 'pad_sheet.dart';

FeedHttp _feed() => FeedHttp()
  ..pages[1] = [
    for (var i = 0; i < 30; i++)
      feedItem(
        'BV1p$i',
        title: i % 3 == 1 ? '短标题' : '小猫们找朋友大会：深林山洞篇，标题长到要两行才写得下，再长就省略',
        reason: i % 5 == 2 ? '2万点赞' : null,
      ),
  ];

const _icon = ValueKey('icon');

const _corner = 'https://i0.hdslb.com/bfs/live/corner.png';
const _tagIcon = 'https://i0.hdslb.com/bfs/live/tag.png';

FakeLiveApi _live() => FakeLiveApi(
  feedPages: [
    LiveFeedPage(
      page: 1,
      bigCards: [
        for (var i = 0; i < 4; i++)
          LiveBigCard(
            card: liveCard(100 + i, title: '大卡直播间 $i'),
            rankText: i == 1 ? '人气榜TOP·2' : '',
            rankValue: i == 1 ? '2009助力值' : '',
          ),
      ],
      following: [
        for (var i = 0; i < 4; i++)
          liveCard(
            200 + i,
            name: '关注的主播$i',
            title: '关注的直播间',
            verify: LiveVerify.personal,
            badge: const LiveBadge(text: 'TopStar', icon: _tagIcon),
          ),
      ],
      followingTotal: 4,
      areas: liveAreas,
      cards: [
        for (var i = 0; i < 20; i++)
          liveCard(
            i,
            title: '直播间的标题也可以很长很长很长 $i',
            badge: i.isEven ? const LiveBadge(text: 'SS主播', icon: _tagIcon) : null,
            corner: i.isEven ? _corner : '',
            verify: i % 3 == 0 ? LiveVerify.organization : LiveVerify.none,
          ),
      ],
      hasMore: false,
    ),
  ],
);

/// The art the shots draw, decoded ahead of them.
Future<void> _artReady(WidgetTester tester) async {
  await tester.runAsync(loadIconFonts);
  final context = tester.element(find.byType(MaterialApp));
  await tester.runAsync(
    () => Future.wait([
      for (final asset in [
        DefaultAvatar.asset,
        CoverPlaceholder.asset,
        'assets/images/card/stat_play.png',
        'assets/images/card/stat_danmaku.png',
        'assets/images/card/up_badge.png',
        'assets/images/home/hot_play_counts.png',
        FeedDivider.icon,
        LiveArt.watched,
        LiveArt.liked,
        LiveArt.coverSwitch,
        LiveArt.areas,
      ])
        precacheImage(AssetImage(asset), context),
    ]),
  );
  await settlePictures(tester);
}

Future<void> _shot(WidgetTester tester, String name) async {
  final shots = Platform.environment['BILIFAST_SHOTS'];
  if (shots != null) await saveShot(tester, find.byKey(padScreen), '$shots/$name.png', pixelRatio: 2);
}

Future<void> _turnTo(WidgetTester tester, String tab) async {
  await tester.tap(find.byKey(ValueKey('home-tab-$tab')));
  await settlePad(tester);
  await settlePictures(tester);
}

/// Every icon [icons] finds that is laid out on screen, whole.
int _allWhole(WidgetTester tester, Finder icons, String what) {
  var seen = 0;
  final sheet = padSheet(tester.view.physicalSize / tester.view.devicePixelRatio);
  for (var i = 0; i < icons.evaluate().length; i++) {
    final rect = tester.getRect(icons.at(i));
    // A row scrolled half under the top or the sheet's bottom, or a carousel's neighbour beyond its sides.
    final under = find.byType(SearchGlyphIcon).evaluate().contains(icons.evaluate().elementAt(i))
        ? sheet.top
        : sheet.top + PadHomeTheme.headHeight;
    if (rect.top < under || rect.bottom > sheet.bottom || rect.left < sheet.left || rect.right > sheet.right) continue;
    expectWhole(tester, icons.at(i), reason: '$what $i at $rect');
    seen++;
  }
  return seen;
}

Finder _asset(String name) =>
    find.byWidgetPredicate((widget) => widget is Image && widget.image is AssetImage && _named(widget.image, name));

bool _named(ImageProvider image, String name) => (image as AssetImage).assetName == name;

Finder _painted<T extends CustomPainter>() =>
    find.byWidgetPredicate((widget) => widget is CustomPaint && widget.painter is T);

Finder _picture(String url) => find.byWidgetPredicate((widget) => widget is RemoteImage && widget.url == url);

/// 首页 alone in the iPad's sheet, as the shell gives it. With BILIFAST_SHOTS naming a folder outside the repo, 2× shots
/// are saved there.
void main() {
  setUp(() => LivePlayers());

  for (final size in padScreens) {
    for (final dark in [false, true]) {
      final name = '${size.width.toInt()}x${size.height.toInt()}-${dark ? 'night' : 'day'}';

      testWidgets('$name: 推荐, 热门 and 直播 lay out in the sheet, every icon whole', (tester) async {
        await servePictures(tester);
        await showPadHome(tester, http: PadHomeHttp(_feed()), size: size, dark: dark, live: _live(), word: '星之海传说');
        await _artReady(tester);
        expect(tester.takeException(), isNull);
        await _shot(tester, 'feed-$name');
        expect(_allWhole(tester, find.byType(SearchGlyphIcon), 'the magnifier'), 1);
        expect(_allWhole(tester, find.byIcon(Icons.more_vert), "a card's ⋮"), greaterThan(5));
        for (final asset in ['stat_play', 'stat_danmaku', 'up_badge']) {
          expect(_allWhole(tester, _asset('assets/images/card/$asset.png'), asset), greaterThan(5));
        }

        await _turnTo(tester, 'hot');
        expect(tester.takeException(), isNull);
        await _shot(tester, 'hot-$name');
        expect(_allWhole(tester, _painted<HistoryMorePainter>(), "a row's ⋮"), greaterThan(5));
        expect(_allWhole(tester, _asset('assets/images/home/hot_play_counts.png'), 'the plays'), greaterThan(5));
        expect(
          _allWhole(
            tester,
            find.descendant(of: find.byType(HotRow), matching: _asset('assets/images/card/up_badge.png')),
            'the UP',
          ),
          greaterThan(5),
        );

        await _turnTo(tester, 'live');
        expect(tester.takeException(), isNull);
        await _shot(tester, 'live-$name');
        expect(_allWhole(tester, _picture(_tagIcon), "a tag's picture"), greaterThan(1));
        expect(_allWhole(tester, _asset(LiveArt.coverSwitch), '切换封面'), 1);
        expect(_allWhole(tester, _asset(LiveArt.areas), '全部分区'), 1);
        expect(_allWhole(tester, _painted<LiveChevronPainter>(), "查看全部's ›"), 1);
        await tester.drag(find.byKey(const ValueKey('live-list')), const Offset(0, -500));
        await settlePad(tester);
        await settlePictures(tester);
        expect(tester.takeException(), isNull);
        await _shot(tester, 'live-down-$name');
        expect(_allWhole(tester, _picture(_corner), 'a corner picture'), greaterThan(1));
        expect(_allWhole(tester, _picture(_tagIcon), "a tag's picture"), greaterThan(1));
        expect(_allWhole(tester, _asset(LiveArt.watched), '👁'), greaterThan(1));
        expect(_allWhole(tester, _asset(LiveArt.liked), '👍'), greaterThan(1));
      });
    }
  }

  testWidgets('a card turned over by 不感兴趣 keeps the cover its size and corners, its icons whole', (tester) async {
    await servePictures(tester);
    await tester.runAsync(loadIconFonts);
    showAsPad(tester);
    final card = FeedCard.fromOfficial(officialItem('BV1over'));
    Widget over({required bool turned}) => MaterialApp(
      home: Material(
        color: PadIslandTheme.card,
        child: RepaintBoundary(
          key: padScreen,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 220,
              height: FeedCardSize.height(220, TextScaler.noScaling, pad: true),
              child: FeedCardView(
                card: card,
                onOpen: (_) {},
                onWatchLater: () {},
                dislike: turned ? CardDislike(card.dislike!.video!) : null,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpWidget(over(turned: false));
    await settlePictures(tester);
    final cover = tester.getRect(find.byType(RemoteImage));
    expect(cover.height, moreOrLessEquals(220 * 9 / 16, epsilon: 0.01));
    await tester.pumpWidget(over(turned: true));
    await settlePad(tester);
    await settlePictures(tester);
    await _shot(tester, 'disliked');
    expect(tester.getRect(find.byType(RemoteImage)), cover);
    final corners = tester.widget<ClipRRect>(
      find.ancestor(of: find.byType(RemoteImage), matching: find.byType(ClipRRect)).first,
    );
    expect(corners.borderRadius, BorderRadius.circular(PadIslandTheme.coverRadius));
    expect(find.byType(FeedDislikeGlyphIcon), findsNWidgets(2));
    for (final (name, icon) in [
      ('↶', find.byType(FeedDislikeGlyphIcon).first),
      ('›', find.byType(FeedDislikeGlyphIcon).last),
      ('the ✓', find.byType(FeedDislikeCheck)),
    ]) {
      expectWhole(tester, icon, reason: name);
    }
  });

  testWidgets("each drawn icon's ink stays inside its own box", (tester) async {
    await tester.runAsync(loadIconFonts);
    final icons = <String, Widget>{
      'the magnifier': SearchGlyphIcon(SearchGlyph.magnifier, size: PadHomeTheme.fieldGlyph, color: BiliColors.text),
      "a card's ⋮": Icon(Icons.more_vert, size: PadHomeTheme.more, color: BiliColors.text),
      "a row's ⋮": const SizedBox.square(
        dimension: HotListTheme.moreTarget,
        child: CustomPaint(painter: HistoryMorePainter()),
      ),
      "a room's ⋮": const SizedBox(
        width: LiveTabTheme.moreTarget,
        height: LiveTabTheme.gridBand / 2,
        child: CustomPaint(painter: LiveMorePainter()),
      ),
      'the ✓': const FeedDislikeCheck(),
    };
    for (final MapEntry(key: name, value: icon) in icons.entries) {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: RepaintBoundary(
              key: padScreen,
              child: ColoredBox(
                color: const Color(0xFF00FF00),
                child: SizedBox.square(
                  dimension: 80,
                  child: Center(
                    child: KeyedSubtree(key: _icon, child: icon),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final ink = await _ink(tester);
      final box = tester.getRect(find.byKey(_icon)).shift(-tester.getTopLeft(find.byKey(padScreen)));
      expect(box.inflate(0.5).intersect(ink!), ink, reason: name);
    }
  });

  testWidgets("the grid's ⋮ dots stand inside the card", (tester) async {
    await showPadHome(tester, http: PadHomeHttp(_feed()));
    await tester.runAsync(loadIconFonts);
    final icon = tester.getRect(find.byIcon(Icons.more_vert).first);
    final card = tester.getRect(find.byKey(const ValueKey('feed-card-BV1p0')));
    // The dots are a sixth of the icon's square across.
    expect(icon.center.dx + icon.width / 12, lessThanOrEqualTo(card.right));
  });
}

/// The box of what differs from the green around it, in pt.
Future<Rect?> _ink(WidgetTester tester) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(padScreen));
  final (bytes, width) = (await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 4);
    final data = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List();
    final width = image.width;
    image.dispose();
    return (data, width);
  }))!;
  Rect? ink;
  for (var i = 0; i < bytes.length; i += 4) {
    if (bytes[i] < 40 && bytes[i + 1] > 215 && bytes[i + 2] < 40) continue;
    final pixel = i ~/ 4;
    final at = Offset(pixel % width / 4, pixel ~/ width / 4) & const Size.square(0.25);
    ink = ink?.expandToInclude(at) ?? at;
  }
  return ink;
}
