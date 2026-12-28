import 'package:bili_core/api.dart'
    show BiliClient, CookieJar, HTTPRequest, HTTPResponse, HTTPTransport, StaffMember, VideoCard;
import 'package:bili_core/devlog.dart' show Logger;
import 'package:bilifast/danmaku/block_rule_store.dart';
import 'package:bilifast/danmaku/danmaku_session.dart';
import 'package:bilifast/danmaku/danmaku_settings_store.dart';
import 'package:bilifast/playback/danmaku_feed.dart';
import 'package:bilifast/shared/menu.dart';
import 'package:bilifast/shared/theme.dart';
import 'package:bilifast/video/fake_page_api.dart';
import 'package:bilifast/video/intro/action_row.dart';
import 'package:bilifast/video/intro/intro_tab.dart';
import 'package:bilifast/video/intro/related_list.dart';
import 'package:bilifast/video/intro/tag_chips.dart';
import 'package:bilifast/video/intro/title_block.dart';
import 'package:bilifast/video/intro/triple_ring.dart';
import 'package:bilifast/video/intro/uploader_row.dart';
import 'package:bilifast/video/pad/pad_body.dart';
import 'package:bilifast/video/player_session.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_player_session.dart';
import '../../support/fake_video_actions.dart';
import '../../support/look_alike.dart';
import 'pad_body_fixtures.dart';

final class _NoNetwork implements HTTPTransport {
  @override
  Future<HTTPResponse> send(HTTPRequest request) => throw StateError('tests never reach the network');
}

final class _Feed extends DanmakuFeed {
  _Feed()
    : super(
        client: BiliClient(transport: _NoNetwork(), cookies: CookieJar(), logger: _logger),
        logger: _logger,
      );

  static final _logger = Logger(session: 'test');

  bool uploaderClosed = false;

  @override
  bool get closed => uploaderClosed;
}

