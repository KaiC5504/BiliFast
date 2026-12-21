import 'package:bilifast/offline/fake_offline_library.dart';
import 'package:bilifast/offline/offline_models.dart';
import 'package:bilifast/offline/page/offline_folder_list.dart';
import 'package:bilifast/offline/page/offline_page_body.dart' show OfflinePageHeader;
import 'package:bilifast/offline/page/offline_playback.dart';
import 'package:bilifast/player/bili_player.dart' show PlayerStatus;
import 'package:bilifast/shared/cover_placeholder.dart';
import 'package:bilifast/shared/theme.dart';
import 'package:bilifast/video/intro/collection_row.dart' show PlayingBars;
import 'package:bilifast/video/queue/play_queue.dart' show QueueOrder;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsAction;
import 'package:flutter_test/flutter_test.dart';

import 'page_line_support.dart';

/// An offline page's list while it plays through a line of 离线缓存: the line's parts alone, as the queue's sheet lists
/// a 收藏夹 (296), from the phone.
void main() {
  late FakeOfflineLibrary library;
  late TitledLine line;
  late ValueNotifier<PlayerStatus> status;
  late List<String> calls;

  Future<void> show(
    WidgetTester tester, {
    int cid = 7006,
    String title = '默认收藏夹',
    int? playing = 7006,
    double height = 956,
    FakeOfflineLibrary? parts,
    Map<int, String> covers = const {},
  }) async {
    tester.view
      ..physicalSize = Size(440, height)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    library = parts ?? FakeOfflineLibrary.demo();
    line = TitledLine(OfflinePlaylist(library, cid: cid), title, covers: covers);
    status = ValueNotifier(PlayerStatus.playing);
    calls = [];
    await tester.pumpWidget(
      MaterialApp(
        home: OfflineFolderList(
          library: library,
          playlist: line,
          playing: playing,
          status: status,
          onPlay: (item) => calls.add('play ${item.cid}'),
          onMore: (item) => calls.add('more ${item.cid}'),
        ),
      ),
    );
    await tester.pump();
  }

  Finder row(int cid) => find.byKey(ValueKey('offline-line-row-$cid'));

  Finder inRow(int cid, Finder finder) => find.descendant(of: row(cid), matching: finder);

  List<int> rows(WidgetTester tester) => [
    for (final row in tester.widgetList<OfflineLineRow>(find.byType(OfflineLineRow))) row.part.cid,
  ];

  testWidgets('the line\'s parts alone, under its name, N个视频 and 选集, then 内容到底啦', (tester) async {
    await show(tester);
    expect(rows(tester), [7006, 7005]);
    for (final other in [7001, 7002, 7003]) {
      expect(row(other), findsNothing, reason: 'another line or a part alone');
    }
    expect(find.text('默认收藏夹'), findsOneWidget);
    expect(find.text('2个视频'), findsOneWidget);
    expect(find.text('选集'), findsOneWidget);
    expect(find.text('正序'), findsOneWidget);
    expect(find.text('内容到底啦'), findsOneWidget);
    expect(find.byKey(const ValueKey('queue-sheet-fold')), findsNothing, reason: 'nothing folds it');
    expect(find.byKey(const ValueKey('queue-sheet-like')), findsNothing, reason: '👍 needs Bilibili');
    expect(find.textContaining('创建者'), findsNothing);
    // 296's places, the band's 42 standing in for the sheet's grabber and title row: 选集 21 into its row, the first
    // cover 12 under it.
    final top = tester.getTopLeft(find.byKey(const ValueKey('offline-line'))).dy;
    expect(tester.getCenter(find.text('默认收藏夹')).dy - top, closeTo(QueueTheme.lineTitleCentre, 1));
    expect(tester.getRect(row(7006)).top - top, 42 + 27 + 42);
    expect(tester.getRect(row(7005)).top - tester.getRect(row(7006)).top, closeTo(QueueTheme.rowExtent, 0.01));
  });

  testWidgets('a row: the cover from the phone with its length, the title, the uploader and the size', (tester) async {
    await show(tester, cid: 7002, title: '星铁', playing: null, covers: {7002: '/covers/7002.jpg'});
    expect(rows(tester), [7002, 7001]);
    expect(inRow(7002, find.text('03:39')), findsOneWidget);
    expect(inRow(7002, find.textContaining('真珠虚照怎么抽', findRichText: true)), findsOneWidget);
    expect(inRow(7002, find.text('问寒不留白')), findsOneWidget);
    final vip = tester.widget<Text>(inRow(7001, find.byKey(const ValueKey('queue-row-note'))));
    expect(vip.data, '大会员专享 · 75.0M');
    expect(vip.style?.color, OfflinePageTheme.vip);
    final saved = tester.widget<Image>(inRow(7002, find.byType(Image)).first);
    expect(((saved.image as ResizeImage).imageProvider as FileImage).file.path, '/covers/7002.jpg');
    expect(inRow(7001, find.byType(CoverPlaceholder)), findsOneWidget, reason: 'no cover saved, and no download');

    await show(tester);
    final plain = tester.widget<Text>(inRow(7006, find.byKey(const ValueKey('queue-row-note'))));
    expect(plain.data, '25.0M');
    expect(plain.style?.color, BiliColors.secondaryText);
  });

  testWidgets('the order control turns the line 正序 → 倒序 → 随机 → 正序, through the playlist', (tester) async {
    await show(tester);
    await tester.tap(find.byKey(const ValueKey('queue-sheet-order')));
    await tester.pump();
    expect(line.orders, [QueueOrder.reverse]);
    expect(find.text('倒序'), findsOneWidget);
    expect(rows(tester), [7005, 7006]);

    await tester.tap(find.byKey(const ValueKey('queue-sheet-order')));
    await tester.pump();
    expect(find.text('随机'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('queue-sheet-order')));
    await tester.pump();
    expect(line.orders, [QueueOrder.reverse, QueueOrder.shuffle, QueueOrder.forward]);
    expect(find.text('正序'), findsOneWidget);
    expect(rows(tester), [7006, 7005]);

    final control = tester.getSemantics(find.byKey(const ValueKey('queue-sheet-order')));
    expect(control.label, '正序');
    expect(control.getSemanticsData().hasAction(SemanticsAction.tap), isTrue, reason: 'pressed through accessibility');
  });

  testWidgets('the part playing is pink after the bars, which hold still while the player doesn\'t play', (
    tester,
  ) async {
    await show(tester, playing: 7005);
    final playing = tester.widget<RichText>(inRow(7005, find.textContaining('星穹铁道', findRichText: true)));
    expect(playing.text.style?.color, QueueTheme.playing);
    final other = tester.widget<RichText>(inRow(7006, find.textContaining('绯英', findRichText: true)));
    expect(other.text.style?.color, BiliColors.text);
    expect(inRow(7005, find.byType(PlayingBars)), findsOneWidget);
    expect(find.byType(PlayingBars), findsOneWidget);

    bool still() => MediaQuery.disableAnimationsOf(tester.element(find.byType(PlayingBars)));
    expect(still(), isFalse);
    status.value = PlayerStatus.paused;
    await tester.pump();
    expect(still(), isTrue);
    status.value = PlayerStatus.playing;
    await tester.pump();
    expect(still(), isFalse);
  });

  testWidgets('a tap plays the part, ⋮ opens its sheet', (tester) async {
    await show(tester);
    await tester.tap(row(7005));
    expect(calls, ['play 7005']);
    await tester.tap(inRow(7006, find.byKey(const ValueKey('queue-row-more-BV1fake00006'))));
    expect(calls, ['play 7005', 'more 7006']);
    final more = tester.getSemantics(inRow(7006, find.byKey(const ValueKey('queue-row-more-BV1fake00006'))));
    expect(more.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
  });

  testWidgets('选集 stays under the name while the rows scroll, N个视频 scrolling away', (tester) async {
    final parts = FakeOfflineLibrary(
      items: [
        for (var n = 1; n <= 8; n++)
          OfflineItem(
            request: OfflineRequest(
              bvid: 'BV1line0000$n',
              aid: 8000 + n,
              cid: 8000 + n,
              title: '视频 $n',
              duration: 60,
              cover: '',
              ownerMid: 1,
              ownerName: '火播君',
              favFolder: const OfflineFavFolder(id: 5001, title: '默认收藏夹'),
            ),
            state: OfflineState.done,
            addedAt: DateTime(2026, 10, 30, 17, n),
            bytes: 1048576 * n,
          ),
      ],
    );
    await show(tester, cid: 8001, playing: 8008, height: 400, parts: parts);
    final top = tester.getTopLeft(find.byKey(const ValueKey('offline-line'))).dy;
    expect(rows(tester).first, 8008, reason: 'newest favourite first');
    expect(find.text('8个视频').hitTestable(), findsOneWidget);
    await tester.drag(find.byKey(const ValueKey('offline-line-list')), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byKey(const ValueKey('queue-sheet-section'))).top - top, QueueTheme.lineTitleRowHeight);
    expect(tester.getCenter(find.text('默认收藏夹')).dy - top, closeTo(QueueTheme.lineTitleCentre, 1));
    expect(find.text('8个视频').hitTestable(), findsNothing, reason: 'scrolled away');
  });

  testWidgets('it opens on the part playing, under 选集', (tester) async {
    final parts = FakeOfflineLibrary(
      items: [
        for (var n = 1; n <= 8; n++)
          OfflineItem(
            request: OfflineRequest(
              bvid: 'BV1line0000$n',
              aid: 8000 + n,
              cid: 8000 + n,
              title: '视频 $n',
              duration: 60,
              cover: '',
              ownerMid: 1,
              ownerName: '火播君',
              favFolder: const OfflineFavFolder(id: 5001, title: '默认收藏夹'),
            ),
            state: OfflineState.done,
            addedAt: DateTime(2026, 10, 30, 17, n),
            bytes: 1048576,
          ),
      ],
    );
    await show(tester, cid: 8001, playing: 8004, height: 400, parts: parts);
    await tester.pump();
    final section = tester.getRect(find.byKey(const ValueKey('queue-sheet-section')));
    expect(tester.getRect(row(8004)).top, closeTo(section.bottom, 0.01));
  });

  testWidgets('before the page has its session the band has no count, as its list has no rows', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: OfflinePageHeader(count: null, danmakuOn: true, onToggleDanmaku: null, onSendDanmaku: () {})),
    );
    expect(find.text('离线缓存'), findsOneWidget);
    expect(find.byKey(const ValueKey('offline-count')), findsNothing);
  });

  testWidgets('a download\'s progress and a saved position leave the rows as they were', (tester) async {
    await show(tester);
    final before = tester.widget(row(7006));
    final part = library.items.firstWhere((item) => item.state == OfflineState.downloading);
    library
      ..put(part.copyWith(bytes: part.bytes + 2400000))
      ..put(library.item(7006)!.copyWith(position: 40));
    await tester.pump();
    expect(identical(tester.widget(row(7006)), before), isTrue);
  });
}
