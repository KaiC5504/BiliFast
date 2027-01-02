import 'dart:async';

import 'package:bili_core/api.dart' show VideoCard;
import 'package:bilifast/shared/remote_image.dart';
import 'package:bilifast/shared/theme.dart';
import 'package:bilifast/space/uploader_tap.dart';
import 'package:bilifast/video/intro/related_list.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

VideoCard card(int i, {int duration = 175, int views = 4815000, int danmaku = 17000, int? mid, String? name}) =>
    VideoCard(
      aid: i,
      bvid: 'BV$i',
      cid: i,
      title: '相关视频 $i',
      cover: '',
      duration: duration,
      ownerMid: mid ?? i,
      ownerName: name ?? '学姐圆$i',
      ownerFace: 'https://i0.hdslb.com/face$i.jpg',
      views: views,
      danmaku: danmaku,
      likes: 0,
    );

Future<void> show(
  WidgetTester tester,
  List<VideoCard> cards, {
  ValueChanged<VideoCard>? onOpen,
  ValueChanged<VideoCard>? onWatchLater,
  ValueChanged<UploaderRef>? onUploader,
  bool still = false,
  Size screen = const Size(440, 956),
  bool column = false,
}) async {
  tester.view.physicalSize = screen;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  if (still) {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }
  await tester.pumpWidget(
    MaterialApp(
      home: UploaderTap(
        open: onUploader ?? (_) {},
        child: Material(
          child: CustomScrollView(
            slivers: [
              RelatedSliver(
                cards: cards,
                column: column,
                onOpen: onOpen ?? (_) {},
                onWatchLater: onWatchLater ?? (_) {},
              ),
              const SliverToBoxAdapter(child: SizedBox(key: ValueKey('after'), height: 10)),
            ],
          ),
        ),
      ),
    ),
  );
}

Finder row(int i) => find.ancestor(of: find.text('相关视频 $i'), matching: find.byType(KeyedSubtree)).first;

