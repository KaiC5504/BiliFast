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

/// Whether [gone] is let go by everyone: collected within some seconds of making garbage.
Future<bool> collected(WeakReference<Object> gone) async {
  final clock = Stopwatch()..start();
  while (gone.target != null && clock.elapsed < const Duration(seconds: 10)) {
    for (var i = 0; i < 20; i++) {
      List<int>.filled(1 << 17, i);
    }
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
  return gone.target == null;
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
  late bool offline;

  /// The addresses whose next answer is a 503.
  late Set<String> failing;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('original_picture');
    OriginalFiles.folder = Directory('${folder.path}/copies');
    logs = MemorySink();
    Logger.shared.add(logs);
    forgetLoggedOriginals();
    asked = [];
    answers = {};
    hold = null;
    offline = false;
    failing = {};
    cache = ImageDiskCache.shared = ImageDiskCache(
      folder: '${folder.path}/stored',
      fetch: (url, _) async {
        asked.add('$url');
        await hold?.future;
        if (offline) throw const PictureDownloadException('offline');
        final answer = answers['$url'];
        if (failing.remove('$url')) throw NetworkImageLoadException(statusCode: 503, uri: url);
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

  /// The engine's pictures alive that were made since.
  int Function() countImages() {
    var alive = 0;
    ui.Image.onCreate = (_) => alive += 1;
    ui.Image.onDispose = (_) => alive -= 1;
    addTearDown(() => ui.Image.onCreate = ui.Image.onDispose = null);
    return () => alive;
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

    test('disposed while it decodes, whole or in strips, nothing is left of it', () async {
      const big = CommentPicture(url: 'https://i1.hdslb.com/bfs/big.png', width: 2000, height: 2000);
      const tall = CommentPicture(url: 'https://i1.hdslb.com/bfs/tall.png', width: 1000, height: 9000);
      answers[big.url] = await _png(2000, 2000, const Color(0xFF00FF00));
      await cut(StripPlan.original(tall)!);
      for (final (picture, long) in [(big, false), (tall, true)]) {
        final alive = countImages();
        final original = OriginalPicture(picture);
        var atDispose = -1;
        original.addListener(() {
          // The file is in: an event later the engine is at work on it.
          if (original.progress == 1 && atDispose < 0) {
            atDispose = 0;
            Timer.run(() {
              atDispose = alive();
              expect(original.stage, OriginalStage.loading);
              original.dispose();
            });
          }
        });
        expect(await original.load(box: const Size(440, 956), devicePixelRatio: 3, long: long), isFalse);
        expect(atDispose, 0, reason: 'disposed before its first frame');
        // Until the engine is done with it.
        await Future<void>.delayed(const Duration(milliseconds: 500));
        expect(alive(), 0);
        expect(failures(), isEmpty);
      }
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

  group('one the CDN does not cut as told', () {
    const picture = CommentPicture(url: 'https://i1.hdslb.com/bfs/told.png', width: 64, height: 9000);
    final plan = StripPlan.original(picture)!;
    late OriginalPicture original;

    setUp(() => original = OriginalPicture(picture));

    tearDown(() async {
      original.dispose();
      await cache.settle();
    });

    Future<bool> load() => original.load(box: _box, devicePixelRatio: 1, long: true);

    test('as its size is another, is fetched whole, its progress starting over', () async {
      answers[plan.address(0)] = await _png(60, 4094, const Color(0xFF00FF00));
      answers[picture.url] = await _png(60, 8333, const Color(0xFF00FF00));
      final progress = <double>[];
      original.addListener(() => progress.add(original.progress));
      expect(await load(), isTrue);
      expect(original.stage, OriginalStage.ready);
      expect(asked, [plan.address(0), picture.url]);
      expect(progress, [0, 1, 0, 1, 1]);
    });

    test('as it refuses, is fetched whole', () async {
      answers[picture.url] = await _png(64, 9000, const Color(0xFF00FF00));
      expect(await load(), isTrue);
      expect(asked, [plan.address(0), picture.url]);
    });

    test('a busy server is not taken for that, and the next try is cut', () async {
      answers[picture.url] = await _png(64, 9000, const Color(0xFF00FF00));
      await cut(plan);
      failing.add(plan.address(0));
      expect(await load(), isFalse);
      expect(original.stage, OriginalStage.idle);
      expect(await load(), isTrue);
      expect(asked, isNot(contains(picture.url)));
    });

    test('a lost connection is not taken for that', () async {
      offline = true;
      expect(await load(), isFalse);
      expect(original.stage, OriginalStage.idle);
      expect(asked, [plan.address(0)]);
    });
  });

  group('above 40 million pixels', () {
    const huge = CommentPicture(url: 'http://i0.hdslb.com/bfs/huge.png', width: 9000, height: 9000);
    const original = 'https://i1.hdslb.com/bfs/huge.png';

    test('all but a JPEG and a GIF is asked at the size it decodes at, a PNG still as one', () {
      String? scaled(String name, double width, double height, {bool long = false}) => OriginalPicture.scaledFor(
        CommentPicture(url: 'https://i0.hdslb.com/bfs/$name', width: width, height: height),
        (box: const Size(440, 956), devicePixelRatio: 3, long: long),
      );
      expect(scaled('a.png', 9000, 9000), 'https://i1.hdslb.com/bfs/a.png@5120w_5120h.png');
      expect(scaled('a.PNG', 30000, 2000), 'https://i1.hdslb.com/bfs/a.PNG@5280w_352h.png');
      expect(scaled('a.webp', 9000, 9000), 'https://i1.hdslb.com/bfs/a.webp@5120w_5120h_100q.webp');
      expect(
        scaled('a.webp', 2000, 30000, long: true),
        'https://i1.hdslb.com/bfs/a.webp@1092w_16383h_100q.webp',
        reason: 'a WebP is no taller',
      );
      expect(scaled('a.png', 8000, 5000), isNull);
      expect(scaled('a.jpg', 9000, 9000), isNull);
      expect(scaled('a.gif', 9000, 9000), isNull);
      expect(
        OriginalPicture.scaledFor(const CommentPicture(url: 'https://example.com/a.png', width: 9000, height: 9000), (
          box: const Size(440, 956),
          devicePixelRatio: 3,
          long: false,
        )),
        isNull,
      );
    });

    test('is never downloaded as it is, unless the CDN refuses to scale it', () async {
      answers['$original@256w_256h.png'] = await _png(256, 256, const Color(0xFF00FF00));
      answers[original] = await _png(900, 900, const Color(0xFF00FF00));
      final scaled = OriginalPicture(huge);
      addTearDown(scaled.dispose);
      expect(await scaled.load(box: _box, devicePixelRatio: 1, long: false), isTrue);
      expect(asked, ['$original@256w_256h.png']);

      final refused = OriginalPicture(huge);
      addTearDown(refused.dispose);
      expect(await refused.load(box: const Size(100, 200), devicePixelRatio: 1, long: false), isTrue);
      expect(asked.skip(1), ['$original@400w_400h.png', original]);

      failing.add('$original@300w_300h.png');
      final busy = OriginalPicture(huge);
      addTearDown(busy.dispose);
      expect(await busy.load(box: const Size(75, 150), devicePixelRatio: 1, long: false), isFalse);
      expect(asked.skip(3), ['$original@300w_300h.png'], reason: 'whole it takes 300 MB');

      offline = true;
      final lost = OriginalPicture(huge);
      addTearDown(lost.dispose);
      expect(await lost.load(box: const Size(50, 100), devicePixelRatio: 1, long: false), isFalse);
      expect(asked.skip(4), ['$original@200w_200h.png']);
      await cache.settle();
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

    test('scrolling a wide one never changes how sharp its strips are', () {
      hold = Completer<void>();
      for (final width in [4000, 4200, 4400]) {
        for (final zoom in [1.5, 1.6, 1.65, 1.7, 1.8]) {
          final plan = StripPlan.original(
            CommentPicture(url: 'https://i0.hdslb.com/bfs/wide$width.png', width: width.toDouble(), height: 40000),
          )!;
          final strips = PictureStripSet(plan);
          final halvings = <int>{};
          for (var top = 0.0; top < 1200; top += 10) {
            strips.show((box: const Size(440, 956), devicePixelRatio: 3, transform: scrolled(top, scale: zoom)));
            halvings.add(strips.halvings);
          }
          strips.dispose();
          expect(halvings, hasLength(1), reason: '$width px at $zoom');
        }
      }
    });

    test('hold nothing of their files once decoded', () async {
      final plan = StripPlan.original(_tall)!;
      await cut(plan);
      late WeakReference<Uint8List> file;
      cache = ImageDiskCache.shared = ImageDiskCache(
        folder: '${folder.path}/weak',
        fetch: (url, _) async {
          final bytes = Uint8List.fromList(answers['$url']!);
          file = WeakReference(bytes);
          return bytes;
        },
      );
      final strips = PictureStripSet(plan)..show(sight(0));
      addTearDown(strips.dispose);
      expect(await strips.arrived, isTrue);
      await cache.settle();
      expect(await collected(file), isTrue);
      expect(strips.images, hasLength(1));
    });

    group('one that failed', () {
      var now = DateTime(2027);
      late StripPlan plan;
      late PictureStripSet strips;

      setUp(() async {
        PictureStripSet.now = () => now;
        addTearDown(() => PictureStripSet.now = DateTime.now);
        plan = StripPlan.original(_tall)!;
        await cut(plan);
        strips = PictureStripSet(plan);
      });

      tearDown(() async {
        strips.dispose();
        await cache.settle();
      });

      /// Until what was asked has been answered: the stored copy's read before a download is real IO.
      Future<void> over() async {
        await cache.settle();
        await pumpEventQueue();
      }

      int times(int index) => asked.where((address) => address == plan.address(index)).length;

      test('is asked again while on screen only after a rest', () async {
        offline = true;
        strips.show(sight(0));
        expect(await strips.arrived, isFalse);
        expect(strips.uncuttable, isFalse);
        offline = false;
        now = now.add(const Duration(seconds: 4));
        strips.show(sight(1));
        await over();
        expect(times(0), 1);
        now = now.add(const Duration(seconds: 1));
        await over();
        expect(times(0), 1, reason: 'not by itself');
        strips.show(sight(0));
        await until(() => strips.images.containsKey(0));
        expect(times(0), 2);
      });

      test('is asked again as it comes on screen, though it was never let go', () async {
        strips.show(sight(3800));
        await until(() => strips.images.containsKey(0));
        offline = true;
        // Within a screenful of it, and then on it.
        strips.show(sight(3900));
        await until(() => failures().isNotEmpty);
        await over();
        strips.show(sight(3901));
        await over();
        expect(times(1), 1, reason: 'off screen it can wait');
        strips.show(sight(4000));
        await over();
        expect(times(1), 2);
        strips.show(sight(3900));
        offline = false;
        strips.show(sight(4000));
        await until(() => strips.images.containsKey(1));
        expect(times(1), 3);
      });

      test('only to get sharper keeps what it has', () async {
        const wide = CommentPicture(url: 'https://i0.hdslb.com/bfs/wide.png', width: 256, height: 20000);
        final plan = StripPlan.original(wide)!;
        await cut(plan);
        final strips = PictureStripSet(plan)..show(sight(0));
        addTearDown(strips.dispose);
        await strips.arrived;
        await cache.settle();
        await cache.forget(plan.address(0));
        offline = true;
        asked.clear();
        strips.show(sight(0, scale: 4));
        await until(() => failures().isNotEmpty);
        await over();
        expect(strips.images[0]!.width, 64);
        strips.show(sight(0, scale: 4));
        await over();
        expect(asked, [plan.address(0)]);
        offline = false;
        now = now.add(PictureStripSet.retryAfter);
        strips.show(sight(0, scale: 4));
        await until(() => strips.images[0]!.width == 256);
      });
    });

    test('a load with one strip missing draws the others; with none it fails', () async {
      final plan = StripPlan.original(_tall)!;
      await cut(plan);
      answers.remove(plan.address(1));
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
      expect(strips.uncuttable, isTrue);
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

    /// The side of the whole original as it is drawn; null while it is not.
    int? drawnWidth(WidgetTester tester) =>
        tester.widgetList<RawImage>(find.byType(RawImage)).firstOrNull?.image?.width;

    Future<void> loaded(WidgetTester tester, OriginalPicture original, {required bool long}) async {
      bool? loaded;
      unawaited(original.load(box: _box, devicePixelRatio: 1, long: long).then((value) => loaded = value));
      await pumpUntil(tester, () => loaded != null, 'never loaded');
      expect(loaded, isTrue);
      await tester.pump();
      await picturesStored(tester, cache);
    }

    testWidgets('a turned screen that shows more decodes it larger, drawn all the while', (tester) async {
      const picture = CommentPicture(url: _url, width: 1200, height: 800);
      answers[_url] = (await tester.runAsync(() => _png(1200, 800, const Color(0xFF00FF00))))!;
      final original = OriginalPicture(picture);
      addTearDown(original.dispose);
      final transform = ValueNotifier(Matrix4.identity());
      addTearDown(transform.dispose);
      Widget view(Size box) => page(
        OriginalPictureView(original: original, box: box, long: false, transform: transform, under: under),
        box: box,
      );
      await tester.pumpWidget(view(_box));
      await loaded(tester, original, long: false);
      await pumpUntil(tester, () => drawnWidth(tester) == 256, '64 px at zoom 4');
      const turned = Size(128, 64);
      await tester.pumpWidget(view(turned));
      await pumpUntil(tester, () {
        expect(find.byKey(const ValueKey('under')), findsNothing);
        return drawnWidth(tester) != 256;
      }, 'never decoded larger');
      expect(drawnWidth(tester), 384, reason: '64 px tall at zoom 4');
      expect(asked, [_url]);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a redraw that failed is not tried again until the look changes or the view comes back', (
      tester,
    ) async {
      const picture = CommentPicture(url: _url, width: 1200, height: 800);
      answers[_url] = (await tester.runAsync(() => _png(1200, 800, const Color(0xFF00FF00))))!;
      final original = OriginalPicture(picture);
      addTearDown(original.dispose);
      final transform = ValueNotifier(Matrix4.identity());
      addTearDown(transform.dispose);
      Widget view(Size box) => page(
        OriginalPictureView(original: original, box: box, long: false, transform: transform, under: under),
        box: box,
      );
      Future<void> rest() async {
        for (var i = 0; i < 20; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 2)));
          await tester.pump();
        }
      }

      await tester.pumpWidget(view(_box));
      await loaded(tester, original, long: false);
      var forgotten = false;
      unawaited(cache.forget(_url).then((_) => forgotten = true));
      await pumpUntil(tester, () => forgotten, 'never forgotten');
      offline = true;
      const turned = Size(128, 64);
      for (var i = 0; i < 5; i++) {
        await tester.pumpWidget(view(turned));
        await rest();
      }
      expect(asked, hasLength(2), reason: 'rebuilt, it is left alone');
      expect(drawnWidth(tester), 256, reason: 'what it had is still drawn');
      await tester.pumpWidget(view(const Size(200, 100)));
      await rest();
      expect(asked, hasLength(3));

      await tester.pumpWidget(const SizedBox());
      offline = false;
      await tester.pumpWidget(view(const Size(200, 100)));
      await pumpUntil(tester, () => drawnWidth(tester) == 600, 'never drawn again');
      await picturesStored(tester, cache);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('one drawn whole asks once for the strips of a look they fail in, and survives a turn back', (
      tester,
    ) async {
      const picture = CommentPicture(url: 'https://i1.hdslb.com/bfs/b.png', width: 64, height: 9000);
      final plan = StripPlan.original(picture)!;
      answers[picture.url] = (await tester.runAsync(() => _png(64, 9000, const Color(0xFF00FF00))))!;
      final original = OriginalPicture(picture);
      addTearDown(original.dispose);
      final transform = ValueNotifier(Matrix4.identity());
      addTearDown(transform.dispose);
      Widget view({required bool long}) => page(
        OriginalPictureView(original: original, box: _box, long: long, transform: transform, under: under),
        height: long ? 9000 : null,
      );
      Future<void> rest() async {
        for (var i = 0; i < 20; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 2)));
          await tester.pump();
        }
      }

      await tester.pumpWidget(view(long: false));
      await loaded(tester, original, long: false);
      asked.clear();
      offline = true;
      for (var i = 0; i < 5; i++) {
        await tester.pumpWidget(view(long: true));
        await rest();
      }
      expect(asked, [plan.address(0)]);
      expect(original.stage, OriginalStage.ready);

      await tester.pumpWidget(view(long: false));
      await rest();
      await tester.runAsync(() => cut(plan));
      asked.clear();
      offline = false;
      final held = hold = Completer<void>();
      await tester.pumpWidget(view(long: true));
      await pumpUntil(tester, () => asked.isNotEmpty, 'never asked');
      await tester.pumpWidget(view(long: false));
      held.complete();
      await rest();
      expect(find.byKey(const ValueKey('under')), findsNothing, reason: 'strips late for the look before');
      await tester.pumpWidget(const SizedBox());
      await picturesStored(tester, cache);
    });

    testWidgets('one the CDN does not cut stays whole for its redraws, and becomes so in one', (tester) async {
      const picture = CommentPicture(url: 'https://i1.hdslb.com/bfs/told.png', width: 64, height: 9000);
      final plan = StripPlan.original(picture)!;
      await tester.runAsync(() => cut(plan));
      final original = OriginalPicture(picture);
      addTearDown(original.dispose);
      final transform = ValueNotifier(Matrix4.identity());
      addTearDown(transform.dispose);
      Widget view() => page(
        OriginalPictureView(original: original, box: _box, long: true, transform: transform, under: under),
        height: 9000,
      );
      final whole = find.byKey(const ValueKey('original-whole'));
      await tester.pumpWidget(view());
      await loaded(tester, original, long: true);
      expect(whole, findsNothing);
      await tester.pumpWidget(const SizedBox());

      var forgotten = false;
      unawaited(cache.forget(plan.address(0)).then((_) => forgotten = true));
      await pumpUntil(tester, () => forgotten, 'never forgotten');
      answers.clear();
      answers[picture.url] = (await tester.runAsync(() => _png(64, 8333, const Color(0xFF00FF00))))!;
      asked.clear();
      for (var time = 0; time < 2; time++) {
        await tester.pumpWidget(view());
        await pumpUntil(tester, () => whole.evaluate().isNotEmpty, 'never drawn whole');
        expect(original.stage, OriginalStage.ready);
        await picturesStored(tester, cache);
        await tester.pumpWidget(const SizedBox());
      }
      expect(asked, [plan.address(0), picture.url], reason: 'then from storage, and never cut again');
    });

    testWidgets('a scaled one is asked anew, larger, for a turned screen that shows more', (tester) async {
      const picture = CommentPicture(url: 'https://i1.hdslb.com/bfs/huge.png', width: 9000, height: 9000);
      final (small, large) = ('${picture.url}@256w_256h.png', '${picture.url}@400w_400h.png');
      answers[small] = (await tester.runAsync(() => _png(256, 256, const Color(0xFF00FF00))))!;
      // Smaller than told: it never gets as large as wanted, and is not asked again for that.
      answers[large] = (await tester.runAsync(() => _png(300, 300, const Color(0xFF00FF00))))!;
      final original = OriginalPicture(picture);
      addTearDown(original.dispose);
      final transform = ValueNotifier(Matrix4.identity());
      addTearDown(transform.dispose);
      Widget view(Size box) => page(
        OriginalPictureView(original: original, box: box, long: false, transform: transform, under: under),
        box: box,
      );
      await tester.pumpWidget(view(_box));
      await loaded(tester, original, long: false);
      for (var i = 0; i < 5; i++) {
        await tester.pumpWidget(view(const Size(100, 200)));
        await pumpUntil(tester, () => drawnWidth(tester) == 300, 'never asked larger');
        await picturesStored(tester, cache);
      }
      expect(asked, [small, large]);
      await tester.pumpWidget(const SizedBox());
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

    testWidgets("the scaled strips under an original's rest while it covers the screen", (tester) async {
      const picture = CommentPicture(url: 'https://i0.hdslb.com/bfs/both.jpg', width: 128, height: 60000);
      final sharp = StripPlan.original(picture)!;
      final scaled = StripPlan.scaled(picture, pixelWidth: 64)!;
      await tester.runAsync(() async {
        await cut(sharp, color: const Color(0xFF00FF00));
        await cut(scaled, color: const Color(0xFF0000FF));
      });
      answers.remove(sharp.address(9));
      final alive = countImages();
      final original = OriginalPicture(picture);
      addTearDown(original.dispose);
      final transform = ValueNotifier(Matrix4.identity());
      addTearDown(transform.dispose);
      final settled = <bool>[];
      await tester.pumpWidget(
        page(
          ValueListenableBuilder(
            valueListenable: transform,
            builder: (context, value, child) => Transform(transform: value, child: child),
            child: OriginalPictureView(
              original: original,
              box: _box,
              long: true,
              transform: transform,
              under: PictureStrips(
                picture: picture,
                box: _box,
                transform: transform,
                under: under,
                onSettled: settled.add,
              ),
            ),
          ),
          height: 30000,
        ),
      );
      await pumpUntil(tester, () => settled.isNotEmpty, 'never settled');
      await tester.pump();
      expect(await pixel(tester, 32, 64), 0x0000FFFF);
      expect(alive(), 1);

      bool? loaded;
      unawaited(original.load(box: _box, devicePixelRatio: 1, long: true).then((value) => loaded = value));
      await pumpUntil(tester, () => loaded != null, 'never loaded');
      await tester.pump();
      expect(await pixel(tester, 32, 64), 0x00FF00FF);
      expect(alive(), 1, reason: "the original's only");

      Future<void> settle() async {
        await picturesStored(tester, cache);
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pump();
      }

      // The original's second strip comes, then a place it covers with the scaled picture's second just below.
      transform.value = Matrix4.translationValues(0, -2000, 0);
      await settle();
      expect(asked, contains(sharp.address(1)));
      transform.value = Matrix4.translationValues(0, -3900, 0);
      await settle();
      expect(asked, contains(sharp.address(2)));
      expect(asked, isNot(contains(scaled.address(1))));

      transform.value = Matrix4.translationValues(0, -19000, 0);
      await settle();
      expect(asked, contains(sharp.address(9)));
      expect(await pixel(tester, 32, 64), 0x0000FFFF, reason: 'the scaled one where the original has none');
      await tester.pumpWidget(const SizedBox());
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

    test('whole, a very tall picture fits one WebP and the budget', () {
      String whole(double width, double height, double pixelWidth) {
        final picture = CommentPicture(url: 'http://i0.hdslb.com/bfs/a.jpg', width: width, height: height);
        return PictureStrips.wholeAddress(picture, StripPlan.scaled(picture, pixelWidth: pixelWidth)!);
      }

      expect(whole(1080, 30000, 1320), 'https://i1.hdslb.com/bfs/a.jpg@589w_16383h.webp');
      final sides = RegExp(r'@(\d+)w_(\d+)h').firstMatch(whole(2500, 20000, 2500))!;
      final (width, height) = (int.parse(sides[1]!), int.parse(sides[2]!));
      expect(width * height * 4, inInclusiveRange(pictureBudget * 0.99, pictureBudget));
    });

    testWidgets('PictureStrips draws a picture the CDN does not cut whole, and a turned one again so', (tester) async {
      const picture = CommentPicture(url: 'https://i0.hdslb.com/bfs/told.jpg', width: 256, height: 120000);
      String whole(double width) => PictureStrips.wholeAddress(picture, StripPlan.scaled(picture, pixelWidth: width)!);
      final plan = StripPlan.scaled(picture, pixelWidth: 64)!;
      answers[plan.address(0)] = (await tester.runAsync(() => _png(60, 4094, const Color(0xFF00FF00))))!;
      // See-through, so that what is under would be seen.
      for (final width in [64.0, 128.0]) {
        answers[whole(width)] = (await tester.runAsync(() => _png(64, 30000, const Color(0x00000000))))!;
      }
      final transform = ValueNotifier(Matrix4.identity());
      addTearDown(transform.dispose);
      final settled = <bool>[];
      Widget strips(Size box) => page(
        PictureStrips(picture: picture, box: box, transform: transform, under: under, onSettled: settled.add),
        box: box,
        height: 30000,
      );
      await tester.pumpWidget(strips(_box));
      await pumpUntil(tester, () => settled.isNotEmpty, 'never settled');
      await tester.pump();
      expect(settled, [true]);
      expect(asked, [plan.address(0), whole(64)]);
      expect(await pixel(tester, 32, 64), 0);
      await tester.pumpWidget(strips(const Size(128, 64)));
      await pumpUntil(tester, () => settled.length > 1, 'never settled');
      expect(asked.skip(2), [if (whole(128) != whole(64)) whole(128)]);
      await picturesStored(tester, cache);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('PictureStrips says a strip fetched ahead came only once it is scrolled to', (tester) async {
      const picture = CommentPicture(url: 'https://i0.hdslb.com/bfs/ahead.jpg', width: 64, height: 30000);
      final plan = StripPlan.scaled(picture, pixelWidth: 64)!;
      await tester.runAsync(() => cut(plan));
      failing.add(plan.address(0));
      // The first strip's last rows are on screen, the second just below them.
      final seam = plan.drawn(0).bottom.toDouble();
      final transform = ValueNotifier(Matrix4.translationValues(0, -(seam - _box.height), 0));
      addTearDown(transform.dispose);
      final settled = <bool>[];
      await tester.pumpWidget(
        page(
          PictureStrips(picture: picture, box: _box, transform: transform, under: under, onSettled: settled.add),
          height: 30000,
        ),
      );
      await pumpUntil(tester, () => settled.isNotEmpty, 'never settled');
      await picturesStored(tester, cache);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
      expect(asked.toSet(), {plan.address(0), plan.address(1)});
      expect(settled, [false]);
      transform.value = Matrix4.translationValues(0, -seam, 0);
      await pumpUntil(tester, () => settled.length > 1, 'never told');
      expect(settled, [false, true]);
      await picturesStored(tester, cache);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('PictureStrips says so when a strip comes after none could', (tester) async {
      var now = DateTime(2027);
      PictureStripSet.now = () => now;
      addTearDown(() => PictureStripSet.now = DateTime.now);
      const picture = CommentPicture(url: 'https://i0.hdslb.com/bfs/late.jpg', width: 64, height: 30000);
      await tester.runAsync(() => cut(StripPlan.scaled(picture, pixelWidth: 64)!));
      offline = true;
      final transform = ValueNotifier(Matrix4.identity());
      addTearDown(transform.dispose);
      final settled = <bool>[];
      await tester.pumpWidget(
        page(
          PictureStrips(picture: picture, box: _box, transform: transform, under: under, onSettled: settled.add),
          height: 30000,
        ),
      );
      await pumpUntil(tester, () => settled.isNotEmpty, 'never settled');
      expect(settled, [false]);
      offline = false;
      now = now.add(PictureStripSet.retryAfter);
      transform.value = Matrix4.translationValues(0, -1, 0);
      await pumpUntil(tester, () => settled.length > 1, 'never came');
      expect(settled, [false, true]);
      await picturesStored(tester, cache);
      await tester.pumpWidget(const SizedBox());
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

    test('one that could not be put in place leaves nothing behind', () async {
      answers[_url] = await _png(1, 1, const Color(0xFF00FF00));
      final file = await OriginalPicture.file(_photo);
      await file.delete();
      await Directory(file.path).create();
      await File('${file.path}/held').create();
      await expectLater(OriginalPicture.file(_photo), throwsA(isA<PictureDownloadException>()));
      expect(file.parent.listSync(), hasLength(1));
      await cache.settle();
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
