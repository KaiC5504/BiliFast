import 'dart:io';

import 'package:bili_core/api.dart' show CommentPicture;
import 'package:bilifast/comments/picture_actions.dart';
import 'package:bilifast/comments/picture_sheet.dart';
import 'package:bilifast/shared/ios/picture_api.g.dart' show PictureSave;
import 'package:bilifast/shared/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsAction;
import 'package:flutter_test/flutter_test.dart';

import '../support/look_alike.dart';
import '../support/stand_in_fonts.dart';

const _picture = CommentPicture(url: 'https://i0.hdslb.com/bfs/new_dyn/a.jpg', width: 1080, height: 1920);
const _screen = ValueKey('screen');

/// The sheet over a page that counts what reaches it.
final class _Rig {
  final open = ValueNotifier(false);
  final shared = <(String, Rect)>[];
  final saved = <String>[];
  int behindTaps = 0;
  double behindDrag = 0;

  late final actions = PictureActions(
    original: (picture) async => File(picture.url.split('/').last),
    share: (file, {mimeType, required origin}) async => shared.add((file.path, origin)),
    save: (path) async {
      saved.add(path);
      return PictureSave.saved;
    },
  );

  Future<void> mount(WidgetTester tester, {bool still = false}) async {
    addTearDown(open.dispose);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: RepaintBoundary(key: _screen, child: child),
        ),
        home: GestureDetector(
          onVerticalDragUpdate: (details) => behindDrag += details.delta.dy,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Semantics(
                label: '图片',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => behindTaps++,
                  child: const ColoredBox(color: Color(0xFFFFFFFF)),
                ),
              ),
              PictureSheet(open: open, picture: _picture, actions: actions),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> raise(WidgetTester tester) async {
    open.value = true;
    await tester.pumpAndSettle();
  }
}

final _sheet = find.byKey(const ValueKey('picture-sheet'));
final _dim = find.byKey(const ValueKey('picture-sheet-dim'));

Finder _target(PictureShareTarget target) => find.byKey(ValueKey('picture-share-${target.name}'));

