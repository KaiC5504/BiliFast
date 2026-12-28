import 'dart:async';
import 'dart:math' as math;

import 'package:bili_core/api.dart'
    show Comment, CommentMember, CommentPicture, TextRun, VideoCard, VideoDetail, VideoOwner, VideoStat;
import 'package:bili_core/devlog.dart';
import 'package:bili_core/shared.dart' show ManualClock;
import 'package:bilifast/account/keychain_store.dart';
import 'package:bilifast/app/app_environment.dart';
import 'package:bilifast/app/app_scope.dart';
import 'package:bilifast/app/form_factor.dart';
import 'package:bilifast/app/route_observer.dart';
import 'package:bilifast/app/swipe_back_route.dart';
import 'package:bilifast/app/zoom_back_route.dart';
import 'package:bilifast/comments/comment_overlays.dart';
import 'package:bilifast/comments/comment_row.dart';
import 'package:bilifast/comments/comments_tab.dart';
import 'package:bilifast/comments/comments_model.dart';
import 'package:bilifast/comments/mention_picker.dart';
import 'package:bilifast/comments/picture_viewer.dart';
import 'package:bilifast/comments/thread_view.dart';
import 'package:bilifast/danmaku/danmaku_layer.dart';
import 'package:bilifast/danmaku/danmaku_overlays.dart';
import 'package:bilifast/device/device_controls.dart';
import 'package:bilifast/device/orientation.dart';
import 'package:bilifast/device/player_device.dart';
import 'package:bilifast/home/recent_store.dart';
import 'package:bilifast/playback/playback_controller.dart';
import 'package:bilifast/player/bili_player.dart';
import 'package:bilifast/player_ui/pad/pad_end_inline.dart';
import 'package:bilifast/player_ui/panels/panel_controller.dart';
import 'package:bilifast/player_ui/panels/panel_layer.dart';
import 'package:bilifast/player_ui/player_ui.dart';
import 'package:bilifast/shared/menu.dart';
import 'package:bilifast/shared/pad_island.dart';
import 'package:bilifast/shared/theme.dart';
import 'package:bilifast/space/uploader_sheet.dart';
import 'package:bilifast/space/uploader_tap.dart';
import 'package:bilifast/video/actions/action_overlays.dart';
import 'package:bilifast/video/actions/video_actions.dart';
import 'package:bilifast/video/fake_page_api.dart';
import 'package:bilifast/video/intro/intro_tab.dart';
import 'package:bilifast/video/intro/related_list.dart';
import 'package:bilifast/video/intro/uploader_row.dart';
import 'package:bilifast/video/pad/pad_body.dart';
import 'package:bilifast/video/page_details.dart';
import 'package:bilifast/video/page_session.dart';
import 'package:bilifast/video/page_tabs.dart';
import 'package:bilifast/video/player_prefs.dart';
import 'package:bilifast/video/player_session.dart';
import 'package:bilifast/video/video_page.dart';
import 'package:bilifast/video/video_player_area.dart';
import 'package:bilifast/video/video_route.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app/fake_keychain.dart';
import '../playback/fakes.dart';
import '../support/fake_player.dart';
import '../support/fake_player_session.dart';
import '../support/fake_video_actions.dart';
import '../support/look_alike.dart';
import '../support/stand_in_fonts.dart';
import 'mixed_lines.dart' show appTheme;

const bv = 'BV1GJ411x7h7';
const p1 = 137649199;

/// An iPad Pro 11" in points.
const wide = Size(1194, 834);
const tall = Size(834, 1194);

/// Where the islands are on it.
// 16:9 to the nearest whole pixel.
const widePlayer = Rect.fromLTWH(12, 32, 778, 437.5);
final wideInfo = Rect.fromLTRB(12, widePlayer.bottom + 12, 790, 822);
const wideLists = Rect.fromLTRB(802, 32, 1182, 822);
const tallPlayer = Rect.fromLTWH(12, 32, 810, 455.5);
final tallLists = Rect.fromLTRB(12, tallPlayer.bottom + 12, 822, 1182);

