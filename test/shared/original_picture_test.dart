import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:bili_core/api.dart' show CommentPicture;
import 'package:bili_core/devlog.dart';
import 'package:bilifast/shared/image_disk_cache.dart';
import 'package:bilifast/shared/original_file.dart';
import 'package:bilifast/shared/original_picture.dart';
import 'package:bilifast/shared/original_strips.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'stored_pictures.dart';

const _url = 'https://i1.hdslb.com/bfs/new_dyn/photo.png';
const _photo = CommentPicture(url: 'http://i0.hdslb.com/bfs/new_dyn/photo.png', width: 300, height: 200, sizeKb: 2);
const _tall = CommentPicture(url: 'https://i0.hdslb.com/bfs/new_dyn/tall.png', width: 64, height: 30001);

/// The tall picture's whole width, twice as tall as wide.
const _box = Size(64, 128);

/// [width] × [height] of [color], the rows of [red] in red.
Future<Uint8List> _png(int width, int height, Color color, {Iterable<int> red = const []}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)
    ..drawRect(Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()), Paint()..color = color);
  for (final row in red) {
    canvas.drawRect(Rect.fromLTWH(0, row.toDouble(), width.toDouble(), 1), Paint()..color = const Color(0xFFFF0000));
  }
  final image = await recorder.endRecording().toImage(width, height);
  final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
  image.dispose();
  return bytes.buffer.asUint8List();
}

/// Answers each request with a body the test feeds, as URLSession's client would.
final class _Client extends http.BaseClient {
  final sent = <http.BaseRequest>[];
  final bodies = <StreamController<List<int>>>[];
  int? length;
  int aborted = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    sent.add(request);
    final body = StreamController<List<int>>();
    bodies.add(body);
    (request as http.Abortable).abortTrigger?.then((_) {
      aborted += 1;
      if (!body.isClosed) body.addError(http.RequestAbortedException(request.url));
    });
    return http.StreamedResponse(body.stream, 200, contentLength: length);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory folder;
  late MemorySink logs;
  late ImageDiskCache cache;

