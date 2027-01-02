import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:bili_core/api.dart' hide RichText;
import 'package:bilifast/comments/picture_sheet.dart';
import 'package:bilifast/comments/picture_viewer.dart';
import 'package:bilifast/comments/picture_viewer_row.dart';
import 'package:bilifast/dynamic/card/dynamic_pictures.dart';
import 'package:bilifast/shared/image_disk_cache.dart';
import 'package:bilifast/shared/original_picture.dart';
import 'package:bilifast/shared/theme.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../shared/stored_pictures.dart';
import '../support/look_alike.dart';

const _pictures = [
  CommentPicture(url: '', width: 1080, height: 1920, sizeKb: 1331),
  CommentPicture(url: '', width: 400, height: 300, sizeKb: 394.4),
  CommentPicture(url: '', width: 400, height: 300),
];

/// An original whose download the test moves by hand.
final class _Original extends OriginalPicture {
  _Original(super.picture);

  OriginalStage _stage = OriginalStage.idle;
  double _progress = 0;
  Completer<bool>? _load;
  final asked = <({Size box, double pixels, bool long})>[];
  bool disposed = false;

  @override
  OriginalStage get stage => _stage;

  @override
  double get progress => _progress;

  @override
  Future<bool> load({required Size box, required double devicePixelRatio, required bool long}) {
    asked.add((box: box, pixels: devicePixelRatio, long: long));
    _stage = OriginalStage.loading;
    _progress = 0;
    notifyListeners();
    return (_load = Completer<bool>()).future;
  }

  void reach(double progress) {
    _progress = progress;
    notifyListeners();
  }

  void end({required bool loaded}) {
    _stage = loaded ? OriginalStage.ready : OriginalStage.idle;
    notifyListeners();
    _load!.complete(loaded);
  }

  @override
  void dispose() {
    disposed = true;
    super.dispose();
  }
}

/// Originals as the app has them, stored in a temporary folder: the scaled picture is there when asked for, the
/// original once the test answers.
final class _Cdn {
  _Cdn._(this._folder, this._bytes);

  static const photo = CommentPicture(url: 'https://i0.hdslb.com/bfs/new_dyn/photo.png', width: 108, height: 192);
  static const long = CommentPicture(url: 'https://i0.hdslb.com/bfs/new_dyn/long.png', width: 108, height: 800);

  final Directory _folder;
  final Uint8List _bytes;

  /// The original's downloads not answered yet.
  final _asked = <Completer<Uint8List>>[];
  late final _cache = ImageDiskCache(
    folder: _folder.path,
    fetch: (url, _) {
      if ('$url'.contains('@')) return Future.value(_bytes);
      _asked.add(Completer());
      return _asked.last.future;
    },
  );

  static Future<_Cdn> serve(WidgetTester tester, CommentPicture picture) async {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    final cdn = (await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(const Color(0xFF00FF00), BlendMode.src);
      final image = await recorder.endRecording().toImage(picture.width.toInt(), picture.height.toInt());
      final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      image.dispose();
      return _Cdn._(await Directory.systemTemp.createTemp('viewer_originals'), png.buffer.asUint8List());
    }))!;
    ImageDiskCache.shared = cdn._cache;
    addTearDown(() => ImageDiskCache.shared = null);
    return cdn;
  }

  /// The original is in and drawn in the scaled picture's place, the test's clock standing still meanwhile.
  Future<void> arrive(WidgetTester tester) async {
    final asked = await _download(tester);
    expect(_whole, findsNothing);
    asked.complete(_bytes);
    await pumpUntil(tester, () => _whole.evaluate().isNotEmpty, 'the original was never drawn');
    expect(_scaled, findsNothing);
  }

  Future<void> refuse(WidgetTester tester) async => (await _download(tester)).completeError(Exception('refused'));

  Future<Completer<Uint8List>> _download(WidgetTester tester) async {
    await pumpUntil(tester, () => _asked.isNotEmpty, 'the original was never asked for');
    return _asked.removeLast();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    await picturesStored(tester, _cache);
    await tester.runAsync(() => _folder.delete(recursive: true));
  }
}

final class _Rig {
  final sheetOpen = ValueNotifier(false);
  final originals = <_Original>[];
  int closes = 0;

