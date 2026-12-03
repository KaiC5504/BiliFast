import 'dart:io';

import 'package:bili_core/devlog.dart';
import 'package:bilifast/account/keychain_store.dart';
import 'package:bilifast/app/app_environment.dart';
import 'package:bilifast/app/app_scope.dart';
import 'package:bilifast/dynamic/fake_dynamic_api.dart';
import 'package:bilifast/dynamic/follow_tab/face_sheet.dart';
import 'package:bilifast/dynamic/follow_tab/follow_tab_page.dart';
import 'package:bilifast/home/glass_bar.dart';
import 'package:bilifast/home/home_page.dart';
import 'package:bilifast/home/home_tab_bar.dart';
import 'package:bilifast/home/main_shell.dart';
import 'package:bilifast/home/recent_store.dart';
import 'package:bilifast/home/tab_bar_icons.dart';
import 'package:bilifast/me/fake_me_api.dart';
import 'package:bilifast/me/me_page.dart';
import 'package:bilifast/message/fake_message_api.dart';
import 'package:bilifast/message/message_model.dart';
import 'package:bilifast/message/message_page.dart';
import 'package:bilifast/search/fake_search_api.dart';
import 'package:bilifast/shared/theme.dart';
import 'package:bilifast/skin/skin.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app/fake_keychain.dart';
import '../dynamic/follow_tab/follow_fixtures.dart' show BadgeServices, RecordingFollowBadge, faces, posts;
import '../me/me_page_support.dart' show FixedSkinModel;
import '../playback/fakes.dart';
import '../support/look_alike.dart';
import '../support/stand_in_fonts.dart';
import '../video/mixed_lines.dart' show appTheme;
import 'fake_login_gate.dart';
import 'feed_fakes.dart';
import 'skin_fixtures.dart';

const _screen = ValueKey('screen');

/// A place's width in the capsule on a 440 pt screen.
const _place = (440 - 2 * GlassBarTheme.side) / 5;

/// The capsule's top over a 34 pt home indicator: 21 pt up, 62 pt tall.
const _capsuleTop = 956 - 21 - GlassBarTheme.height;

/// The row's 49 pt box, 78 pt over the screen's bottom.
const _rowTop = _capsuleTop + GlassBarTheme.rowTop;

late SkinPictures _pictures;