Future<void> _toastGone(WidgetTester tester) async {
  for (var i = 0; i < 60; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  testWidgets('down it is nothing and lets touches through; open raises it over a dimmed page, and closed it goes', (
    tester,
  ) async {
    showAsPhone(tester);
    final rig = _Rig();
    await rig.mount(tester);
    expect(_sheet, findsNothing);
    await tester.tapAt(const Offset(220, 900));
    expect(rig.behindTaps, 1);

    rig.open.value = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    final rising = tester.getRect(_sheet).top;
    expect(rising, greaterThan(956 - PictureSheetTheme.height - 34));
    await tester.pumpAndSettle();
    expect(tester.getRect(_sheet).top, moreOrLessEquals(956 - PictureSheetTheme.height - 34));
    expect(tester.getRect(_sheet).bottom, 956);

    rig.open.value = false;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.getRect(_sheet).top, greaterThan(956 - PictureSheetTheme.height - 34));
    await tester.tapAt(const Offset(220, 300));
    expect(rig.behindTaps, 2, reason: 'on its way out it is deaf');
    await tester.pumpAndSettle();
    expect(_sheet, findsNothing);
    expect(_dim, findsNothing);
  });

  testWidgets('with Reduce Motion it is up and gone at once', (tester) async {
    showAsPhone(tester);
    final rig = _Rig();
    await rig.mount(tester, still: true);
    rig.open.value = true;
    await tester.pump();
    expect(tester.getRect(_sheet).bottom, 956);
    rig.open.value = false;
    await tester.pump();
    expect(_sheet, findsNothing);
  });

  testWidgets('×, the dim and a pull down close it; a short pull springs back; nothing reaches the page', (
    tester,
  ) async {
    showAsPhone(tester);
    final rig = _Rig();
    await rig.mount(tester);

    await rig.raise(tester);
    await tester.tap(find.byKey(const ValueKey('picture-sheet-close')));
    expect(rig.open.value, isFalse);
    await tester.pumpAndSettle();

    await rig.raise(tester);
    await tester.tapAt(const Offset(220, 300));
    expect(rig.open.value, isFalse);
    await tester.pumpAndSettle();

    await rig.raise(tester);
    await tester.timedDragFrom(const Offset(350, 780), const Offset(0, 50), const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(rig.open.value, isTrue);
    expect(tester.getRect(_sheet).bottom, 956);

    await tester.timedDragFrom(const Offset(220, 300), const Offset(0, 200), const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(rig.open.value, isTrue, reason: 'a drag on the dim is not a tap');

    await tester.timedDragFrom(
      tester.getCenter(_target(PictureShareTarget.qq)),
      const Offset(0, 180),
      const Duration(milliseconds: 600),
    );
    expect(rig.open.value, isFalse);
    await tester.pumpAndSettle();
    expect(_sheet, findsNothing);

    await rig.raise(tester);
    expect(tester.getRect(_sheet).bottom, 956, reason: 'pulled away, it comes back to its place');
    expect(rig.behindTaps, 0);
    expect(rig.behindDrag, 0);
    expect(rig.shared, isEmpty);
    expect(rig.saved, isEmpty);
  });

  testWidgets('each target closes it and shares the original from its own place', (tester) async {
    showAsPhone(tester);
    final rig = _Rig();
    await rig.mount(tester);
    for (final target in PictureShareTarget.values) {
      await rig.raise(tester);
      final place = tester.getRect(_target(target));
      await tester.tap(_target(target));
      expect(rig.open.value, isFalse, reason: target.label);
      await tester.pumpAndSettle();
      expect(_sheet, findsNothing);
      expect(rig.shared.removeLast(), ('a.jpg', place), reason: target.label);
      expect(rig.shared, isEmpty);
    }
    expect(rig.saved, isEmpty);
  });

  testWidgets('保存图片 closes it and saves the original', (tester) async {
    showAsPhone(tester);
    final rig = _Rig();
    await rig.mount(tester);
    await rig.raise(tester);
    await tester.tap(find.byKey(const ValueKey('picture-save')));
    expect(rig.open.value, isFalse);
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(rig.saved, ['a.jpg']);
    expect(find.text('已保存到相册'), findsOneWidget);
    await _toastGone(tester);
    expect(_sheet, findsNothing);
  });

  testWidgets('every button answers accessibility presses, and the page behind is out of reach while it is up', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    showAsPhone(tester);
    final rig = _Rig();
    await rig.mount(tester);
    expect(find.semantics.byLabel('图片'), findsOne);

    for (final target in PictureShareTarget.values) {
      await rig.raise(tester);
      expect(find.semantics.byLabel('图片'), findsNothing);
      tester.semantics.tap(find.semantics.byLabel(target.label));
      await tester.pumpAndSettle();
    }
    expect(rig.shared, hasLength(4));

    await rig.raise(tester);
    tester.semantics.tap(find.semantics.byLabel('保存图片'));
    await _toastGone(tester);
    expect(rig.saved, hasLength(1));

    await rig.raise(tester);
    tester.semantics.tap(
      find.semantics.byPredicate((node) {
        final data = node.getSemanticsData();
        return data.label == '关闭' && data.flagsCollection.isButton && data.hasAction(SemanticsAction.tap);
      }),
    );
    await tester.pumpAndSettle();
    expect(rig.open.value, isFalse);
    expect(find.semantics.byLabel('图片'), findsOne);
    semantics.dispose();
  });

  testWidgets('on the iPad it takes the whole width, as 热门\'s', (tester) async {
    showAsPad(tester, landscape: true);
    final rig = _Rig();
    await rig.mount(tester);
    await rig.raise(tester);
    final sheet = tester.getRect(_sheet);
    expect((sheet.left, sheet.right, sheet.bottom), (0, 1194, 834));
    expect(tester.getRect(_target(PictureShareTarget.qq)).left, 12);
  });

  // With BILIFAST_SHOTS naming a folder outside the repo, the 3× shot is saved there for tools/screen_diff.py.
  for (final dark in [false, true]) {
    testWidgets("104's sheet as an iPhone 17 Pro Max draws it${dark ? ', at night' : ''}", (tester) async {
      final family = BiliFonts.family;
      addTearDown(() => BiliFonts.family = family);
      await tester.runAsync(loadSystemFontStandIns);
      showAsPhone(tester, dark: dark);
      BiliFonts.family = BiliFonts.system;
      final rig = _Rig();
      await rig.mount(tester);
      await rig.raise(tester);
      await drawAssets(tester);

      final top = tester.getRect(_sheet).top;
      expect(top, moreOrLessEquals(703.33, epsilon: 0.01));
      for (final (index, target) in PictureShareTarget.values.indexed) {
        final circle = tester.getRect(find.descendant(of: _target(target), matching: find.byType(Image)));
        expect(circle.left, moreOrLessEquals(23.0 + 66 * index), reason: target.label);
        expect(circle.top, moreOrLessEquals(747.33, epsilon: 0.01), reason: target.label);
        expect(circle.size, const Size(44, 44));
      }
      expect(
        tester.getCenter(find.byKey(const ValueKey('picture-sheet-close'))),
        within(distance: 0.01, from: const Offset(414, 725.5)),
      );
      expect(tester.getRect(find.byKey(const ValueKey('picture-save'))).top, moreOrLessEquals(854, epsilon: 0.01));

      final shots = Platform.environment['BILIFAST_SHOTS'];
      if (shots != null) {
        await saveShot(tester, find.byKey(_screen), '$shots/104-picture-sheet${dark ? '-night' : ''}-ours.png');
      }
    });
  }
}