  /// [picture] with the app's own originals, the scaled picture drawn and 查看原图 tapped.
  Future<void> mountReal(WidgetTester tester, CommentPicture picture, {Future<void> Function()? beforeTap}) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PictureViewer(pictures: [picture], initialIndex: 0, sheetOpen: sheetOpen, onClose: () => closes++),
      ),
    );
    await picturesArrive(tester);
    await beforeTap?.call();
    expect(_scaled, findsOneWidget);
    await tester.tap(_pill);
    await tester.pump();
    expect(_pillText(tester), '0%');
    expect(_scaled, findsOneWidget, reason: 'until the original is in');
  }

  Future<void> mount(WidgetTester tester, {List<CommentPicture> pictures = _pictures, bool offered = true}) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PictureViewer(
          pictures: pictures,
          initialIndex: 0,
          sheetOpen: sheetOpen,
          onClose: () => closes++,
          original: (picture) {
            if (!offered) return null;
            final original = _Original(picture);
            originals.add(original);
            return original;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
  }
}

Finder get _pill => find.byKey(const ValueKey('picture-original'));

String? _pillText(WidgetTester tester) => tester
    .widgetList<Text>(find.descendant(of: _pill, matching: find.byType(Text)))
    .map((text) => text.data)
    .firstOrNull;

Finder _art(String name) => find.byWidgetPredicate(
  (widget) => widget is Image && widget.image is AssetImage && (widget.image as AssetImage).assetName.contains(name),
);

Matrix4 _zoom(WidgetTester tester) =>
    tester.widget<InteractiveViewer>(find.byType(InteractiveViewer)).transformationController!.value;

/// The picture Bilibili scaled, drawn until its original is.
Finder get _scaled => find.descendant(of: find.byKey(const ValueKey('original-under')), matching: find.byType(Image));

/// The original, drawn.
Finder get _whole => find.byKey(const ValueKey('original-whole'));

Future<void> _swipe(WidgetTester tester, double dx) async {
  await tester.timedDragFrom(Offset(220 - dx / 2, 478), Offset(dx, 0), const Duration(milliseconds: 200));
  await tester.pumpAndSettle();
}

Future<void> _tapAway(WidgetTester tester, Offset at) async {
  await tester.tapAt(at);
  await tester.pump(kDoubleTapTimeout);
  await tester.pumpAndSettle();
}

Future<void> _doubleTap(WidgetTester tester, Offset at) async {
  await tester.tapAt(at);
  await tester.pump(kDoubleTapMinTime);
  await tester.tapAt(at);
}

