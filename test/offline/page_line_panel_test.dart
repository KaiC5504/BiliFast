import 'package:bili_core/devlog.dart';
import 'package:bilifast/account/keychain_store.dart';
import 'package:bilifast/app/app_environment.dart';
import 'package:bilifast/app/app_scope.dart';
import 'package:bilifast/home/recent_store.dart';
import 'package:bilifast/offline/fake_offline_library.dart';
import 'package:bilifast/offline/page/offline_folder_list.dart' show OfflineLineRow;
import 'package:bilifast/offline/page/offline_playback.dart';
import 'package:bilifast/player_ui/panels/episodes_panel.dart';
import 'package:bilifast/shared/cover_placeholder.dart';
import 'package:bilifast/shared/theme.dart';
import 'package:bilifast/video/page_session.dart';
import 'package:bilifast/video/player_session.dart' show Episode;
import 'package:bilifast/video/queue/play_queue.dart' show QueueOrder;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app/fake_keychain.dart';
import '../playback/fakes.dart';
import '../support/fake_player_session.dart';
import 'page_line_support.dart';

/// An offline page's session with its playlist, the rest a [FakePlayerSession].
class _LineSession extends FakePlayerSession implements PagePlayerSession {
  _LineSession(this.playlist);

  @override
  final SessionPlaylist playlist;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Landscape's 选集 on an offline page playing through a line of 离线缓存: 298's strip, as a 收藏夹's queue lists it,
/// from the phone.
void main() {
  late FakeOfflineLibrary library;
  late TitledLine line;
  late _LineSession session;
  late int closed;

  Future<void> show(WidgetTester tester, {int playing = 7001, String? title = '星铁', bool pad = false}) async {
    tester.view
      ..physicalSize = pad ? const Size(1194, 834) : const Size(956, 440)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    library = FakeOfflineLibrary.demo();
    final parts = OfflinePlaylist(library, cid: playing);
    final SessionPlaylist playlist = title == null ? parts : line = TitledLine(parts, title);
    session = _LineSession(playlist)
      ..offline = true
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

  Finder row(int cid) => find.byKey(ValueKey('queue-panel-row-$cid'));

  testWidgets('298\'s strip: the header with the line\'s order, its parts from the phone and 内容到底啦', (tester) async {
    await show(tester);
    expect(EpisodesPanel.queueStrip(session), isTrue);
    expect(find.text('选集'), findsOneWidget);
    expect(find.text('正序'), findsOneWidget);
    expect(find.byKey(const ValueKey('queue-panel-list')), findsOneWidget);
    expect(
      [for (final row in tester.widgetList<OfflineLineRow>(find.byType(OfflineLineRow))) row.part.cid],
      [7002, 7001],
    );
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
  });

  testWidgets('the order control turns the line through the playlist', (tester) async {
    await show(tester);
    await tester.tap(find.byKey(const ValueKey('queue-sheet-order')));
    await tester.pumpAndSettle();
    expect(line.orders, [QueueOrder.reverse]);
    expect(find.text('倒序'), findsOneWidget);
    expect(
      [for (final row in tester.widgetList<OfflineLineRow>(find.byType(OfflineLineRow))) row.part.cid],
      [7001, 7002],
    );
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