void main() {
  late FakeVideoActions actions;
  late FakePageDetails details;
  late FakePlayerSession player;
  late _Feed feed;
  late DanmakuSession danmaku;
  late bool loggedIn;
  late int logins;

  setUp(() {
    actions = padActions();
    details = FakePageDetails(actions: actions, uploader: padUploader, tags: padTags, online: '4000+');
    player = FakePlayerSession();
    feed = _Feed();
    loggedIn = true;
    logins = 0;
    final api = FakePageApi();
    danmaku = DanmakuSession(
      feed: feed,
      settings: DanmakuSettingsStore.memory(),
      rules: BlockRuleStore(api: api, isLoggedIn: () => loggedIn),
      api: api,
      target: () => (bvid: 'BV1', cid: 1),
      position: () => 0,
      isLoggedIn: () => loggedIn,
      isVip: () => false,
      accountMid: () => 1,
      requestLogin: () => logins += 1,
    );
  });

  tearDown(() {
    danmaku.dispose();
    feed.dispose();
    player.dispose();
    actions.dispose();
    details.dispose();
  });

  Widget page(Widget child) => MaterialApp(
    home: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: Material(child: child),
      ),
    ),
  );

  Future<void> head(WidgetTester tester, {bool landscape = true, IntroContent? content}) async {
    showAsPad(tester, landscape: landscape);
    final width = landscape ? 822.0 : 810.0;
    await tester.pumpWidget(
      page(
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: IntroHead(
              content: content ?? IntroContent(detail: padDetail()),
              details: details,
              onSeek: (_) {},
              onOpenVideo: (_) {},
              onPlayEpisode: (Episode _) {},
              onOpenEpisodes: () {},
              trailing: landscape ? PadDanmakuEntry(player: player, danmaku: danmaku) : null,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  group('IntroHead', () {
    testWidgets(
      'the card holds the title, the counts, the uploader, the actions, the 合集 and the chips, at the insets',
      (tester) async {
        await head(
          tester,
          content: IntroContent(
            detail: padDetail(season: padSeason),
            episodes: padEpisodes,
          ),
        );
        final title = tester.getRect(find.text(padDetail().title));
        expect(title.top, PadIslandTheme.infoTop);
        expect(title.height, 28, reason: 'one line');
        final order = [
          title,
          tester.getRect(find.text('4000+人正在看')),
          tester.getRect(find.byKey(const ValueKey('uploader-open'))),
          tester.getRect(find.byKey(const ValueKey('action-like'))),
          tester.getRect(find.byType(PressHighlight)),
          tester.getRect(find.byType(ChipName).first),
        ];
        for (var i = 1; i < order.length; i++) {
          expect(order[i].top, greaterThanOrEqualTo(order[i - 1].bottom), reason: 'section $i');
        }
        const left = PadIslandTheme.infoInset, right = 822 - PadIslandTheme.infoInset;
        expect(order[2].left, left);
        expect((order[4].left, order[4].right), (left, right));
        final chevron = find.byWidgetPredicate(
          (w) => w is CustomPaint && '${w.painter.runtimeType}' == '_ChevronPainter',
        );
        expect(tester.getRect(chevron.first).right, right);
        expect(find.text('BV1Fk4x7NqTz'), findsNothing, reason: 'the BV id is in the opened details');
      },
    );

    testWidgets('the title opens the description, the BV id and the plain tags in place, and closes them again', (
      tester,
    ) async {
      await head(tester);
      expect(find.text('qwnrt?'), findsNothing);
      final actionsTop = tester.getTopLeft(find.byKey(const ValueKey('action-like'))).dy;

      await tester.tap(find.text(padDetail().title));
      await tester.pumpAndSettle();
      expect(find.text('qwnrt?'), findsOneWidget);
      expect(find.text('BV1Fk4x7NqTz'), findsOneWidget);
      expect(find.text('AI游戏全世界'), findsOneWidget);
      expect(tester.getTopLeft(find.byKey(const ValueKey('action-like'))).dy, greaterThan(actionsTop + 50));

      await tester.tap(find.text(padDetail().title));
      await tester.pumpAndSettle();
      expect(find.text('qwnrt?'), findsNothing);
      expect(tester.getTopLeft(find.byKey(const ValueKey('action-like'))).dy, actionsTop);
    });

    testWidgets('sideways, 点我发弹幕 opens the send bar as the tab row does, and 弹 turns danmaku off', (tester) async {
      await head(tester);
      expect(danmaku.sendOpen.value, isFalse);
      await tester.tap(find.byKey(const ValueKey('danmaku-send')));
      await tester.pump();
      expect(danmaku.sendOpen.value, isTrue);
      expect(find.text('弹幕输入中'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('danmaku-toggle')));
      await tester.pump();
      expect(player.calls, contains('setDanmakuOn false'));
    });

    testWidgets('logged out, 点我发弹幕 asks for the login instead', (tester) async {
      loggedIn = false;
      await head(tester);
      await tester.tap(find.byKey(const ValueKey('danmaku-send')));
      await tester.pump();
      expect(danmaku.sendOpen.value, isFalse);
      expect(logins, 1);
    });

    testWidgets('the uploader closed danmaku: the field reads UP主已关闭弹幕 and opens nothing', (tester) async {
      feed.uploaderClosed = true;
      await head(tester);
      expect(find.text('UP主已关闭弹幕'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('danmaku-send')));
      await tester.pump();
      expect(danmaku.sendOpen.value, isFalse);
    });

    testWidgets("upright the field is the switch's row's, not the head's", (tester) async {
      await head(tester, landscape: false);
      expect(find.byType(PadDanmakuCapsule), findsNothing);
      expect(find.byType(UploaderRow), findsOneWidget);
    });

    testWidgets('each of the field\'s words fits before the toggle', (tester) async {
      for (final text in ['点我发弹幕', '弹幕输入中', 'UP主已关闭弹幕']) {
        await tester.pumpWidget(
          page(
            Center(
              child: PadDanmakuCapsule(on: true, onToggle: null, onSend: null, text: text, duration: Duration.zero),
            ),
          ),
        );
        final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(of: find.text(text), matching: find.byType(RichText)),
        );
        expect(paragraph.size.width, paragraph.getMaxIntrinsicWidth(double.infinity), reason: text);
      }
    });

    testWidgets('a 联合投稿 keeps its staff, 关注 and 点我发弹幕 on one row', (tester) async {
      await head(
        tester,
        content: IntroContent(
          detail: padDetail(
            staff: [for (var i = 0; i < 12; i++) StaffMember(mid: i + 1, title: '参演', name: '小猫$i', face: '')],
          ),
        ),
      );
      final follow = tester.getRect(find.byType(FollowPill));
      final capsule = tester.getRect(find.byType(PadDanmakuCapsule));
      expect(capsule.right, 822 - PadIslandTheme.infoInset);
      expect(capsule.left, greaterThan(follow.right));
      expect(capsule.center.dy, follow.center.dy);
      expect(capsule.height, PadBodyTheme.capsuleHeight);
      await tester.tap(find.byKey(const ValueKey('danmaku-send')));
      await tester.pump();
      expect(danmaku.sendOpen.value, isTrue);
    });

    testWidgets('the actions spread over the card, each doing what the iPhone\'s does', (tester) async {
      await head(tester);
      expect(tester.getRect(find.byKey(const ValueKey('action-like'))).left, PadIslandTheme.infoInset);
      expect(tester.getRect(find.byKey(const ValueKey('action-share'))).right, 822 - PadIslandTheme.infoInset);
      expect(
        tester.getCenter(find.byKey(const ValueKey('action-coin'))).dx,
        closeTo(411, 0.01),
        reason: 'the middle one is centred',
      );

      await tester.tap(find.byKey(const ValueKey('action-like')));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.byKey(const ValueKey('action-dislike')));
      await tester.tap(find.byKey(const ValueKey('action-coin')));
      await tester.tap(find.byKey(const ValueKey('action-favourite')));
      await tester.tap(find.byKey(const ValueKey('action-share')));
      await tester.pump();
      expect(actions.calls, ['toggleLike', 'toggleDislike', 'ask coin', 'ask favourites', 'ask share']);
    });

    testWidgets('holding 点赞 fills the rings and does 三连', (tester) async {
      await head(tester);
      final press = await tester.startGesture(tester.getCenter(find.byKey(const ValueKey('action-like'))));
      await tester.pump(TripleTiming.delay);
      await tester.pump(TripleTiming.fill * 0.5);
      expect(tester.widgetList<TripleRing>(find.byType(TripleRing)).map((ring) => ring.progress.value), [
        for (var i = 0; i < 3; i++) closeTo(0.5, 0.05),
      ]);
      expect(actions.calls, isEmpty);
      await tester.pump(TripleTiming.fill);
      await press.up();
      await tester.pumpAndSettle();
      expect(actions.calls, ['triple']);
    });

    testWidgets('a like turns the thumb and its count pink at once (optimistic, as the model says)', (tester) async {
      await head(tester);
      actions
        ..liked = true
        ..likeCount = 3960
        ..changed();
      await tester.pumpAndSettle();
      expect(find.text('3960'), findsOneWidget);
      final count = tester.widget<Text>(find.text('3960'));
      expect(count.style?.color, BiliColors.pink);
    });

    testWidgets('+ 关注 sits right after the name and the counts and follows through the actions', (tester) async {
      await head(tester);
      final names = tester.getRect(find.byKey(const ValueKey('uploader-open')));
      final pill = tester.getRect(find.byType(FollowPill));
      expect(pill.left - names.right, IntroTheme.avatarGap);
      expect(pill.size, const Size(72, 30));
      expect(find.text('2.1万粉丝  519视频', findRichText: true), findsOneWidget);
      expect(find.text('关注'), findsOneWidget);
      await tester.tap(find.text('关注'));
      await tester.pump();
      expect(actions.calls, ['tapFollow']);
      actions
        ..following = true
        ..changed();
      await tester.pumpAndSettle();
      expect(find.text('已关注'), findsOneWidget);
    });

    testWidgets('nothing shows before the detail arrives', (tester) async {
      showAsPad(tester, landscape: true);
      await tester.pumpWidget(
        page(
          IntroHead(
            content: const IntroContent(),
            details: details,
            onSeek: (_) {},
            onOpenVideo: (_) {},
            onPlayEpisode: (Episode _) {},
            onOpenEpisodes: () {},
          ),
        ),
      );
      expect(find.byType(UploaderRow), findsNothing);
      expect(find.byType(ActionRow), findsNothing);
    });
  });

  group('推荐', () {
    Future<List<String>> column(WidgetTester tester, {List<String>? later}) async {
      showAsPad(tester, landscape: true);
      final opened = <String>[];
      await tester.pumpWidget(
        page(
          Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: PadIslandTheme.sideWidth,
              height: 300,
              child: PadRelatedColumn(
                cards: padRelated,
                onOpen: (card) => opened.add(card.bvid),
                onWatchLater: (card) => later?.add(card.bvid),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return opened;
    }

    Finder row(String title) => find.ancestor(of: find.text(title), matching: find.byType(Stack)).last;
    Finder coverOf(String title) => find.descendant(of: row(title), matching: find.byType(ClipRRect)).first;

    testWidgets('sideways: one column in the 336 pt card, 144 × 81 covers, the words clear of ⋮', (tester) async {
      await column(tester);
      final first = tester.getRect(coverOf(padRelated[0].title));
      expect(first.topLeft, const Offset(PadIslandTheme.listInset, 8));
      expect(first.size, const Size(144, 81));
      expect(tester.getRect(coverOf(padRelated[1].title)).top - first.top, 97);
      expect(tester.widget<ClipRRect>(coverOf(padRelated[0].title)).borderRadius, BorderRadius.circular(10));
      expect(find.byKey(const ValueKey('related-hairline')), findsNothing);
      expect(find.text('4:15'), findsOneWidget, reason: "the iPhone's wording");
      final title = tester.getRect(find.text(padRelated[0].title));
      expect(title.height, 40, reason: 'two lines');
      expect(title.right, lessThanOrEqualTo(PadIslandTheme.sideWidth - PadIslandTheme.listInset));
      expect(tester.widget<Text>(find.text(padRelated[0].title)).style?.fontWeight, FontWeight.w500);
      final counts = tester.getRect(find.text('679'));
      final dots = find.descendant(
        of: find.byKey(const ValueKey('related-more')).first,
        matching: find.byType(CustomPaint),
      );
      expect(counts.right, lessThan(tester.getRect(dots).left));
    });

    testWidgets('two long counts shrink to the row instead of overflowing it', (tester) async {
      showAsPad(tester, landscape: true);
      await tester.pumpWidget(
        page(
          Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: PadIslandTheme.sideWidth,
              child: PadRelatedColumn(
                cards: [padCard('BV1r9', '石头', '河边dot', 12345000, 1234000, 36000)],
                onOpen: (_) {},
                onWatchLater: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.getRect(find.text('123.4万')).right, lessThan(PadIslandTheme.sideWidth - 14 - 6));
    });

    testWidgets('the column scrolls with the primary controller', (tester) async {
      await column(tester);
      final controller = PrimaryScrollController.of(tester.element(find.byType(PadRelatedColumn)));
      controller.jumpTo(97);
      await tester.pump();
      expect(tester.getRect(coverOf(padRelated[1].title)).top, 8);
    });

    testWidgets('a tap opens the video; ⋮ offers 稍后再看, as on the iPhone', (tester) async {
      final later = <String>[];
      final opened = await column(tester, later: later);
      await tester.tap(find.text(padRelated[1].title));
      await tester.pumpAndSettle();
      expect(opened, [padRelated[1].bvid]);

      await tester.tap(
        find.descendant(of: row(padRelated[0].title), matching: find.byKey(const ValueKey('related-more'))),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('稍后再看'));
      await tester.pumpAndSettle();
      expect(later, [padRelated[0].bvid]);
      expect(opened, [padRelated[1].bvid]);
    });

    testWidgets('upright: two columns across the card under a hairline, 20 from its sides and from each other', (
      tester,
    ) async {
      showAsPad(tester);
      await tester.pumpWidget(
        page(
          Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 810,
              child: CustomScrollView(
                slivers: [RelatedSliver(cards: padRelated, onOpen: (_) {}, onWatchLater: (_) {})],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final line = tester.getRect(
        find.descendant(of: find.byKey(const ValueKey('related-hairline')), matching: find.byType(ColoredBox)),
      );
      expect((line.left, line.right), (20, 790));
      final covers = [for (final card in padRelated) tester.getRect(coverOf(card.title))];
      expect(covers[0].left, 20);
      expect(covers[1].left, 415);
      expect(covers[1].top, covers[0].top);
      expect(covers[2].left, 20);
      expect(covers[2].top - covers[0].top, 97);
      final leftWords = tester.getRect(find.text(padRelated[0].title));
      expect(leftWords.right, lessThanOrEqualTo(395));
    });
  });

  for (final screen in const [
    Size(1194, 834),
    Size(834, 1194),
    Size(1133, 744),
    Size(744, 1133),
    Size(1376, 1032),
    Size(1032, 1376),
  ]) {
    testWidgets('both cards lay out on ${screen.width.toInt()} × ${screen.height.toInt()}, closed and opened', (
      tester,
    ) async {
      showAsPad(tester);
      tester.view.physicalSize = screen * 2;
      final card = padCards(
        screen: screen,
        content: IntroContent(
          detail: padDetail(season: padSeason, notice: '个人观点，仅供参考'),
          related: padRelated,
          episodes: padEpisodes,
        ),
        details: details,
      );
      await tester.pumpWidget(page(card));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(padRelated[0].title), findsOneWidget);
      await tester.tap(find.text(padDetail().title));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('qwnrt?'), findsOneWidget);
    });
  }

  group('the iPhone stays as it was', () {
    testWidgets('IntroTab at the phone size builds the iPhone sections, at the iPad size the pad head', (tester) async {
      Future<void> tab(Size size) async {
        tester.view
          ..physicalSize = size
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          page(
            IntroTab(
              content: IntroContent(detail: padDetail(), related: padRelated),
              details: details,
              onSeek: (_) {},
              onOpenVideo: (_) {},
              onPlayEpisode: (Episode _) {},
              onOpenEpisodes: () {},
              onOpenRelated: (VideoCard _) {},
              onWatchLater: (VideoCard _) {},
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await tab(const Size(440, 956));
      expect(find.byType(UploaderRow), findsOneWidget);
      expect(find.byType(TitleBlock), findsOneWidget);
      expect(
        tester.getRect(find.byType(UploaderRow)).top,
        lessThan(tester.getRect(find.byType(TitleBlock)).top),
        reason: 'the uploader first',
      );
      expect(find.byKey(const ValueKey('related-hairline')), findsNothing);
      expect(tester.widget<UploaderRow>(find.byType(UploaderRow)).metrics, UploaderMetrics.phone);
      expect(tester.widget<TitleBlock>(find.byType(TitleBlock)).metrics.titleText, IntroTheme.titleText);
      final phoneLike = tester.getSize(find.byKey(const ValueKey('action-like')));
      expect(phoneLike.width, closeTo((440 - 24) / 5, 0.01), reason: 'the five cells share the row');

      await tab(const Size(834, 1194));
      expect(
        tester.getRect(find.byType(TitleBlock)).top,
        lessThan(tester.getRect(find.byType(UploaderRow)).top),
        reason: 'the title first',
      );
      expect(find.byType(PadDanmakuCapsule), findsNothing);
      final head = tester.widget<TitleBlock>(find.byType(TitleBlock));
      expect(head.metrics.titleText, PadBodyTheme.titleText);
    });

    test("the iPhone's action metrics are the theme's", () {
      final phone = ActionRowMetrics.phone;
      expect(phone.cell, isNull);
      expect(phone.icon, ActionTheme.iconSize);
      expect(phone.coinDrop, IntroTheme.actionCoinDrop);
      expect(phone.countColor, ActionTheme.count);
      expect(phone.gutter, BiliMetrics.gutter);
    });
  });
}