void main() {
  setUpAll(() async => _pictures = await SkinPictures.draw());
  tearDownAll(() => _pictures.dispose());

  late FeedHttp http;
  late AppServices services;
  late RecordingFollowBadge badge;
  late _Messages messages;

  setUp(() {
    http = FeedHttp()..pages[1] = [for (var i = 0; i < 20; i++) feedItem('BV1g$i')];
  });

  /// The shell at [size] (440×956 unless given) under a 62 pt status bar and a [safeBottom] home indicator, 液态玻璃底栏
  /// set to [glass]; [phone] makes it KaiC's iPhone at 3× under the system font, [dark] at night. [skin] is the
  /// equipped 装扮, its pictures decoded first; its model is returned.
  Future<FixedSkinModel?> show(
    WidgetTester tester, {
    bool glass = true,
    bool phone = false,
    bool dark = false,
    Size size = const Size(440, 956),
    double safeBottom = 34,
    Skin? skin,
  }) async {
    await tester.pumpWidget(const SizedBox.shrink());
    if (phone) {
      final saved = BiliFonts.family;
      addTearDown(() => BiliFonts.family = saved);
      await tester.runAsync(loadSystemFontStandIns);
      showAsPhone(tester, dark: dark);
    } else {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1
        ..padding = FakeViewPadding(top: 62, bottom: safeBottom)
        ..viewPadding = FakeViewPadding(top: 62, bottom: safeBottom);
      addTearDown(tester.view.reset);
    }
    final logger = Logger(session: 'test');
    final environment = await AppEnvironment.load(
      keychain: FakeKeychain(const StoredCookies(Canned.cookies)),
      http: http,
      logger: logger,
    );
    await environment.refreshAccount();
    final playback = AppPlayback(() => throw StateError('no playback here'));
    addTearDown(playback.dispose);
    badge = RecordingFollowBadge(environment);
    addTearDown(badge.dispose);
    messages = _Messages(environment);
    services = BadgeServices(
      badge: badge,
      environment: environment,
      playback: playback,
      recents: await RecentStore.load(null, logger: logger),
      searchApi: FakeSearchApi(defaultWord: '崩铁新版本即将上线'),
      meApi: FakeMeApi.demo(),
      dynamicApi: FakeDynamicApi(posts: posts(3, mid: 101), upList: faces),
      loginGate: FakeLoginGate(),
      messageApi: FakeMessageApi(),
      messages: messages,
    );
    await services.interfacePrefs.setGlassBar(glass);
    if (skin != null) await SkinPictures.load(tester, skin);
    final skins = skin == null ? null : FixedSkinModel(skin, environment: environment);
    if (skins != null) addTearDown(skins.dispose);
    if (phone) BiliFonts.family = BiliFonts.system;
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        builder: (context, child) => RepaintBoundary(
          key: _screen,
          child: AppScope(services: services, child: child!),
        ),
        home: MainShell(skin: skins),
      ),
    );
    return skins;
  }

  /// Lets requests answer and frames run without waiting on the loading cards' endless sweep.
  Future<void> settle(WidgetTester tester, [int frames = 10]) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Finder slot(HomeTab tab) => find.byKey(ValueKey('home-tab-${tab.name}'));
  Finder capsule() => find.byKey(const ValueKey('glass-bar-plain'));
  Finder pill() => find.byKey(const ValueKey('home-tab-pill'));
  Finder count(HomeTab tab) => find.byKey(ValueKey('home-tab-${tab.name}-count'));

  Future<void> tapTab(WidgetTester tester, HomeTab tab) async {
    await tester.tap(slot(tab));
    await tester.pump();
  }

  Offset glyph(WidgetTester tester, HomeTab tab) =>
      tester.getCenter(find.descendant(of: slot(tab), matching: find.byType(HomeTabIcon)));

  Color? labelColour(WidgetTester tester, HomeTab tab) =>
      tester.widget<Text>(find.descendant(of: slot(tab), matching: find.text(tab.label))).style?.color;

  bool plain(WidgetTester tester) => tester.widget<GlassBarSurface>(find.byType(GlassBarSurface)).plain;

  MediaQueryData pageMedia(WidgetTester tester, Type page) =>
      MediaQuery.of(tester.element(find.byType(page, skipOffstage: false)));

  /// The place's box in the capsule over a 34 pt home indicator.
  Rect placeRect(int index) => Rect.fromLTWH(GlassBarTheme.side + _place * index, _capsuleTop, _place, 62);

  void expectSelected(WidgetTester tester, HomeTab selected) {
    for (final tab in HomeTab.values) {
      final on = tab == selected;
      expect(
        tester.getSemantics(slot(tab)),
        isSemantics(label: tab.label, isButton: true, hasTapAction: true, hasSelectedState: true, isSelected: on),
        reason: tab.label,
      );
      final icon = find.descendant(of: slot(tab), matching: find.byType(HomeTabIcon));
      expect(tester.widget<HomeTabIcon>(icon).selected, on, reason: tab.label);
      if (tab == HomeTab.post) continue;
      expect(labelColour(tester, tab), on ? HomeTabBarTheme.selected : HomeTabBarTheme.label, reason: tab.label);
    }
    expect(pill(), findsOneWidget);
    expect(find.descendant(of: slot(selected), matching: pill()), findsOneWidget);
  }

  for (final (safe, lift) in [(34.0, 21.0), (0.0, 8.0)]) {
    testWidgets(
      'over a ${safe.round()} pt home indicator the capsule is 62 pt tall, 21 pt from the sides and ${lift.round()} pt '
      'off the bottom; its surface 12 pt bigger all round',
      (tester) async {
        await show(tester, safeBottom: safe);
        await settle(tester);
        final rect = Rect.fromLTRB(21, 956 - lift - 62, 419, 956 - lift);
        expect(tester.getRect(capsule()), rect);
        expect(tester.getRect(find.byType(GlassBarSurface)), rect.inflate(GlassBarTheme.room));
        expect(tester.getRect(slot(HomeTab.home)).top, rect.top);
        expect(tester.getRect(slot(HomeTab.mine)).bottomRight, offsetMoreOrLessEquals(rect.bottomRight));
        final shape = tester.widget<DecoratedBox>(capsule()).decoration as ShapeDecoration;
        expect(shape.color, GlassBarTheme.plainFill);
        expect(
          shape.shape,
          StadiumBorder(
            side: BorderSide(color: GlassBarTheme.plainRim, width: GlassBarTheme.plainRimWidth),
          ),
        );
        expect(
          find.descendant(of: find.byType(HomeTabBar), matching: find.byType(DecoratedBox)).evaluate().where((box) {
            final decoration = (box.widget as DecoratedBox).decoration;
            return decoration is BoxDecoration && (decoration.color != null || decoration.border != null);
          }),
          isEmpty,
          reason: 'no fill and no hairline',
        );
      },
    );
  }

  testWidgets("the five places share the capsule's width, centred from 60.8 pt 79.6 apart, the stock row's 49 pt box "
      '78 pt over the bottom; glyphs and labels as the stock bar draws them', (tester) async {
    await show(tester, glass: false);
    await settle(tester);
    final stock = {
      for (final tab in HomeTab.values)
        tab: (
          tester.getSize(find.descendant(of: slot(tab), matching: find.byType(HomeTabIcon))),
          tab == HomeTab.post ? null : tester.widget<Text>(find.text(tab.label)).style,
        ),
    };
    expect(tester.getRect(slot(HomeTab.home)).top, 956 - 83.0, reason: "the stock row's top");

    await show(tester);
    await settle(tester);
    for (final (i, tab) in HomeTab.values.indexed) {
      final centre = 60.8 + 79.6 * i;
      expect(tester.getRect(slot(tab)), rectMoreOrLessEquals(placeRect(i)), reason: tab.label);
      final icon = glyph(tester, tab);
      expect(icon.dx, moreOrLessEquals(centre, epsilon: 0.01), reason: tab.label);
      expect(
        icon.dy,
        moreOrLessEquals(
          _rowTop + (tab == HomeTab.post ? HomeTabBarTheme.postCentre : HomeTabBarTheme.iconCentre),
          epsilon: 0.01,
        ),
        reason: tab.label,
      );
      expect(
        tester.getSize(find.descendant(of: slot(tab), matching: find.byType(HomeTabIcon))),
        stock[tab]!.$1,
        reason: tab.label,
      );
      if (tab == HomeTab.post) {
        expect(find.text(tab.label), findsNothing, reason: 'the + has no label');
        continue;
      }
      final label = tester.getRect(find.text(tab.label));
      expect(label.center.dx, moreOrLessEquals(centre, epsilon: 0.01), reason: tab.label);
      expect(label.top, moreOrLessEquals(_rowTop + HomeTabBarTheme.labelTop, epsilon: 0.01), reason: tab.label);
      expect(tester.widget<Text>(find.text(tab.label)).style, stock[tab]!.$2, reason: tab.label);
    }
    expect(_rowTop, 956 - 78.0);
  });

  testWidgets('every place does what it does on the stock bar: 首页 again reloads 推荐, + says 暂未开放, the others '
      'switch; the whole capsule takes the taps, and beside it the page does', (tester) async {
    await show(tester);
    await settle(tester, 40);
    expectSelected(tester, HomeTab.home);
    final asked = List.of(http.asked);

    await tapTab(tester, HomeTab.home);
    await settle(tester, 20);
    expect(http.asked, [...asked, 1], reason: '首页 on 首页 refreshes 推荐');
    await settle(tester, 40);

    await tapTab(tester, HomeTab.post);
    expect(find.text('暂未开放'), findsOneWidget);
    await settle(tester, 60);
    expectSelected(tester, HomeTab.home);

    for (final (tab, page) in [
      (HomeTab.follow, FollowTabPage),
      (HomeTab.messages, MessagePage),
      (HomeTab.mine, MePage),
    ]) {
      await tapTab(tester, tab);
      await settle(tester);
      expectSelected(tester, tab);
      expect(find.byType(page), findsOneWidget, reason: tab.label);
      expect(find.byType(HomePage), findsNothing, reason: 'offstage');
    }
    expect(tester.widget<MePage>(find.byType(MePage)).active, isTrue);
    expect(messages.refreshes, 1);

    await tapTab(tester, HomeTab.messages);
    await settle(tester);
    final refreshes = messages.refreshes;
    await tapTab(tester, HomeTab.messages);
    await settle(tester);
    expect(messages.refreshes, refreshes + 1, reason: '消息 again reloads it');

    for (final (i, tab) in [(1, HomeTab.follow), (4, HomeTab.mine)]) {
      final place = placeRect(i);
      await tester.tapAt(Offset(place.center.dx, place.top + 1));
      await settle(tester);
      expectSelected(tester, tab);
      await tester.tapAt(Offset(place.center.dx, place.bottom - 1));
      await settle(tester);
      expectSelected(tester, tab);
    }
    final places = {for (final tab in HomeTab.values) tester.renderObject(slot(tab))};
    for (final at in [
      const Offset(10, _capsuleTop + 31),
      const Offset(430, _capsuleTop + 31),
      const Offset(220, _capsuleTop - 1),
      const Offset(220, 956 - 10),
    ]) {
      final path = tester.hitTestOnBinding(at).path;
      expect(path.where((entry) => places.contains(entry.target)), isEmpty, reason: '$at is the page\'s');
    }
    expect(http.asked, [...asked, 1]);
  });

  testWidgets("消息's and 关注's counts sit off their glyphs exactly as on the stock bar", (tester) async {
    Future<Map<HomeTab, (Offset, Size)>> measure() async {
      badge.show(3);
      messages.setBadge(120);
      await tester.pump();
      return {
        for (final tab in [HomeTab.follow, HomeTab.messages])
          tab: (tester.getCenter(count(tab)) - glyph(tester, tab), tester.getSize(count(tab))),
      };
    }

    await show(tester, glass: false);
    await settle(tester);
    final stock = await measure();
    await show(tester);
    await settle(tester);
    final glass = await measure();
    for (final tab in [HomeTab.follow, HomeTab.messages]) {
      expect(glass[tab]!.$1, offsetMoreOrLessEquals(stock[tab]!.$1), reason: tab.label);
      expect(glass[tab]!.$2, stock[tab]!.$2, reason: tab.label);
    }
    expect(
      stock[HomeTab.messages]!.$1,
      offsetMoreOrLessEquals(
        const Offset(MessageTabTheme.countRight, MessageTabTheme.countStockTop - HomeTabBarTheme.iconCentre),
      ),
    );
    expect(find.descendant(of: count(HomeTab.messages), matching: find.text('99+')), findsOneWidget);
    expect(find.descendant(of: count(HomeTab.follow), matching: find.text('3')), findsOneWidget);
    expect(tester.getSemantics(slot(HomeTab.messages)), isSemantics(label: '消息', value: '99+', isButton: true));

    messages.setBadge(0);
    await tester.pump();
    expect(count(HomeTab.messages), findsNothing);
  });

  testWidgets('a pill 4 pt inside the capsule and its place, under the glyph and label, behind the selected place '
      'only; it moves with the selection and never to 发布', (tester) async {
    await show(tester);
    await settle(tester);
    expect(pill(), findsOneWidget);
    expect(tester.getRect(pill()), rectMoreOrLessEquals(placeRect(0).deflate(GlassBarTheme.pillInset)));
    final decoration = tester.widget<DecoratedBox>(pill()).decoration as ShapeDecoration;
    expect(decoration.color, GlassBarTheme.pill);
    expect(decoration.shape, const StadiumBorder());
    final painted = find
        .descendant(
          of: slot(HomeTab.home),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget.key == const ValueKey('home-tab-pill') ||
                widget is HomeTabIcon ||
                (widget is Text && widget.data == HomeTab.home.label),
          ),
        )
        .evaluate()
        .map((element) => element.widget.runtimeType);
    expect(painted, [DecoratedBox, HomeTabIcon, Text], reason: 'painted first, under the glyph and the label');

    for (final (i, tab) in [(4, HomeTab.mine), (1, HomeTab.follow), (3, HomeTab.messages)]) {
      await tapTab(tester, tab);
      await settle(tester);
      expect(pill(), findsOneWidget, reason: tab.label);
      expect(
        find.descendant(of: slot(tab), matching: pill()),
        findsOneWidget,
        reason: tab.label,
      );
      expect(tester.getRect(pill()), rectMoreOrLessEquals(placeRect(i).deflate(GlassBarTheme.pillInset)));
    }

    await tapTab(tester, HomeTab.post);
    await settle(tester, 60);
    expect(find.descendant(of: slot(HomeTab.post), matching: pill()), findsNothing);
    expect(find.descendant(of: slot(HomeTab.messages), matching: pill()), findsOneWidget);
  });

  testWidgets("a dressing 装扮 leaves the glass bar stock (its icons, label colours and counts' place) while the pages "
      'keep theirs', (tester) async {
    final skin = _pictures.skin();
    final skins = await show(tester, skin: skin);
    await settle(tester);
    expect(HomeTabBar.dresses(skin), isTrue);
    expect(find.byKey(const ValueKey('home-tab-art')), findsNothing);
    expect(find.byType(HomeTabIcon), findsNWidgets(HomeTab.values.length));
    expect(find.byType(SkinTabIcon), findsNothing);
    expect(find.descendant(of: find.byType(HomeTabBar), matching: find.byType(SkinPicture)), findsNothing);
    expect(find.byKey(const ValueKey('home-tab-home-rise')), findsNothing);
    expect(tester.getRect(find.byType(HomeTabBar)).top, _capsuleTop, reason: 'nothing rises over the capsule');
    expect(capsule(), findsOneWidget);
    for (final tab in HomeTab.values.where((tab) => tab != HomeTab.post)) {
      expect(labelColour(tester, tab), tab == HomeTab.home ? HomeTabBarTheme.selected : HomeTabBarTheme.label);
    }
    badge.show(3);
    await tester.pump();
    expect(
      tester.getCenter(count(HomeTab.follow)) - glyph(tester, HomeTab.follow),
      offsetMoreOrLessEquals(
        const Offset(MessageTabTheme.countRight, MessageTabTheme.countStockTop - HomeTabBarTheme.iconCentre),
      ),
    );

    expect(tester.widget<HomePage>(find.byType(HomePage)).skin, same(skin));
    expect(tester.widget<FollowTabPage>(find.byType(FollowTabPage, skipOffstage: false)).skin, same(skin));
    expect(tester.widget<MessagePage>(find.byType(MessagePage, skipOffstage: false)).skin, same(skin));
    expect(tester.widget<MePage>(find.byType(MePage, skipOffstage: false)).skin, same(skins));
    expect(find.byKey(const ValueKey('home-head-art')), findsOneWidget, reason: "首页's header stays dressed");
    expect(pageMedia(tester, HomePage).padding.bottom, GlassBarTheme.extent(34));
  });

  testWidgets('turned off while running, a dressing 装扮 has its bar and layout back at once; on again, the glass; '
      'the pages and the layers over the bar keep their state', (tester) async {
    await show(tester, skin: _pictures.skin());
    await settle(tester);
    final home = tester.state(find.byType(HomePage));
    final me = tester.state(find.byType(MePage, skipOffstage: false));
    final sheet = tester.state(find.byType(FaceSheetLayer));

    await services.interfacePrefs.setGlassBar(false);
    await tester.pump();
    expect(find.byType(GlassBarSurface), findsNothing);
    expect(pill(), findsNothing);
    expect(find.byKey(const ValueKey('home-tab-art')), findsOneWidget);
    expect(find.byType(SkinTabIcon), findsNWidgets(4));
    expect(
      tester.getRect(find.byType(HomeTabBar)),
      const Rect.fromLTRB(0, 873 - HomeTabBarTheme.skinIconOverhang, 440, 956),
    );
    expect(tester.getRect(slot(HomeTab.home)), const Rect.fromLTWH(0, 873, 88, HomeTabBarTheme.height));
    expect(tester.getRect(find.byKey(const ValueKey('feed'))).bottom, 956);
    expect(pageMedia(tester, HomePage).padding.bottom, HomeTabBarTheme.height + 34);

    await services.interfacePrefs.setGlassBar(true);
    await tester.pump();
    expect(capsule(), findsOneWidget);
    expect(find.byKey(const ValueKey('home-tab-art')), findsNothing);
    expect(tester.getRect(slot(HomeTab.home)), rectMoreOrLessEquals(placeRect(0)));
    expect(tester.state(find.byType(HomePage)), same(home));
    expect(tester.state(find.byType(MePage, skipOffstage: false)), same(me));
    expect(tester.state(find.byType(FaceSheetLayer)), same(sheet));
  });

  testWidgets('turned on while running over the stock bar, the glass at once; off again, the stock layout exactly', (
    tester,
  ) async {
    await show(tester, glass: false);
    await settle(tester);
    final stockFeed = tester.getRect(find.byKey(const ValueKey('feed')));
    final stockBar = tester.getRect(find.byType(HomeTabBar));
    expect(stockFeed.bottom, 873);
    expect(find.byType(GlassBarSurface), findsNothing);

    await services.interfacePrefs.setGlassBar(true);
    await tester.pump();
    expect(capsule(), findsOneWidget);
    expect(tester.getRect(slot(HomeTab.home)), rectMoreOrLessEquals(placeRect(0)));
    expect(tester.getRect(find.byKey(const ValueKey('feed'))).bottom, 956);
    expect(pageMedia(tester, HomePage).padding.bottom, GlassBarTheme.extent(34));

    await services.interfacePrefs.setGlassBar(false);
    await tester.pump();
    expect(find.byType(GlassBarSurface), findsNothing);
    expect(tester.getRect(find.byKey(const ValueKey('feed'))), stockFeed);
    expect(tester.getRect(find.byType(HomeTabBar)), stockBar);
    expect(pageMedia(tester, HomePage).padding.bottom, 0);
  });

  for (final (safe, extent) in [(34.0, 83.0), (0.0, 70.0)]) {
    testWidgets('over a ${safe.round()} pt home indicator the pages run to the bottom inset ${extent.round()} pt, so '
        "推荐's end comes above the capsule and scrolls on behind it", (tester) async {
      /// The lowest card's bottom with 推荐 scrolled to its end.
      Future<double> end() async {
        final scroll = tester
            .state<ScrollableState>(
              find.descendant(of: find.byKey(const ValueKey('feed')), matching: find.byType(Scrollable)).first,
            )
            .position;
        for (var i = 0; i < 2; i++) {
          scroll.jumpTo(scroll.maxScrollExtent);
          await settle(tester);
        }
        return find
            .byWidgetPredicate((widget) => '${widget.key}'.startsWith("[<'feed-card-"))
            .evaluate()
            .map((card) => tester.getRect(find.byWidget(card.widget)).bottom)
            .reduce((a, b) => a > b ? a : b);
      }

      await show(tester, glass: false, safeBottom: safe);
      await settle(tester);
      final stockEnd = await end();

      await show(tester, safeBottom: safe);
      await settle(tester);
      expect(tester.getRect(find.byType(HomePage)).bottom, 956);
      expect(tester.getRect(find.byKey(const ValueKey('feed'))).bottom, 956);
      for (final page in [HomePage, FollowTabPage, MessagePage, MePage]) {
        expect(pageMedia(tester, page).padding.bottom, extent, reason: '$page');
        expect(pageMedia(tester, page).viewPadding.bottom, extent, reason: '$page');
      }
      final capsuleTop = tester.getRect(capsule()).top;
      expect(capsuleTop, 956 - extent);
      final glassEnd = await end();
      expect(glassEnd, lessThanOrEqualTo(capsuleTop));
      expect(
        capsuleTop - glassEnd,
        moreOrLessEquals(956 - HomeTabBarTheme.height - safe - stockEnd),
        reason: 'as far over the capsule as the stock bar\'s list ends over its row',
      );
    });
  }

  testWidgets('the iPad keeps its stock bar and layout with the switch on', (tester) async {
    const pad = Size(834, 1194);
    await show(tester, glass: false, size: pad);
    await settle(tester);
    final bar = tester.getRect(find.byType(HomeTabBar));
    final home = tester.getRect(find.byType(HomePage));

    await show(tester, size: pad);
    await settle(tester);
    expect(services.interfacePrefs.glassBar, isTrue);
    expect(find.byType(GlassBarSurface), findsNothing);
    expect(pill(), findsNothing);
    expect(tester.widget<HomeTabBar>(find.byType(HomeTabBar)).glass, isFalse);
    expect(tester.getRect(find.byType(HomeTabBar)), bar);
    expect(tester.getRect(find.byType(HomePage)), home);
    expect(pageMedia(tester, HomePage).padding.bottom, 0);
  });

  testWidgets(
    "the surface is plain while 关注's face sheet is up and through its 220 ms close, until its frost is gone",
    (tester) async {
      await show(tester);
      await settle(tester);
      await tapTab(tester, HomeTab.follow);
      await settle(tester);
      expect(plain(tester), isFalse);
      final frost = find.byKey(const ValueKey('face-sheet-frost'));

      await tester.tap(find.byKey(const ValueKey('follow-face-101')));
      await tester.pump();
      expect(plain(tester), isTrue, reason: 'from the frame its frost starts');
      await settle(tester, 12);
      expect(plain(tester), isTrue);

      await tester.tap(find.byKey(const ValueKey('face-sheet-close')));
      await tester.pump();
      expect(plain(tester), isTrue, reason: 'closed, but the frost is still fading');
      await tester.pump(DynamicFeedTheme.sheetOut - const Duration(milliseconds: 20));
      expect(frost, findsOneWidget);
      expect(plain(tester), isTrue);
      await tester.pump(const Duration(milliseconds: 20));
      expect(plain(tester), isTrue, reason: 'the frost, faded out, is let go in the next frame');
      await tester.pump(const Duration(milliseconds: 16));
      expect(frost, findsNothing);
      expect(plain(tester), isFalse, reason: 'in the same frame');

      await tester.tap(find.byKey(const ValueKey('follow-face-101')));
      await settle(tester, 12);
      messages.requestShow();
      await tester.pump();
      expect(find.byType(MessagePage), findsOneWidget);
      expect(plain(tester), isTrue, reason: 'a tapped 私信 notification closes it the same way');
      await settle(tester, 6);
      expect(frost, findsNothing);
      expect(plain(tester), isFalse);
    },
  );

  testWidgets('under Reduce Motion the face sheet closes at once, and the surface is the glass again in that frame', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await show(tester);
    await settle(tester);
    await tester.tap(slot(HomeTab.follow));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('follow-face-101')));
    await tester.pump();
    expect(plain(tester), isTrue);

    await tester.tap(find.byKey(const ValueKey('face-sheet-close')));
    await tester.pump();
    expect(find.byKey(const ValueKey('face-sheet-frost')), findsNothing);
    expect(plain(tester), isFalse);
  });

  testWidgets('beside, above and below the capsule the tap reaches 推荐, not only misses the bar', (tester) async {
    await show(tester);
    await settle(tester, 40);
    final feed = tester.renderObject(find.byKey(const ValueKey('feed')));
    for (final at in [
      const Offset(10, _capsuleTop + 31),
      const Offset(430, _capsuleTop + 31),
      const Offset(220, _capsuleTop - 1),
      const Offset(220, 956 - 10),
      // Inside the capsule's box, past its round ends.
      const Offset(24, _capsuleTop + 3),
      const Offset(416, _capsuleTop + 59),
    ]) {
      expect(tester.hitTestOnBinding(at).path.any((entry) => entry.target == feed), isTrue, reason: "$at is the page's");
    }
  });

  group('the surface', () {
    final ios = TargetPlatformVariant.only(TargetPlatform.iOS);
    final native = find.byKey(const ValueKey('glass-bar-native'));

    Widget host({bool plain = false}) => Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: SizedBox(width: 422, height: 86, child: GlassBarSurface(plain: plain)),
      ),
    );

    testWidgets('off iOS is the plain capsule, 12 pt inside its box, taking no touches', (tester) async {
      await tester.pumpWidget(host());
      expect(find.byType(UiKitView), findsNothing);
      expect(tester.getRect(capsule()), tester.getRect(find.byType(GlassBarSurface)).deflate(GlassBarTheme.room));
      expect(find.ancestor(of: capsule(), matching: find.byType(IgnorePointer)), findsWidgets);
    });

    group('on iOS', () {
      late List<MethodCall> views;

      setUp(() {
        views = [];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform_views,
          (call) async {
            views.add(call);
            return null;
          },
        );
      });
      tearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform_views,
          null,
        ),
      );

      Iterable<MethodCall> calls(String method) => views.where((call) => call.method == method);

      testWidgets("is the system's glass in a native view over its whole box, with the room round the capsule, "
          'letting touches through', (tester) async {
        await tester.pumpWidget(host());
        expect(capsule(), findsOneWidget, reason: 'the plain capsule stands in until iOS has made the view');
        await tester.pump();
        await tester.pump();
        final view = tester.widget<UiKitView>(native);
        expect(view.viewType, 'bilifast/glass_bar');
        expect(view.creationParams, {'inset': GlassBarTheme.room});
        expect(view.creationParamsCodec, isA<StandardMessageCodec>());
        expect(view.hitTestBehavior, PlatformViewHitTestBehavior.transparent);
        expect(find.ancestor(of: native, matching: find.byType(IgnorePointer)), findsWidgets);
        expect(tester.getRect(native), tester.getRect(find.byType(GlassBarSurface)));
        expect(capsule(), findsNothing);
        final create = calls('create').single.arguments as Map<Object?, Object?>;
        expect(create['viewType'], GlassBar.viewType);
        expect(const StandardMessageCodec().decodeMessage(ByteData.sublistView(create['params']! as Uint8List)), {
          'inset': GlassBarTheme.room,
        });
      }, variant: ios);

      testWidgets('plain, the capsule shows over a view kept out of the frame, which comes back without being made '
          'again', (tester) async {
        await tester.pumpWidget(host());
        await tester.pump();
        await tester.pump();
        await tester.pumpWidget(host(plain: true));
        expect(capsule(), findsOneWidget);
        expect(native, findsNothing);
        expect(find.byKey(const ValueKey('glass-bar-native'), skipOffstage: false), findsOneWidget);

        await tester.pumpWidget(host());
        expect(capsule(), findsNothing);
        expect(native, findsOneWidget);
        expect(calls('create'), hasLength(1));
        expect(calls('dispose'), isEmpty);
      }, variant: ios);
    });
  });

  for (final dark in [false, true]) {
    testWidgets("on KaiC's iPhone ${dark ? 'at night' : 'by day'}, the capsule, its rim and the pill in their tokens", (
      tester,
    ) async {
      await show(tester, phone: true, dark: dark);
      await settle(tester, 40);
      messages.setBadge(3);
      await tester.pump();
      expect(tester.getRect(capsule()), const Rect.fromLTRB(21, _capsuleTop, 419, 956 - 21.0));
      final shape = tester.widget<DecoratedBox>(capsule()).decoration as ShapeDecoration;
      expect(shape.color, dark ? const Color(0xF217181A) : const Color(0xF2FFFFFF));
      expect((shape.shape as StadiumBorder).side.color, BiliColors.divider);
      final fill = (tester.widget<DecoratedBox>(pill()).decoration as ShapeDecoration).color;
      expect(fill, dark ? const Color(0x1FFFFFFF) : const Color(0x14000000));
      expect(labelColour(tester, HomeTab.mine), dark ? const Color(0xFFA2A7AE) : const Color(0xFF61666D));

      final shots = Platform.environment['BILIFAST_SHOTS'];
      if (shots != null) await saveShot(tester, find.byKey(_screen), '$shots/glass-bar-${dark ? 'dark' : 'light'}.png');
    });
  }
}

/// 消息's model with its badge set by the test, counting the page's reloads; it asks Bilibili nothing.
class _Messages extends MessageModel {
  _Messages(AppEnvironment environment) : super(api: FakeMessageApi(), environment: environment);

  int refreshes = 0;
  int _badge = 0;

  void setBadge(int badge) {
    _badge = badge;
    notifyListeners();
  }

  @override
  int get badge => _badge;

  @override
  void start() {}

  @override
  Future<bool> refresh() async {
    refreshes++;
    return true;
  }
}