void main() {
  late PlaybackController controller;
  late FakePlayer player;
  late GlobalKey<NavigatorState> nav;
  late OrientationController orientation;
  late List<FakePlayerSession> sessions;
  late List<PlaybackController> controllers;
  var withActions = false;

  setUp(() {
    sessions = [];
    controllers = [];
  });

  PlayerSession fakeSession({
    required PlaybackController controller,
    required AppServices services,
    required SessionOpen open,
    required void Function(double seconds) onSeeked,
    required VoidCallback requestLogin,
    required VoidCallback willPlay,
  }) {
    final session = FakePlayerSession(player: controller.player as FakePlayer);
    sessions.add(session);
    return session;
  }

  PageDetails fakeDetails({
    required PlayerSession session,
    required AppServices services,
    required void Function(String message) toast,
    required VoidCallback requestLogin,
    required Listenable logins,
  }) => FakePageDetails(actions: withActions ? FakeVideoActions() : null);

  /// [systemFont] renders under the stand-ins for the iPad's system font, set once the app's font store has loaded.
  Future<void> host(WidgetTester tester, {bool landscape = true, bool phone = false, bool systemFont = false}) async {
    if (phone) {
      showAsPhone(tester);
    } else {
      showAsPad(tester, landscape: landscape);
      expect(FormFactor.device, FormFactor.pad, reason: 'the orientation rules are the iPad\'s');
    }
    final logger = Logger(session: 'test');
    final http = Canned.http()..routes['/x/click-interface/web/heartbeat'] = (200, '{"code":0,"message":"0"}');
    final environment = await AppEnvironment.load(
      keychain: FakeKeychain(const StoredCookies(Canned.cookies)),
      http: http,
      logger: logger,
    );
    await environment.refreshAccount();
    final time = ManualClock(10000);
    final now = DateTime.fromMillisecondsSinceEpoch((Canned.deadline - 1000) * 1000);
    PlaybackController make() {
      player = FakePlayer();
      controller = PlaybackController(
        client: environment.client,
        engine: FakeEngine(),
        player: player,
        clock: time.clock,
        now: () => now,
        startTimer: FakeTimers().start,
        logger: logger,
      );
      controllers.add(controller);
      return controller;
    }

    make();
    final playback = AppPlayback(() async => make());
    addTearDown(playback.dispose);
    orientation = OrientationController();
    final api = FakePageApi()..commentList = [for (var i = 1; i <= 30; i++) comment(300 + i)];
    final services = AppServices(
      environment: environment,
      playback: playback,
      recents: await RecentStore.load(null, logger: logger),
      device: PlayerDevice(orientation: orientation, controls: NoDeviceControls()),
      pageApi: api,
    );
    nav = services.navigator;
    if (systemFont) {
      final saved = BiliFonts.family;
      addTearDown(() => BiliFonts.family = saved);
      await tester.runAsync(loadSystemFontStandIns);
      BiliFonts.family = BiliFonts.system;
    }
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: nav,
        navigatorObservers: [pageRoutes],
        theme: appTheme(),
        builder: (context, child) => RepaintBoundary(
          key: const ValueKey('screen'),
          child: AppScope(services: services, child: child!),
        ),
        home: const SizedBox(),
      ),
    );
  }

  Future<void> frames(WidgetTester tester, [int n = 10]) async {
    for (var i = 0; i < n; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Widget page(VideoRoute route) => VideoPage(route: route, createSession: fakeSession, createDetails: fakeDetails);

  /// A page with its video known, its detail and related videos in, playing.
  Future<void> opened(WidgetTester tester) async {
    unawaited(
      nav.currentState!.push(
        SwipeBackPageRoute<void>(
          builder: (_) => page(const VideoRoute(bvid: bv, cid: p1, start: 0)),
        ),
      ),
    );
    await frames(tester, 20);
    sessions.single
      ..video = controller.video
      ..detail = detail(bv)
      ..related = [for (var i = 0; i < 20; i++) quietCard('BV1r$i')]
      ..changed();
    player.emit(const StatusChanged(PlayerStatus.playing));
    await frames(tester, 20);
  }

  Future<void> turn(WidgetTester tester, Size to) async {
    tester.view.physicalSize = to * 2;
    await frames(tester, 4);
  }

  Rect area(WidgetTester tester) => tester.getRect(find.byType(VideoPlayerArea));
  Rect at(WidgetTester tester, String key) => tester.getRect(find.byKey(ValueKey(key)));
  PlayerUi ui(WidgetTester tester) => tester.widget<PanelLayer>(find.byType(PanelLayer, skipOffstage: false)).ui;
  ScrollPosition listOf(WidgetTester tester, Type tab) => tester
      .state<ScrollableState>(find.descendant(of: find.byType(tab), matching: find.byType(Scrollable)).first)
      .position;

  Future<void> back(WidgetTester tester) async {
    unawaited(nav.currentState!.maybePop());
    await frames(tester, 20);
  }

  Future<void> showComments(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('tab-comments')));
    await frames(tester, 20);
  }

  void expectRect(Rect actual, Rect expected, {String? reason}) {
    for (final (a, b) in [
      (actual.left, expected.left),
      (actual.top, expected.top),
      (actual.right, expected.right),
      (actual.bottom, expected.bottom),
    ]) {
      expect(a, closeTo(b, 0.01), reason: '${reason ?? ''} $actual, not $expected');
    }
  }

  group('sideways', () {
    testWidgets('the player over the info card, 推荐 | 评论 in the card at the right', (tester) async {
      await host(tester);
      await opened(tester);
      expectRect(area(tester), widePlayer);
      expectRect(at(tester, 'pad-info'), wideInfo);
      expectRect(at(tester, 'pad-lists'), wideLists);
      expect(find.descendant(of: find.byKey(const ValueKey('pad-info')), matching: find.byType(IntroHead)), findsOne);
      expect(find.byType(PadRelatedColumn).hitTestable(), findsOneWidget);
      expect(find.byType(IntroTab), findsNothing);
      expect(find.text('推荐'), findsOneWidget);
      expect(find.text('评论 30'), findsOneWidget);
      expect(find.byType(PadDanmakuCapsule), findsOneWidget, reason: 'the info card\'s own');
      await showComments(tester);
      expect(find.byType(CommentsTab).hitTestable(), findsOneWidget);
      expect(find.byType(CommentWriteBar), findsOneWidget);
      expect(
        tester.getRect(find.byKey(const ValueKey('comment-field'))).bottom,
        lessThanOrEqualTo(834 - 20),
        reason: 'over the home indicator',
      );
      await back(tester);
    });

    testWidgets('paused and scrolled, the player keeps its size and nothing shrinks', (tester) async {
      await host(tester);
      await opened(tester);
      await showComments(tester);
      player.emit(const StatusChanged(PlayerStatus.paused));
      await frames(tester, 2);
      await tester.timedDragFrom(const Offset(1000, 700), const Offset(0, -400), const Duration(milliseconds: 300));
      await frames(tester);
      expect(listOf(tester, CommentsTab).pixels, greaterThan(100));
      expectRect(area(tester), widePlayer);
      expect(find.byKey(const ValueKey('collapse-bar')), findsNothing);
      await back(tester);
    });

    testWidgets('评论详情 rises in the card under the switch; a tap on 推荐 there closes it', (tester) async {
      await host(tester);
      await opened(tester);
      await showComments(tester);
      final overlays = tester.widget<CommentOverlays>(find.byType(CommentOverlays));
      overlays.callbacks.openThread(comment(301));
      await frames(tester, 20);
      expectRect(
        tester.getRect(find.byType(ThreadView)),
        Rect.fromLTRB(wideLists.left, wideLists.top + PadListsHeader.height, wideLists.right, wideLists.bottom),
      );
      expect(tester.getSize(find.byType(CommentOverlays)), wide, reason: 'its edge swipe starts at the screen\'s edge');
      await tester.tap(find.byKey(const ValueKey('tab-intro')));
      await frames(tester, 20);
      expect(find.byType(ThreadView), findsNothing);
      expect(find.byType(PadRelatedColumn).hitTestable(), findsOneWidget);
      await back(tester);
    });

    testWidgets('the uploader sheet fills the right card; a swipe from the screen\'s left edge closes it', (
      tester,
    ) async {
      await host(tester);
      await opened(tester);
      UploaderTap.maybeOf(tester.element(find.byType(IntroHead)))!(const UploaderRef(mid: 9, name: 'UP主', face: ''));
      await frames(tester, 20);
      expectRect(at(tester, 'uploader-sheet'), wideLists);
      expect(tester.takeException(), isNull);
      await tester.dragFrom(const Offset(4, 500), const Offset(700, 0));
      await frames(tester, 20);
      expect(find.byKey(const ValueKey('uploader-sheet')), findsNothing);
      expect(find.byType(VideoPage), findsOneWidget);
      await back(tester);
    });

    testWidgets('a detail that never came offers the retry in the info card', (tester) async {
      await host(tester);
      unawaited(
        nav.currentState!.push(
          SwipeBackPageRoute<void>(
            builder: (_) => page(const VideoRoute(bvid: bv, cid: p1, start: 0)),
          ),
        ),
      );
      await frames(tester, 20);
      sessions.single
        ..video = controller.video
        ..detailFailed = true
        ..changed();
      await frames(tester);
      await tester.tap(
        find.descendant(of: find.byKey(const ValueKey('pad-info')), matching: find.byType(IntroRetryLine)),
      );
      expect(sessions.single.detailRetries, 1);
      await back(tester);
    });

    testWidgets('评论 loads as it first shows, clear of the home indicator', (tester) async {
      await host(tester);
      await opened(tester);
      final comments = tester.widget<CommentOverlays>(find.byType(CommentOverlays)).model!;
      expect(comments.comments, isEmpty);
      await showComments(tester);
      expect(comments.comments, isNotEmpty);
      expect(
        MediaQuery.paddingOf(tester.element(find.byType(CommentsTab))).bottom,
        20 - PadIslandTheme.margin,
        reason: 'the card already ends over the screen\'s bottom',
      );
      await back(tester);
    });
  });

  group('sideways, 推荐', () {
    Finder inLists(Finder finder) => find.descendant(of: find.byKey(const ValueKey('pad-lists')), matching: finder);
    final retry = inLists(find.byKey(const ValueKey('intro-retry')));
    final empty = inLists(find.text('这里还什么都没有呢～'));

    testWidgets('that failed offers the retry; that has none says so', (tester) async {
      await host(tester);
      await opened(tester);
      final session = sessions.single;
      session
        ..related = const []
        ..relatedState = RelatedState.asking
        ..changed();
      await frames(tester, 2);
      expect(retry, findsNothing);
      expect(empty, findsNothing);
      final loading = inLists(find.byKey(const ValueKey('related-loading')));
      expect(loading, findsOneWidget);
      session
        ..relatedState = RelatedState.failed
        ..changed();
      await frames(tester, 2);
      expect(loading, findsNothing);
      expect(tester.getCenter(retry).dx, closeTo(wideLists.center.dx, 0.5));
      await tester.tap(retry);
      expect(session.relatedRetries, 1);
      session
        ..relatedState = RelatedState.loaded
        ..changed();
      await frames(tester, 2);
      expect(retry, findsNothing);
      expect(empty.hitTestable(), findsOneWidget);
      session
        ..related = [quietCard('BV1late')]
        ..changed();
      await frames(tester, 10);
      expect(empty, findsNothing);
      expect(find.byType(RelatedSliver), findsOneWidget);
      await back(tester);
    });

    testWidgets('⋮ and a comment\'s ⋮ open their menus the usual margin inside the card', (tester) async {
      await host(tester);
      await opened(tester);
      await tester.tap(find.byKey(const ValueKey('related-more')).first);
      await frames(tester, 10);
      expect(tester.getRect(find.byType(GlassPanel)).right, wideLists.right - BiliMetrics.gutter);
      Navigator.of(tester.element(find.byType(GlassPanel))).pop();
      await frames(tester, 10);
      await showComments(tester);
      await tester.tap(find.byKey(const ValueKey('comment-more')).first);
      await frames(tester, 10);
      expect(tester.getRect(find.byType(GlassPanel)).right, wideLists.right - BiliMetrics.gutter);
      Navigator.of(tester.element(find.byType(GlassPanel))).pop();
      await frames(tester, 10);
      await back(tester);
    });
  });

  group('upright', () {
    testWidgets('the player over one card of 简介 | 评论 with 点我发弹幕 in the switch\'s row', (tester) async {
      await host(tester, landscape: false);
      await opened(tester);
      expectRect(area(tester), tallPlayer);
      expectRect(at(tester, 'pad-lists'), tallLists);
      expect(find.byKey(const ValueKey('pad-info')), findsNothing);
      expect(find.byType(IntroTab), findsOneWidget);
      expect(find.byType(RelatedSliver), findsOneWidget);
      expect(find.byType(PadRelatedColumn), findsNothing);
      expect(tester.getSize(find.byType(PadSwitch)).width, PadIslandTheme.switchUprightWidth);
      final capsule = tester.getRect(
        find.descendant(of: find.byType(PadListsHeader), matching: find.byType(PadDanmakuCapsule)),
      );
      expect(capsule.right, tallLists.right - PadPageTheme.capsuleRight);
      expect(capsule.center.dy, tester.getCenter(find.byType(PadSwitch)).dy);
      await showComments(tester);
      expect(find.byType(CommentsTab).hitTestable(), findsOneWidget);
      await back(tester);
    });

    testWidgets('paused, the player shrinks to the pink bar and the card rises with it; a tap on the bar plays and '
        'both are back', (tester) async {
      await host(tester, landscape: false);
      await opened(tester);
      player.emit(const StatusChanged(PlayerStatus.paused));
      await frames(tester, 2);
      final gesture = await tester.startGesture(const Offset(400, 1000));
      await gesture.moveBy(const Offset(0, -40));
      await tester.pump();
      await gesture.moveBy(const Offset(0, -60));
      await tester.pump();
      final scrolled = listOf(tester, IntroTab).pixels;
      expect(scrolled, greaterThan(0));
      final box = at(tester, 'page-player');
      expect(box.height, closeTo(tallPlayer.height - scrolled, 0.25));
      expect(area(tester).height, closeTo(tallPlayer.height, 0.01), reason: 'the video keeps its size');
      expect(area(tester).bottom, closeTo(box.bottom, 0.01));
      expect(at(tester, 'pad-lists').top, closeTo(box.bottom + 12, 0.01));
      await gesture.moveBy(const Offset(0, -700));
      await tester.pump();
      await gesture.up();
      await frames(tester);
      const bar = Rect.fromLTWH(12, 32, 810, PadPageTheme.barHeight);
      expectRect(at(tester, 'collapse-bar'), bar);
      expectRect(at(tester, 'pad-lists'), const Rect.fromLTRB(12, 104, 822, 1182));
      expect(find.text('立即播放'), findsOneWidget);
      final calls = sessions.single.calls.length;
      await tester.tap(find.byKey(const ValueKey('collapse-resume')));
      await tester.pump();
      expect(sessions.single.calls.sublist(calls), ['togglePlay']);
      player.emit(const StatusChanged(PlayerStatus.playing));
      await frames(tester, 10);
      expect(listOf(tester, IntroTab).pixels, 0);
      expectRect(area(tester), tallPlayer);
      expect(find.text('立即播放'), findsNothing);
      await back(tester);
    });

    testWidgets('on the bar ⋮ opens the ⋮ panel and ‹ leaves the page', (tester) async {
      await host(tester, landscape: false);
      await opened(tester);
      player.emit(const StatusChanged(PlayerStatus.paused));
      await frames(tester, 2);
      await tester.timedDragFrom(const Offset(400, 1000), const Offset(0, -800), const Duration(milliseconds: 300));
      await frames(tester);
      await tester.tap(find.byKey(const ValueKey('collapse-more')));
      await frames(tester, 4);
      expect(ui(tester).panels.value, isNotNull);
      ui(tester).panels.close();
      await frames(tester, 10);
      await tester.tap(find.byKey(const ValueKey('collapse-back')));
      await frames(tester, 20);
      expect(find.byType(VideoPage), findsNothing);
    });

    testWidgets('评论详情 and the uploader sheet cover the card under the player', (tester) async {
      await host(tester, landscape: false);
      await opened(tester);
      await showComments(tester);
      tester.widget<CommentOverlays>(find.byType(CommentOverlays)).callbacks.openThread(comment(301));
      await frames(tester, 20);
      expectRect(tester.getRect(find.byType(ThreadView)), tallLists);
      await back(tester);
      UploaderTap.maybeOf(tester.element(find.byType(CommentsTab)))!(const UploaderRef(mid: 9, name: 'UP主', face: ''));
      await frames(tester, 20);
      expectRect(at(tester, 'uploader-sheet'), tallLists);
      await back(tester);
      await back(tester);
    });
  });

  group('the comment layers', () {
    for (final (name, size, card) in [('sideways', wide, wideLists), ('upright', tall, tallLists)]) {
      testWidgets('$name: a picture and the delete alert take the whole screen, the composer\'s sheet ends '
          'on the card', (tester) async {
        await host(tester, landscape: size == wide);
        await opened(tester);
        await showComments(tester);
        final overlays = tester.widget<CommentOverlays>(find.byType(CommentOverlays)).controller;
        const picture = CommentPicture(url: '', width: 1080, height: 8000);
        overlays.viewPictures(const [picture], 0);
        await frames(tester);
        expect(tester.getRect(find.byType(PictureViewer)), Offset.zero & size);
        final shown = tester.getRect(
          find.descendant(of: find.byType(InteractiveViewer), matching: find.byType(SizedBox)).first,
        );
        expectRect(shown, Rect.fromLTWH(0, 0, size.width, size.width * 8000 / 1080), reason: 'a tall picture');
        overlays.confirmDelete(comment(301));
        await frames(tester);
        expect(at(tester, 'comment-delete-dim'), Offset.zero & size);
        overlays.close();
        await frames(tester);
        overlays.compose(const ReplyToVideo());
        await frames(tester);
        final sheet = at(tester, 'composer-sheet');
        expect((sheet.left, sheet.right, sheet.bottom), (card.left, card.right, card.bottom));
        expect(at(tester, 'composer-dim'), Offset.zero & size);
        final corners = tester.widget<ClipRRect>(
          find.ancestor(of: find.byKey(const ValueKey('composer-sheet')), matching: find.byType(ClipRRect)).first,
        );
        expect(corners.borderRadius, const BorderRadius.vertical(bottom: Radius.circular(PadIslandTheme.radius)));
        final editor = at(tester, 'composer-field').bottom;
        tester.view.viewInsets = const FakeViewPadding(bottom: 800);
        await frames(tester);
        expect(at(tester, 'composer-sheet').bottom, size.height, reason: 'on behind the keyboard');
        expect(at(tester, 'composer-field').bottom, closeTo(editor - (400 - 20), 0.01));
        tester.view.viewInsets = FakeViewPadding.zero;
        await frames(tester);
        overlays.close();
        await frames(tester);
        await back(tester);
      });

      testWidgets('$name: the @ picker is the card\'s width', (tester) async {
        await host(tester, landscape: size == wide);
        await opened(tester);
        await showComments(tester);
        final overlays = tester.widget<CommentOverlays>(find.byType(CommentOverlays)).controller;
        overlays.compose(const ReplyToVideo());
        await frames(tester);
        await tester.tap(find.byKey(const ValueKey('composer-mention')));
        await frames(tester);
        final picker = tester.getRect(find.byType(MentionPicker));
        expect((picker.left, picker.right), (card.left, card.right));
        overlays.close();
        await frames(tester);
        await back(tester);
      });
    }
  });

  group('turning the iPad', () {
    testWidgets('keeps the session, the player, the native view and the chosen tab', (tester) async {
      await host(tester, landscape: false);
      await opened(tester);
      await showComments(tester);
      final video = tester.element(find.byKey(const ValueKey('fake-video')));
      final calls = sessions.single.calls.length;
      final playing = controller;
      for (final (size, rect) in [(wide, widePlayer), (tall, tallPlayer)]) {
        await turn(tester, size);
        expectRect(area(tester), rect);
        expect(identical(tester.element(find.byKey(const ValueKey('fake-video'))), video), isTrue);
        expect(find.byType(CommentsTab).hitTestable(), findsOneWidget, reason: 'still 评论 at $size');
      }
      expect(sessions, hasLength(1));
      expect(controller, same(playing), reason: 'no second player');
      expect(controllers.last, same(playing));
      expect(sessions.single.calls.sublist(calls), isEmpty, reason: 'playback untouched');
      expect(orientation.presentation, Presentation.inline);
      await back(tester);
    });

    testWidgets('keeps 评论\'s, 推荐\'s and 简介\'s places, each its own', (tester) async {
      await host(tester, landscape: false);
      await opened(tester);
      listOf(tester, IntroTab).jumpTo(200);
      await frames(tester, 2);
      await showComments(tester);
      listOf(tester, CommentsTab).jumpTo(600);
      await frames(tester, 2);
      await turn(tester, wide);
      expect(listOf(tester, CommentsTab).pixels, 600);
      await tester.tap(find.byKey(const ValueKey('tab-intro')));
      await frames(tester, 20);
      expect(listOf(tester, PadRelatedColumn).pixels, 0, reason: 'another list than 简介');
      listOf(tester, PadRelatedColumn).jumpTo(150);
      await frames(tester, 2);
      await turn(tester, tall);
      expect(listOf(tester, IntroTab).pixels, 200);
      await turn(tester, wide);
      expect(listOf(tester, PadRelatedColumn).pixels, 150);
      await turn(tester, tall);
      await showComments(tester);
      expect(listOf(tester, CommentsTab).pixels, 600);
      await back(tester);
    });

    testWidgets('paused upright as the bar: sideways the whole player with its controls and 评论 where it was, upright '
        'the bar again; played meanwhile, the whole player', (tester) async {
      await host(tester, landscape: false);
      await opened(tester);
      await showComments(tester);
      player.emit(const StatusChanged(PlayerStatus.paused));
      await frames(tester, 2);
      listOf(tester, CommentsTab).jumpTo(1000);
      await frames(tester, 4);
      const reserve = 810 * 9 / 16 - PadPageTheme.barHeight;
      expect(at(tester, 'collapse-bar').height, PadPageTheme.barHeight);
      await turn(tester, wide);
      expectRect(area(tester), widePlayer);
      final shown = tester.widget<VideoPlayerArea>(find.byType(VideoPlayerArea));
      expect((shown.shrunk, shown.barred), (false, false));
      expect(find.byKey(const ValueKey('collapse-bar')), findsNothing);
      expect(listOf(tester, CommentsTab).pixels, closeTo(1000 - reserve, 0.01));
      await turn(tester, tall);
      expect(at(tester, 'collapse-bar').height, PadPageTheme.barHeight);
      expect(listOf(tester, CommentsTab).pixels, closeTo(1000, 0.01));

      await turn(tester, wide);
      player.emit(const StatusChanged(PlayerStatus.playing));
      await frames(tester);
      await turn(tester, tall);
      expectRect(area(tester), tallPlayer);
      expect(listOf(tester, CommentsTab).pixels, closeTo(1000 - reserve, 0.01), reason: 'the same rows on top');
      await back(tester);
    });

    testWidgets('remounts none of the page\'s layers, nor does full screen', (tester) async {
      await host(tester);
      await opened(tester);
      final layers = [CommentOverlays, PanelLayer, ActionOverlays, UploaderSheetLayer, DanmakuOverlays, PageTabs];
      Element of(Type type) => tester.element(find.byType(type, skipOffstage: false));
      final before = [for (final type in layers) of(type)];
      void kept(String when) {
        for (final (i, type) in layers.indexed) {
          expect(identical(of(type), before[i]), isTrue, reason: '$type $when');
        }
      }

      for (final size in [tall, wide]) {
        await turn(tester, size);
        kept('at $size');
        orientation.enterLandscape();
        await frames(tester);
        kept('in full screen at $size');
        orientation.exitToInline();
        await frames(tester);
        kept('back from it at $size');
      }
      await back(tester);
    });

    for (final (name, from, to) in [('upright', wide, tall), ('sideways', tall, wide)]) {
      final lists = to == wide ? wideLists : tallLists;
      final under = to == wide ? wideInfo : tallLists;

      testWidgets('$name keeps the composer, 评论详情 and the uploader sheet open, each on its card', (tester) async {
        await host(tester, landscape: from == wide);
        await opened(tester);
        await showComments(tester);
        final overlays = tester.widget<CommentOverlays>(find.byType(CommentOverlays));
        overlays.controller.compose(const ReplyToVideo());
        await frames(tester);
        await turn(tester, to);
        final composer = at(tester, 'composer-sheet');
        expect((composer.left, composer.right, composer.bottom), (lists.left, lists.right, lists.bottom));
        overlays.controller.close();
        await frames(tester);

        await turn(tester, from);
        overlays.callbacks.openThread(comment(301));
        await frames(tester, 20);
        await turn(tester, to);
        final top = to == wide ? lists.top + PadListsHeader.height : lists.top;
        expectRect(tester.getRect(find.byType(ThreadView)), Rect.fromLTRB(lists.left, top, lists.right, lists.bottom));
        await back(tester);

        await turn(tester, from);
        UploaderTap.maybeOf(tester.element(find.byType(CommentsTab)))!(
          const UploaderRef(mid: 9, name: 'UP主', face: ''),
        );
        await frames(tester, 20);
        await turn(tester, to);
        await frames(tester);
        expectRect(at(tester, 'uploader-sheet'), lists);
        await back(tester);
        await back(tester);
      });

      testWidgets('$name keeps a panel, 收藏 and the send bar open, each on the card under the player', (tester) async {
        withActions = true;
        addTearDown(() => withActions = false);
        await host(tester, landscape: from == wide);
        await opened(tester);
        final panels = ui(tester).panels..open(PlayerPanel.more);
        await frames(tester);
        await turn(tester, to);
        expectRect(at(tester, 'panel-frame'), under);
        panels.close();
        await frames(tester);

        await turn(tester, from);
        final actions = tester.widget<ActionOverlays>(find.byType(ActionOverlays)).controller
          ..value = ActionPrompt.favourites;
        await frames(tester);
        await turn(tester, to);
        await frames(tester);
        expectRect(at(tester, 'favourite-sheet'), under);
        actions.close();
        await frames(tester);

        await turn(tester, from);
        final danmaku = ui(tester).danmaku!..openSend();
        await frames(tester);
        await turn(tester, to);
        final bar = at(tester, 'danmaku-send-bar');
        expect((bar.left, bar.right), (under.left, under.right));
        danmaku.closeSend();
        await frames(tester);
        await back(tester);
      });
    }
  });

  group('the grip between the columns', () {
    late double? kept;
    setUp(() {
      kept = PlayerPrefs.shared.padSideWidth;
      PlayerPrefs.shared.padSideWidth = null;
    });
    tearDown(() => PlayerPrefs.shared.padSideWidth = kept);

    final grip = find.byKey(const ValueKey('pad-side-grip'));

    testWidgets(
      'dragged, it widens the lists as far as they go, the video keeping its shape and the lists their place',
      (tester) async {
        await host(tester);
        await opened(tester);
        await showComments(tester);
        listOf(tester, CommentsTab).jumpTo(400);
        await frames(tester);
        final finger = await tester.startGesture(tester.getCenter(grip));
        for (final (dx, width) in [(-20.0, 400.0), (-40.0, 440.0), (-400.0, wide.width * PadIslandTheme.sideShare)]) {
          await finger.moveBy(Offset(dx, 0));
          await tester.pump();
          final lists = at(tester, 'pad-lists');
          final video = area(tester);
          expect(lists.width, closeTo(width, 0.01));
          expect(lists.right, wide.width - 12);
          expect(video.right, closeTo(lists.left - 12, 0.01));
          expect(video.height, closeTo(video.width * 9 / 16, 0.5));
          expect(at(tester, 'pad-info').top, closeTo(video.bottom + 12, 0.01));
          expect(at(tester, 'pad-info').width, closeTo(video.width, 0.01));
          expect(listOf(tester, CommentsTab).pixels, 400);
          expect(tester.getCenter(grip).dx, closeTo(lists.left - 6, 0.01));
        }
        expect(PlayerPrefs.shared.padSideWidth, isNull, reason: 'kept once let go');
        await finger.up();
        await frames(tester);
        expect(PlayerPrefs.shared.padSideWidth, wide.width * PadIslandTheme.sideShare);
        expect(at(tester, 'pad-lists').width, closeTo(wide.width * PadIslandTheme.sideShare, 0.01));
        await back(tester);
      },
    );

    testWidgets('narrower stops at the least, a double tap puts it back, and the next page has what was kept', (
      tester,
    ) async {
      await host(tester);
      await opened(tester);
      await tester.dragFrom(tester.getCenter(grip), const Offset(300, 0));
      await frames(tester);
      expect(at(tester, 'pad-lists').width, PadIslandTheme.sideLeast);
      await back(tester);
      sessions.clear();
      await opened(tester);
      expect(at(tester, 'pad-lists').width, PadIslandTheme.sideLeast);
      await tester.tap(grip);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tap(grip);
      await frames(tester);
      expect(at(tester, 'pad-lists').width, PadIslandTheme.sideWidth);
      expect(PlayerPrefs.shared.padSideWidth, isNull);
      await back(tester);
    });

    testWidgets('it is there sideways alone, and not in full screen', (tester) async {
      await host(tester);
      await opened(tester);
      expect(grip.hitTestable(), findsOneWidget);
      orientation.enterLandscape();
      await frames(tester);
      expect(grip.hitTestable(), findsNothing);
      orientation.exitToInline();
      await frames(tester);
      await turn(tester, tall);
      expect(grip, findsNothing);
      await back(tester);
    });
  });

  group('full screen', () {
    /// Every island's place, and the video's.
    List<Rect> places(WidgetTester tester) => [
      area(tester),
      for (final key in ['pad-info', 'pad-lists', 'page-player', 'pad-switch-pill', 'page-tabs-area'])
        if (find.byKey(ValueKey(key)).evaluate().isNotEmpty) at(tester, key),
    ];

    /// The places of all but the video.
    List<Rect> islands(WidgetTester tester) => [
      for (final key in ['pad-info', 'pad-lists', 'pad-switch-pill', 'page-tabs-area', 'page-tab-row'])
        if (find.byKey(ValueKey(key)).evaluate().isNotEmpty) at(tester, key),
    ];

    Future<Uint8List> pixels(WidgetTester tester) async {
      final screen = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('screen')));
      return (await tester.runAsync(() async {
        final image = await screen.toImage();
        final bytes = (await image.toByteData())!.buffer.asUint8List();
        image.dispose();
        return bytes;
      }))!;
    }

    for (final (name, size) in [('sideways', wide), ('upright', tall)]) {
      testWidgets('$name: the video alone grows over the page and shrinks back', (tester) async {
        await host(tester, landscape: size == wide);
        await opened(tester);
        final box = area(tester);
        final still = islands(tester);
        final screen = Offset.zero & size;

        /// Every frame's video, the islands seen in place and unmoved behind it.
        Future<List<Rect>> run() async {
          final seen = <Rect>[];
          for (var i = 0; i < 30; i++) {
            await tester.pump(i == 0 ? Duration.zero : const Duration(milliseconds: 16));
            if (area(tester) != screen) expect(islands(tester), still, reason: 'frame $i');
            seen.add(area(tester));
          }
          return seen;
        }

        orientation.enterLandscape();
        final into = await run();
        expect((into.first, into.last), (box, screen));
        expect(into.toSet().length, greaterThan(10), reason: 'it is seen growing');
        for (final (i, rect) in into.indexed.skip(1)) {
          expect(rect.expandToInclude(into[i - 1]), rect, reason: 'only ever larger, frame $i');
        }
        expect(find.byType(PadListsHeader).hitTestable(), findsNothing);
        expect(tester.view.physicalSize, size * 2, reason: 'the iPad doesn\'t turn for it');

        // The hidden status bar gives its inset up, and gets it back a moment after the page is back.
        tester.view
          ..padding = const FakeViewPadding(bottom: 40)
          ..viewPadding = const FakeViewPadding(bottom: 40);
        await frames(tester);
        orientation.exitToInline();
        final out = await run();
        expect((out.first, out.last), (screen, box));
        expect(out.toSet().length, greaterThan(10), reason: 'it is seen shrinking');
        for (final (i, rect) in out.indexed.skip(1)) {
          expect(rect.intersect(out[i - 1]), rect, reason: 'only ever smaller, frame $i');
        }
        final inline = places(tester);
        tester.view
          ..padding = const FakeViewPadding(top: 48, bottom: 40)
          ..viewPadding = const FakeViewPadding(top: 48, bottom: 40);
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          expect(places(tester), inline, reason: 'frame $i');
        }
        await back(tester);
      });

      for (final thread in [false, true]) {
        testWidgets('$name: round the moving video the page is drawn as it rests${thread ? ', 评论详情 open' : ''}', (
          tester,
        ) async {
          await host(tester, landscape: size == wide);
          await opened(tester);
          if (thread) {
            await showComments(tester);
            tester.widget<CommentOverlays>(find.byType(CommentOverlays)).callbacks.openThread(comment(301));
            await frames(tester, 20);
            expect(find.byType(ThreadView), findsOneWidget);
          }
          ui(tester).chrome.show();
          await frames(tester);
          final rest = await pixels(tester);

          /// How many pixels where [among] holds differ from the page at rest, and how many there are.
          Future<(int, int)> changed(bool Function(Offset at) among) async {
            final now = await pixels(tester);
            var (differ, all) = (0, 0);
            for (var y = 0; y < size.height; y += 3) {
              for (var x = 0; x < size.width; x += 3) {
                if (!among(Offset(x.toDouble(), y.toDouble()))) continue;
                all++;
                final at = (y * size.width.toInt() + x) * 4;
                if (!listEquals(now.sublist(at, at + 4), rest.sublist(at, at + 4))) differ++;
              }
            }
            return (differ, all);
          }

          for (final go in [orientation.enterLandscape, orientation.exitToInline]) {
            go();
            await tester.pump();
            for (var i = 0; i < 3; i++) {
              await tester.pump(const Duration(milliseconds: 60));
              final video = area(tester);
              final (differ, all) = await changed((at) => !video.inflate(2).contains(at));
              expect(all, greaterThan(1000), reason: 'the page is still seen');
              expect(differ, 0, reason: 'step $i');
              final lists = at(tester, 'pad-lists').deflate(2);
              final (over, shared) = await changed((at) => video.deflate(2).contains(at) && lists.contains(at));
              expect(over, shared, reason: 'the video is over the lists, step $i');
            }
            await frames(tester);
          }
          // They may have hidden by themselves meanwhile.
          ui(tester).chrome.show();
          await frames(tester);
          expect(listEquals(await pixels(tester), rest), isTrue, reason: 'back as it was');
          if (thread) {
            unawaited(nav.currentState!.maybePop());
            await frames(tester, 20);
          }
          await back(tester);
        });
      }

      testWidgets('$name: 评论 lands on the page with 评论 open, at once', (tester) async {
        await host(tester, landscape: size == wide);
        await opened(tester);
        orientation.enterLandscape();
        await frames(tester);
        ui(tester).onComments!();
        await tester.pump();
        expect(orientation.presentation, Presentation.inline);
        final first = islands(tester);
        expectRect(at(tester, 'pad-switch-pill'), at(tester, 'tab-comments'));
        await frames(tester);
        expect(find.byType(CommentsTab).hitTestable(), findsOneWidget);
        expect(islands(tester), first);
        await back(tester);
      });
    }

    for (final (name, size) in [('sideways', wide), ('upright', tall)]) {
      for (final paused in [false, true]) {
        testWidgets('$name${paused ? ', paused' : ''}: both lists are where they were left', (tester) async {
          await host(tester, landscape: size == wide);
          await opened(tester);
          for (final tab in [PageTab.intro, PageTab.comments]) {
            if (tab == PageTab.comments) await showComments(tester);
            final type = tab == PageTab.comments ? CommentsTab : (size == wide ? PadRelatedColumn : IntroTab);
            final list = listOf(tester, type)..jumpTo(400);
            await frames(tester);
            if (paused) player.emit(const StatusChanged(PlayerStatus.paused));
            await frames(tester);
            final before = list.pixels;
            orientation.enterLandscape();
            await frames(tester, 20);
            orientation.exitToInline();
            await frames(tester, 30);
            expect(listOf(tester, type).pixels, before, reason: '$tab');
          }
          await back(tester);
        });
      }
    }

    testWidgets(
      'iOS telling of a tap on the status bar in full screen, or just after, leaves the comments where they are',
      (tester) async {
        Future<void> tapStatusBar() => tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          SystemChannels.statusBar.name,
          SystemChannels.statusBar.codec.encodeMethodCall(const MethodCall('handleScrollToTop')),
          (_) {},
        );
        await host(tester);
        await opened(tester);
        await showComments(tester);
        listOf(tester, CommentsTab).jumpTo(400);
        await frames(tester);
        orientation.enterLandscape();
        await frames(tester);
        await tapStatusBar();
        await frames(tester, 30);
        orientation.exitToInline();
        await tester.pump();
        await tapStatusBar();
        await frames(tester, 30);
        expect(listOf(tester, CommentsTab).pixels, 400);
        await tapStatusBar();
        await frames(tester, 30);
        expect(listOf(tester, CommentsTab).pixels, 0, reason: 'on the page it goes to the top');
        await back(tester);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    );

    /// Two fingers landing [apart] on the video's middle, then ending [to] apart.
    Future<void> pinch(WidgetTester tester, double apart, double to, {Duration between = Duration.zero}) async {
      final middle = area(tester).center;
      final a = await tester.startGesture(middle - Offset(apart / 2, 0));
      if (between > Duration.zero) {
        await a.moveBy(const Offset(-14, 0));
        await tester.pump(between);
      }
      final b = await tester.createGesture();
      await b.down(middle + Offset(apart / 2, 0), timeStamp: between);
      for (var i = 0; i < 5; i++) {
        final stamp = between + Duration(milliseconds: 16 * (i + 1));
        await a.moveBy(Offset((apart - to) / 10, 0), timeStamp: stamp);
        await b.moveBy(Offset((to - apart) / 10, 0), timeStamp: stamp);
        await tester.pump(const Duration(milliseconds: 16));
      }
      await a.up();
      await b.up();
    }

    testWidgets('two fingers apart go in, and together come out, whatever the controls', (tester) async {
      await host(tester);
      await opened(tester);
      final box = area(tester);
      for (final shown in [true, false]) {
        final chrome = ui(tester).chrome;
        shown ? chrome.show() : chrome.hide();
        await frames(tester);
        await pinch(tester, 60, 240);
        await frames(tester);
        expect(area(tester), Offset.zero & wide);
        await pinch(tester, 60, 240);
        await frames(tester);
        expect(area(tester), Offset.zero & wide, reason: 'apart again changes nothing');
        await pinch(tester, 300, 100);
        await frames(tester);
        expect(area(tester), box);
        await pinch(tester, 300, 100);
        await frames(tester);
        expect(area(tester), box, reason: 'together again changes nothing');
      }
      expect(sessions.single.calls.where((call) => call.contains('scrub') || call.contains('toggle')), isEmpty);
      await back(tester);
    });

    testWidgets('a pinch whose first finger had begun a seek still counts, and seeks nowhere', (tester) async {
      await host(tester);
      await opened(tester);
      sessions.single.duration.value = 200;
      await pinch(tester, 60, 240, between: const Duration(milliseconds: 60));
      await frames(tester);
      expect(area(tester), Offset.zero & wide);
      final calls = sessions.single.calls;
      expect(calls.where((call) => call.startsWith('scrub')), isNotEmpty, reason: 'it had begun');
      expect(calls.last, 'cancelScrub');
      orientation.exitToInline();
      await frames(tester);
      await back(tester);
    });

    testWidgets('a finger landing late, or two that hardly move, is no pinch', (tester) async {
      await host(tester);
      await opened(tester);
      final box = area(tester);
      await pinch(tester, 60, 240, between: const Duration(milliseconds: 500));
      await frames(tester);
      expect(area(tester), box, reason: 'the first finger keeps its seek');
      await pinch(tester, 100, 120);
      await frames(tester);
      expect(area(tester), box);
      await back(tester);
    });

    testWidgets('the end screen answers the pinch too', (tester) async {
      await host(tester);
      await opened(tester);
      final box = area(tester);
      sessions.single
        ..ended = true
        ..changed();
      await frames(tester);
      expect(find.byType(PadEndInline), findsOneWidget);
      await pinch(tester, 60, 240);
      await frames(tester);
      expect(area(tester), Offset.zero & wide);
      await pinch(tester, 300, 100);
      await frames(tester);
      expect(area(tester), box);
      await back(tester);
    });

    testWidgets('the danmaku are laid out once each way, and cut at the video\'s edge while it moves', (tester) async {
      await host(tester);
      await opened(tester);
      final layer = find.byType(DanmakuLayer);
      final box = tester.renderObject<RenderBox>(layer).size;
      for (final (go, rest) in [(orientation.enterLandscape, wide), (orientation.exitToInline, box)]) {
        go();
        for (var i = 0; i < 24; i++) {
          await tester.pump(i == 0 ? Duration.zero : const Duration(milliseconds: 16));
          expect(tester.renderObject<RenderBox>(layer).size, rest, reason: 'frame $i');
          if (area(tester) == Offset.zero & wide || area(tester) == widePlayer) continue;
          final clips = tester.widgetList<ClipRect>(find.ancestor(of: layer, matching: find.byType(ClipRect)));
          expect(clips.first.clipBehavior, Clip.hardEdge, reason: 'frame $i');
        }
      }
      await back(tester);
    });

    testWidgets('what is open over the cards goes at once, and the controls are there at the end', (tester) async {
      await host(tester);
      await opened(tester);
      final danmaku = ui(tester).danmaku!;
      for (final (name, open, isOpen) in [
        ('the send bar', danmaku.openSend, () => danmaku.sendOpen.value),
        ('⋮', () => ui(tester).panels.open(PlayerPanel.more), () => ui(tester).panels.value != null),
      ]) {
        open();
        await frames(tester);
        expect(isOpen(), isTrue, reason: name);
        ui(tester).chrome.show();
        orientation.enterLandscape();
        await tester.pump();
        expect(isOpen(), isFalse, reason: name);
        for (var i = 0; i < 6; i++) {
          expect(find.byKey(const ValueKey('danmaku-send-bar')), findsNothing, reason: '$name, frame $i');
          expect(find.byType(PanelLayer), findsNothing, reason: '$name, frame $i');
          await tester.pump(const Duration(milliseconds: 40));
        }
        await frames(tester);
        expect(ui(tester).chrome.visible, isTrue, reason: name);
        orientation.exitToInline();
        await frames(tester);
      }
      await back(tester);
    });

    testWidgets('turned while it grows or shrinks, it ends where the iPad is held', (tester) async {
      await host(tester);
      await opened(tester);
      orientation.enterLandscape();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      await turn(tester, tall);
      await frames(tester);
      expect(area(tester), Offset.zero & tall);
      orientation.exitToInline();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      await turn(tester, wide);
      await frames(tester);
      expectRect(area(tester), widePlayer);
      await back(tester);
    });

    testWidgets('back onto a paused player shrunk to its bar, the picture lands without a jump', (tester) async {
      await host(tester, landscape: false);
      await opened(tester);
      await showComments(tester);
      player.emit(const StatusChanged(PlayerStatus.paused));
      await frames(tester);
      listOf(tester, CommentsTab).jumpTo(1000);
      await frames(tester);
      final box = at(tester, 'page-player');
      expect(box.height, PadPageTheme.barHeight);
      final rest = area(tester);
      orientation.enterLandscape();
      await frames(tester);
      orientation.exitToInline();
      var last = area(tester);
      for (var i = 0; i < 24; i++) {
        await tester.pump(i == 0 ? Duration.zero : const Duration(milliseconds: 16));
        final now = area(tester);
        expect(now.height, greaterThanOrEqualTo(rest.height), reason: 'the picture isn\'t squeezed, frame $i');
        expect((now.top - last.top).abs(), lessThan(130), reason: 'frame $i');
        last = now;
      }
      expectRect(last, rest);
      expect(at(tester, 'page-player'), box);
      await back(tester);
    });

    testWidgets('left again half-way, the video goes back from where it is', (tester) async {
      await host(tester);
      await opened(tester);
      final box = area(tester);
      orientation.enterLandscape();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      final half = area(tester);
      expect(half.width, inExclusiveRange(box.width, wide.width));
      orientation.exitToInline();
      await tester.pump();
      expectRect(area(tester), half);
      await tester.pump(const Duration(milliseconds: 60));
      expect(area(tester).width, lessThan(half.width));
      await frames(tester);
      expect(area(tester), box);
      await back(tester);
    });

    testWidgets('under Reduce Motion it is there at once, both ways', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
        disableAnimations: true,
      );
      addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await host(tester);
      await opened(tester);
      final box = area(tester);
      orientation.enterLandscape();
      await tester.pump();
      expect(area(tester), Offset.zero & wide);
      orientation.exitToInline();
      await tester.pump();
      expect(area(tester), box);
      await back(tester);
    });

    testWidgets('the controls are away while the video moves', (tester) async {
      await host(tester);
      await opened(tester);
      ui(tester).chrome.show();
      await frames(tester);
      bool painted() => tester
          .widget<Visibility>(
            find.descendant(of: find.byKey(const ValueKey('video-chrome')), matching: find.byType(Visibility)).first,
          )
          .visible;
      expect(painted(), isTrue);
      for (final go in [orientation.enterLandscape, orientation.exitToInline]) {
        go();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
        expect(painted(), isFalse);
        await frames(tester);
        expect(painted(), isTrue);
      }
      await back(tester);
    });

    testWidgets('an uploader sheet open as it begins is gone when the page is back', (tester) async {
      await host(tester);
      await opened(tester);
      UploaderTap.maybeOf(tester.element(find.byType(IntroHead)))!(const UploaderRef(mid: 9, name: 'UP主', face: ''));
      await frames(tester, 20);
      expect(find.byKey(const ValueKey('uploader-sheet')).hitTestable(), findsOneWidget);
      orientation.enterLandscape();
      await tester.pump();
      expect(find.byKey(const ValueKey('uploader-sheet')), findsNothing, reason: 'nothing slides but the video');
      await frames(tester, 20);
      orientation.exitToInline();
      await tester.pump();
      expect(find.byKey(const ValueKey('uploader-sheet')), findsNothing);
      await back(tester);
    });

    testWidgets('评论详情 on its way out as it begins is gone when the page is back', (tester) async {
      await host(tester);
      await opened(tester);
      await showComments(tester);
      tester.widget<CommentOverlays>(find.byType(CommentOverlays)).callbacks.openThread(comment(301));
      await frames(tester, 20);
      unawaited(nav.currentState!.maybePop());
      await tester.pump();
      expect(find.byType(ThreadView), findsOneWidget, reason: 'still leaving');
      orientation.enterLandscape();
      await frames(tester, 20);
      orientation.exitToInline();
      await tester.pump();
      expect(find.byType(ThreadView), findsNothing);
      await back(tester);
    });

    testWidgets('the player\'s round corners are the page\'s alone', (tester) async {
      await host(tester);
      await opened(tester);
      double radius() => tester
          .widget<PadCorners>(
            find.descendant(of: find.byKey(const ValueKey('page-player')), matching: find.byType(PadCorners)),
          )
          .radius;
      expect(radius(), PadIslandTheme.playerRadius);
      orientation.enterLandscape();
      await tester.pump();
      expect(radius(), PadIslandTheme.playerRadius);
      await tester.pump(const Duration(milliseconds: 100));
      expect(radius(), 0, reason: 'square before it is over an island, whose colour they don\'t have');
      await frames(tester);
      expect(radius(), 0);
      orientation.exitToInline();
      await frames(tester);
      expect(radius(), PadIslandTheme.playerRadius);
      await back(tester);
    });

    testWidgets('竖屏 is full screen, and turning the iPad there keeps the whole screen', (tester) async {
      await host(tester, landscape: false);
      await opened(tester);
      orientation.enterVertical();
      await frames(tester);
      expect(orientation.presentation, Presentation.landscape);
      expect(area(tester), Offset.zero & tall);
      await turn(tester, wide);
      expect(orientation.presentation, Presentation.landscape);
      expect(area(tester), Offset.zero & wide);
      orientation.exitToInline();
      await frames(tester);
      expectRect(area(tester), widePlayer);
      expect(find.byType(PadRelatedColumn), findsOneWidget);
      await back(tester);
    });

    testWidgets('opened in full screen (详情页直接全屏播放), the page is at rest', (tester) async {
      final prefs = PlayerPrefs.shared;
      final saved = prefs.detailFullScreen;
      prefs.detailFullScreen = true;
      addTearDown(() => prefs.detailFullScreen = saved);
      await host(tester);
      var (opening, arrived) = (false, false);
      void restsOnlyWhenFull() {
        if (arrived || sessions.isEmpty || find.byType(VideoPlayerArea).evaluate().isEmpty) return;
        final moving = area(tester).width > widePlayer.width && area(tester) != Offset.zero & wide;
        opening |= moving;
        if (moving) expect(sessions.single.settles, 0, reason: 'still growing');
      }

      tester.binding.addPersistentFrameCallback((_) => restsOnlyWhenFull());
      await opened(tester);
      sessions.single
        ..videoShape = (width: 1920, height: 1080)
        ..changed();
      await frames(tester);
      expect(orientation.presentation, Presentation.landscape);
      arrived = true;
      expect(opening, isTrue, reason: 'it was seen growing');
      expect(sessions.single.settles, greaterThan(0));
      orientation.exitToInline();
      await frames(tester);
      await back(tester);
    });

    testWidgets('its status bar shows and hides with the controls (issue 35); inline has it back', (tester) async {
      final calls = <(String, Object?)>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method.startsWith('SystemChrome.setEnabledSystemUI')) calls.add((call.method, call.arguments));
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      const shown = ('SystemChrome.setEnabledSystemUIOverlays', ['SystemUiOverlay.top']);
      const hidden = ('SystemChrome.setEnabledSystemUIOverlays', <String>[]);
      Matcher call((String, List<String>) bars) =>
          isA<(String, Object?)>().having((c) => c.$1, 'method', bars.$1).having((c) => c.$2, 'overlays', bars.$2);
      await host(tester);
      await opened(tester);
      ui(tester).chrome.show();
      orientation.enterLandscape();
      await frames(tester, 4);
      expect(calls.single, call(shown));
      ui(tester).chrome.hide();
      await frames(tester, 4);
      expect(calls.last, call(hidden), reason: 'gone with the controls');
      ui(tester).chrome.show();
      await frames(tester, 4);
      expect(calls.last, call(shown), reason: 'back with them');
      ui(tester).chrome.hide();
      await frames(tester, 4);
      sessions.single
        ..ended = true
        ..changed();
      await frames(tester, 4);
      expect(calls.last, call(shown), reason: 'the end screen shows it');
      sessions.single
        ..ended = false
        ..changed();
      await frames(tester, 4);
      expect(calls.last, call(hidden));
      orientation.exitToInline();
      await frames(tester, 4);
      expect(calls.last, ('SystemChrome.setEnabledSystemUIMode', 'SystemUiMode.edgeToEdge'));
      final inline = calls.length;
      ui(tester).chrome.show();
      ui(tester).chrome.hide();
      await frames(tester, 4);
      expect(calls, hasLength(inline), reason: 'inline the controls leave it alone');
      await back(tester);
    });

    testWidgets('an open panel takes the status bar with the controls, and neither it nor 收藏 moves as the bar\'s '
        'inset goes', (tester) async {
      final calls = <Object?>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'SystemChrome.setEnabledSystemUIOverlays') calls.add(call.arguments);
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      withActions = true;
      addTearDown(() => withActions = false);
      await host(tester);
      await opened(tester);
      void inset(double top) => tester.view
        ..padding = FakeViewPadding(top: top * 2, bottom: 40)
        ..viewPadding = FakeViewPadding(top: top * 2, bottom: 40);
      double topIn(String key) =>
          tester.getRect(find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(Text)).first).top;
      orientation.enterLandscape();
      ui(tester).chrome.show();
      await frames(tester, 4);
      expect(calls.last, ['SystemUiOverlay.top']);

      final panels = ui(tester).panels..open(PlayerPanel.more);
      await tester.pump();
      expect(calls.last, isEmpty, reason: 'the controls are away under it');
      await frames(tester, 10);
      final top = topIn('panel-frame');
      inset(0);
      await tester.pump();
      expect(topIn('panel-frame'), top);
      panels.close();
      await tester.pump();
      expect(topIn('panel-frame'), top, reason: 'the first frame of closing');
      await frames(tester, 10);
      expect(calls.last, isEmpty, reason: 'closed to the bare video');

      inset(24);
      ui(tester).chrome.show();
      await frames(tester, 4);
      final overlays = tester.widget<ActionOverlays>(find.byType(ActionOverlays)).controller;
      overlays.value = ActionPrompt.favourites;
      await frames(tester, 10);
      final side = topIn('favourite-panel');
      inset(0);
      await tester.pump();
      expect(topIn('favourite-panel'), side);
      overlays.close();
      await frames(tester, 10);
      orientation.exitToInline();
      inset(24);
      await frames(tester);
      await back(tester);
    });

    testWidgets('turning it there leaves the controls as they are; the page settles them on the way back', (
      tester,
    ) async {
      await host(tester, landscape: false);
      await opened(tester);
      await showComments(tester);
      player.emit(const StatusChanged(PlayerStatus.paused));
      ui(tester).chrome.show();
      await frames(tester, 2);
      listOf(tester, CommentsTab).jumpTo(1000);
      await frames(tester, 4);
      expect(ui(tester).chrome.visible, isFalse, reason: 'shrunk');
      await turn(tester, wide);
      expect(ui(tester).chrome.visible, isTrue, reason: 'whole again beside the list');
      orientation.enterLandscape();
      await frames(tester);
      await turn(tester, tall);
      expect(ui(tester).chrome.visible, isTrue, reason: 'in full screen nothing shrinks');
      orientation.exitToInline();
      await frames(tester);
      expect(at(tester, 'collapse-bar').height, PadPageTheme.barHeight);
      expect(ui(tester).chrome.visible, isFalse, reason: 'the bar again');

      // Up over the bar in full screen, they are away on it again, and back once it is whole.
      orientation.enterLandscape();
      await frames(tester);
      ui(tester).chrome.show();
      orientation.exitToInline();
      await frames(tester);
      expect(ui(tester).chrome.visible, isFalse);
      orientation.enterLandscape();
      await frames(tester);
      player.emit(const StatusChanged(PlayerStatus.playing));
      await frames(tester);
      expect(ui(tester).chrome.visible, isFalse, reason: 'played there, they stay as they were');
      orientation.exitToInline();
      await tester.pump();
      expect(ui(tester).chrome.visible, isTrue);
      await frames(tester);
      await back(tester);
    });

    testWidgets('its status bar is given back as the page goes', (tester) async {
      final calls = <Object?>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method.startsWith('SystemChrome.setEnabledSystemUI')) calls.add(call.arguments);
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      for (final cover in [true, false]) {
        await host(tester);
        await opened(tester);
        orientation.enterLandscape();
        await frames(tester, 2);
        ui(tester).chrome.hide();
        await frames(tester, 2);
        expect(calls.last, isEmpty);
        if (cover) {
          unawaited(nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => const SizedBox())));
        } else {
          nav.currentState!.pop();
        }
        await frames(tester, 20);
        expect(calls.last, 'SystemUiMode.edgeToEdge', reason: cover ? 'covered' : 'gone');
        await tester.pumpWidget(const SizedBox());
        sessions.clear();
        await frames(tester, 2);
      }
    });

    testWidgets('the bar\'s icons follow the island page, and are light over the video', (tester) async {
      await host(tester);
      await opened(tester);
      SystemUiOverlayStyle style() => tester
          .widget<AnnotatedRegion<SystemUiOverlayStyle>>(
            find
                .descendant(of: find.byType(VideoPage), matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>))
                .first,
          )
          .value;
      expect(style(), SystemUiOverlayStyle.dark);
      final comments = tester.widget<CommentOverlays>(find.byType(CommentOverlays)).controller;
      comments.viewPictures(const [CommentPicture(url: '', width: 1080, height: 1080)], 0);
      await frames(tester);
      expect(style(), SystemUiOverlayStyle.light, reason: 'over the black picture viewer');
      comments.close();
      await frames(tester);
      expect(style(), SystemUiOverlayStyle.dark);
      orientation.enterLandscape();
      await tester.pump();
      expect(style(), SystemUiOverlayStyle.dark, reason: 'the page is still behind it');
      await frames(tester);
      expect(style(), SystemUiOverlayStyle.light);
      orientation.exitToInline();
      await tester.pump();
      expect(style(), SystemUiOverlayStyle.light, reason: 'the video is still behind it');
      await frames(tester);
      expect(style(), SystemUiOverlayStyle.dark);
      BiliTheme.dark = true;
      addTearDown(() => BiliTheme.dark = false);
      await turn(tester, tall);
      expect(style(), SystemUiOverlayStyle.light);
      await back(tester);
    });

    testWidgets('the danmaku layer lays out for the iPad, as the chrome does', (tester) async {
      await host(tester);
      await opened(tester);
      expect(tester.widget<DanmakuLayer>(find.byKey(const ValueKey('video-danmaku'))).formFactor, FormFactor.pad);
      orientation.enterLandscape();
      await tester.pump();
      expect(tester.widget<DanmakuLayer>(find.byKey(const ValueKey('video-danmaku'))).formFactor, FormFactor.pad);
      orientation.exitToInline();
      await tester.pump();
      await back(tester);
    });
  });

  group('the lists\' scrolling', () {
    testWidgets('rebuilds neither the page, the head nor the comments frame by frame, playing or paused', (
      tester,
    ) async {
      await host(tester, landscape: false);
      await opened(tester);
      await showComments(tester);
      var heads = 0;
      var rows = 0;
      var pages = 0;
      var built = 0;
      // A list row built for the first time as it scrolls in isn't a rebuild.
      final seen = <Element>{};
      final saved = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (element, _) {
        if (element.widget is VideoPage) pages++;
        if (element.widget is! IntroHead && element.widget is! CommentRow) return;
        if (seen.add(element)) {
          if (element.widget is CommentRow) built++;
          return;
        }
        if (element.widget is IntroHead) heads++;
        if (element.widget is CommentRow) rows++;
      };
      addTearDown(() => debugOnRebuildDirtyWidget = saved);
      await tester.timedDragFrom(const Offset(300, 1000), const Offset(0, -300), const Duration(milliseconds: 300));
      await frames(tester);
      expect((heads, rows, pages), (0, 0, 0), reason: 'playing');
      player.emit(const StatusChanged(PlayerStatus.paused));
      await frames(tester, 2);
      heads = 0;
      rows = 0;
      pages = 0;
      await tester.timedDragFrom(const Offset(300, 1000), const Offset(0, -600), const Duration(milliseconds: 400));
      await frames(tester);
      expect(at(tester, 'collapse-bar').height, PadPageTheme.barHeight);
      // The page itself rebuilds where the shrink starts and where it becomes the bar, not on every frame.
      expect(pages, lessThanOrEqualTo(2));
      expect(heads, lessThanOrEqualTo(pages));
      expect(rows, lessThanOrEqualTo(pages * built));
      debugOnRebuildDirtyWidget = saved;
      await back(tester);
    });
  });

  group('an upright video', () {
    for (final (name, size, rect) in [('sideways', wide, widePlayer), ('upright', tall, tallPlayer)]) {
      testWidgets('$name: the box stays 16:9', (tester) async {
        await host(tester, landscape: size == wide);
        await opened(tester);
        sessions.single
          ..videoShape = (width: 1080, height: 1920)
          ..changed();
        await frames(tester, 10);
        expectRect(area(tester), rect);
        await back(tester);
      });
    }
  });

  group('the page\'s sheets and the send bar', () {
    Finder dimIn(Type layer) => find.descendant(of: find.byType(layer), matching: find.byType(PadSheetDim));
    Finder relatedCard(String bvid) => find.byWidgetPredicate(
      (widget) => switch (widget.key) {
        ValueKey<(int, String)>(value: (_, final b)) => b == bvid,
        _ => false,
      },
    );
    final otherPage = find.byWidgetPredicate((widget) => widget is VideoPage && widget.route.bvid != bv);
    ActionOverlayController actionOverlays(WidgetTester tester) =>
        tester.widget<ActionOverlays>(find.byType(ActionOverlays)).controller;

    Future<void> openWithActions(WidgetTester tester, Size size) async {
      withActions = true;
      addTearDown(() => withActions = false);
      await host(tester, landscape: size == wide);
      await opened(tester);
    }

    /// Taps [at], beside the player, and checks it closed what [isOpen] reads and opened no video.
    Future<void> tapClosesOnly(WidgetTester tester, Offset at, bool Function() isOpen, String reason) async {
      expect(isOpen(), isTrue, reason: reason);
      await tester.tapAt(at);
      await frames(tester, 10);
      expect(isOpen(), isFalse, reason: reason);
      expect(otherPage, findsNothing, reason: '$reason: no video opened');
    }

    for (final (name, size, width) in [('sideways', wide, 778.0), ('upright', tall, 810.0)]) {
      // Sideways a related card where it sits beside the player; upright the page over the player.
      Offset outside(WidgetTester tester) {
        if (size != wide) return const Offset(400, PadIslandTheme.top / 2);
        final card = tester.getRect(relatedCard('BV1r0'));
        return Offset(card.center.dx, (card.top + math.min(card.bottom, area(tester).bottom)) / 2);
      }

      testWidgets('$name: the send bar is the player\'s width, all but the player dims, and a tap there closes it', (
        tester,
      ) async {
        await openWithActions(tester, size);
        if (size == wide) {
          expect(tester.getRect(relatedCard('BV1r0')).top, lessThan(area(tester).bottom), reason: 'beside the player');
        }
        final danmaku = ui(tester).danmaku!..openSend();
        await frames(tester, 4);
        final bar = tester.getRect(find.byKey(const ValueKey('danmaku-send-bar')));
        expect((bar.left, bar.width), (12.0, width));
        final foot = find.ancestor(
          of: find.byKey(const ValueKey('danmaku-send-bar')),
          matching: find.byType(PadCardFoot),
        );
        final card = size == wide ? wideInfo : tallLists;
        expect(tester.getRect(foot).bottom, card.bottom);
        expect(at(tester, 'danmaku-send-keyboard').height, 20 - PadIslandTheme.margin, reason: 'the rest of the strip');
        await tester.tap(find.byKey(const ValueKey('danmaku-send-style')));
        await frames(tester, 4);
        expect(at(tester, 'danmaku-style-panel').bottom, card.bottom);
        tester.view.viewInsets = const FakeViewPadding(bottom: 800);
        await frames(tester, 4);
        expect(tester.getRect(foot).bottom, size.height, reason: 'on behind the keyboard');
        tester.view.viewInsets = FakeViewPadding.zero;
        await frames(tester, 4);
        expect(tester.widget<PadSheetDim>(dimIn(DanmakuOverlays)).player, area(tester));
        expect(tester.getRect(dimIn(DanmakuOverlays)), Offset.zero & size);
        await tester.tapAt(area(tester).center);
        await frames(tester, 4);
        expect(danmaku.sendOpen.value, isTrue, reason: 'the player itself takes its own taps');
        await tapClosesOnly(tester, outside(tester), () => danmaku.sendOpen.value, 'send bar');
        await back(tester);
      });

      for (final panel in [PlayerPanel.more, PlayerPanel.speed, PlayerPanel.danmakuSettings, PlayerPanel.episodes]) {
        testWidgets('$name: ${panel.name} sits on the card under the player, all but the player dims, and a tap '
            'there closes it', (tester) async {
          await openWithActions(tester, size);
          final panels = ui(tester).panels..open(panel);
          await frames(tester, 10);
          final sheet = tester.getRect(find.byKey(const ValueKey('panel-frame')));
          final card = size == wide ? wideInfo : tallLists;
          expect((sheet.left, sheet.width, sheet.bottom), (12.0, width, card.bottom));
          if (panel == PlayerPanel.speed) {
            expect(sheet.top, greaterThan(card.top));
          } else {
            expectRect(sheet, card);
          }
          expect(tester.widget<PadSheetDim>(dimIn(PanelLayer)).player, area(tester));
          expect(tester.getRect(dimIn(PanelLayer)), Offset.zero & size);
          await tapClosesOnly(tester, outside(tester), () => panels.value != null, panel.name);
          await back(tester);
        });
      }

      testWidgets('$name: 收藏 covers the card under the player, all but the player dims, and a tap there '
          'closes it', (tester) async {
        await openWithActions(tester, size);
        final controller = actionOverlays(tester)..value = ActionPrompt.favourites;
        await frames(tester, 10);
        final sheet = tester.getRect(find.byKey(const ValueKey('favourite-sheet')));
        expectRect(sheet, size == wide ? wideInfo : tallLists);
        expect(tester.widget<PadSheetDim>(dimIn(ActionOverlays)).player, area(tester));
        expect(tester.getRect(dimIn(ActionOverlays)), Offset.zero & size);
        await tapClosesOnly(tester, outside(tester), () => controller.value != null, '收藏');
        await back(tester);
      });
    }

    for (final (size, card) in [
      (wide, wideInfo),
      (tall, tallLists),
      (const Size(744, 1133), const Rect.fromLTRB(12, 449, 732, 1121)),
    ]) {
      testWidgets('${size.width.round()} × ${size.height.round()}: ⋮ covers the card with its round corners, and '
          'scrolls to its end over the home indicator', (tester) async {
        await openWithActions(tester, size);
        await turn(tester, size);
        ui(tester).panels.open(PlayerPanel.more);
        await frames(tester, 10);
        final sheet = find.byKey(const ValueKey('panel-frame'));
        expectRect(tester.getRect(sheet), card);
        final clip = find.ancestor(of: sheet, matching: find.byType(ClipRRect)).first;
        expectRect(tester.getRect(clip), card);
        expect(tester.widget<ClipRRect>(clip).borderRadius, BorderRadius.circular(PadIslandTheme.radius));
        final list = tester
            .stateList<ScrollableState>(find.descendant(of: sheet, matching: find.byType(Scrollable)))
            .firstWhere((list) => list.position.axis == Axis.vertical);
        list.position.jumpTo(list.position.maxScrollExtent);
        await frames(tester, 2);
        final last = tester
            .widgetList(find.descendant(of: sheet, matching: find.byType(Text)))
            .map((text) => tester.getRect(find.byWidget(text)).bottom)
            .reduce(math.max);
        expect(last, lessThanOrEqualTo(card.bottom - (20 - PadIslandTheme.margin)));
        ui(tester).panels.close();
        await frames(tester, 10);
        await back(tester);
      });
    }

    testWidgets('with nothing up, the related card beside the player opens its video', (tester) async {
      await host(tester);
      await opened(tester);
      await tester.tapAt(tester.getRect(relatedCard('BV1r0')).centerLeft + const Offset(60, 0));
      await frames(tester, 20);
      expect(otherPage, findsOneWidget, reason: 'so the taps above reached the dim, not the card');
    });

    testWidgets('the iPhone\'s sheets and send bar keep the full width and dim nothing above the player', (
      tester,
    ) async {
      withActions = true;
      addTearDown(() => withActions = false);
      await host(tester, phone: true);
      await opened(tester);
      final player = area(tester);
      ui(tester).danmaku!.openSend();
      await frames(tester, 4);
      expect(find.byType(PadSheetDim), findsNothing);
      expect(tester.getRect(find.byKey(const ValueKey('danmaku-send-dim'))), Rect.fromLTRB(0, player.bottom, 440, 956));
      expect(tester.getRect(find.byKey(const ValueKey('danmaku-send-bar'))).width, 440);
      ui(tester).danmaku!.closeSend();
      await frames(tester, 4);
      final panels = ui(tester).panels..open(PlayerPanel.danmakuSettings);
      await frames(tester, 10);
      expect(find.byType(PadSheetDim), findsNothing);
      expect(tester.getRect(find.byKey(const ValueKey('panel-sheet-dim'))), Rect.fromLTRB(0, player.bottom, 440, 956));
      expect(tester.getRect(find.byKey(const ValueKey('panel-frame'))).width, 440);
      panels.close();
      await frames(tester, 10);
      actionOverlays(tester).value = ActionPrompt.favourites;
      await frames(tester, 10);
      expect(find.byType(PadSheetDim), findsNothing);
      expect(tester.getRect(find.byKey(const ValueKey('favourite-sheet'))).width, 440);
      await back(tester);
    });
  });

  group('opening (21)', () {
    for (final phone in [false, true]) {
      testWidgets(
        phone
            ? 'a 推荐 card on the iPhone still zooms back into its card'
            : 'a 推荐 card on the iPad opens '
                  'and swipes back with the plain slide',
        (tester) async {
          await host(tester, phone: phone);
          unawaited(openVideoPage(nav.currentContext!, VideoRoute(bvid: bv, zoomSource: () => null)));
          await tester.pump();
          await tester.pump();
          final route = ModalRoute.of(tester.element(find.byType(VideoPage)));
          expect(route, isA<SwipeBackPageRoute<void>>());
          expect(route is ZoomBackPageRoute<void>, phone);
          await frames(tester, 20);
          await back(tester);
        },
      );
    }

    testWidgets('the iPhone keeps its own page: no iPad piece at 440 × 956', (tester) async {
      await host(tester, phone: true);
      await opened(tester);
      expect(find.byType(PageTabRow), findsOneWidget);
      expect(find.byType(PadListsHeader), findsNothing);
      expect(find.byType(PadIsland), findsNothing);
      expect(tester.widget<UploaderRow>(find.byType(UploaderRow)).metrics, UploaderMetrics.phone);
      expect(area(tester).top, 62);
      expect(tester.widget<DanmakuLayer>(find.byKey(const ValueKey('video-danmaku'))).formFactor, FormFactor.phone);
      await back(tester);
    });

    testWidgets('the iPhone\'s status bar is light by day and stays in full screen as the controls go', (tester) async {
      final calls = <Object?>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method.startsWith('SystemChrome.setEnabledSystemUI')) calls.add(call.arguments);
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      await host(tester, phone: true);
      await opened(tester);
      final style = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
        find.descendant(of: find.byType(VideoPage), matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>)).first,
      );
      expect(style.value, SystemUiOverlayStyle.light);
      orientation.enterVertical();
      await frames(tester, 20);
      ui(tester).chrome.hide();
      await frames(tester, 4);
      expect(calls, [
        ['SystemUiOverlay.top'],
      ]);
      orientation.exitToInline();
      await frames(tester, 20);
      await back(tester);
    });
  });
}

