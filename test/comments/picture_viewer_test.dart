import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bili_core/api.dart' hide RichText;
import 'package:bilifast/comments/comment_row.dart' show CommentPictures;
import 'package:bilifast/comments/picture_viewer.dart';
import 'package:bilifast/shared/image_disk_cache.dart';
import 'package:bilifast/shared/theme.dart';
import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../shared/stored_pictures.dart';

const _pictures = [
  CommentPicture(url: 'https://i0.hdslb.com/bfs/new_dyn/a.jpg', width: 1080, height: 1920),
  CommentPicture(url: 'http://i0.hdslb.com/bfs/new_dyn/b.png', width: 0, height: 0),
  CommentPicture(url: 'https://example.com/c.jpg', width: 400, height: 300),
];

const _top = 62.0;

final class Rig {
  int closes = 0;
  final sheetOpen = ValueNotifier(false);

  PictureViewer _viewerOf(List<CommentPicture> pictures, int index) => PictureViewer(
    pictures: pictures,
    initialIndex: index,
    sheetOpen: sheetOpen,
    onClose: () => closes++,
    original: (_) => null,
  );

  Future<void> mount(
    WidgetTester tester, {
    List<CommentPicture> pictures = _pictures,
    int initialIndex = 0,
    bool disableAnimations = false,
  }) async {
    tester.view.physicalSize = const Size(1320, 2868);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(
          size: const Size(440, 956),
          devicePixelRatio: 3,
          padding: const EdgeInsets.only(top: _top),
          disableAnimations: disableAnimations,
        ),
        child: Directionality(textDirection: TextDirection.ltr, child: _viewerOf(pictures, initialIndex)),
      ),
    );
  }

  /// One picture on a screen of [size] at 1×; mounted again with another size, the screen has turned.
  Future<void> mountIn(WidgetTester tester, Size size, CommentPicture picture) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(size: size),
        child: Directionality(textDirection: TextDirection.ltr, child: _viewerOf([picture], 0)),
      ),
    );
  }
}

List<String> _urls(WidgetTester tester) => [
  for (final image in tester.widgetList<Image>(_drawnImage)) (image.image as NetworkImage).url,
];

/// The pictures, without the row's icons.
Finder get _drawnImage => find.descendant(of: find.byType(PageView), matching: find.byType(Image));

Finder get _count =>
    find.byWidgetPredicate((widget) => widget is Text && RegExp(r'^\d+ / \d+$').hasMatch(widget.data!));

String? _countText(WidgetTester tester) => tester.widgetList<Text>(_count).map((text) => text.data).firstOrNull;

InteractiveViewer _viewer(WidgetTester tester) => tester.widget<InteractiveViewer>(find.byType(InteractiveViewer));

Offset _offsetOf(Transform transform) {
  final moved = transform.transform.getTranslation();
  return Offset(moved.x, moved.y);
}

double _scale(WidgetTester tester) => _viewer(tester).transformationController!.value.getMaxScaleOnAxis();

ScrollPhysics? _physics(WidgetTester tester) => tester.widget<PageView>(find.byType(PageView)).physics;

Future<void> _doubleTap(WidgetTester tester, Offset at) async {
  await tester.tapAt(at);
  await tester.pump(kDoubleTapMinTime);
  await tester.tapAt(at);
}

Future<void> _swipe(WidgetTester tester, double dx) async {
  await tester.fling(find.byType(PageView), Offset(dx, 0), 1000);
  await tester.pumpAndSettle();
}

/// An image load the test finishes or fails by hand.
final class _Load extends ImageStreamCompleter {
  void finish(ui.Image image) => setImage(ImageInfo(image: image.clone()));
  void fail() => reportError(exception: Exception('refused'), silent: true);
}

NetworkImage _key(String url) => NetworkImage(url, headers: BiliClient.mediaHeaders);

/// Puts [url] in the image cache as [load], or as an already decoded image.
Future<_Load> _cache(WidgetTester tester, String url, {bool loaded = false}) async {
  final load = _Load();
  PaintingBinding.instance.imageCache.putIfAbsent(_key(url), () => load);
  if (loaded) load.finish(await _image(tester));
  return load;
}

Future<ui.Image> _image(WidgetTester tester) async =>
    (await tester.runAsync(() => createTestImage(width: 4, height: 4)))!;

Future<Uint8List> _solid(int width, int height) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawColor(const Color(0xFF00FF00), BlendMode.src);
  final image = await recorder.endRecording().toImage(width, height);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return png!.buffer.asUint8List();
}

void _clearImages() {
  PaintingBinding.instance.imageCache
    ..clear()
    ..clearLiveImages();
}

Finder get _spinner => find.byType(CupertinoActivityIndicator);

const _long = CommentPicture(url: 'https://i0.hdslb.com/bfs/new_dyn/long.jpg', width: 1080, height: 8000);
const _longAddress = 'https://i1.hdslb.com/bfs/new_dyn/long.jpg@1080w.webp';

/// The long picture's box: full width and as tall as its shape makes it.
Finder get _longBox => find.byWidgetPredicate((widget) => widget is SizedBox && widget.height == 440 * 8000 / 1080);

