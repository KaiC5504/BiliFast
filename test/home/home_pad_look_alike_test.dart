import 'dart:io';

import 'package:bilifast/dynamic/follow_tab/follow_tab_page.dart';
import 'package:bilifast/home/home_page.dart';
import 'package:bilifast/home/home_tab_bar.dart';
import 'package:bilifast/home/pad/pad_rail.dart';
import 'package:bilifast/me/me_page.dart';
import 'package:bilifast/message/fake_message_api.dart';
import 'package:bilifast/message/message_page.dart';
import 'package:bilifast/shared/pad_island.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../dynamic/follow_tab/follow_fixtures.dart';
import '../support/look_alike.dart';
import 'skin_fixtures.dart';

const _upright = Size(834, 1194);
const _sideways = Size(1194, 834);

/// The mini, the 11" and the 13", both ways.
const _sizes = [Size(744, 1133), Size(1133, 744), _upright, _sideways, Size(1032, 1376), Size(1376, 1032)];

const _pages = {
  HomeTab.home: HomePage,
  HomeTab.follow: FollowTabPage,
  HomeTab.messages: MessagePage,
  HomeTab.mine: MePage,
};

/// The iPad's whole shell: the rail and the sheet beside it. With BILIFAST_SHOTS naming a folder outside the repo, the
/// 2× shots are saved there.
void main() {
  late SkinPictures pictures;
  setUpAll(() async => pictures = await SkinPictures.draw());
  tearDownAll(() => pictures.dispose());

  final shots = Platform.environment['BILIFAST_SHOTS'];

  Future<void> tapPlace(WidgetTester tester, HomeTab tab) async {
    await tester.tap(find.byKey(ValueKey('home-tab-${tab.name}')));
    await settle(tester, 20);
  }

  Rect sheetOf(Size size) => Rect.fromLTRB(84, 32, size.width - 12, size.height - 12);

  for (final size in _sizes) {
    for (final dark in [false, true]) {
      final name = '${size.width.round()}x${size.height.round()}-${dark ? 'night' : 'day'}';
      testWidgets('$name: the rail at the left, each place filling one sheet, nothing overflowing', (tester) async {
        final rig = await showShell(tester, pad: size, dark: dark, messageApi: FakeMessageApi());
        rig.badge.show(3);
        await tester.runAsync(loadIconFonts);
        await settle(tester, 40);
        expect(find.byType(HomeTabBar), findsNothing);
        expect(tester.getRect(find.byType(PadIsland).first), sheetOf(size));
        final rail = tester.getRect(find.byType(PadRail));
        expect(rail.topLeft, const Offset(10, 40));
        expect(rail.right, lessThan(sheetOf(size).left));
        expect(rail.bottom, lessThan(size.height - 20));
        for (final MapEntry(key: tab, value: page) in _pages.entries) {
          await tapPlace(tester, tab);
          expect(tester.takeException(), isNull, reason: '${tab.label} at $name');
          expect(tester.getRect(find.byType(page)), sheetOf(size), reason: tab.label);
          final media = MediaQuery.of(tester.element(find.byType(page)));
          expect(media.size, sheetOf(size).size);
          expect((media.padding, media.viewPadding), (EdgeInsets.zero, EdgeInsets.zero));
          expect(tester.getRect(find.byType(PadRail)), rail, reason: 'the rail stays put');
          if (shots != null) {
            await saveShot(tester, find.byKey(shellScreen), '$shots/shell-${tab.name}-$name.png', pixelRatio: 2);
          }
        }
      });
    }
  }

  for (final size in [const Size(744, 1133), _upright, _sideways]) {
    testWidgets("${size.width.round()} pt wide: every glyph and word at a page's top is whole inside the sheet", (
      tester,
    ) async {
      await showShell(tester, pad: size, messageApi: FakeMessageApi());
      await settle(tester, 20);
      final sheet = sheetOf(size);
      final shape = RRect.fromRectAndRadius(sheet, const Radius.circular(20));
      for (final tab in [HomeTab.follow, HomeTab.messages, HomeTab.mine]) {
        await tapPlace(tester, tab);
        await drawAssets(tester);
        final drawn = find.descendant(
          of: find.byType(_pages[tab]!),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Text ||
                widget is Image && widget.width != double.infinity ||
                widget is CustomPaint && (widget.painter ?? widget.foregroundPainter) != null,
          ),
        );
        var checked = 0;
        for (final element in drawn.evaluate()) {
          final box = element.renderObject! as RenderBox;
          final rect = box.localToGlobal(Offset.zero) & box.size;
          if (rect.isEmpty || rect.height > 60 || rect.width > 200 || rect.top > sheet.top + 60) continue;
          checked++;
          for (final corner in [rect.topLeft, rect.topRight, rect.bottomLeft, rect.bottomRight]) {
            expect(shape.contains(corner), isTrue, reason: '${tab.label}: ${element.widget} at $rect');
          }
        }
        expect(checked, greaterThan(1), reason: tab.label);
      }
    });
  }

  testWidgets('turning the iPad keeps the place and its page, the sheet taking the new size', (tester) async {
    await showShell(tester, pad: _sideways, messageApi: FakeMessageApi());
    await settle(tester);
    await tapPlace(tester, HomeTab.mine);
    final me = tester.state(find.byType(MePage));
    tester.view.physicalSize = _upright * 2;
    await settle(tester);
    expect(tester.state(find.byType(MePage)), same(me));
    expect(tester.getRect(find.byType(MePage)), sheetOf(_upright));
    expect(tester.takeException(), isNull);
  });

  for (final dark in [false, true]) {
    testWidgets(
      'the status bar follows the page, ${dark ? 'light at night' : 'dark by day'}, whatever a 装扮 inside asks for',
      (tester) async {
        // The fixture's header asks for light text over its dark picture.
        final skin = pictures.skin();
        expect(skin.lightStatusHome, isTrue);
        await showShell(tester, pad: _sideways, dark: dark, skin: skin, messageApi: FakeMessageApi());
        await tester.runAsync(loadIconFonts);
        await settle(tester, 40);
        for (final tab in _pages.keys) {
          await tapPlace(tester, tab);
          expect(tester.takeException(), isNull, reason: tab.label);
          expect(
            SystemChrome.latestStyle?.statusBarIconBrightness,
            dark ? Brightness.light : Brightness.dark,
            reason: tab.label,
          );
          if (shots != null) {
            final name = 'skin-${tab.name}-${dark ? 'night' : 'day'}';
            await saveShot(tester, find.byKey(shellScreen), '$shots/$name.png', pixelRatio: 2);
          }
        }
      },
    );
  }

  testWidgets("关注's face sheet covers the whole screen, the rail too", (tester) async {
    await showShell(tester, pad: _sideways, messageApi: FakeMessageApi());
    await tester.runAsync(loadIconFonts);
    await settle(tester, 40);
    await tapPlace(tester, HomeTab.follow);
    await tester.tap(find.byKey(const ValueKey('follow-face-101')));
    await settle(tester, 20);
    expect(tester.getRect(find.byKey(const ValueKey('face-sheet-frost'))), Offset.zero & _sideways);
    expect(tester.takeException(), isNull);
    if (shots != null) await saveShot(tester, find.byKey(shellScreen), '$shots/face-sheet.png', pixelRatio: 2);
  });
}
