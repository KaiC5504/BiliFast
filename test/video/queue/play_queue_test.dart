import 'dart:async';
import 'dart:math';

import 'package:bili_core/api.dart' show BiliHTTPError;
import 'package:bili_core/devlog.dart';
import 'package:bilifast/video/queue/play_queue.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../playback/fakes.dart';

QueueItem _item(int n) => QueueItem(bvid: 'BV$n', title: 'video $n');

PlayQueue _queue({
  int count = 3,
  String? playing,
  QueueLoader? loader,
  bool hasMore = false,
  Logger? logger,
  FakeTimers? timers,
}) => PlayQueue(
  kind: QueueKind.folder,
  title: 'Test',
  items: [for (var n = 1; n <= count; n++) _item(n)],
  playing: playing,
  loader: loader,
  hasMore: hasMore,
  random: Random(1),
  logger: logger,
  startTimer: timers?.start,
);

List<String> _bvids(PlayQueue queue) => [for (final item in queue.items) item.bvid];

/// A folder of [pages] pages of [size] videos (BV1, BV2, ...), page 1 already loaded; [asked] records each page asked.
({PlayQueue queue, List<int> asked}) _folder({
  int pages = 3,
  int size = 2,
  String playing = 'BV1',
  FakeTimers? timers,
  Logger? logger,
  Set<int> failing = const {},
}) {
  final asked = <int>[];
  final queue = PlayQueue(
    kind: QueueKind.folder,
    title: 'Test',
    items: [for (var n = 1; n <= size; n++) _item(n)],
    hasMore: pages > 1,
    playing: playing,
    random: Random(2),
    startTimer: timers?.start,
    logger: logger,
    loader: (page) async {
      asked.add(page);
      if (failing.contains(page)) throw const BiliHTTPError(412);
      return (
        items: [for (var n = (page - 1) * size + 1; n <= page * size; n++) _item(n)],
        hasMore: page < pages,
      );
    },
  );
  return (queue: queue, asked: asked);
}

