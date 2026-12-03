import 'package:bilifast/player_ui/panels/episodes_panel.dart';
import 'package:bilifast/shared/theme.dart';
import 'package:bilifast/video/intro/collection_row.dart' show PlayingBars;
import 'package:bilifast/video/player_session.dart' show Episode;
import 'package:bilifast/video/queue/play_queue.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_player_session.dart';

QueueItem _item(int n) =>
    QueueItem(bvid: 'BV$n', title: '视频 $n', ownerName: 'UP $n', duration: 60, views: 1000 * n, danmaku: n);

/// Landscape's 选集 on a page with a queue (298), in a frame of its own height as 298's strip, and in today's panel
/// scroll.
void main() {
  setUp(() {
    PlayingBars.debugHoldStill = true;
    addTearDown(() => PlayingBars.debugHoldStill = false);
  });

  late FakePlayerSession session;
  late int closed;

  PlayQueue queue({int count = 3, bool hasMore = false, QueueLoader? loader}) => PlayQueue(
    kind: QueueKind.folder,
    title: 'Test',
    items: [for (var n = 1; n <= count; n++) _item(n)],
    playing: 'BV2',
    hasMore: hasMore,
    loader: loader,
  );

  Future<void> show(WidgetTester tester, PlayQueue? queue, {bool bounded = true, bool settle = true}) async {
    tester.view
      ..physicalSize = const Size(956, 440)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    session = FakePlayerSession()..queue = queue;
    closed = 0;
    final panel = EpisodesPanel(session: session, close: () => closed += 1);
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          color: QueueTheme.panelFill,
          child: Align(
            alignment: Alignment.centerRight,
            child: SizedBox(
              width: QueueTheme.panelWidth * 956,
              child: bounded ? panel : SingleChildScrollView(child: panel),
            ),
          ),
        ),
      ),
    );
    // With more to come the end's spinner turns, and nothing settles.
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump(const Duration(seconds: 1));
    }
  }

  testWidgets('298: the header, the queue\'s rows in the night palette and 内容到底啦', (tester) async {
    await show(tester, queue());
    expect(find.text('选集'), findsOneWidget);
    for (var n = 1; n <= 3; n++) {
      expect(find.byKey(ValueKey('queue-panel-row-BV$n')), findsOneWidget);
    }
    expect(find.text('内容到底啦'), findsOneWidget);
    final playing = tester.widget<RichText>(find.textContaining('视频 2', findRichText: true));
    expect(playing.text.style?.color, QueueTheme.panelPlaying);
    final other = tester.widget<RichText>(find.textContaining('视频 1', findRichText: true));
    expect(other.text.style?.color, QueueTheme.panelText);
    expect(find.byType(PlayingBars), findsOneWidget);
    expect(find.text('1'), findsNothing, reason: 'no danmaku count');
    expect(find.byKey(const ValueKey('queue-row-more-BV1')), findsNothing, reason: 'no ⋮');
    final first = tester.getRect(find.byKey(const ValueKey('queue-panel-row-BV1')));
    expect(first.top, QueueTheme.panelHeaderHeight);
    expect(first.left, 956 - QueueTheme.panelWidth * 956);
  });

  testWidgets('a row\'s tap plays it and closes; the one playing only closes', (tester) async {
    await show(tester, queue());
    await tester.tap(find.byKey(const ValueKey('queue-panel-row-BV3')));
    expect(session.calls, ['playQueued BV3']);
    expect(closed, 1);
    await tester.tap(find.byKey(const ValueKey('queue-panel-row-BV2')));
    expect(session.calls, ['playQueued BV3']);
    expect(closed, 2);
  });

  testWidgets('in its own frame the rows scroll under the header and the end asks for more', (tester) async {
    final asked = <int>[];
    await show(
      tester,
      queue(
        count: 10,
        hasMore: true,
        loader: (page) async {
          asked.add(page);
          return (items: [_item(11)], hasMore: false);
        },
      ),
      settle: false,
    );
    expect(asked, isEmpty);
    await tester.drag(find.byKey(const ValueKey('queue-panel-row-BV3')), const Offset(0, -900));
    await tester.pump(const Duration(seconds: 1));
    expect(asked, [2]);
    await tester.pumpAndSettle();
    expect(tester.getRect(find.text('选集')).top, lessThan(QueueTheme.panelHeaderHeight), reason: 'the header stays');
    await tester.drag(find.byKey(const ValueKey('queue-panel-row-BV8')), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('queue-panel-row-BV11')), findsOneWidget);
  });

  testWidgets('in the panel\'s scroll the rows go with it, and its end asks for more too', (tester) async {
    final asked = <int>[];
    await show(
      tester,
      queue(
        count: 10,
        hasMore: true,
        loader: (page) async {
          asked.add(page);
          return (items: [_item(11)], hasMore: false);
        },
      ),
      bounded: false,
      settle: false,
    );
    await tester.drag(find.byKey(const ValueKey('queue-panel-row-BV3')), const Offset(0, -900));
    await tester.pump(const Duration(seconds: 1));
    expect(asked, [2]);
    await tester.pumpAndSettle();
  });

  testWidgets('without a queue it lists the parts as before', (tester) async {
    await show(tester, null);
    session
      ..episodes = const [
        Episode(bvid: 'BV9', cid: 1, title: 'P1 开场', current: true),
        Episode(bvid: 'BV9', cid: 2, title: 'P2 正片', current: false),
      ]
      ..changed();
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: SingleChildScrollView(
            child: EpisodesPanel(session: session, close: () {}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('P2 正片'), findsOneWidget);
    expect(find.text('内容到底啦'), findsNothing);
    expect(find.byKey(const ValueKey('queue-panel-row-BV1')), findsNothing);
  });
}