void main() {
  testWidgets('opens at the tapped picture on black, fading in, with the count in the row under the safe area', (
    tester,
  ) async {
    final rig = Rig();
    await rig.mount(tester, initialIndex: 1);
    final fade = find.ancestor(of: find.byType(PageView), matching: find.byType(Opacity));
    expect(tester.widget<Opacity>(fade).opacity, 0);
    await tester.pump(CommentTextTheme.viewerFadeIn ~/ 2);
    expect(tester.widget<Opacity>(fade).opacity, inExclusiveRange(0, 1));
    await tester.pumpAndSettle();
    expect(tester.widget<Opacity>(fade).opacity, 1);

    expect(
      tester
          .widget<ColoredBox>(find.ancestor(of: find.byType(PageView), matching: find.byType(ColoredBox)).first)
          .color,
      CommentTextTheme.viewerBackground,
    );
    expect(_countText(tester), '2 / 3');
    final count = tester.widget<Text>(_count);
    expect(count.style?.fontSize, CommentTextTheme.viewerCountText);
    expect(count.style?.color, CommentTextTheme.viewerText);
    expect(count.style?.fontFamily, BiliFonts.family);
    expect(tester.getCenter(_count).dy, moreOrLessEquals(_top + CommentTextTheme.viewerRowCentre, epsilon: 0.5));
    expect(tester.getTopRight(_count).dx, 440 - CommentTextTheme.viewerCountRight);
  });

  testWidgets("the status bar is light over a page whose own is dark", (tester) async {
    Widget page({required bool viewing}) => MediaQuery(
      data: const MediaQueryData(
        size: Size(440, 956),
        padding: EdgeInsets.only(top: _top),
      ),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.dark,
          child: Stack(fit: StackFit.expand, children: [if (viewing) Rig()._viewerOf(_pictures, 0)]),
        ),
      ),
    );
    tester.view.padding = const FakeViewPadding(top: _top);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(page(viewing: false));
    await tester.pump();
    expect(SystemChrome.latestStyle?.statusBarBrightness, SystemUiOverlayStyle.dark.statusBarBrightness);
    await tester.pumpWidget(page(viewing: true));
    await tester.pumpAndSettle();
    expect(SystemChrome.latestStyle?.statusBarBrightness, SystemUiOverlayStyle.light.statusBarBrightness);
  });

  testWidgets('under Reduce Motion it is there at once', (tester) async {
    final rig = Rig();
    await rig.mount(tester, disableAnimations: true);
    final fade = find.ancestor(of: find.byType(PageView), matching: find.byType(Opacity));
    expect(tester.widget<Opacity>(fade).opacity, 1);
  });

  testWidgets('pictures load fitted inside the screen, never cropped and never above their own size', (tester) async {
    final rig = Rig();
    await rig.mount(tester, initialIndex: 1);
    await tester.pumpAndSettle();
    expect(_urls(tester), ['https://i1.hdslb.com/bfs/new_dyn/b.png@1320w_2868h.webp']);
    expect(tester.widget<Image>(_drawnImage).fit, BoxFit.contain);

    await _swipe(tester, 300);
    expect(_urls(tester), ['https://i1.hdslb.com/bfs/new_dyn/a.jpg@1080w_1920h.webp']);

    await rig.mount(tester, initialIndex: 2);
    await tester.pumpAndSettle();
    expect(_urls(tester), ['https://example.com/c.jpg']);
  });

  testWidgets('swipes page between the pictures and the count follows', (tester) async {
    final rig = Rig();
    await rig.mount(tester);
    await tester.pumpAndSettle();
    expect(_countText(tester), '1 / 3');

    await _swipe(tester, -300);
    expect(_countText(tester), '2 / 3');
    await _swipe(tester, -300);
    expect(_countText(tester), '3 / 3');
    await _swipe(tester, -300);
    expect(_countText(tester), '3 / 3');
    await _swipe(tester, 300);
    expect(_countText(tester), '2 / 3');
    expect(rig.closes, 0);
  });

  testWidgets('one picture shows no count; an out-of-range index opens the last', (tester) async {
    final rig = Rig();
    await rig.mount(tester, pictures: _pictures.take(1).toList());
    await tester.pumpAndSettle();
    expect(_count, findsNothing);

    await rig.mount(tester, pictures: _pictures, initialIndex: 9);
    await tester.pumpAndSettle();
    expect(_countText(tester), '3 / 3');
  });

  testWidgets('a double tap zooms in around the finger and locks paging; another zooms back out', (tester) async {
    final rig = Rig();
    await rig.mount(tester);
    await tester.pumpAndSettle();
    const point = Offset(300, 500);

    await _doubleTap(tester, point);
    await tester.pump();
    await tester.pump(CommentTextTheme.viewerZoomDuration ~/ 2);
    expect(_scale(tester), inExclusiveRange(1, CommentTextTheme.viewerDoubleTapScale));
    await tester.pumpAndSettle();
    final zoomed = _viewer(tester).transformationController!.value;
    expect(zoomed.getMaxScaleOnAxis(), moreOrLessEquals(CommentTextTheme.viewerDoubleTapScale));
    expect(MatrixUtils.transformPoint(zoomed, point), offsetMoreOrLessEquals(point));
    expect(_physics(tester), isA<NeverScrollableScrollPhysics>());
    expect(_viewer(tester).panEnabled, isTrue);

    await _swipe(tester, -300);
    expect(_countText(tester), '1 / 3');

    await _doubleTap(tester, point);
    await tester.pumpAndSettle();
    expect(_scale(tester), moreOrLessEquals(1));
    expect(_physics(tester), isNull);
    expect(_viewer(tester).panEnabled, isFalse);
    await _swipe(tester, -300);
    expect(_countText(tester), '2 / 3');
    expect(rig.closes, 0);
  });

  testWidgets('under Reduce Motion a double tap zooms at once', (tester) async {
    final rig = Rig();
    await rig.mount(tester, disableAnimations: true);
    await _doubleTap(tester, const Offset(220, 478));
    await tester.pump();
    expect(_scale(tester), moreOrLessEquals(CommentTextTheme.viewerDoubleTapScale));
    await tester.pumpAndSettle();
  });

  testWidgets('pinching zooms in, no further than the maximum', (tester) async {
    final rig = Rig();
    await rig.mount(tester);
    await tester.pumpAndSettle();
    final first = await tester.startGesture(const Offset(170, 478));
    final second = await tester.startGesture(const Offset(270, 478), pointer: 2);
    for (var step = 0; step < 40; step++) {
      await first.moveBy(const Offset(-4, 0));
      await second.moveBy(const Offset(4, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await first.up();
    await second.up();
    await tester.pumpAndSettle();
    expect(_scale(tester), greaterThan(2));
    expect(_scale(tester), lessThanOrEqualTo(CommentTextTheme.viewerMaxScale));
    expect(_countText(tester), '1 / 3');
    expect(_physics(tester), isA<NeverScrollableScrollPhysics>());
    expect(rig.closes, 0);
  });

  testWidgets('a tap closes it, zoomed or not', (tester) async {
    final rig = Rig();
    await rig.mount(tester);
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(220, 478));
    await tester.pump(kDoubleTapTimeout);
    await tester.pumpAndSettle();
    expect(rig.closes, 1);

    await _doubleTap(tester, const Offset(220, 478));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(100, 800));
    await tester.pump(kDoubleTapTimeout);
    await tester.pumpAndSettle();
    expect(rig.closes, 2);

    await rig.mount(tester, pictures: const []);
    await tester.tapAt(const Offset(220, 478));
    await tester.pumpAndSettle();
    expect(rig.closes, 3);
  });

  group('a vertical swipe', () {
    double backdrop(WidgetTester tester) => tester
        .widget<ColoredBox>(find.descendant(of: find.byType(PictureViewer), matching: find.byType(ColoredBox)).first)
        .color
        .a;

    Offset carried(WidgetTester tester) =>
        _offsetOf(tester.widget<Transform>(find.byKey(const ValueKey('picture-thrown'))));

    testWidgets('carries the picture with the finger, shrinking it while the black fades to the comments', (
      tester,
    ) async {
      final rig = Rig();
      await rig.mount(tester);
      await tester.pumpAndSettle();
      expect(backdrop(tester), 1);

      final finger = await tester.startGesture(const Offset(220, 478));
      await finger.moveBy(const Offset(0, 20));
      await finger.moveBy(const Offset(30, 140));
      await tester.pump();
      expect(carried(tester).dy, greaterThan(100), reason: 'it follows the finger, sideways too');
      expect(carried(tester).dx, greaterThan(0));
      // 160 of a third of 956 pt: about half faded, about 80% of its size.
      expect(backdrop(tester), closeTo(1 - 160 / (956 / 3), 0.08));
      final scale = tester.widget<Transform>(find.byKey(const ValueKey('picture-shrunk')));
      expect(scale.transform.entry(0, 0), closeTo(1 - 0.4 * 160 / (956 / 3), 0.04), reason: 'z keeps 1');
      final row = _offsetOf(tester.widget<Transform>(find.byKey(const ValueKey('picture-row-thrown'))));
      expect(row, offsetMoreOrLessEquals(Offset(0, -0.4 * carried(tester).dy)), reason: 'the row leaves upwards');
      await finger.up();
      await tester.pumpAndSettle();
    });

    testWidgets('down or up past 100 pt throws it off the screen and closes', (tester) async {
      final rig = Rig();
      await rig.mount(tester);
      await tester.pumpAndSettle();
      await tester.timedDragFrom(const Offset(220, 478), const Offset(0, 160), const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 100));
      expect(rig.closes, 0, reason: 'still flying');
      await tester.pumpAndSettle();
      expect(rig.closes, 1);
      expect(backdrop(tester), 0);
    });

    testWidgets('up works the same', (tester) async {
      final rig = Rig();
      await rig.mount(tester);
      await tester.pumpAndSettle();
      await tester.timedDragFrom(const Offset(220, 478), const Offset(0, -160), const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(rig.closes, 1);
      expect(_offsetOf(tester.widget<Transform>(find.byKey(const ValueKey('picture-thrown')))).dy, -956);
      expect(tester.getRect(_count).bottom, lessThan(0), reason: 'the row goes up whichever way the picture flies');
    });

    testWidgets('a short flick at 1500 pt/s throws it too', (tester) async {
      final rig = Rig();
      await rig.mount(tester);
      await tester.pumpAndSettle();
      await tester.flingFrom(const Offset(220, 478), const Offset(0, 60), 1500);
      await tester.pumpAndSettle();
      expect(rig.closes, 1);
    });

    testWidgets('a short slow one settles back, full size on black', (tester) async {
      final rig = Rig();
      await rig.mount(tester);
      await tester.pumpAndSettle();
      await tester.timedDragFrom(const Offset(220, 478), const Offset(0, 60), const Duration(milliseconds: 800));
      await tester.pumpAndSettle();
      expect(rig.closes, 0);
      expect(carried(tester), Offset.zero);
      expect(backdrop(tester), 1);
    });

    testWidgets('sideways swipes still page, and a zoomed picture pans instead', (tester) async {
      final rig = Rig();
      await rig.mount(tester);
      await tester.pumpAndSettle();
      await tester.timedDragFrom(const Offset(400, 478), const Offset(-300, 0), const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      expect(_countText(tester), '2 / 3');
      expect(rig.closes, 0);

      await _doubleTap(tester, const Offset(220, 478));
      await tester.pumpAndSettle();
      await tester.timedDragFrom(const Offset(220, 478), const Offset(0, 200), const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      expect(rig.closes, 0);
      expect(backdrop(tester), 1);
    });

    testWidgets('under Reduce Motion it closes at once', (tester) async {
      final rig = Rig();
      await rig.mount(tester, disableAnimations: true);
      await tester.timedDragFrom(const Offset(220, 478), const Offset(0, 160), const Duration(milliseconds: 400));
      await tester.pump();
      expect(rig.closes, 1);
    });
  });

  testWidgets('accessibility: each picture is 图片 i/N, and 关闭 closes', (tester) async {
    final semantics = tester.ensureSemantics();
    final rig = Rig();
    await rig.mount(tester, initialIndex: 1);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('图片 2/3'), findsOneWidget);
    expect(find.bySemanticsLabel('2 / 3'), findsNothing);
    expect(
      tester.getSemantics(find.bySemanticsLabel('关闭')),
      matchesSemantics(label: '关闭', isButton: true, hasTapAction: true),
    );
    tester.semantics.tap(find.semantics.byLabel('关闭'));
    await tester.pump();
    expect(rig.closes, 1);

    await tester.tap(find.bySemanticsLabel('关闭'));
    await tester.pump();
    expect(rig.closes, 2);
    semantics.dispose();
  });

  testWidgets('pinching in on a picture at full size leaves it at full size', (tester) async {
    final rig = Rig();
    await rig.mount(tester);
    await tester.pumpAndSettle();
    expect(_viewer(tester).minScale, 1);
    final first = await tester.startGesture(const Offset(120, 478));
    final second = await tester.startGesture(const Offset(320, 478), pointer: 2);
    for (var step = 0; step < 40; step++) {
      await first.moveBy(const Offset(2, 0));
      await second.moveBy(const Offset(-2, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await first.up();
    await second.up();
    await tester.pumpAndSettle();
    expect(_scale(tester), moreOrLessEquals(1));
    expect(_physics(tester), isNull);
  });

  group('loading', () {
    const fullAddress = 'https://i1.hdslb.com/bfs/new_dyn/a.jpg@1080w_1920h.webp';

    Finder image(String url) => find.byWidgetPredicate(
      (widget) => switch (widget) {
        Image(image: final NetworkImage image) => image.url == url,
        _ => false,
      },
    );
    double thumbnailOpacity(WidgetTester tester, String url) => tester
        .widget<AnimatedOpacity>(find.ancestor(of: image(url), matching: find.byType(AnimatedOpacity)).first)
        .opacity;
    // The picture's own fade comes after the thumbnail's in the stack the picture builds while it loads.
    double pictureOpacity(WidgetTester tester) => tester
        .widget<AnimatedOpacity>(find.descendant(of: image(fullAddress), matching: find.byType(AnimatedOpacity)).last)
        .opacity;

    testWidgets("the list's thumbnail shows under a spinner until the picture arrives, then fades out", (tester) async {
      _clearImages();
      final full = await _cache(tester, fullAddress);
      final thumbnail = CommentPictures.thumbnail(_pictures[0].url, width: 360);
      await _cache(tester, CommentPictures.thumbnail(_pictures[0].url, width: 180), loaded: true);
      await _cache(tester, thumbnail, loaded: true);
      final rig = Rig();
      await rig.mount(tester, pictures: _pictures.take(1).toList());
      await tester.pump(CommentTextTheme.viewerFadeIn);
      expect(_urls(tester), [fullAddress, thumbnail]);
      expect(_spinner, findsOneWidget);
      final spinner = tester.widget<CupertinoActivityIndicator>(_spinner);
      expect(spinner.color, CommentTextTheme.viewerText);
      expect(spinner.radius, CommentTextTheme.viewerSpinnerRadius);
      expect(tester.getCenter(_spinner), const Offset(220, 478));
      expect(thumbnailOpacity(tester, thumbnail), 1);
      expect(pictureOpacity(tester), 0);

      full.finish(await _image(tester));
      await tester.pump();
      expect(_spinner, findsNothing);
      await tester.pumpAndSettle();
      expect(thumbnailOpacity(tester, thumbnail), 0);
      expect(pictureOpacity(tester), 1);
      expect(find.byType(PictureFailedGlyph), findsNothing);
      _clearImages();
    });

    testWidgets('with no thumbnail cached it waits on black under the spinner; a cached picture shows at once', (
      tester,
    ) async {
      _clearImages();
      final stored = await StoredPictures.keep(tester);
      final full = await _cache(tester, fullAddress);
      final rig = Rig();
      await rig.mount(tester, pictures: _pictures.take(1).toList());
      await tester.pump();
      expect(_urls(tester), [fullAddress]);
      expect(_spinner, findsOneWidget);
      full.finish(await _image(tester));
      await tester.pumpAndSettle();

      await rig.mount(tester, pictures: const []);
      await rig.mount(tester, pictures: _pictures.take(1).toList());
      await tester.pump();
      expect(_spinner, findsNothing);
      expect(_urls(tester), [fullAddress]);
      expect(stored.downloads, isEmpty, reason: 'shown from memory');
      await stored.drop(tester);
    });

    testWidgets('a picture that fails shows the picture glyph in the middle, and a tap still closes', (tester) async {
      _clearImages();
      final full = await _cache(tester, fullAddress);
      await _cache(tester, CommentPictures.thumbnail(_pictures[0].url, width: 360), loaded: true);
      final rig = Rig();
      await rig.mount(tester, pictures: _pictures.take(1).toList());
      await tester.pump();
      expect(find.byType(PictureFailedGlyph), findsNothing);

      full.fail();
      await tester.pump();
      expect(_spinner, findsNothing);
      expect(_urls(tester), [fullAddress]);
      final glyph = find.byType(PictureFailedGlyph);
      expect(glyph, findsOneWidget);
      expect(tester.getSize(glyph), const Size.square(CommentTextTheme.viewerFailedGlyph));
      expect(tester.getCenter(glyph), const Offset(220, 478));

      await tester.tapAt(const Offset(220, 300));
      await tester.pump(kDoubleTapTimeout);
      await tester.pumpAndSettle();
      expect(rig.closes, 1);
      _clearImages();
    });
  });

  group('long pictures', () {
    test("taller than the screen's shape is long, and is asked for by width alone", () {
      const screen = Size(440, 956);
      expect(isLongPicture(_long, screen), isTrue);
      expect(isLongPicture(const CommentPicture(url: 'u', width: 1080, height: 2400), screen), isTrue);
      expect(isLongPicture(_pictures[0], screen), isFalse);
      expect(isLongPicture(_pictures[1], screen), isFalse);
      expect(isLongPicture(_long, Size.zero), isFalse);

      const pixels = Size(1320, 2868);
      expect(viewerAddress(_long, pixels, long: true), _longAddress);
      expect(
        viewerAddress(
          const CommentPicture(url: '//i0.hdslb.com/bfs/new_dyn/w.png', width: 3000, height: 20000),
          pixels,
          long: true,
        ),
        'https://i1.hdslb.com/bfs/new_dyn/w.png@1320w.webp',
      );
      expect(viewerAddress(_long, pixels, long: false), 'https://i1.hdslb.com/bfs/new_dyn/long.jpg@1080w_2868h.webp');
      expect(viewerAddress(_pictures[2], pixels, long: true), 'https://example.com/c.jpg');
    });

    group('too tall for one WebP', () {
      const tall = CommentPicture(url: 'https://i0.hdslb.com/bfs/new_dyn/tall.png', width: 16, height: 40000);
      final region = RegExp(r'^https://i1\.hdslb\.com/bfs/new_dyn/tall\.png@0-(\d+)-16-(\d+)a_16w\.webp$');

      testWidgets('is asked for in strips near the screen, the spinner over it until they are in', (tester) async {
        _clearImages();
        final strips = <int, Uint8List>{};
        final asked = <String>[];
        final folder = (await tester.runAsync(() => Directory.systemTemp.createTemp('tall_picture')))!;
        await tester.runAsync(() async {
          for (final height in [4094, 4096]) {
            strips[height] = await _solid(16, height);
          }
        });
        final cache = ImageDiskCache.shared = ImageDiskCache(
          folder: folder.path,
          fetch: (url, _) async {
            asked.add('$url');
            return strips[int.parse(region.firstMatch('$url')!.group(2)!)]!;
          },
        );
        addTearDown(() => ImageDiskCache.shared = null);
        final rig = Rig();
        await rig.mount(tester, pictures: const [tall]);
        expect(_spinner, findsOneWidget);
        expect(tester.getCenter(_spinner), const Offset(220, 478));
        await pumpUntil(tester, () => _spinner.evaluate().isEmpty, 'the strips never came');
        expect(find.byType(PictureFailedGlyph), findsNothing);
        expect(asked, everyElement(matches(region)));
        expect(asked.length, lessThan(3));

        await tester.pumpWidget(const SizedBox());
        await picturesStored(tester, cache);
        await tester.runAsync(() => folder.delete(recursive: true));
      });

      testWidgets('shows the glyph when none of its strips can be had', (tester) async {
        _clearImages();
        final stored = await StoredPictures.keep(tester);
        ImageDiskCache.shared = ImageDiskCache(
          folder: '',
          fetch: (url, _) async => throw NetworkImageLoadException(statusCode: 404, uri: url),
        );
        final rig = Rig();
        await rig.mount(tester, pictures: const [tall]);
        final glyph = find.byType(PictureFailedGlyph);
        await pumpUntil(tester, () => glyph.evaluate().isNotEmpty, 'never failed');
        expect(_spinner, findsNothing);
        expect(tester.getCenter(glyph), const Offset(220, 478));
        await tester.pumpWidget(const SizedBox());
        await stored.drop(tester);
      });
    });

    testWidgets('a long picture fills the width from its top and scrolls; it still pages, zooms and closes', (
      tester,
    ) async {
      final rig = Rig();
      await rig.mount(tester, pictures: [_long, _pictures[0]]);
      await tester.pumpAndSettle();
      expect(_urls(tester), [_longAddress]);
      const height = 440 * 8000 / 1080;
      expect(tester.getRect(_longBox), const Rect.fromLTWH(0, 0, 440, height));
      expect(_viewer(tester).constrained, isFalse);
      expect(_viewer(tester).panEnabled, isTrue);
      expect(_physics(tester), isNull);

      final finger = await tester.startGesture(const Offset(220, 800));
      for (var step = 0; step < 30; step++) {
        await finger.moveBy(const Offset(0, -20));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await finger.up();
      await tester.pumpAndSettle();
      final scrolled = tester.getTopLeft(_longBox);
      expect(scrolled.dy, lessThan(-500));
      expect(scrolled.dx, moreOrLessEquals(0));
      expect(_scale(tester), moreOrLessEquals(1));
      expect(_countText(tester), '1 / 2');
      expect(rig.closes, 0);

      await _doubleTap(tester, const Offset(220, 478));
      await tester.pumpAndSettle();
      expect(_scale(tester), moreOrLessEquals(CommentTextTheme.viewerDoubleTapScale));
      expect(_physics(tester), isA<NeverScrollableScrollPhysics>());
      await _doubleTap(tester, const Offset(220, 478));
      await tester.pumpAndSettle();
      expect(_scale(tester), moreOrLessEquals(1));
      final back = tester.getRect(_longBox);
      expect(back.left, moreOrLessEquals(0));
      expect(back.top, lessThan(0));
      expect(back.bottom, greaterThanOrEqualTo(956));

      await _swipe(tester, -300);
      expect(_countText(tester), '2 / 2');
      await _swipe(tester, 300);
      expect(_countText(tester), '1 / 2');
      await tester.tapAt(const Offset(220, 478));
      await tester.pump(kDoubleTapTimeout);
      await tester.pumpAndSettle();
      expect(rig.closes, 1);
    });

    testWidgets(
      'in a box smaller than the screen (issue 35) a long picture takes the box\'s width, not the screen\'s',
      (tester) async {
        tester.view
          ..physicalSize = const Size(1194, 834)
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        const box = Rect.fromLTWH(0, 32, 757, 802);
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(size: Size(1194, 834)),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Stack(
                children: [
                  Positioned.fromRect(rect: box, child: Rig()._viewerOf(const [_long], 0)),
                ],
              ),
            ),
          ),
        );
        await tester.pump();
        final picture = tester.getRect(
          find.descendant(of: find.byType(InteractiveViewer), matching: find.byType(SizedBox)).first,
        );
        expect(picture, Rect.fromLTWH(box.left, box.top, box.width, box.width * _long.height / _long.width));
        expect(_urls(tester).single, 'https://i1.hdslb.com/bfs/new_dyn/long.jpg@757w.webp');
      },
    );

    testWidgets("a long picture's spinner and failure glyph sit in the middle of the screen, not of the picture", (
      tester,
    ) async {
      _clearImages();
      final load = await _cache(tester, _longAddress);
      final rig = Rig();
      await rig.mount(tester, pictures: const [_long]);
      await tester.pump();
      expect(tester.getCenter(_spinner), const Offset(220, 478));
      load.fail();
      await tester.pump();
      expect(tester.getCenter(find.byType(PictureFailedGlyph)), const Offset(220, 478));
      expect(tester.getRect(_longBox).height, moreOrLessEquals(440 * 8000 / 1080));
      _clearImages();
    });
  });

  group('on the iPad', () {
    const upright = Size(834, 1194);
    const sideways = Size(1194, 834);

    Finder content() => find.descendant(of: find.byType(InteractiveViewer), matching: find.byType(SizedBox)).first;

    /// Where the picture itself is drawn: contained in the box the viewer gives it.
    Rect drawn(WidgetTester tester, CommentPicture picture) {
      expect(tester.widget<Image>(_drawnImage).fit, BoxFit.contain);
      final box = tester.getRect(content());
      final fitted = applyBoxFit(BoxFit.contain, Size(picture.width, picture.height), box.size).destination;
      return Alignment.center.inscribe(fitted, box);
    }

    for (final (name, screen) in [('sideways', sideways), ('upright', upright)]) {
      for (final (width, height) in [(1600, 1200), (1200, 1200), (1200, 1600), (1080, 1920)]) {
        testWidgets('issue 35, $name: a $width×$height photo opens whole, and a swipe down closes it', (tester) async {
          final rig = Rig();
          final picture = CommentPicture(
            url: 'https://i0.hdslb.com/p.jpg',
            width: width.toDouble(),
            height: height.toDouble(),
          );
          await rig.mountIn(tester, screen, picture);
          await tester.pumpAndSettle();
          final rect = drawn(tester, picture);
          expect(rect.size.width, lessThanOrEqualTo(screen.width));
          expect(rect.size.height, lessThanOrEqualTo(screen.height));
          expect(rect.center, screen.center(Offset.zero));
          expect(_viewer(tester).panEnabled, isFalse);

          await tester.timedDrag(find.byType(PageView), const Offset(0, 300), const Duration(milliseconds: 200));
          await tester.pumpAndSettle();
          expect(rig.closes, 1);
        });
      }

      testWidgets('$name: a tall strip still opens at full width from its top', (tester) async {
        await Rig().mountIn(tester, screen, _long);
        await tester.pumpAndSettle();
        expect(tester.getRect(content()), Rect.fromLTWH(0, 0, screen.width, screen.width * 8000 / 1080));
      });
    }

    test("a phone's screenshot is fitted, anything taller is long", () {
      for (final screen in [upright, sideways]) {
        bool long(int width, int height) => isLongPicture(
          CommentPicture(url: 'u', width: width.toDouble(), height: height.toDouble()),
          screen,
          pad: true,
        );
        expect(long(1320, 2868), isFalse);
        expect(long(1000, 2200), isTrue);
        expect(long(0, 0), isFalse);
      }
      expect(isLongPicture(_long, Size.zero, pad: true), isFalse);
    });

    Future<void> scroll(WidgetTester tester, double by) async {
      final finger = await tester.startGesture(const Offset(400, 400));
      final step = by.sign * 40;
      for (var moved = 0.0; moved.abs() < by.abs(); moved += step) {
        await finger.moveBy(Offset(0, step));
        await tester.pump(const Duration(milliseconds: 16));
      }
      // Held still before the lift, so nothing glides on.
      await tester.pump(const Duration(milliseconds: 200));
      await finger.up();
      await tester.pumpAndSettle();
    }

    testWidgets('turning keeps the same share of a scrolled long picture in view, and its end stays on the screen', (
      tester,
    ) async {
      const picture = CommentPicture(url: 'https://i0.hdslb.com/s.jpg', width: 1000, height: 8000);
      final rig = Rig();
      await rig.mountIn(tester, upright, picture);
      await tester.pumpAndSettle();
      await scroll(tester, -2000);
      final before = tester.getRect(content());
      expect(before.top, lessThan(-1500));

      await rig.mountIn(tester, sideways, picture);
      await tester.pump();
      final after = tester.getRect(content());
      expect(after.size, const Size(1194, 1194 * 8));
      expect(after.left, 0);
      expect(after.top / after.height, moreOrLessEquals(before.top / before.height));

      await scroll(tester, -12000);
      expect(tester.getRect(content()).bottom, moreOrLessEquals(834, epsilon: 0.5));
      await rig.mountIn(tester, upright, picture);
      await tester.pump();
      final end = tester.getRect(content());
      expect(end.size, const Size(834, 834 * 8));
      expect(end.bottom, moreOrLessEquals(1194, epsilon: 0.5));
      await scroll(tester, 400);
      expect(tester.getRect(content()).top, greaterThan(end.top + 300), reason: 'the finger still moves it');
    });

    testWidgets('a scroll still gliding stops at the turn', (tester) async {
      final rig = Rig();
      await rig.mountIn(tester, upright, _long);
      await tester.pumpAndSettle();
      await tester.fling(find.byType(PageView), const Offset(0, -300), 3000);
      await tester.pump(const Duration(milliseconds: 32));
      final gliding = tester.getRect(content()).top;
      await tester.pump(const Duration(milliseconds: 32));
      expect(tester.getRect(content()).top, lessThan(gliding));

      await rig.mountIn(tester, sideways, _long);
      await tester.pump();
      final turned = tester.getRect(content());
      await tester.pumpAndSettle();
      expect(tester.getRect(content()), turned);
    });

    testWidgets('turning a zoomed photo shows it whole again: it pages and closes as before', (tester) async {
      const photo = CommentPicture(url: 'https://i0.hdslb.com/z.jpg', width: 1000, height: 1300);
      final rig = Rig();
      await rig.mountIn(tester, upright, photo);
      await tester.pumpAndSettle();
      await _doubleTap(tester, const Offset(100, 100));
      await tester.pumpAndSettle();
      expect(_scale(tester), greaterThan(2));

      await rig.mountIn(tester, sideways, photo);
      await tester.pump();
      expect(_scale(tester), 1);
      expect(tester.getRect(content()), Offset.zero & sideways);
      expect(_physics(tester), isNull);

      // Half way into a zoom too.
      await _doubleTap(tester, const Offset(900, 100));
      await tester.pump();
      await tester.pump(CommentTextTheme.viewerZoomDuration ~/ 2);
      expect(_scale(tester), greaterThan(1));
      await rig.mountIn(tester, upright, photo);
      await tester.pumpAndSettle();
      expect(tester.getRect(content()), Offset.zero & upright);

      await tester.timedDrag(find.byType(PageView), const Offset(0, 300), const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      expect(rig.closes, 1);
    });

    testWidgets('turning mid-swipe leaves the picture in its place', (tester) async {
      const photo = CommentPicture(url: 'https://i0.hdslb.com/z.jpg', width: 1000, height: 1300);
      final rig = Rig();
      await rig.mountIn(tester, upright, photo);
      await tester.pumpAndSettle();
      final finger = await tester.startGesture(const Offset(400, 400));
      await finger.moveBy(const Offset(0, 30));
      await finger.moveBy(const Offset(0, 40));
      await tester.pump(const Duration(milliseconds: 200));
      await finger.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      Offset thrown() => _offsetOf(tester.widget<Transform>(find.byKey(const ValueKey('picture-thrown'))));
      expect(thrown().dy, greaterThan(0));
      await rig.mountIn(tester, sideways, photo);
      expect(thrown(), Offset.zero);
      await tester.pumpAndSettle();
      expect(rig.closes, 0);
    });

    for (final (came, name) in [(true, 'in'), (false, 'refused')]) {
      testWidgets('a turn that asks for new strips waits for them as at first, the old ones $name', (tester) async {
        // Wider than the screen either way, so each way up has strips of its own.
        const tall = CommentPicture(url: 'https://i0.hdslb.com/bfs/new_dyn/tall.png', width: 1200, height: 30000);
        _clearImages();
        final strips = (await tester.runAsync(
          () async => {'834': await _solid(834, 4094), '1194': await _solid(1194, 3510)},
        ))!;
        final turned = Completer<void>();
        final folder = (await tester.runAsync(() => Directory.systemTemp.createTemp('turned_strips')))!;
        final cache = ImageDiskCache.shared = ImageDiskCache(
          folder: folder.path,
          fetch: (url, _) async {
            final width = RegExp(r'_(\d+)w\.webp$').firstMatch('$url')!.group(1)!;
            if (width == '1194') await turned.future;
            if (width == '834' && !came) throw Exception('refused');
            return strips[width]!;
          },
        );
        addTearDown(() => ImageDiskCache.shared = null);
        final glyph = find.byType(PictureFailedGlyph);
        final rig = Rig();
        await rig.mountIn(tester, upright, tall);
        expect(_spinner, findsOneWidget);
        await pumpUntil(tester, () => _spinner.evaluate().isEmpty, 'the strips never settled');
        expect(glyph, came ? findsNothing : findsOneWidget);

        await rig.mountIn(tester, sideways, tall);
        expect(_spinner, findsOneWidget);
        expect(glyph, findsNothing);
        turned.complete();
        await pumpUntil(tester, () => _spinner.evaluate().isEmpty, 'the new strips never came');
        expect(glyph, findsNothing);

        await tester.pumpWidget(const SizedBox());
        await picturesStored(tester, cache);
        await tester.runAsync(() => folder.delete(recursive: true));
      });
    }

    testWidgets('a turn that keeps the strips, the picture being no wider than the screen, shows no spinner', (
      tester,
    ) async {
      const tall = CommentPicture(url: 'https://i0.hdslb.com/bfs/new_dyn/tall.png', width: 16, height: 40000);
      _clearImages();
      final stored = await StoredPictures.keep(tester);
      // No strip comes, nor the scaled picture in their place, and the glyph stays.
      ImageDiskCache.shared = ImageDiskCache(
        folder: '',
        fetch: (url, _) async => throw NetworkImageLoadException(statusCode: 404, uri: url),
      );
      final rig = Rig();
      await rig.mountIn(tester, upright, tall);
      await pumpUntil(tester, () => _spinner.evaluate().isEmpty, 'never settled');
      await rig.mountIn(tester, sideways, tall);
      await tester.pump();
      expect(_spinner, findsNothing);
      expect(find.byType(PictureFailedGlyph), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await stored.drop(tester);
    });

    testWidgets('a turn keeps a loaded long picture on the screen', (tester) async {
      _clearImages();
      await _cache(tester, 'https://i1.hdslb.com/bfs/new_dyn/long.jpg@834w.webp', loaded: true);
      final rig = Rig();
      await rig.mountIn(tester, upright, _long);
      await tester.pumpAndSettle();
      expect(_spinner, findsNothing);
      final wider = await _cache(tester, 'https://i1.hdslb.com/bfs/new_dyn/long.jpg@1080w.webp');
      await rig.mountIn(tester, sideways, _long);
      await tester.pump();
      final drawn = find.descendant(of: _drawnImage, matching: find.byType(RawImage));
      expect(tester.widget<RawImage>(drawn).image, isNotNull);
      wider.finish(await _image(tester));
      await tester.pumpAndSettle();
      _clearImages();
    });
  });
}