void main() {
  test('durations drop the leading zero of the minutes', () {
    expect(RelatedSliver.duration(175), '2:55');
    expect(RelatedSliver.duration(30), '0:30');
    expect(RelatedSliver.duration(754), '12:34');
    expect(RelatedSliver.duration(3723), '1:02:03');
  });

  testWidgets('a row shows the title, UP and its uploader, the counts and the duration', (tester) async {
    await show(tester, [card(1)]);
    await tester.pumpAndSettle();

    expect(find.text('相关视频 1'), findsOneWidget);
    expect(find.text('UP'), findsOneWidget);
    expect(find.text('学姐圆1'), findsOneWidget);
    expect(find.text('481.5万'), findsOneWidget);
    expect(find.text('1.7万'), findsOneWidget);
    expect(find.text('2:55'), findsOneWidget);
  });

  testWidgets('no duration tag on a card without one', (tester) async {
    await show(tester, [card(1, duration: 0)]);
    await tester.pumpAndSettle();

    expect(find.text('0:00'), findsNothing);
  });

  testWidgets('rows are 92 apart under the gap above, the cover 128 × 72 at the gutter', (tester) async {
    await show(tester, [card(1), card(2)]);
    await tester.pumpAndSettle();

    final first = tester.getRect(row(1));
    final second = tester.getRect(row(2));
    expect(first.top, moreOrLessEquals(IntroListTheme.sectionTop));
    expect(first.height, IntroListTheme.relatedRowHeight);
    expect(second.top - first.top, IntroListTheme.relatedRowHeight);
    final cover = tester.getRect(find.descendant(of: row(1), matching: find.byType(ClipRRect)).first);
    expect(cover.left, BiliMetrics.gutter);
    expect(cover.top - first.top, moreOrLessEquals(IntroListTheme.relatedCoverTop));
    expect(cover.size, const Size(IntroListTheme.relatedCoverWidth, IntroListTheme.relatedCoverHeight));
    expect(
      tester.getRect(find.text('相关视频 1')).left,
      BiliMetrics.gutter + IntroListTheme.relatedCoverWidth + IntroListTheme.relatedTextGap,
    );
  });

  testWidgets('the cover\'s corners are the iPhone\'s, and the counts end where ⋮ begins', (tester) async {
    await show(tester, [card(1)]);
    await tester.pumpAndSettle();

    final cover = tester.widget<ClipRRect>(find.descendant(of: row(1), matching: find.byType(ClipRRect)).first);
    expect(cover.borderRadius, BorderRadius.circular(IntroListTheme.relatedCoverRadius));
    final counts = tester.getRect(find.ancestor(of: find.text('481.5万'), matching: find.byType(Row)).first);
    expect(counts.right, tester.getRect(find.byKey(const ValueKey('related-more'))).left);
  });

  testWidgets('the first hairline runs the full width, the ones between rows start 10 in', (tester) async {
    await show(tester, [card(1), card(2)]);
    await tester.pumpAndSettle();

    Rect hairline(int i) => tester.getRect(
      find.descendant(
        of: row(i),
        matching: find.byWidgetPredicate((widget) => widget is ColoredBox && widget.color == BiliColors.divider),
      ),
    );
    expect(hairline(1).left, 0);
    expect(hairline(1).width, 440);
    expect(hairline(2).left, IntroListTheme.relatedDividerInset);
    expect(hairline(2).height, moreOrLessEquals(BiliMetrics.panelHairline));
  });

  testWidgets('a tap on a row opens its video', (tester) async {
    final opened = <String>[];
    await show(tester, [card(1), card(2)], onOpen: (card) => opened.add(card.bvid));
    await tester.pumpAndSettle();

    await tester.tap(find.text('相关视频 2'));
    expect(opened, ['BV2']);
  });

  group("the uploader's name", () {
    final name = find.byKey(const ValueKey('related-uploader'));
    bool lit(WidgetTester tester) => find
        .byWidgetPredicate(
          (widget) =>
              widget is DecoratedBox &&
              widget.decoration is BoxDecoration &&
              (widget.decoration as BoxDecoration).color == BiliColors.pressedFill,
        )
        .evaluate()
        .isNotEmpty;

    testWidgets('a tap on it opens that uploader, not the video, and the row stays unlit', (tester) async {
      final opened = <String>[];
      final uploaders = <UploaderRef>[];
      await show(tester, [card(1), card(2)], onOpen: (card) => opened.add(card.bvid), onUploader: uploaders.add);
      await tester.pumpAndSettle();

      final target = find.descendant(of: row(2), matching: name);
      final gesture = await tester.startGesture(tester.getCenter(target));
      await tester.pump(const Duration(milliseconds: 300));
      expect(lit(tester), isFalse);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(opened, isEmpty);
      expect(uploaders.map((uploader) => (uploader.mid, uploader.name, uploader.face)), [
        (2, '学姐圆2', 'https://i0.hdslb.com/face2.jpg'),
      ]);

      final held = await tester.startGesture(tester.getCenter(find.text('相关视频 2')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(lit(tester), isTrue, reason: 'the rest of the row lights under the finger');
      await held.up();
      await tester.pumpAndSettle();
      expect(opened, ['BV2'], reason: 'and opens the video');
      expect(uploaders, hasLength(1));
    });

    testWidgets('its target is the name and a few pt above and below it, not the whole line', (tester) async {
      final opened = <String>[];
      final uploaders = <UploaderRef>[];
      await show(tester, [card(1)], onOpen: (card) => opened.add(card.bvid), onUploader: uploaders.add);
      await tester.pumpAndSettle();

      final text = tester.getRect(find.text('学姐圆1'));
      final target = tester.getRect(name);
      expect(target.left, moreOrLessEquals(text.left));
      expect(target.width, moreOrLessEquals(text.width));
      expect(target.top, lessThan(text.top));
      expect(target.top, greaterThan(tester.getRect(find.text('相关视频 1')).bottom));
      expect(target.bottom, greaterThanOrEqualTo(text.bottom));
      expect(target.bottom, lessThan(tester.getRect(find.text('481.5万')).top));

      await tester.tapAt(Offset(target.right + 20, target.center.dy));
      await tester.pumpAndSettle();
      expect(opened, ['BV1'], reason: 'beside the name the row opens the video');
      expect(uploaders, isEmpty);
    });

    testWidgets('without a mid there is nothing to open: the name opens the video as the row does', (tester) async {
      final opened = <String>[];
      final uploaders = <UploaderRef>[];
      await show(tester, [card(1, mid: 0)], onOpen: (card) => opened.add(card.bvid), onUploader: uploaders.add);
      await tester.pumpAndSettle();

      expect(name, findsNothing);
      await tester.tap(find.text('学姐圆1'));
      expect(opened, ['BV1']);
      expect(uploaders, isEmpty);
    });

    testWidgets('it is a button of its own named by the uploader, which presses it', (tester) async {
      final handle = tester.ensureSemantics();
      final opened = <String>[];
      final uploaders = <UploaderRef>[];
      await show(tester, [card(1)], onOpen: (card) => opened.add(card.bvid), onUploader: uploaders.add);
      await tester.pumpAndSettle();

      final node = tester.getSemantics(find.bySemanticsLabel('学姐圆1'));
      expect(node, isSemantics(isButton: true, hasTapAction: true));
      node.owner!.performAction(node.id, SemanticsAction.tap);
      expect(uploaders.single.mid, 1);
      expect(opened, isEmpty);
      handle.dispose();
    });

    final long = '一个很长很长的名字' * 20;
    for (final (layout, screen, column) in [
      ('the iPhone', const Size(440, 956), false),
      ("the iPad's column", const Size(1194, 834), true),
    ]) {
      testWidgets('on $layout a name cut short by the line: the target ends where the drawn name does', (tester) async {
        await show(
          tester,
          [card(1, name: long)],
          screen: screen,
          column: column,
        );
        await tester.pumpAndSettle();

        final drawn = find.text(long);
        expect(tester.renderObject<RenderParagraph>(drawn).didExceedMaxLines, isTrue);
        expect(tester.getRect(name).right, moreOrLessEquals(tester.getRect(drawn).right, epsilon: 0.01));
      });
    }
  });

  testWidgets('⋮ opens a menu whose 稍后再看 saves the video and closes it', (tester) async {
    final later = <String>[];
    final opened = <String>[];
    await show(
      tester,
      [card(1), card(2)],
      onWatchLater: (card) => later.add(card.bvid),
      onOpen: (card) => opened.add(card.bvid),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.descendant(of: row(2), matching: find.byKey(const ValueKey('related-more'))));
    await tester.pumpAndSettle();
    expect(find.text('稍后再看'), findsOneWidget);
    expect(opened, isEmpty);

    await tester.tap(find.text('稍后再看'));
    await tester.pumpAndSettle();
    expect(later, ['BV2']);
    expect(find.text('稍后再看'), findsNothing);
  });

  testWidgets('a tap beside the menu closes it without saving', (tester) async {
    final later = <String>[];
    await show(tester, [card(1)], onWatchLater: (card) => later.add(card.bvid));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('related-more')));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(20, 900));
    await tester.pumpAndSettle();
    expect(find.text('稍后再看'), findsNothing);
    expect(later, isEmpty);
  });

  testWidgets('each row is a button named by its title, and ⋮ a button of its own', (tester) async {
    final handle = tester.ensureSemantics();
    final opened = <String>[];
    final later = <String>[];
    await show(
      tester,
      [card(1)],
      onOpen: (card) => opened.add(card.bvid),
      onWatchLater: (card) => later.add(card.bvid),
    );
    await tester.pumpAndSettle();

    final node = tester.getSemantics(find.bySemanticsLabel('相关视频 1'));
    expect(node, isSemantics(isButton: true, hasTapAction: true));
    node.owner!.performAction(node.id, SemanticsAction.tap);
    expect(opened, ['BV1']);

    final more = tester.getSemantics(find.bySemanticsLabel('更多'));
    expect(more, isSemantics(isButton: true, hasTapAction: true));
    more.owner!.performAction(more.id, SemanticsAction.tap);
    await tester.pumpAndSettle();
    final watchLater = tester.getSemantics(find.bySemanticsLabel('稍后再看'));
    watchLater.owner!.performAction(watchLater.id, SemanticsAction.tap);
    await tester.pumpAndSettle();
    expect(later, ['BV1']);
    handle.dispose();
  });

  testWidgets('builds only the rows on screen', (tester) async {
    await show(tester, [for (var i = 0; i < 200; i++) card(i)]);
    await tester.pumpAndSettle();

    expect(find.text('相关视频 0'), findsOneWidget);
    expect(find.text('相关视频 199'), findsNothing);
    // 956 pt of screen and the viewport's cache hold about 13 rows of 92.
    expect(find.textContaining('相关视频 ').evaluate().length, lessThan(16));
  });

  testWidgets('an empty list draws nothing, not even its gap', (tester) async {
    await show(tester, const []);

    expect(find.text('UP'), findsNothing);
    expect(tester.getRect(find.byKey(const ValueKey('after'))).top, 0);
  });

  testWidgets('the rows come in when the list arrives, and settle', (tester) async {
    await show(tester, const []);
    await show(tester, [card(1), card(2)]);

    final opacity = find.ancestor(of: find.text('相关视频 2'), matching: find.byType(Opacity));
    expect(tester.widget<Opacity>(opacity.first).opacity, lessThan(1));
    await tester.pumpAndSettle();
    expect(tester.widget<Opacity>(opacity.first).opacity, 1);
  });

  testWidgets('with reduced motion the rows are simply there', (tester) async {
    await show(tester, [card(1)], still: true);

    expect(find.ancestor(of: find.text('相关视频 1'), matching: find.byType(Opacity)), findsNothing);
  });

  group('the end of the list', () {
    late int told;
    setUp(() => told = 0);

    /// A list of [rows] rows of 100 on a 956 screen.
    Future<ScrollController> list(WidgetTester tester, int rows, {ScrollPhysics? physics}) async {
      tester.view.physicalSize = const Size(440, 956);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: RelatedEndListener(
            onNear: () => told++,
            child: CustomScrollView(
              controller: scroll,
              physics: physics ?? const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: 100,
                    child: ListView.builder(
                      key: const ValueKey('sideways'),
                      scrollDirection: Axis.horizontal,
                      itemBuilder: (_, i) => SizedBox(width: 100, child: Text('$i')),
                      itemCount: 9,
                    ),
                  ),
                ),
                SliverFixedExtentList.builder(
                  itemExtent: 100,
                  itemCount: rows - 1,
                  itemBuilder: (_, i) => Text('row $i'),
                ),
              ],
            ),
          ),
        ),
      );
      return scroll;
    }

    Future<void> drag(WidgetTester tester, double by) async {
      await tester.dragFrom(const Offset(220, 600), Offset(0, by));
      await tester.pumpAndSettle();
    }

    testWidgets('is told of once a scroll, from a screen and a half before it', (tester) async {
      // 4000 in all: 3044 to scroll, near from 1610.
      final scroll = await list(tester, 40);
      await drag(tester, -300);
      expect(told, 0);
      scroll.jumpTo(1560);
      await tester.pumpAndSettle();
      await drag(tester, -40);
      expect(scroll.offset, inExclusiveRange(1560, 1610));
      expect(told, 0);
      scroll.jumpTo(1600);
      await tester.pumpAndSettle();
      await drag(tester, -300);
      expect(scroll.offset, greaterThan(1610));
      expect(told, 1);
      await drag(tester, -100);
      expect(told, 2, reason: 'another scroll');
    });

    testWidgets('is not told of for the page moving the list, a scroll back up, or a row scrolled sideways', (
      tester,
    ) async {
      final scroll = await list(tester, 40);
      scroll.jumpTo(3000);
      await tester.pumpAndSettle();
      unawaited(scroll.animateTo(3044, duration: const Duration(milliseconds: 200), curve: Curves.linear));
      await tester.pumpAndSettle();
      expect(told, 0);
      await drag(tester, 200);
      expect(told, 0);
      final short = await list(tester, 5);
      await tester.drag(find.byKey(const ValueKey('sideways')), const Offset(-200, 0));
      await tester.pumpAndSettle();
      expect((short.offset, told), (0, 0));
    });

    for (final (name, physics) in const [
      ('bouncing', BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics())),
      ('stopping', ClampingScrollPhysics(parent: AlwaysScrollableScrollPhysics())),
    ]) {
      testWidgets('already on screen counts only once the reader scrolls a $name list', (tester) async {
        await list(tester, 5, physics: physics);
        await tester.pumpAndSettle();
        expect(told, 0);
        await drag(tester, -100);
        expect(told, 1);
      });
    }

    testWidgets('growing, the rows drawn stay where they are with the pictures they have', (tester) async {
      final cards = [for (var i = 0; i < 10; i++) card(i)];
      await show(tester, cards);
      await tester.pumpAndSettle();
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -2000));
      await tester.pumpAndSettle();
      final scroll = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
      final offset = scroll.pixels;
      List<(int, Rect, Element)> drawn() => [
        for (var i = 0; i < 10; i++)
          if (find.text('相关视频 $i').evaluate().isNotEmpty)
            (
              i,
              tester.getRect(find.text('相关视频 $i')),
              tester.element(find.descendant(of: row(i), matching: find.byType(RemoteImage)).first),
            ),
      ];
      final before = drawn();
      expect(before.length, greaterThan(3));
      await show(tester, [...cards, for (var i = 10; i < 40; i++) card(i)]);
      expect(scroll.pixels, offset);
      expect(drawn(), before);
      await tester.pump(const Duration(milliseconds: 50));
      expect(drawn(), before, reason: 'nothing comes in again');
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(find.text('相关视频 11'), findsOneWidget);
    });
  });
}
