import 'dart:typed_data';

import 'package:bili_core/api.dart';
import 'package:bilifast/dynamic/fake_dynamic_api.dart';
import 'package:bilifast/home/home_page.dart';
import 'package:bilifast/home/home_tab_bar.dart';
import 'package:bilifast/home/pad/pad_rail.dart';
import 'package:bilifast/home/tab_bar_icons.dart';
import 'package:bilifast/me/me_page.dart';
import 'package:bilifast/shared/pad_island.dart';
import 'package:bilifast/shared/theme.dart';
import 'package:bilifast/skin/skin.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../dynamic/follow_tab/follow_fixtures.dart';
import '../../video/mixed_lines.dart' show appTheme;
import '../skin_fixtures.dart';

const _pad = Size(1194, 834);

/// A widget's pixels at 2×, as RGBA rows.
typedef _Pixels = ({ByteData bytes, int width, int height});

late SkinPictures _pictures;

void main() {
  setUpAll(() async => _pictures = await SkinPictures.draw());
  tearDownAll(() => _pictures.dispose());

  final taps = <HomeTab>[];
  var avatarTaps = 0;
  setUp(() {
    taps.clear();
    avatarTaps = 0;
  });

  /// The rail alone on [ground], 20 pt from the boundary keyed `shot`, so ink outside the rail's own box shows too.
  Future<void> show(
    WidgetTester tester, {
    HomeTab selected = HomeTab.home,
    Skin? skin,
    int messageBadge = 0,
    int followBadge = 0,
    Color? ground,
  }) async {
    tester.view
      ..physicalSize = const Size(300, 1400)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    if (skin != null) await SkinPictures.load(tester, skin);
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        home: Align(
          alignment: Alignment.topLeft,
          child: RepaintBoundary(
            key: const ValueKey('shot'),
            child: ColoredBox(
              color: ground ?? PadIslandTheme.page,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: PadRail(
                  selected: selected,
                  onTap: taps.add,
                  onAvatar: () => avatarTaps++,
                  skin: skin,
                  messageBadge: messageBadge,
                  followBadge: followBadge,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
  }

  Finder place(HomeTab tab) => find.byKey(ValueKey('home-tab-${tab.name}'));
  Finder count(HomeTab tab) => find.byKey(ValueKey('home-tab-${tab.name}-count'));
  Finder icon(HomeTab tab) => find.descendant(of: place(tab), matching: find.byType(HomeTabIcon));
  final pill = find.byKey(const ValueKey('home-tab-pill'));

  Color? labelColour(WidgetTester tester, HomeTab tab) =>
      tester.widget<Text>(find.descendant(of: place(tab), matching: find.text(tab.label))).style?.color;

  Future<_Pixels> pixels(WidgetTester tester, Finder boundary) async {
    late _Pixels taken;
    await tester.runAsync(() async {
      final image = await tester.renderObject<RenderRepaintBoundary>(boundary).toImage(pixelRatio: 2);
      taken = (bytes: (await image.toByteData())!, width: image.width, height: image.height);
      image.dispose();
    });
    return taken;
  }

  int at(_Pixels pixels, int x, int y) => pixels.bytes.getUint32((y * pixels.width + x) * 4);

  /// The + is a dithered gradient, a shade or two apart from one place to another.
  bool close(int a, int b) {
    for (var shift = 0; shift < 32; shift += 8) {
      if (((a >> shift & 0xFF) - (b >> shift & 0xFF)).abs() > 6) return false;
    }
    return true;
  }

  testWidgets("the avatar over the iPhone's five places in its order, 64 pt wide, their icons 25 pt and the + 40", (
    tester,
  ) async {
    await show(tester);
    final rail = tester.getRect(find.byType(PadRail));
    expect(
      tester.getSize(find.descendant(of: find.byKey(const ValueKey('rail-avatar')), matching: find.byType(ClipOval))),
      const Size(42, 42),
    );
    var top = rail.top + PadRailTheme.avatar + PadRailTheme.avatarGap;
    for (final tab in HomeTab.values) {
      final box = tester.getRect(place(tab));
      expect(box.topLeft, Offset(rail.left, top), reason: tab.label);
      expect(box.width, PadRailTheme.place);
      top = box.bottom + PadRailTheme.placeGap;
      expect(tester.getSize(icon(tab)), Size.square(tab == HomeTab.post ? PadRailTheme.post : PadRailTheme.icon));
      expect(tester.getCenter(icon(tab)).dx, box.center.dx);
      expect(find.text(tab.label), tab == HomeTab.post ? findsNothing : findsOneWidget);
    }
  });

  testWidgets('the chosen place alone sits on the card, pink; each answers a tap, and so does the avatar', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    for (final selected in HomeTab.values.where((tab) => tab != HomeTab.post)) {
      await show(tester, selected: selected);
      expect(tester.getRect(pill), tester.getRect(place(selected)));
      for (final tab in HomeTab.values) {
        final on = tab == selected;
        expect(
          tester.getSemantics(place(tab)),
          isSemantics(label: tab.label, isButton: true, hasTapAction: true, hasSelectedState: true, isSelected: on),
        );
        expect(tester.widget<HomeTabIcon>(icon(tab)).selected, on);
        if (tab != HomeTab.post) {
          expect(labelColour(tester, tab), on ? HomeTabBarTheme.selected : HomeTabBarTheme.label);
        }
      }
    }
    for (final tab in HomeTab.values) {
      await tester.tap(place(tab));
    }
    expect(taps, HomeTab.values);
    final avatar = find.byKey(const ValueKey('rail-avatar'));
    expect(tester.getSemantics(avatar), isSemantics(label: '账号', isButton: true, hasTapAction: true));
    await tester.tap(avatar);
    expect(avatarTaps, 1);
    semantics.dispose();
  });

  testWidgets("消息's and 关注's counts, inside their places even at 99+, none at 0", (tester) async {
    final semantics = tester.ensureSemantics();
    await show(tester);
    expect(find.byType(TabCount), findsNothing);
    await show(tester, messageBadge: 120, followBadge: 3);
    expect(find.descendant(of: count(HomeTab.messages), matching: find.text('99+')), findsOneWidget);
    expect(find.descendant(of: count(HomeTab.follow), matching: find.text('3')), findsOneWidget);
    for (final tab in [HomeTab.messages, HomeTab.follow]) {
      final box = tester.getRect(count(tab));
      expect(tester.getRect(place(tab)).expandToInclude(box), tester.getRect(place(tab)), reason: tab.label);
      expect(box.center.dy, moreOrLessEquals(tester.getRect(icon(tab)).top, epsilon: 0.01));
      expect(box.right, greaterThan(tester.getRect(icon(tab)).right));
    }
    expect(tester.getSemantics(place(HomeTab.messages)), isSemantics(label: '消息', value: '99+'));
    semantics.dispose();
  });

  testWidgets('every icon keeps all its ink: as drawn on its own with room round it, chosen or not', (tester) async {
    for (final selected in HomeTab.values.where((tab) => tab != HomeTab.post)) {
      await show(tester, selected: selected, ground: PadIslandTheme.card);
      final boxes = {for (final tab in HomeTab.values) tab: tester.getRect(icon(tab))};
      final rail = await pixels(tester, find.byKey(const ValueKey('shot')));
      for (final tab in HomeTab.values) {
        final size = boxes[tab]!.width;
        const room = 3.0;
        await tester.pumpWidget(
          Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(
              key: const ValueKey('alone'),
              child: ColoredBox(
                color: PadIslandTheme.card,
                child: Padding(
                  padding: const EdgeInsets.all(room),
                  child: SizedBox.square(
                    dimension: size,
                    child: HomeTabIcon(tab, selected: tab == selected),
                  ),
                ),
              ),
            ),
          ),
        );
        final alone = await pixels(tester, find.byKey(const ValueKey('alone')));
        final ground = at(alone, 0, 0);
        var ink = 0;
        var outside = 0;
        var differ = 0;
        final left = ((boxes[tab]!.left - room) * 2).round();
        final top = ((boxes[tab]!.top - room) * 2).round();
        for (var y = 0; y < alone.height; y++) {
          for (var x = 0; x < alone.width; x++) {
            final pixel = at(alone, x, y);
            if (pixel != ground) {
              ink++;
              // An edge on the box's own may leave a breath of antialiasing past it.
              if (!close(pixel, ground) &&
                  (x < room * 2 || y < room * 2 || x >= (room + size) * 2 || y >= (room + size) * 2)) {
                outside++;
              }
            }
            if (!close(pixel, at(rail, left + x, top + y))) differ++;
          }
        }
        expect(ink, greaterThan(250), reason: '$tab draws');
        expect(outside, 0, reason: '$tab stays in its box');
        expect(differ, 0, reason: '$tab in the rail with $selected chosen');
      }
    }
  });

  group('a 装扮 that dresses the bar', () {
    /// Label colours that read on the day's page and card.
    const colours = SkinColors(tailColor: 0xFF305070, tailColorSelected: 0xFFA01030);

    String picture(WidgetTester tester, HomeTab tab) {
      final box = find.byKey(ValueKey('home-tab-${tab.name}-skin'));
      final image = tester.widget<Image>(find.descendant(of: box, matching: find.byType(Image)).first);
      return (image.image as FileImage).file.path;
    }

    testWidgets("gives its icons and label colours, never the bar's picture", (tester) async {
      await show(
        tester,
        selected: HomeTab.follow,
        skin: _pictures.skin(colors: colours),
      );
      expect(find.byType(HomeTabIcon), findsNothing);
      expect(picture(tester, HomeTab.home), _pictures['tail_icon_0.png'].path);
      expect(picture(tester, HomeTab.follow), _pictures['tail_icon_selected_1.png'].path);
      expect(picture(tester, HomeTab.post), _pictures['pub.png'].path);
      expect(picture(tester, HomeTab.messages), _pictures['tail_icon_3.png'].path);
      expect(picture(tester, HomeTab.mine), _pictures['tail_icon_4.png'].path);
      expect(find.byKey(const ValueKey('home-tab-art')), findsNothing);
      final drawn = [
        for (final image in tester.widgetList<Image>(find.byType(Image)))
          if (image.image case final FileImage file) file.file.path,
      ];
      expect(drawn, isNot(contains(_pictures['tail_bg.png'].path)));
      expect(labelColour(tester, HomeTab.home), const Color(0xFF305070));
      expect(labelColour(tester, HomeTab.follow), const Color(0xFFA01030));
    });

    testWidgets("keeps every icon whole: its box in its place, clear of the chosen card's round corners", (
      tester,
    ) async {
      for (final selected in HomeTab.values.where((tab) => tab != HomeTab.post)) {
        await show(
          tester,
          selected: selected,
          skin: _pictures.skin(colors: colours),
          messageBadge: 120,
        );
        final corners = RRect.fromRectAndRadius(
          tester.getRect(place(selected)),
          const Radius.circular(PadRailTheme.placeRadius),
        );
        for (final tab in HomeTab.values) {
          final skinIcon = tester.getRect(find.byKey(ValueKey('home-tab-${tab.name}-skin')));
          final box = tester.getRect(place(tab));
          expect(box.expandToInclude(skinIcon), box, reason: tab.label);
          if (tab == HomeTab.post) continue;
          expect(skinIcon.bottom, lessThan(tester.getRect(find.text(tab.label)).top), reason: tab.label);
          if (tab != selected) continue;
          for (final corner in [skinIcon.topLeft, skinIcon.topRight, skinIcon.bottomLeft, skinIcon.bottomRight]) {
            expect(corners.contains(corner), isTrue, reason: '${tab.label} $corner');
          }
        }
        final messages = tester.getRect(place(HomeTab.messages));
        expect(messages.expandToInclude(tester.getRect(count(HomeTab.messages))), messages);
      }
    });

    testWidgets("whose label colours were picked for a dark picture keeps the stock ones that read", (tester) async {
      await show(tester, skin: _pictures.skin());
      expect(find.byType(SkinTabIcon), findsNWidgets(4));
      expect(labelColour(tester, HomeTab.mine), HomeTabBarTheme.label);
      expect(labelColour(tester, HomeTab.home), HomeTabBarTheme.selected);
      BiliTheme.dark = true;
      await show(tester, skin: _pictures.skin());
      expect(labelColour(tester, HomeTab.mine), const Color(0xFFFAF0E4));
      expect(labelColour(tester, HomeTab.home), const Color(0xFFFFDA76));
    });

    testWidgets("stays stock when an icon won't decode, or when it doesn't dress the bar", (tester) async {
      for (final skin in [
        _pictures.skin(iconFiles: {3: 'broken.png'}),
        _pictures.skin(icons: 4),
      ]) {
        await show(tester, skin: skin);
        expect(find.byType(HomeTabIcon), findsNWidgets(5));
        expect(find.byType(SkinTabIcon), findsNothing);
      }
    });
  });

  group('in the shell', () {
    Future<void> tapPlace(WidgetTester tester, HomeTab tab) async {
      await tester.tap(place(tab));
      await settle(tester);
    }

    testWidgets("the avatar shows 首页 and asks it for the account's page", (tester) async {
      await showShell(tester, pad: _pad);
      await settle(tester);
      var asked = 0;
      tester.widget<HomePage>(find.byType(HomePage)).avatarTaps!.addListener(() => asked++);
      await tapPlace(tester, HomeTab.mine);
      expect(find.byType(MePage), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('rail-avatar')));
      await tester.pump();
      expect(asked, 1);
      expect(tester.widget<PadRail>(find.byType(PadRail, skipOffstage: false)).selected, HomeTab.home);
      await settle(tester, 20);
    });

    testWidgets('首页 again reloads 推荐; + says 暂未开放 and changes nothing', (tester) async {
      final rig = await showShell(tester, pad: _pad);
      await settle(tester, 40);
      final asked = List.of(rig.http.asked);
      await tapPlace(tester, HomeTab.post);
      expect(find.text('暂未开放'), findsOneWidget);
      expect(tester.widget<PadRail>(find.byType(PadRail)).selected, HomeTab.home);
      expect(rig.http.asked, asked);
      await settle(tester, 60);
      await tapPlace(tester, HomeTab.home);
      await settle(tester, 40);
      expect(rig.http.asked.skip(asked.length).first, 1, reason: 'from the first page');
    });

    testWidgets("关注's faces open over their own place in the sheet, then slide to the screen's edge", (tester) async {
      await showShell(tester, pad: _pad);
      await settle(tester);
      await tapPlace(tester, HomeTab.follow);
      final face = find.byKey(const ValueKey('follow-face-101'));
      final from = tester.getTopLeft(face);
      expect(from.dx, greaterThan(PadRailTheme.width));
      await tester.tap(face);
      await tester.pump();
      await tester.pump(const Duration(microseconds: 1));
      final layer = find.byKey(const ValueKey('face-sheet-faces'));
      final moving = find.descendant(of: layer, matching: find.byKey(const ValueKey('follow-face-101')));
      expect(tester.getTopLeft(moving).dx, moreOrLessEquals(from.dx, epsilon: 1));
      expect(tester.getTopLeft(moving).dy, moreOrLessEquals(from.dy, epsilon: 1));
      await settle(tester, 20);
      expect(tester.getRect(layer).left, 0);
      expect(tester.getRect(layer).width, _pad.width);
      expect(tester.getRect(find.byKey(const ValueKey('face-sheet'))).width, _pad.width);
    });

    testWidgets("关注's faces scrolled to their end open where they were, and close back there", (tester) async {
      const live = [
        DynamicLiveUp(mid: 301, name: '晚星直播', face: '', roomId: 30001),
        DynamicLiveUp(mid: 302, name: '月下直播', face: '', roomId: 30002),
      ];
      final many = [for (var i = 0; i < 24; i++) DynamicUp(mid: 101 + i, name: '测试$i', face: '')];
      await showShell(
        tester,
        pad: _pad,
        api: FakeDynamicApi(posts: posts(3), upList: many, liveUps: live),
      );
      await settle(tester);
      await tapPlace(tester, HomeTab.follow);
      await settle(tester);
      final face = find.byKey(const ValueKey('follow-face-122'));
      await tester.drag(find.byKey(const ValueKey('follow-face-105')), const Offset(-3000, 0));
      await settle(tester, 60);
      final from = tester.getTopLeft(face).dx;
      await tester.tap(face);
      await tester.pump();
      await tester.pump(const Duration(microseconds: 1));
      final layer = find.byKey(const ValueKey('face-sheet-faces'));
      final moving = find.descendant(of: layer, matching: face);
      expect(tester.getTopLeft(moving).dx, moreOrLessEquals(from, epsilon: 1));
      expect(
        tester.getRect(find.descendant(of: layer, matching: find.byType(ClipRect)).first).left,
        moreOrLessEquals(PadRailTheme.width, epsilon: 1),
        reason: 'no face over the rail',
      );

      var at = from;
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        final to = tester.getTopLeft(moving).dx;
        expect((to - at).abs(), lessThan(12), reason: 'frame $i');
        at = to;
      }
      expect(tester.getRect(layer), isA<Rect>().having((rect) => (rect.left, rect.right), 'across', (0, _pad.width)));

      await tester.tap(find.byKey(const ValueKey('face-sheet-close')));
      var frames = 0;
      while (moving.evaluate().isNotEmpty) {
        final to = tester.getTopLeft(moving).dx;
        expect((to - at).abs(), lessThan(12), reason: 'closing frame $frames');
        at = to;
        frames++;
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(frames, greaterThan(5));
      expect(at, moreOrLessEquals(from, epsilon: 1.5));
      expect(tester.getTopLeft(face).dx, from);
    });

    testWidgets("the sheet's corners are painted, never clipped, so a playing video keeps its own view", (
      tester,
    ) async {
      await showShell(tester, pad: _pad);
      await settle(tester);
      final sheet = tester.widget<PadIsland>(
        find.ancestor(of: find.byType(HomePage), matching: find.byType(PadIsland)),
      );
      expect(sheet.overVideo, isTrue);
      expect(sheet.radius, PadIslandTheme.sheetRadius);
    });
  });
}
