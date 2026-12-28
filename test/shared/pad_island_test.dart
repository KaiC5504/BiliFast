import 'dart:ui' as ui;

import 'package:bilifast/shared/pad_island.dart';
import 'package:bilifast/shared/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget host(Widget child) => MaterialApp(
    home: Center(
      child: RepaintBoundary(
        key: const ValueKey('shot'),
        child: SizedBox(width: 200, height: 100, child: child),
      ),
    ),
  );

  Future<Color> pixel(WidgetTester tester, int x, int y) async {
    final box = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
    final data = await tester.runAsync(() async {
      final image = await box.toImage();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      return bytes!;
    });
    final at = (y * 200 + x) * 4;
    return Color.fromARGB(255, data!.getUint8(at), data.getUint8(at + 1), data.getUint8(at + 2));
  }

  testWidgets('the corners take the page colour without a clip, and a tap there still reaches the child', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      host(
        PadCorners(
          child: GestureDetector(
            onTap: () => taps += 1,
            child: const ColoredBox(color: Color(0xFF00FF00)),
          ),
        ),
      ),
    );
    expect(await pixel(tester, 0, 0), PadIslandTheme.page);
    expect(await pixel(tester, 199, 99), PadIslandTheme.page);
    expect(await pixel(tester, 100, 50), const Color(0xFF00FF00));
    expect(await pixel(tester, 100, 0), const Color(0xFF00FF00));
    expect(find.descendant(of: find.byType(PadCorners), matching: find.byType(ClipRRect)), findsNothing);
    await tester.tapAt(tester.getTopLeft(find.byType(PadCorners)) + const Offset(1, 1));
    expect(taps, 1);
  });

  testWidgets('a box that ends between two pixels leaves no line across its corners', (tester) async {
    await tester.pumpWidget(
      host(
        const ColoredBox(
          color: Color(0xFFFFFFFF),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 150.4,
              height: 60.4,
              child: PadCorners(child: ColoredBox(color: Color(0xFF000000))),
            ),
          ),
        ),
      ),
    );
    final page = PadIslandTheme.page;
    for (final (x, y) in [(1, 60), (149, 60), (150, 1), (150, 59)]) {
      expect((await pixel(tester, x, y)).computeLuminance(), greaterThanOrEqualTo(page.computeLuminance() - 0.01));
    }
  });

  testWidgets('the pill sits under the chosen side and follows the position between them', (tester) async {
    final position = ValueNotifier<double>(0);
    addTearDown(position.dispose);
    final chosen = <int>[];
    await tester.pumpWidget(
      host(
        Center(
          child: PadSwitch(
            sides: const [(key: ValueKey('a'), label: '推荐'), (key: ValueKey('b'), label: '评论 63')],
            position: () => position.value,
            moves: position,
            onSelect: chosen.add,
          ),
        ),
      ),
    );
    final pill = find.byKey(const ValueKey('pad-switch-pill'));
    Rect side(String key) => tester.getRect(find.byKey(ValueKey(key)));
    expect(tester.getRect(pill), side('a'));

    position.value = 0.5;
    await tester.pump();
    expect(tester.getRect(pill).center.dx, side('a').right);

    position.value = 1;
    await tester.pump();
    expect(tester.getRect(pill), side('b'));

    await tester.tap(find.byKey(const ValueKey('a')));
    expect(chosen, [0]);
  });

  testWidgets('each side answers an accessibility press', (tester) async {
    final semantics = tester.ensureSemantics();
    final chosen = <int>[];
    await tester.pumpWidget(
      host(
        Center(
          child: PadSwitch(
            sides: const [(key: ValueKey('a'), label: '推荐'), (key: ValueKey('b'), label: '评论')],
            position: () => 0,
            moves: ChangeNotifier(),
            onSelect: chosen.add,
          ),
        ),
      ),
    );
    tester.semantics.tap(find.semantics.byLabel('评论'));
    expect(chosen, [1]);
    semantics.dispose();
  });

  testWidgets("a card's sheet lets a touch beside it, or one it ignores, through", (tester) async {
    var under = 0;
    Widget page(Widget sheet) => host(
      Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => under++),
          ),
          Positioned.fromRect(
            rect: const Rect.fromLTWH(50, 20, 100, 60),
            child: PadCardSheet(slot: const PadCardSlot(Rect.fromLTWH(50, 20, 100, 60)), child: sheet),
          ),
        ],
      ),
    );
    await tester.pumpWidget(page(const IgnorePointer(child: ColoredBox(color: BiliColors.sheetDim))));
    await tester.tapAt(const Offset(400, 300));
    expect(under, 1);
    await tester.pumpWidget(page(const ColoredBox(color: BiliColors.sheetDim)));
    await tester.tapAt(const Offset(400, 300));
    expect(under, 1);
  });
}