VideoCard quietCard(String bvid) => VideoCard(
  aid: 2,
  bvid: bvid,
  cid: 3,
  title: '相关视频',
  cover: '',
  duration: 60,
  ownerMid: 4,
  ownerName: 'UP',
  views: 1,
  danmaku: 1,
  likes: 1,
);

VideoDetail detail(String bvid) => VideoDetail(
  bvid: bvid,
  aid: 1,
  title: '测试视频',
  cover: '',
  pubdate: 0,
  duration: 712,
  desc: '',
  descParts: const [],
  copyright: 1,
  owner: const VideoOwner(mid: 9, name: 'UP主', face: ''),
  stat: const VideoStat(view: 0, danmaku: 0, reply: 30, favorite: 0, coin: 0, share: 0, like: 0),
  pages: const [],
  season: null,
  staff: const [],
  width: 1920,
  height: 1080,
  honor: null,
  redirectURL: null,
);

Comment comment(int rpid) => Comment(
  rpid: rpid,
  oid: 1,
  mid: 2001,
  root: 0,
  parent: 0,
  ctime: rpid,
  likes: 10,
  replyCount: 0,
  member: CommentMember(mid: 2001, name: '测试用户$rpid', level: 5),
  message: '第$rpid条评论',
  runs: [TextRun('第$rpid条评论')],
  previewReplies: const [],
);