  /// What is asked of the CDN, and its answers by address; any other address is a 404.
  late List<String> asked;
  late Map<String, Uint8List> answers;
  Completer<void>? hold;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('original_picture');
    OriginalFiles.folder = Directory('${folder.path}/copies');
    logs = MemorySink();
    Logger.shared.add(logs);
    forgetLoggedOriginals();
    asked = [];
    answers = {};
    hold = null;
    cache = ImageDiskCache.shared = ImageDiskCache(
      folder: '${folder.path}/stored',
      fetch: (url, _) async {
        asked.add('$url');
        await hold?.future;
        final answer = answers['$url'];
        if (answer == null) throw NetworkImageLoadException(statusCode: 404, uri: url);
        return answer;
      },
    );
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  });

  tearDown(() {
    ImageDiskCache.shared = null;
    ImageDiskCache.session = null;
    Logger.shared.remove(logs);
    for (final event in logs.events) {
      final line = [
        event.msg,
        for (final MapEntry(:key, :value) in event.f.entries) '$key ${value.toJson()}',
      ].join(' ');
      for (final part in ['/bfs/', 'http', 'new_dyn', folder.path]) {
        expect(line, isNot(contains(part)), reason: 'no address or path reaches the log');
      }
    }
    try {
      folder.deleteSync(recursive: true);
    } on FileSystemException {
      // A store a test didn't wait for.
    }
  });

  List<LogEvent> failures() => [
    for (final event in logs.events)
      if (event.msg == 'original picture failed') event,
  ];

  /// Every strip of [plan] in one colour each, green then blue; the outermost row it shares with a neighbour, which is
  /// never drawn, in red.
  Future<void> cut(StripPlan plan, {Color? color}) async {
    for (var index = 0; index < plan.count; index++) {
      final (:top, :bottom) = plan.asked(index);
      answers[plan.address(index)] = await _png(
        plan.width,
        bottom - top,
        color ?? (index.isEven ? const Color(0xFF00FF00) : const Color(0xFF0000FF)),
        red: [if (index > 0) 0, if (index < plan.count - 1) bottom - top - 1],
      );
    }
  }

  group('offered', () {
    test('only where the CDN scales the picture', () {
      bool offered(String url) => OriginalPicture.offered(CommentPicture(url: url, width: 1, height: 1));
      expect(offered('http://i0.hdslb.com/bfs/a.jpg'), isTrue);
      expect(offered('//i2.hdslb.com/bfs/a.jpg'), isTrue);
      expect(offered('https://i0.hdslb.com/bfs/a.jpg@100w.webp'), isFalse);
      expect(offered('https://i0.hdslb.com/bfs/a.jpg?sign=x'), isFalse);
      expect(offered('https://example.com/a.jpg'), isFalse);
    });
  });

  group('load', () {
    test('tells its progress up to 1, never backwards, and is ready once its first frame is', () async {
      final client = _Client();
      ImageDiskCache.session = PictureSession.over(client);
      cache = ImageDiskCache.shared = ImageDiskCache(folder: '${folder.path}/session');
      final bytes = await _png(300, 200, const Color(0xFF00FF00));
      client.length = bytes.length;
      final original = OriginalPicture(_photo);
      addTearDown(original.dispose);
      final stages = <OriginalStage>[];
      final progress = <double>[];
      original.addListener(() {
        stages.add(original.stage);
        progress.add(original.progress);
      });
      final loading = original.load(box: const Size(400, 800), devicePixelRatio: 3, long: false);
      expect(original.stage, OriginalStage.loading);
      while (client.bodies.isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      expect('${client.sent.single.url}', _url, reason: 'the original, no suffix');
      final half = bytes.length ~/ 2;
      client.bodies.single.add(bytes.sublist(0, half));
      await pumpEventQueue();
      expect(original.progress, closeTo(0.5, 0.01));
      client.bodies.single.add(bytes.sublist(half));
      unawaited(client.bodies.single.close());
      expect(await loading, isTrue);
      expect(original.stage, OriginalStage.ready);
      expect(original.progress, 1);
      expect(progress, orderedEquals([...progress]..sort()));
      expect(stages.toSet(), {OriginalStage.loading, OriginalStage.ready});
      await cache.settle();
    });

    test("without a length, its progress goes by the picture's told size and never passes 1", () async {
      final client = _Client();
      ImageDiskCache.session = PictureSession.over(client);
      cache = ImageDiskCache.shared = ImageDiskCache(folder: '${folder.path}/session');
      final original = OriginalPicture(_photo);
      addTearDown(original.dispose);
      final loading = original.load(box: const Size(400, 800), devicePixelRatio: 3, long: false);
      while (client.bodies.isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      client.bodies.single.add(List.filled(1024, 0));
      await pumpEventQueue();
      expect(original.progress, 0.5, reason: 'the picture says 2 KB');
      client.bodies.single.add(List.filled(4096, 0));
      await pumpEventQueue();
      expect(original.progress, 1);
      unawaited(client.bodies.single.close());
      expect(await loading, isFalse, reason: 'zeros are no picture');
      await cache.settle();
    });

    test('disposed while loading, the download ends, unless a save waits for it', () async {
      final client = _Client();
      ImageDiskCache.session = PictureSession.over(client);
      cache = ImageDiskCache.shared = ImageDiskCache(folder: '${folder.path}/session');
      Future<void> asked(int count) async {
        while (client.bodies.length < count) {
          await Future<void>.delayed(const Duration(milliseconds: 1));
        }
      }

      final left = OriginalPicture(_photo);
      final loading = left.load(box: const Size(400, 800), devicePixelRatio: 3, long: false);
      await asked(1);
      left.dispose();
      expect(await loading, isFalse);
      await pumpEventQueue();
      expect(client.aborted, 1);
      expect(failures(), isEmpty, reason: 'leaving is no failure');

      final bytes = await _png(300, 200, const Color(0xFF00FF00));
      client.length = bytes.length;
      final shared = OriginalPicture(_photo);
      final shown = shared.load(box: const Size(400, 800), devicePixelRatio: 3, long: false);
      await asked(2);
      final heard = <double>[];
      final saved = OriginalPicture.file(_photo, onProgress: heard.add);
      client.bodies.last.add(bytes.sublist(0, bytes.length ~/ 2));
      await pumpEventQueue();
      expect(shared.progress, closeTo(0.5, 0.01));
      expect(heard.last, closeTo(0.5, 0.01));
      shared.dispose();
      expect(await shown, isFalse);
      client.bodies.last.add(bytes.sublist(bytes.length ~/ 2));
      unawaited(client.bodies.last.close());
      expect(await (await saved).readAsBytes(), bytes);
      expect(client.bodies, hasLength(2), reason: 'both waited for one download');
      expect(client.aborted, 1);
      await cache.settle();
    });

    test('a picture that does not decode is idle again, forgotten, and logged once', () async {
      answers[_url] = Uint8List.fromList(List.filled(64, 7));
      final original = OriginalPicture(_photo);
      addTearDown(original.dispose);
      Future<bool> load() => original.load(box: const Size(400, 800), devicePixelRatio: 3, long: false);
      expect(await load(), isFalse);
      expect(original.stage, OriginalStage.idle);
      await cache.settle();
      await pumpEventQueue();
      while (cache.fileOf(_url).existsSync()) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      answers[_url] = await _png(300, 200, const Color(0xFF00FF00));
      expect(await load(), isTrue, reason: 'asked again, it is downloaded again');
      expect(asked, [_url, _url]);
      expect(failures(), hasLength(1));
      await cache.settle();
    });

    test('a refused download is idle again and logged once, by its status', () async {
      for (var time = 0; time < 2; time++) {
        final original = OriginalPicture(_photo);
        expect(await original.load(box: const Size(400, 800), devicePixelRatio: 3, long: false), isFalse);
        expect(original.stage, OriginalStage.idle);
        original.dispose();
      }
      expect(failures(), hasLength(1));
      expect(failures().single.f['error']!.toJson(), '404');
      expect(failures().single.f['host']!.toJson(), 'i0.hdslb.com');
    });
  });

  group('decoded', () {
    ui.TargetImageSize size(int width, int height, {bool long = false}) =>
        originalDecodeSize(width, height, box: const Size(440, 956), devicePixelRatio: 3, long: long);

    test('no larger than the picture, than the largest zoom shows, or than the budget', () {
      expect(size(4000, 3000).width, isNull, reason: 'its own size');
      expect(size(20000, 2000).width, 5280, reason: '440 pt at 3x and zoom 4');
      final square = size(12000, 12000).width!;
      expect(square * square * 4, lessThanOrEqualTo(pictureBudget));
      expect(square, greaterThan(5000), reason: 'the budget, not much less');
      expect(size(600, 20000, long: true).height, 16384, reason: 'taller, the engine would shrink it by itself');
    });

    test('a picture larger than its viewer can show is decoded smaller, outside the image cache', () async {
      final bytes = await _png(1200, 800, const Color(0xFF00FF00));
      final whole = await DecodedOriginal.decode(
        bytes,
        (width, height) =>
            originalDecodeSize(width, height, box: const Size(100, 100), devicePixelRatio: 1, long: false),
      );
      final width = Completer<int>();
      final stream = whole.image.resolve(ImageConfiguration.empty);
      final listener = ImageStreamListener((image, _) {
        width.complete(image.image.width);
        image.dispose();
      });
      stream.addListener(listener);
      expect(await width.future, 400);
      stream.removeListener(listener);
      expect(whole.fits(const Size(100, 100), 1, long: false), isTrue);
      expect(whole.fits(const Size(200, 200), 1, long: false), isFalse);
      whole.letGo();
      expect(PaintingBinding.instance.imageCache.currentSize, 0);
      expect(PaintingBinding.instance.imageCache.liveImageCount, 0);
    });
  });

  group('the cut', () {
    test('only a long picture too tall or too large whole, never a GIF', () {
      StripPlan? plan(double width, double height, {bool long = true, String name = 'a.jpg'}) =>
          OriginalPicture.stripsFor(
            CommentPicture(url: 'https://i0.hdslb.com/bfs/$name', width: width, height: height),
            (box: const Size(440, 956), devicePixelRatio: 3, long: long),
          );
      expect(plan(1080, 8192), isNull);
      expect(plan(1080, 8193), isNotNull);
      expect(plan(1080, 30000, long: false), isNull);
      expect(plan(1080, 30000, name: 'a.gif'), isNull);
      expect(plan(4000, 8000), isNotNull, reason: '128 MB');
    });

    test('its strips are every row once, each asked with its neighbours\' edge rows, at most 4096 tall', () {
      for (final (width, height) in [(1080, 30000), (64, 30001), (1999, 8193), (9000, 20001), (1080, 4092)]) {
        final plan = StripPlan.original(
          CommentPicture(url: 'https://i0.hdslb.com/bfs/a.jpg', width: width.toDouble(), height: height.toDouble()),
        )!;
        var next = 0;
        for (var index = 0; index < plan.count; index++) {
          final drawn = plan.drawn(index);
          final asked = plan.asked(index);
          expect(drawn.top, next);
          expect(drawn.bottom, greaterThan(drawn.top));
          expect(asked.bottom - asked.top, lessThanOrEqualTo(4096));
          expect((asked.bottom - asked.top) * width * 4, lessThanOrEqualTo(16 * 1024 * 1024));
          expect(asked.top, index == 0 ? 0 : drawn.top - StripPlan.overlap);
          expect(asked.bottom, lessThanOrEqualTo(height));
          next = drawn.bottom;
        }
        expect(next, height);
      }
    });

    test("keeps the original's pixels: a JPEG at quality 100, anything else as PNG", () {
      String first(String name) =>
          StripPlan.original(CommentPicture(url: 'http://i0.hdslb.com/bfs/$name', width: 1000, height: 9000))!
              .address(0);
      expect(first('a.jpg'), 'https://i1.hdslb.com/bfs/a.jpg@0-0-1000-4094a_100q.jpg');
      expect(first('a.JPEG'), 'https://i1.hdslb.com/bfs/a.JPEG@0-0-1000-4094a_100q.jpg');
      expect(first('a.png'), 'https://i1.hdslb.com/bfs/a.png@0-0-1000-4094a.png');
    });

    test('at the screen\'s width it cuts the scaled picture, whose height is rounded as the CDN does', () {
      const picture = CommentPicture(url: 'https://i1.hdslb.com/bfs/a.jpg', width: 1436, height: 81000);
      final plan = StripPlan.scaled(picture, pixelWidth: 1001)!;
      expect((plan.width, plan.height), (1001, 56463));
      expect(plan.address(1), 'https://i1.hdslb.com/bfs/a.jpg@0-4090-1001-4096a_1001w.webp');
      expect(StripPlan.scaled(picture, pixelWidth: 3000)!.width, 1436, reason: 'never above its own');
      expect(PictureStrips.needed(picture, pixelWidth: 1001), isTrue);
      expect(PictureStrips.needed(picture, pixelWidth: 290), isFalse);
      expect(
        PictureStrips.needed(
          const CommentPicture(url: 'https://example.com/a.jpg', width: 100, height: 90000),
          pixelWidth: 100,
        ),
        isFalse,
        reason: 'no CDN to cut it',
      );
    });
  });

  group('strips', () {
    Matrix4 scrolled(double top, {double scale = 1}) =>
        Matrix4.diagonal3Values(scale, scale, 1)..setTranslationRaw(0, -top * scale, 0);

    PictureSight sight(double top, {double scale = 1}) =>
        (box: _box, devicePixelRatio: 1, transform: scrolled(top, scale: scale));

    Future<void> until(bool Function() done) async {
      final clock = Stopwatch()..start();
      while (!done()) {
        if (clock.elapsed > const Duration(seconds: 20)) fail('it never came');
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
    }

    test('only those near the screen are asked, and far ones are let go', () async {
      final plan = StripPlan.original(_tall)!;
      expect(plan.count, 8);
      await cut(plan);
      final strips = PictureStripSet(plan);
      addTearDown(strips.dispose);
      strips.show(sight(0));
      expect(await strips.arrived, isTrue);
      expect(asked, [plan.address(0)]);

      // The screen ends 28 rows above the second strip, within a screenful of it.
      strips.show(sight(4092 - 128 - 28));
      await until(() => strips.images.length == 2);
      expect(asked, [plan.address(0), plan.address(1)]);

      final first = strips.images[0]!;
      strips.show(sight(20000));
      await until(() => strips.images.containsKey(4));
      expect(strips.images.keys, [4]);
      expect(first.debugDisposed, isTrue);
      expect(asked, [plan.address(0), plan.address(1), plan.address(4)]);
      await cache.settle();
    });

    test('one scrolled past before it came is called off', () async {
      final client = _Client();
      ImageDiskCache.session = PictureSession.over(client);
      cache = ImageDiskCache.shared = ImageDiskCache(folder: '${folder.path}/session');
      final strips = PictureStripSet(StripPlan.original(_tall)!)..show(sight(0));
      await until(() => client.bodies.length == 1);
      strips.show(sight(20000));
      await until(() => client.bodies.length == 2);
      expect(client.aborted, 1);
      strips.dispose();
      await pumpEventQueue();
      expect(client.aborted, 2);
      expect(await strips.arrived, isFalse);
      expect(failures(), isEmpty);
    });

    test('are decoded as large as the zoom shows', () async {
      final plan = StripPlan.original(
        const CommentPicture(url: 'https://i0.hdslb.com/bfs/wide.png', width: 256, height: 20000),
      )!;
      await cut(plan);
      final strips = PictureStripSet(plan)..show(sight(0));
      addTearDown(strips.dispose);
      await strips.arrived;
      expect(strips.images[0]!.width, 64, reason: 'the box is 64 px');
      strips.show(sight(0, scale: 4));
      await until(() => strips.images[0]?.width == 256);
      expect(asked.where((address) => address == plan.address(0)), hasLength(1), reason: 'from storage');
      strips.show(sight(0, scale: 1.9));
      expect(strips.halvings, 0, reason: 'a tremble about zoom 2 changes nothing');
      strips.show(sight(0));
      await until(() => strips.images[0]?.width == 64);
      await cache.settle();
    });

    test('what is on screen stays within the budget, sharp as it allows', () async {
      final plan = StripPlan.original(
        const CommentPicture(url: 'https://i0.hdslb.com/bfs/huge.png', width: 5280, height: 60000),
      )!;
      hold = Completer<void>();
      final strips = PictureStripSet(plan)
        ..show((box: const Size(440, 956), devicePixelRatio: 3, transform: Matrix4.identity()));
      addTearDown(strips.dispose);
      await until(() => asked.isNotEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      // 11472 of its rows are on screen: whole they'd be 231 MB, at the screen's width they are 15.
      expect(asked.length, greaterThanOrEqualTo((11472 / plan.rows).ceil()));
      expect(asked.length * plan.rows * 5280 * 4 / 16, lessThanOrEqualTo(pictureBudget));
      expect(strips.halvings, 2);

      void zoom(double scale) => strips.show((
        box: const Size(440, 956),
        devicePixelRatio: 3,
        transform: Matrix4.diagonal3Values(scale, scale, 1),
      ));
      zoom(2.2);
      expect(strips.halvings, 1, reason: 'the zoom shows more, but 5214 rows of it are 110 MB');
      zoom(4);
      expect(strips.halvings, 0);
      hold!.complete();
      await strips.arrived;
    });

    test('a load with one strip missing draws the others; with none it fails', () async {
      final plan = StripPlan.original(_tall)!;
      await cut(plan);
      answers.remove(plan.address(1));
      final transform = ValueNotifier(scrolled(4092 - 64));
      addTearDown(transform.dispose);
      final strips = PictureStripSet(plan)..show(sight(4092 - 64));
      expect(await strips.arrived, isTrue);
      expect(strips.images.keys, [0]);
      expect(failures(), hasLength(1));
      strips.dispose();

      answers.clear();
      final original = OriginalPicture(
        const CommentPicture(url: 'https://i0.hdslb.com/bfs/b.png', width: 64, height: 9000),
      );
      addTearDown(original.dispose);
      expect(await original.load(box: _box, devicePixelRatio: 1, long: true), isFalse);
      expect(original.stage, OriginalStage.idle);
      await cache.settle();
    });

    test('a strip of another size than asked is not drawn, and is forgotten', () async {
      final plan = StripPlan.original(_tall)!;
      answers[plan.address(0)] = await _png(64, 100, const Color(0xFF00FF00));
      final strips = PictureStripSet(plan)..show(sight(0));
      addTearDown(strips.dispose);
      expect(await strips.arrived, isFalse);
      await cache.settle();
      await until(() => !cache.fileOf(plan.address(0)).existsSync());
    });
  });

  group('the view', () {
    final boundary = GlobalKey();
    const under = ColoredBox(key: ValueKey('under'), color: Color(0xFFFF0000));

    Widget page(Widget child, {Size box = _box, double? height}) => Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(),
        child: Align(
          alignment: Alignment.topLeft,
          child: RepaintBoundary(
            key: boundary,
            child: SizedBox(
              width: box.width,
              height: box.height,
              child: ClipRect(
                child: OverflowBox(
                  alignment: Alignment.topLeft,
                  minHeight: 0,
                  maxHeight: double.infinity,
                  child: SizedBox(width: box.width, height: height ?? box.height, child: child),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    Future<int> pixel(WidgetTester tester, int x, int y) async {
      final render = tester.renderObject<RenderRepaintBoundary>(find.byKey(boundary));
      final data = await tester.runAsync(() async {
        final image = await render.toImage();
        final bytes = (await image.toByteData())!;
        final value = bytes.getUint32((y * image.width + x) * 4);
        image.dispose();
        return value;
      });
      return data!;
    }

    testWidgets('shows what is under until the original covers it, and again from storage after going away', (
      tester,
    ) async {
      // See-through on purpose: what is under must not show through it.
      answers[_url] = (await tester.runAsync(() => _png(64, 128, const Color(0x8000FF00))))!;
      final original = OriginalPicture(_photo);
      addTearDown(original.dispose);
      final transform = ValueNotifier(Matrix4.identity());
      addTearDown(transform.dispose);
      Widget view([Size box = _box]) => page(
        OriginalPictureView(original: original, box: box, long: false, transform: transform, under: under),
        box: box,
      );
      await tester.pumpWidget(view());
      expect(find.byKey(const ValueKey('under')), findsOneWidget);
      expect(asked, isEmpty, reason: 'nothing until it is asked');

      bool? loaded;
      unawaited(original.load(box: _box, devicePixelRatio: 1, long: false).then((value) => loaded = value));
      await pumpUntil(tester, () => loaded != null, 'never loaded');
      expect(loaded, isTrue);
      await tester.pump();
      expect(find.byKey(const ValueKey('under')), findsNothing);
      expect(await pixel(tester, 32, 64), 0x00800080, reason: 'half green over nothing');
      expect(PaintingBinding.instance.imageCache.currentSize, 0);
      await picturesStored(tester, cache);

      await tester.pumpWidget(const SizedBox());
      expect(original.stage, OriginalStage.ready);
      await tester.pumpWidget(view());
      expect(find.byKey(const ValueKey('under')), findsOneWidget, reason: 'what it had decoded was let go');
      await pumpUntil(tester, () => find.byKey(const ValueKey('under')).evaluate().isEmpty, 'never drawn again');

      // A turned screen keeps it drawn.
      await tester.pumpWidget(view(const Size(128, 64)));
      expect(find.byKey(const ValueKey('under')), findsNothing);
      await tester.pumpWidget(const SizedBox());
      expect(asked, [_url], reason: 'downloaded once');
    });

    testWidgets('a GIF moves, and stops while its page is off', (tester) async {
      answers['https://i1.hdslb.com/bfs/moving.gif'] = animatedGif;
      final original = OriginalPicture(
        const CommentPicture(url: 'https://i0.hdslb.com/bfs/moving.gif', width: 1, height: 1),
      );
      addTearDown(original.dispose);
      final transform = ValueNotifier(Matrix4.identity());
      addTearDown(transform.dispose);
      Widget view({required bool on}) => page(
        TickerMode(
          enabled: on,
          child: OriginalPictureView(original: original, box: _box, long: false, transform: transform, under: under),
        ),
      );
      await tester.pumpWidget(view(on: true));
      bool? loaded;
      unawaited(original.load(box: _box, devicePixelRatio: 1, long: false).then((value) => loaded = value));
      await pumpUntil(tester, () => loaded != null, 'never loaded');
      expect(loaded, isTrue);
      const step = Duration(milliseconds: 20);
      ui.Image? shown() => tester.widgetList<RawImage>(find.byType(RawImage)).firstOrNull?.image;
      await pumpUntil(tester, () => shown() != null, 'no frame', step: step);
      for (var change = 0; change < 3; change++) {
        final before = shown()!.clone();
        await pumpUntil(tester, () => !shown()!.isCloneOf(before), 'it stands still', step: step);
        before.dispose();
      }
      await tester.pumpWidget(view(on: false));
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 2)));
        await tester.pump(step);
      }
      final still = shown()!.clone();
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 2)));
        await tester.pump(step);
      }
      expect(shown()!.isCloneOf(still), isTrue);
      still.dispose();
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets("a long one's strips cover what is under row by row, and meet with no seam", (tester) async {
      final plan = StripPlan.original(_tall)!;
      await tester.runAsync(() => cut(plan));
      final original = OriginalPicture(_tall);
      addTearDown(original.dispose);
      const top = 4092.0 - 64.4;
      final transform = ValueNotifier(Matrix4.translationValues(0, -top, 0));
      addTearDown(transform.dispose);
      await tester.pumpWidget(
        page(
          ValueListenableBuilder(
            valueListenable: transform,
            builder: (context, value, child) => Transform(transform: value, child: child),
            child: OriginalPictureView(original: original, box: _box, long: true, transform: transform, under: under),
          ),
          height: _tall.height,
        ),
      );
      expect(await pixel(tester, 32, 64), 0xFF0000FF);
      bool? loaded;
      unawaited(original.load(box: _box, devicePixelRatio: 1, long: true).then((value) => loaded = value));
      await pumpUntil(tester, () => loaded != null, 'never loaded');
      expect(loaded, isTrue);
      await tester.pump();
      for (var y = 0; y < 128; y++) {
        final value = await pixel(tester, 32, y);
        expect(value & 0xFF000000, 0, reason: 'nothing under shows at $y');
        expect(value & 0xFF, 0xFF);
      }
      expect(await pixel(tester, 32, 10), 0x00FF00FF);
      expect(await pixel(tester, 32, 110), 0x0000FFFF);
      expect(asked, unorderedEquals([plan.address(0), plan.address(1)]));

      transform.value = Matrix4.translationValues(0, -20000, 0);
      await tester.pump();
      expect(await pixel(tester, 32, 64), 0xFF0000FF, reason: 'under until the strip there comes');
      await pumpUntil(tester, () => asked.contains(plan.address(4)), 'never asked');
      await picturesStored(tester, cache);
      int? now;
      for (var i = 0; i < 200 && now != 0x00FF00FF; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
        await tester.pump();
        now = await pixel(tester, 32, 64);
      }
      expect(now, 0x00FF00FF);
      await tester.pumpWidget(const SizedBox());
      await picturesStored(tester, cache);
    });

    testWidgets("PictureStrips draws the scaled picture's strips and says whether any came", (tester) async {
      const picture = CommentPicture(url: 'https://i0.hdslb.com/bfs/scaled.jpg', width: 128, height: 60000);
      final plan = StripPlan.scaled(picture, pixelWidth: 64)!;
      expect(PictureStrips.needed(picture, pixelWidth: 64), isTrue);
      await tester.runAsync(() => cut(plan, color: const Color(0x00000000)));
      final transform = ValueNotifier(Matrix4.identity());
      addTearDown(transform.dispose);
      final settled = <bool>[];
      Widget strips(CommentPicture picture) => page(
        PictureStrips(
          key: ValueKey(picture.url),
          picture: picture,
          box: _box,
          transform: transform,
          under: under,
          onSettled: settled.add,
        ),
        height: 30000,
      );
      await tester.pumpWidget(strips(picture));
      expect(await pixel(tester, 32, 64), 0xFF0000FF);
      await pumpUntil(tester, () => settled.isNotEmpty, 'never settled');
      await tester.pump();
      expect(settled, [true]);
      expect(await pixel(tester, 32, 64), 0, reason: 'a transparent strip shows nothing of what is under');

      await tester.pumpWidget(
        strips(const CommentPicture(url: 'https://i0.hdslb.com/bfs/refused.jpg', width: 128, height: 60000)),
      );
      await pumpUntil(tester, () => settled.length > 1, 'never settled');
      await tester.pump();
      expect(settled, [true, false]);
      expect(await pixel(tester, 32, 64), 0xFF0000FF);
      await tester.pumpWidget(const SizedBox());
      await picturesStored(tester, cache);
    });
  });

  group('the file', () {
    test('ends in the extension of its bytes, whatever its address says', () async {
      answers['https://i1.hdslb.com/bfs/note/some.jpg'] = animatedGif;
      const picture = CommentPicture(url: 'https://i0.hdslb.com/bfs/note/some.jpg', width: 1, height: 1);
      final file = await OriginalPicture.file(picture);
      expect(file.uri.pathSegments.last, 'some.gif');
      expect(await file.readAsBytes(), animatedGif);
      await cache.settle();
      expect((await OriginalPicture.file(picture)).path, file.path);
      expect(asked, hasLength(1), reason: 'stored, it is not downloaded again');
    });

    test('kinds by their magic numbers', () {
      Uint8List box(String brand, [List<String> more = const []]) => Uint8List.fromList([
        0, 0, 0, 16 + 4 * more.length, //
        ...'ftyp$brand'.codeUnits, 0, 0, 0, 0,
        for (final other in more) ...other.codeUnits,
        1, 2, 3, 4,
      ]);
      expect(OriginalFiles.extension(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0])), 'jpg');
      expect(OriginalFiles.extension(Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 13])), 'png');
      expect(OriginalFiles.extension(animatedGif), 'gif');
      expect(OriginalFiles.extension(Uint8List.fromList('RIFF0000WEBPVP8 '.codeUnits)), 'webp');
      expect(OriginalFiles.extension(box('avif')), 'avif');
      expect(OriginalFiles.extension(box('mif1', ['avif', 'miaf'])), 'avif');
      expect(OriginalFiles.extension(box('heic')), 'heic');
      expect(OriginalFiles.extension(box('mif1', ['heic'])), 'heic');
      expect(OriginalFiles.extension(box('isom')), isNull);
      expect(OriginalFiles.extension(Uint8List(0)), isNull);
    });

    test('an hour on, the next one written deletes it', () async {
      final picture = await _png(1, 1, const Color(0xFF00FF00));
      Future<File> write(String name) {
        answers['https://i1.hdslb.com/bfs/$name.png'] = picture;
        return OriginalPicture.file(CommentPicture(url: 'https://i0.hdslb.com/bfs/$name.png', width: 1, height: 1));
      }

      addTearDown(() => OriginalFiles.now = DateTime.now);
      final one = await write('one');
      OriginalFiles.now = () => DateTime.now().add(const Duration(minutes: 55));
      await write('two');
      expect(one.existsSync(), isTrue);
      OriginalFiles.now = () => DateTime.now().add(const Duration(minutes: 65));
      final three = await write('three');
      expect(one.existsSync(), isFalse);
      expect(three.existsSync(), isTrue);
      expect(OriginalFiles.folder.listSync(), hasLength(1));
      await cache.settle();
    });

    test('a failure says its kind and not its address', () async {
      await expectLater(
        OriginalPicture.file(_photo),
        throwsA(
          isA<PictureDownloadException>()
              .having((error) => error.reason, 'reason', '404')
              .having((error) => '$error', 'text', isNot(contains('hdslb'))),
        ),
      );
    });
  });
}
