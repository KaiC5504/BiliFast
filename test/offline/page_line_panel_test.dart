import 'package:bili_core/devlog.dart';
import 'package:bilifast/account/keychain_store.dart';
import 'package:bilifast/app/app_environment.dart';
import 'package:bilifast/app/app_scope.dart';
import 'package:bilifast/home/recent_store.dart';
import 'package:bilifast/offline/fake_offline_library.dart';
import 'package:bilifast/offline/offline_models.dart';
import 'package:bilifast/offline/offline_prefs.dart';
import 'package:bilifast/offline/page/offline_line_list.dart' show OfflineLineRow;
import 'package:bilifast/offline/page/offline_playback.dart';
import 'package:bilifast/player_ui/panels/episodes_panel.dart';
import 'package:bilifast/shared/cover_placeholder.dart';
import 'package:bilifast/shared/theme.dart';
import 'package:bilifast/video/player_session.dart' show Episode, SessionPlaylist;
import 'package:bilifast/video/queue/play_queue.dart' show QueueOrder;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app/fake_keychain.dart';
import '../playback/fakes.dart';
import '../support/fake_player_session.dart';
import 'page_line_support.dart';

/// Landscape's 选集 on an offline page playing through a line of 离线缓存: 298's strip, as a 收藏夹's queue lists it,
/// from the phone.
void main() {
  late FakeOfflineLibrary library;
  late TitledLine line;
  late FakePlayerSession session;
  late int closed;

  Future<void> host(
    WidgetTester tester,
    SessionPlaylist playlist, {
    required FakeOfflineLibrary parts,
    required int playing,
    bool pad = false,
  }) async {
    tester.view
      ..physicalSize = pad ? const Size(1194, 834) : const Size(956, 440)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    library = parts;
    session = FakePlayerSession()
      ..offline = true
      ..playlist = playlist
      ..episodes = [
        for (final episode in playlist.episodes)
          Episode(
            bvid: episode.bvid,
            cid: episode.cid,
            title: episode.title,
            current: episode.cid == playing,
            duration: episode.duration,
          ),
      ];
    closed = 0;
    final logger = Logger(session: 'test');
    final services = AppServices(
      environment: await AppEnvironment.load(
        keychain: FakeKeychain(const StoredCookies(Canned.cookies)),
        http: Canned.http(),
        logger: logger,
      ),
      playback: AppPlayback(() async => throw StateError('no player in this test')),
      recents: await RecentStore.load(null, logger: logger),
      offline: library,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: AppScope(
          services: services,
          child: Material(
            color: QueueTheme.panelFill,
            child: Align(
              alignment: Alignment.centerRight,
              child: SizedBox(
                width: QueueTheme.panelWidth * 956,
                child: EpisodesPanel(session: session, close: () => closed += 1),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> show(WidgetTester tester, {int playing = 7001, String? title = '星铁', bool pad = false}) async {
    final parts = FakeOfflineLibrary.demo();
    final playlist = OfflinePlaylist(parts, cid: playing, prefs: OfflinePrefs.memory());
    await host(
      tester,
      title == null ? playlist : line = TitledLine(playlist, title),
      parts: parts,
      playing: playing,
      pad: pad,
    );
  }

  Finder row(int cid) => find.byKey(ValueKey('queue-panel-row-$cid'));

  List<int> rows(WidgetTester tester) => [
    for (final row in tester.widgetList<OfflineLineRow>(find.byType(OfflineLineRow))) row.part.cid,
  ];

  testWidgets('298\'s strip: the header with the line\'s order, its parts from the phone and 内容到底啦', (tester) async {
    await show(tester);
    expect(EpisodesPanel.queueStrip(session), isTrue);
    expect(find.text('选集'), findsOneWidget);
    expect(find.text('正序'), findsOneWidget);
    expect(find.byKey(const ValueKey('queue-panel-list')), findsOneWidget);
    expect(rows(tester), [7002, 7001]);
    expect(find.byKey(const ValueKey('queue-panel-row-7003')), findsNothing);
    expect(find.text('内容到底啦'), findsOneWidget);
    expect(tester.widget<OfflineLineRow>(row(7001)).playing, isTrue);
    expect(tester.widget<OfflineLineRow>(row(7002)).playing, isFalse);
    final title = tester.widget<RichText>(find.textContaining('终末命途', findRichText: true));
    expect(title.text.style?.color, QueueTheme.panelPlaying);
    expect(find.descendant(of: row(7002), matching: find.byType(CoverPlaceholder)), findsOneWidget);
    expect(find.text('大会员专享 · 9.6M'), findsOneWidget);
    expect(find.text('问寒不留白'), findsNWidgets(2));
    expect(find.byKey(const ValueKey('queue-row-more-BV1fake00002')), findsNothing, reason: 'no ⋮, as 298');
    expect(tester.getRect(row(7002)).top, QueueTheme.panelHeaderHeight);
    expect(
      find.descendant(of: row(7002), matching: find.byKey(const ValueKey('queue-row-progress'))),
      findsOneWidget,
      reason: 'watched to 3 s',
    );
  });

  testWidgets('大会员专享 takes the always-dark panel\'s pink, not the light theme\'s', (tester) async {
    await show(tester);
    final note = tester.widget<Text>(
      find.descendant(of: row(7002), matching: find.byKey(const ValueKey('queue-row-note'))),
    );
    expect(note.data, '大会员专享 · 9.6M');
    expect(note.style?.color, QueueTheme.panelPlaying);
    expect(note.style?.color, isNot(BiliColors.pink));
  });

  testWidgets('the order control turns the line through the playlist', (tester) async {
    await show(tester);
    await tester.tap(find.byKey(const ValueKey('queue-sheet-order')));
    await tester.pumpAndSettle();
    expect(line.orders, [QueueOrder.reverse]);
    expect(find.text('倒序'), findsOneWidget);
    expect(rows(tester), [7001, 7002]);
  });

  testWidgets('a refused save turns the order back and says 设置失败，请稍后重试', (tester) async {
    final parts = FakeOfflineLibrary.demo();
    final playlist = OfflinePlaylist(parts, cid: 7001, prefs: RefusingPrefs());
    addTearDown(playlist.dispose);
    await host(tester, playlist, parts: parts, playing: 7001);
    await tester.tap(find.byKey(const ValueKey('queue-sheet-order')));
    await tester.pump();
    expect(find.text('倒序'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.text('正序'), findsOneWidget);
    expect(rows(tester), [7002, 7001]);
    expect(find.text('设置失败，请稍后重试'), findsOneWidget);
    // The toast's fade in, its two seconds and its fade out, each on its own pump.
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
  });

  testWidgets('a row\'s tap plays that part and closes; the one playing only closes', (tester) async {
    await show(tester);
    await tester.tap(row(7002));
    expect(session.calls, ['playEpisode BV1fake00002 7002']);
    expect(closed, 1);
    await tester.tap(row(7001));
    expect(session.calls, ['playEpisode BV1fake00002 7002']);
    expect(closed, 2);
  });

  testWidgets('it opens on the part playing and brings it back after the first turn of the order', (tester) async {
    final parts = FakeOfflineLibrary(
      items: [
        for (var n = 1; n <= 12; n++)
          OfflineItem(
            request: OfflineRequest(
              bvid: 'BV1line${n.toString().padLeft(5, '0')}',
              aid: 8000 + n,
              cid: 8000 + n,
              title: '视频 $n',
              duration: 60,
              cover: '',
              ownerMid: 1,
              ownerName: '火播君',
              favFolder: OfflineFavFolder(id: 5001, title: '默认收藏夹', favouritedAt: 1700000000 + n),
            ),
            state: OfflineState.done,
            addedAt: DateTime(2026, 10, 30, 17, n),
            bytes: 1048576,
          ),
      ],
    );
    final prefs = OfflinePrefs.memory();
    final playlist = OfflinePlaylist(parts, cid: 8003, prefs: prefs);
    addTearDown(playlist.dispose);
    await host(tester, playlist, parts: parts, playing: 8003);
    bool inSight() {
      final list = tester.getRect(find.byKey(const ValueKey('queue-panel-list')));
      if (row(8003).evaluate().isEmpty) return false;
      final rect = tester.getRect(row(8003));
      return rect.top >= list.top - 0.01 && rect.bottom <= list.bottom + 0.01;
    }

    expect(inSight(), isTrue, reason: 'opens on it, the 10th of 12');
    // At the end, where the turn would leave it third, out of sight.
    await tester.drag(find.byKey(const ValueKey('queue-panel-list')), const Offset(0, -3000));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('queue-sheet-order')));
    await tester.pumpAndSettle();
    expect(prefs.lineOrder('f5001'), LineOrder.reverse);
    expect(inSight(), isTrue, reason: 'back in sight after the first turn');
  });

  testWidgets('a part alone keeps the cards, and so does the iPad', (tester) async {
    await show(tester, playing: 7003, title: null);
    expect(EpisodesPanel.queueStrip(session), isFalse);
    expect(find.byKey(const ValueKey('queue-panel-list')), findsNothing);
    expect(find.text('选集'), findsOneWidget);

    await show(tester, pad: true);
    expect(find.byKey(const ValueKey('queue-panel-list')), findsNothing);
    expect(find.byType(OfflineLineRow), findsNothing);
  });
}