void main() {
  test('the next video follows the one playing, and the last has none unless it loops', () {
    final queue = _queue(playing: 'BV1');
    expect(queue.next()?.bvid, 'BV2');
    queue.setPlaying('BV3');
    expect(queue.next(), isNull);
    expect(queue.next(loop: true)?.bvid, 'BV1');
    expect(queue.previous()?.bvid, 'BV2');
  });

  test('倒序 turns the list and what comes next', () {
    final queue = _queue(playing: 'BV2')..setOrder(QueueOrder.reverse);
    expect([for (final item in queue.items) item.bvid], ['BV3', 'BV2', 'BV1']);
    expect(queue.next()?.bvid, 'BV1');
  });

  test('随机 keeps every video once and holds its order until the order is set again', () {
    final queue = _queue(count: 8, playing: 'BV1')..setOrder(QueueOrder.shuffle);
    final first = [for (final item in queue.items) item.bvid];
    expect(first.toSet(), {for (var n = 1; n <= 8; n++) 'BV$n'});
    expect([for (final item in queue.items) item.bvid], first);
  });

  test('a video that is not in the list has nothing after it', () {
    expect(_queue(playing: 'BV9').next(), isNull);
    expect(_queue().next(), isNull);
  });

  test('loading more adds the next page once, without videos already listed', () async {
    final asked = <int>[];
    final queue = _queue(
      hasMore: true,
      loader: (page) async {
        asked.add(page);
        return (items: [_item(3), _item(4)], hasMore: false);
      },
    );
    var notified = 0;
    queue.addListener(() => notified += 1);
    final loading = queue.loadMore();
    expect(queue.loading, isTrue);
    await queue.loadMore();
    await loading;
    expect(asked, [2]);
    expect([for (final item in queue.items) item.bvid], ['BV1', 'BV2', 'BV3', 'BV4']);
    expect(queue.hasMore, isFalse);
    expect(notified, 2);
    await queue.loadMore();
    expect(asked, [2]);
  });

  test('随机 starts from the video playing, so a pass from it reaches every video once', () {
    final queue = _queue(count: 8, playing: 'BV5')..setOrder(QueueOrder.shuffle);
    expect(queue.items.first.bvid, 'BV5');
    final seen = <String>[];
    for (var item = queue.items.first; ; item = queue.next()!) {
      seen.add(item.bvid);
      queue.setPlaying(item.bvid);
      if (queue.next() == null) break;
    }
    expect(seen.toSet(), hasLength(8));
    expect(seen, hasLength(8));
  });

  test('a failed page logs one line without its text, stops the paging for good and keeps what came', () async {
    final logs = MemorySink();
    final folder = _folder(failing: {2}, logger: Logger(session: 'test')..add(logs));
    final queue = folder.queue;
    await queue.loadMore();
    expect(folder.asked, [2]);
    expect(queue.hasMore, isFalse, reason: 'the sheet shows its end rather than asking again');
    expect(queue.loading, isFalse);
    expect(_bvids(queue), ['BV1', 'BV2']);
    final failed = logs.events.where((event) => event.msg == 'queue page failed').toList();
    expect(failed, hasLength(1));
    expect(failed.single.f.map((key, value) => MapEntry(key, value.toJson())), {
      'kind': 'folder',
      'page': 2,
      'error': 'BiliHTTPError',
      'code': 412,
    });

    await queue.loadMore();
    queue.setPlaying('BV2');
    expect(await queue.fetchNext(), isNull);
    queue.setOrder(QueueOrder.reverse);
    await settle();
    expect(folder.asked, [2], reason: 'never a retry');
  });

  test('a load that throws something else logs its type alone', () async {
    final logs = MemorySink();
    final queue = _queue(
      hasMore: true,
      logger: Logger(session: 'test')..add(logs),
      loader: (page) async => throw Exception('https://api.bilibili.com/x/v3/fav/resource/list?media_id=1'),
    );
    await queue.loadMore();
    final line = logs.events.singleWhere((event) => event.msg == 'queue page failed');
    expect(line.f['error']?.toJson(), '_Exception');
    expect(line.f.containsKey('code'), isFalse);
  });

  group('倒序 and 随机 over a folder with more pages', () {
    late FakeTimers timers;

    setUp(() => timers = FakeTimers());

    Future<void> gap() async {
      timers.activeWith(PlayQueue.pageGap)!.fire();
      await settle();
    }

    test('load the rest first: a page at once, then one a second, loading meanwhile', () async {
      final folder = _folder(timers: timers);
      final queue = folder.queue..setOrder(QueueOrder.reverse);
      expect(queue.loading, isTrue);
      await settle();
      expect(folder.asked, [2]);
      expect(timers.activeWith(PlayQueue.pageGap), isNotNull, reason: 'the next call waits a second');
      expect(_bvids(queue), ['BV4', 'BV3', 'BV2', 'BV1']);
      await gap();
      expect(folder.asked, [2, 3]);
      expect(queue.hasMore, isFalse);
      expect(queue.loading, isFalse);
      expect(_bvids(queue).first, 'BV6', reason: "the list's true last comes first");
      expect(timers.active, isEmpty);
    });

    test('at most ${PlayQueue.restPagesPerRun} pages a run; the sheet asking again goes on', () async {
      final folder = _folder(pages: 30, size: 1, timers: timers);
      final queue = folder.queue..setOrder(QueueOrder.reverse);
      await settle();
      for (var n = 1; n < PlayQueue.restPagesPerRun; n++) {
        await gap();
      }
      expect(folder.asked, [for (var page = 2; page <= 11; page++) page]);
      expect(queue.loading, isFalse);
      expect(queue.hasMore, isTrue);
      expect(timers.active, isEmpty, reason: 'the run is over');

      unawaited(queue.loadMore());
      await settle();
      expect(folder.asked.last, 12);
      expect(queue.loading, isTrue);
      queue.dispose();
    });

    test('a failure stops the run there, keeping the pages that came', () async {
      final folder = _folder(pages: 5, timers: timers, failing: {3});
      final queue = folder.queue..setOrder(QueueOrder.shuffle);
      await settle();
      await gap();
      expect(folder.asked, [2, 3]);
      expect(queue.loading, isFalse);
      expect(queue.hasMore, isFalse);
      expect(timers.active, isEmpty);
      expect(queue.items.map((item) => item.bvid).toSet(), {'BV1', 'BV2', 'BV3', 'BV4'});
    });

    test('back to 正序, the run stops', () async {
      final folder = _folder(pages: 5, timers: timers);
      final queue = folder.queue..setOrder(QueueOrder.reverse);
      await settle();
      queue.setOrder(QueueOrder.forward);
      await gap();
      expect(folder.asked, [2]);
      expect(queue.loading, isFalse);
      expect(queue.hasMore, isTrue);
    });

    test('a queue let go mid-run asks nothing more and tells no one', () async {
      final folder = _folder(pages: 5, timers: timers);
      final queue = folder.queue..setOrder(QueueOrder.reverse);
      await settle();
      var notified = 0;
      queue
        ..addListener(() => notified += 1)
        ..dispose();
      await settle();
      expect(folder.asked, [2]);
      expect(timers.active, isEmpty);
      expect(notified, 0);
    });

    test('随机 keeps the order played so far; videos that come in go after the one playing', () async {
      final folder = _folder(pages: 3, size: 4, playing: 'BV2', timers: timers);
      final queue = folder.queue..setOrder(QueueOrder.shuffle);
      final before = _bvids(queue);
      expect(before.first, 'BV2');
      queue.setPlaying(before[2]);
      await settle();
      await gap();
      final after = _bvids(queue);
      expect(after, hasLength(12));
      expect(after.take(3), before.take(3), reason: 'nothing already played moves');
      expect(after.skip(3).toSet(), {...before.skip(3), for (var n = 5; n <= 12; n++) 'BV$n'});

      final played = [...after.take(3)];
      for (var item = queue.next(); item != null; item = queue.next()) {
        played.add(item.bvid);
        queue.setPlaying(item.bvid);
      }
      expect(played.toSet(), hasLength(12), reason: 'no video twice before the list is through');
      expect(played, hasLength(12));
    });
  });

  group('the next video on a page not loaded yet', () {
    test('is loaded before the next is answered', () async {
      final gate = Completer<void>();
      final asked = <int>[];
      final queue = _queue(
        count: 2,
        playing: 'BV2',
        hasMore: true,
        loader: (page) async {
          asked.add(page);
          await gate.future;
          return (items: [_item(3)], hasMore: false);
        },
      );
      expect(queue.nextOnLaterPage, isTrue);
      expect(queue.next(), isNull);
      QueueItem? answer;
      unawaited(queue.fetchNext().then((item) => answer = item));
      await settle();
      expect(asked, [2]);
      expect(answer, isNull, reason: 'waits for the page');
      gate.complete();
      await settle();
      expect(answer?.bvid, 'BV3');
      expect(queue.nextOnLaterPage, isFalse);
    });

    test('a page already on its way is waited for, not asked again', () async {
      final gate = Completer<void>();
      final asked = <int>[];
      final queue = _queue(
        count: 2,
        playing: 'BV2',
        hasMore: true,
        loader: (page) async {
          asked.add(page);
          await gate.future;
          return (items: [_item(3)], hasMore: false);
        },
      );
      unawaited(queue.loadMore());
      final next = queue.fetchNext();
      gate.complete();
      expect((await next)?.bvid, 'BV3');
      expect(asked, [2]);
    });

    test('nothing is asked while the next is loaded, nor in 倒序, whose next is always loaded', () async {
      final asked = <int>[];
      Future<QueuePage> loader(int page) async {
        asked.add(page);
        return (items: <QueueItem>[], hasMore: true);
      }

      expect((await _queue(playing: 'BV1', hasMore: true, loader: loader).fetchNext())?.bvid, 'BV2');
      expect(asked, isEmpty);
      final reversed = _queue(playing: 'BV1', hasMore: true, loader: loader, timers: FakeTimers());
      reversed.setOrder(QueueOrder.reverse);
      await settle();
      asked.clear();
      expect(reversed.hasMore, isTrue);
      expect(reversed.nextOnLaterPage, isFalse);
      expect(await reversed.fetchNext(), isNull, reason: 'BV1 ends 倒序');
      expect(asked, isEmpty);
      reversed.dispose();
    });
  });

  test('a copy keeps the videos, the order, the paging and the one playing, and goes on its own', () async {
    final folder = _folder(pages: 3, playing: 'BV2', timers: FakeTimers());
    final queue = folder.queue..setOrder(QueueOrder.shuffle);
    await settle();
    final copy = queue.copy();
    expect(copy.items, queue.items);
    expect(copy.order, QueueOrder.shuffle);
    expect(copy.playing, 'BV2');
    expect(copy.hasMore, isTrue);
    expect(copy.total, queue.total);
    queue.dispose();
    expect(() => ChangeNotifier.debugAssertNotDisposed(queue), throwsFlutterError);
    copy.setOrder(QueueOrder.forward);
    await copy.loadMore();
    expect(folder.asked, [2, 3], reason: 'the copy asks the page after the ones it was handed');
    expect(_bvids(copy), ['BV1', 'BV2', 'BV3', 'BV4', 'BV5', 'BV6']);
    copy.dispose();
  });
}