void main() {
  test('the size is whole K below 1024 K, then M to one decimal, and left out when unknown', () {
    expect(originalSizeLabel(0), '');
    expect(originalSizeLabel(0.2), '（1K）');
    expect(originalSizeLabel(394.4), '（394K）');
    expect(originalSizeLabel(1023.4), '（1023K）');
    expect(originalSizeLabel(1023.7), '（1.0M）');
    expect(originalSizeLabel(1331), '（1.3M）');
  });

  testWidgets('×, the pill, the count and ⋮ stand where 287 has them', (tester) async {
    showAsPhone(tester);
    await _Rig().mount(tester);
    expect(tester.getCenter(_art('viewer_close')), offsetMoreOrLessEquals(const Offset(34, 92)));
    expect(tester.getCenter(_art('viewer_more')), offsetMoreOrLessEquals(const Offset(406, 92 - 1 / 3)));
    expect(_pillText(tester), '查看原图（1.3M）');
    expect(tester.getCenter(_pill), offsetMoreOrLessEquals(const Offset(220, 92)));
    expect(tester.getSize(_pill).height, moreOrLessEquals(68 / 3));
    expect(find.text('1 / 3'), findsOneWidget);
    expect(tester.getTopRight(find.text('1 / 3')).dx, 380);
  });

  testWidgets('on its side the row keeps inside the safe areas, the pill in the middle of the screen', (tester) async {
    showAsPhone(tester, landscape: true);
    await _Rig().mount(tester);
    final inset = MediaQuery.paddingOf(tester.element(find.byType(PictureViewerRow)));
    expect(inset.left, greaterThan(0));
    expect(tester.getCenter(_art('viewer_close')).dx, moreOrLessEquals(inset.left + 34));
    expect(tester.getCenter(_art('viewer_more')).dx, moreOrLessEquals(956 - inset.right - 34));
    expect(tester.getCenter(_pill).dx, moreOrLessEquals(478));
  });

  testWidgets('on the iPad, held either way, the row spans the screen', (tester) async {
    for (final landscape in [false, true]) {
      showAsPad(tester, landscape: landscape);
      await _Rig().mount(tester);
      final size = tester.getSize(find.byType(PictureViewer));
      expect(size, landscape ? const Size(1194, 834) : const Size(834, 1194));
      expect(tester.getCenter(_art('viewer_close')).dx, 34);
      expect(tester.getCenter(_art('viewer_more')).dx, size.width - 34);
      expect(tester.getCenter(_pill).dx, size.width / 2);
    }
  });

  testWidgets('one picture shows no count; one with no original to offer, no pill', (tester) async {
    showAsPhone(tester);
    await _Rig().mount(tester, pictures: const [CommentPicture(url: '', width: 400, height: 300)], offered: false);
    expect(find.textContaining('/'), findsNothing);
    expect(_pill, findsNothing);
    expect(_art('viewer_close'), findsOneWidget);
    expect(_art('viewer_more'), findsOneWidget);
  });

  testWidgets('× closes at once; a tap between the buttons closes too', (tester) async {
    showAsPhone(tester);
    final rig = _Rig();
    await rig.mount(tester);
    await tester.tap(_art('viewer_close'));
    await tester.pump();
    expect(rig.closes, 1);
    await _tapAway(tester, const Offset(110, 92));
    expect(rig.closes, 2);
  });

  group('查看原图', () {
    testWidgets('shows its progress, takes no tap meanwhile, and goes once the original is loaded', (tester) async {
      showAsPhone(tester);
      final rig = _Rig();
      await rig.mount(tester);
      await tester.tap(_pill);
      await tester.pump();
      final original = rig.originals.first;
      expect(original.asked, [(box: const Size(440, 956), pixels: 3.0, long: false)]);
      expect(_pillText(tester), '0%');
      original.reach(0.608);
      await tester.pump();
      expect(_pillText(tester), '60%');
      expect(tester.getCenter(_pill).dx, moreOrLessEquals(220));

      await _tapAway(tester, tester.getCenter(_pill));
      expect(original.asked, hasLength(1));
      expect(rig.closes, 0);

      original.end(loaded: true);
      await tester.pumpAndSettle();
      expect(_pill, findsNothing);
      final drawn = tester.widget<OriginalPictureView>(find.byType(OriginalPictureView));
      expect(drawn.original, same(original));
      expect(drawn.box, const Size(440, 956));
      expect(drawn.long, isFalse);
      expect(find.byKey(const ValueKey('toast')), findsNothing);
    });

    testWidgets('a failure says 加载失败 and brings the pill back; another tap tries again', (tester) async {
      showAsPhone(tester);
      final rig = _Rig();
      await rig.mount(tester);
      await tester.tap(_pill);
      await tester.pump();
      final original = rig.originals.first..end(loaded: false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('加载失败'), findsOneWidget);
      expect(_pillText(tester), '查看原图（1.3M）');
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();

      await tester.tap(_pill);
      await tester.pump();
      expect(original.asked, hasLength(2));
      original.end(loaded: true);
      await tester.pumpAndSettle();
      expect(_pill, findsNothing);
      expect(find.text('加载失败'), findsNothing);
    });

    testWidgets('the original is drawn in the place of the scaled picture, which a failure leaves there', (
      tester,
    ) async {
      showAsPhone(tester);
      final cdn = await _Cdn.serve(tester, _Cdn.photo);
      await _Rig().mountReal(tester, _Cdn.photo);
      await cdn.refuse(tester);
      await pumpUntil(tester, () => _pillText(tester) == '查看原图', 'the failure never came');
      expect(_scaled, findsOneWidget);
      expect(_whole, findsNothing);

      await tester.tap(_pill);
      await tester.pump();
      await cdn.arrive(tester);
      expect(_pill, findsNothing);
      expect(tester.getRect(_whole), const Rect.fromLTWH(0, 0, 440, 956));
      for (var second = 0; second < 4; second++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(find.text('加载失败'), findsNothing);
      await cdn.close(tester);
    });

    testWidgets('each picture keeps its own progress while others are shown, and its original', (tester) async {
      showAsPhone(tester);
      final rig = _Rig();
      await rig.mount(tester);
      await tester.tap(_pill);
      await tester.pump();
      final first = rig.originals.first..reach(0.3);
      await _swipe(tester, -300);
      expect(_pillText(tester), '查看原图（394K）');
      await tester.tap(_pill);
      await tester.pump();
      final second = rig.originals.singleWhere((original) => original.picture == _pictures[1])..reach(0.7);
      first.reach(0.5);
      await tester.pump();
      expect(_pillText(tester), '70%');

      await _swipe(tester, -300);
      expect(_pillText(tester), '查看原图', reason: 'its size is unknown');
      second.end(loaded: true);
      await _swipe(tester, 300);
      expect(_pill, findsNothing);
      expect(tester.widget<OriginalPictureView>(find.byType(OriginalPictureView)).original, same(second));
      await _swipe(tester, 300);
      expect(_pillText(tester), '50%');
      expect(rig.originals, hasLength(3), reason: 'one each, however often it is shown');
    });

    testWidgets('a long picture asks for its original as a long one', (tester) async {
      showAsPhone(tester);
      final rig = _Rig();
      await rig.mount(tester, pictures: const [CommentPicture(url: '', width: 1080, height: 8000, sizeKb: 4000)]);
      await tester.tap(_pill);
      await tester.pump();
      expect(rig.originals.single.asked.single.long, isTrue);
      expect(tester.widget<OriginalPictureView>(find.byType(OriginalPictureView)).long, isTrue);
    });

    testWidgets('a scrolled long picture keeps its place as its original arrives', (tester) async {
      showAsPhone(tester);
      final cdn = await _Cdn.serve(tester, _Cdn.long);
      late final Matrix4 scrolled;
      await _Rig().mountReal(
        tester,
        _Cdn.long,
        beforeTap: () async {
          await tester.timedDragFrom(const Offset(220, 800), const Offset(0, -500), const Duration(milliseconds: 500));
          await tester.pumpAndSettle();
          scrolled = _zoom(tester).clone();
        },
      );
      final top = scrolled.getTranslation().y;
      expect(top, lessThan(-300));
      await cdn.arrive(tester);
      await tester.pumpAndSettle();
      expect(_zoom(tester), scrolled);
      expect(tester.getRect(_whole), rectMoreOrLessEquals(Rect.fromLTWH(0, top, 440, 440 * 800 / 108), epsilon: 0.01));
      await cdn.close(tester);
    });

    testWidgets('the same pinch goes on as the original arrives', (tester) async {
      showAsPhone(tester);
      final cdn = await _Cdn.serve(tester, _Cdn.photo);
      await _Rig().mountReal(tester, _Cdn.photo);

      final fingers = [
        await tester.startGesture(const Offset(170, 478)),
        await tester.startGesture(const Offset(270, 478), pointer: 2),
      ];
      Future<void> spread() async {
        for (var step = 0; step < 10; step++) {
          await fingers.first.moveBy(const Offset(-4, 0));
          await fingers.last.moveBy(const Offset(4, 0));
          await tester.pump(const Duration(milliseconds: 16));
        }
      }

      await spread();
      final half = _zoom(tester).getMaxScaleOnAxis();
      expect(half, greaterThan(1.1));
      await cdn.arrive(tester);
      expect(_zoom(tester).getMaxScaleOnAxis(), half);
      await spread();
      expect(_zoom(tester).getMaxScaleOnAxis(), greaterThan(half + 0.1));
      for (final finger in fingers) {
        await finger.up();
      }
      await tester.pumpAndSettle();
      expect(_whole, findsOneWidget);
      await cdn.close(tester);
    });

    testWidgets('a zoom animating as the original arrives runs to its end', (tester) async {
      showAsPhone(tester);
      final cdn = await _Cdn.serve(tester, _Cdn.photo);
      await _Rig().mountReal(tester, _Cdn.photo);
      await _doubleTap(tester, const Offset(300, 500));
      await tester.pump();
      await tester.pump(CommentTextTheme.viewerZoomDuration ~/ 2);
      final half = _zoom(tester).getMaxScaleOnAxis();
      expect(half, inExclusiveRange(1, CommentTextTheme.viewerDoubleTapScale));
      await cdn.arrive(tester);
      expect(_zoom(tester).getMaxScaleOnAxis(), half);
      await tester.pumpAndSettle();
      expect(_zoom(tester).getMaxScaleOnAxis(), moreOrLessEquals(CommentTextTheme.viewerDoubleTapScale));
      expect(_whole, findsOneWidget);
      await cdn.close(tester);
    });

    testWidgets('originals go with the viewer, or with its pictures when those change', (tester) async {
      showAsPhone(tester);
      final rig = _Rig();
      await rig.mount(tester);
      await tester.tap(_pill);
      await tester.pump();
      final first = rig.originals.single;
      rig.sheetOpen.value = true;
      await rig.mount(tester, pictures: const [CommentPicture(url: '', width: 300, height: 300, sizeKb: 12)]);
      expect(first.disposed, isTrue);
      expect(rig.sheetOpen.value, isFalse, reason: 'the sheet was for the old pictures');
      expect(_pillText(tester), '查看原图（12K）');

      await tester.tap(_pill);
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
      expect(rig.originals.last.disposed, isTrue);
      rig.originals.last._load!.complete(false);
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });

  group('⋮', () {
    testWidgets('opens the sheet for the picture on screen; the viewer takes no touches under it', (tester) async {
      showAsPhone(tester);
      final rig = _Rig();
      await rig.mount(tester);
      await _swipe(tester, -300);
      await tester.tap(_art('viewer_more'));
      await tester.pump();
      expect(rig.sheetOpen.value, isTrue);
      final sheet = tester.widget<PictureSheet>(find.byType(PictureSheet));
      expect(sheet.picture, _pictures[1]);
      expect(sheet.open, same(rig.sheetOpen));

      // Asked of the viewer's own layer, whatever the sheet over it takes.
      final layer = tester.renderObject<RenderAbsorbPointer>(
        find.ancestor(of: find.byType(PageView), matching: find.byType(AbsorbPointer)).first,
      );
      List<HitTestTarget> touched(Offset at) {
        final hit = BoxHitTestResult();
        expect(layer.hitTest(hit, position: at), isTrue, reason: 'nor does the page under it');
        return [for (final entry in hit.path) entry.target];
      }

      const places = [Offset(220, 300), Offset(34, 92), Offset(220, 92)];
      for (final at in places) {
        expect(touched(at).whereType<RenderPointerListener>(), isEmpty);
      }

      rig.sheetOpen.value = false;
      await tester.pumpAndSettle();
      for (final at in places) {
        expect(touched(at).whereType<RenderPointerListener>(), isNotEmpty);
      }
      await _tapAway(tester, places.first);
      expect(rig.closes, 1);
    });

    testWidgets("a drag on its dim moves neither sheet nor picture, which the same drag throws once it is down", (
      tester,
    ) async {
      showAsPhone(tester);
      final rig = _Rig();
      await rig.mount(tester);
      Matrix4 thrown() => tester.widget<Transform>(find.byKey(const ValueKey('picture-thrown'))).transform;
      Future<void> drag() async {
        final finger = await tester.startGesture(const Offset(220, 300));
        for (var step = 0; step < 10; step++) {
          await finger.moveBy(const Offset(0, 20));
          await tester.pump(const Duration(milliseconds: 16));
        }
        await finger.up();
      }

      await tester.tap(_art('viewer_more'));
      await tester.pumpAndSettle();
      await drag();
      expect(thrown(), Matrix4.identity());
      await tester.pumpAndSettle();
      expect(rig.sheetOpen.value, isTrue);
      expect(rig.closes, 0);

      rig.sheetOpen.value = false;
      await tester.pumpAndSettle();
      await drag();
      expect(thrown().getTranslation().y, greaterThan(100));
      await tester.pumpAndSettle();
      expect(rig.closes, 1);
    });

    testWidgets('over a 动态 post, back closes the sheet first, then the viewer', (tester) async {
      showAsPhone(tester);
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          home: const SizedBox.expand(key: ValueKey('page')),
        ),
      );
      showDynamicPictures(tester.element(find.byKey(const ValueKey('page'))), const [DynamicPicture(url: '')], 0);
      await tester.pumpAndSettle();
      await tester.tap(_art('viewer_more'));
      await tester.pumpAndSettle();
      final sheet = tester.widget<PictureSheet>(find.byType(PictureSheet)).open;
      expect(sheet.value, isTrue);

      await navigator.currentState!.maybePop();
      await tester.pumpAndSettle();
      expect(sheet.value, isFalse);
      expect(find.byType(PictureViewer), findsOneWidget);
      await navigator.currentState!.maybePop();
      await tester.pumpAndSettle();
      expect(find.byType(PictureViewer), findsNothing);
    });
  });

  testWidgets('VoiceOver: each button presses by itself, and the progress is read', (tester) async {
    showAsPhone(tester);
    final semantics = tester.ensureSemantics();
    final rig = _Rig();
    await rig.mount(tester);
    for (final label in ['关闭', '查看原图', '更多']) {
      expect(
        tester.getSemantics(find.bySemanticsLabel(label)),
        matchesSemantics(label: label, isButton: true, hasTapAction: true),
      );
    }
    tester.semantics.tap(find.semantics.byLabel('关闭'));
    expect(rig.closes, 1);
    tester.semantics.tap(find.semantics.byLabel('查看原图'));
    rig.originals.first.reach(0.25);
    await tester.pump();
    expect(tester.getSemantics(find.bySemanticsLabel('原图加载中')), matchesSemantics(label: '原图加载中', value: '25%'));
    tester.semantics.tap(find.semantics.byLabel('更多'));
    await tester.pump();
    expect(rig.sheetOpen.value, isTrue);
    expect(find.semantics.byLabel('关闭').evaluate().length, lessThanOrEqualTo(1), reason: "the sheet's own at most");
    expect(find.semantics.byLabel('原图加载中'), findsNothing, reason: 'only the sheet is read');
    semantics.dispose();
  });
}
