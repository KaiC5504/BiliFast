import 'dart:math';

import 'package:bilifast/video/queue/play_queue.dart';
import 'package:flutter_test/flutter_test.dart';

QueueItem _item(int n) => QueueItem(bvid: 'BV$n', title: 'video $n');

PlayQueue _queue({int count = 3, String? playing, QueueLoader? loader, bool hasMore = false}) => PlayQueue(
  kind: QueueKind.folder,
  title: 'Test',
  items: [for (var n = 1; n <= count; n++) _item(n)],
  playing: playing,
  loader: loader,
  hasMore: hasMore,
  random: Random(1),
);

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
}
