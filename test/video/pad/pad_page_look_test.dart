import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:bili_core/api.dart' show Chapter;
import 'package:bili_core/devlog.dart';
import 'package:bili_core/shared.dart' show ManualClock;
import 'package:bilifast/account/keychain_store.dart';
import 'package:bilifast/account/login_gate.dart';
import 'package:bilifast/app/app_environment.dart';
import 'package:bilifast/app/app_scope.dart';
import 'package:bilifast/app/route_observer.dart';
import 'package:bilifast/app/swipe_back_route.dart';
import 'package:bilifast/comments/comment_overlays.dart';
import 'package:bilifast/comments/comments_model.dart';
import 'package:bilifast/comments/comments_tab.dart';
import 'package:bilifast/comments/composer.dart';
import 'package:bilifast/comments/thread_view.dart';
import 'package:bilifast/device/device_controls.dart';
import 'package:bilifast/device/orientation.dart';
import 'package:bilifast/device/player_device.dart';
import 'package:bilifast/home/recent_store.dart';
import 'package:bilifast/playback/playback_controller.dart';
import 'package:bilifast/player/bili_player.dart';
import 'package:bilifast/player_ui/panels/panel_controller.dart';
import 'package:bilifast/player_ui/panels/panel_layer.dart';
import 'package:bilifast/shared/pad_island.dart';
import 'package:bilifast/shared/theme.dart';
import 'package:bilifast/space/uploader_tap.dart';
import 'package:bilifast/video/fake_page_api.dart';
import 'package:bilifast/video/pad/pad_page_layout.dart';
import 'package:bilifast/video/page_session.dart' show SessionOpen;
import 'package:bilifast/video/page_tabs.dart';
import 'package:bilifast/video/player_prefs.dart';
import 'package:bilifast/video/player_session.dart';
import 'package:bilifast/video/video_page.dart';
import 'package:bilifast/video/video_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../app/fake_keychain.dart';
import '../../playback/fakes.dart';
import '../../support/fake_player.dart';
import '../../support/fake_player_session.dart';
import '../../support/fake_video_actions.dart';
import '../../support/look_alike.dart';
import '../../support/stand_in_fonts.dart';
import '../mixed_lines.dart' show appTheme;
import 'pad_body_fixtures.dart';

class _NoLogin implements LoginGate {
  @override
  Future<bool> request(BuildContext context) async => false;
}

const _chapters = [
  Chapter(from: 0, to: 20, title: '开场'),
  Chapter(from: 20, to: 92, title: '寻找好位置'),
  Chapter(from: 92, to: 150, title: '小猫们在午后的屋顶上找到了一个晒太阳的好地方然后睡着了'),
  Chapter(from: 150, to: 254, title: '再见'),
];
const _wide = Size(1194, 834);
const _tall = Size(834, 1194);

/// The iPad's video page in islands, rendered under the system font's stand-ins: nothing overflows at any iPad's size,
/// every icon the frame and its comment layers place is whole, and the page's colours. With BILIFAST_SHOTS naming a
/// folder outside the repo, the 2× shots are saved there.
void main() {
  late GlobalKey<NavigatorState> nav;
  late FakePlayerSession session;
  late FakePlayer player;
  late OrientationController orientation;
  const screen = ValueKey('screen');

  Future<void> frames(WidgetTester tester, [int count = 20]) async {
    for (var i = 0; i < count; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> open(WidgetTester tester, Size size, {bool dark = false}) async {
    final saved = BiliFonts.family;
    addTearDown(() => BiliFonts.family = saved);
    await tester.runAsync(loadSystemFontStandIns);
    await tester.runAsync(loadIconFonts);
    BiliTheme.dark = dark;
    addTearDown(() => BiliTheme.dark = false);
    showAsPad(tester, landscape: size.width > size.height);
    tester.view.physicalSize = size * 2;

    final logger = Logger(session: 'test');
    final environment = await AppEnvironment.load(
      keychain: FakeKeychain(const StoredCookies(Canned.cookies)),
      http: Canned.http(),
      logger: logger,
    );
    await environment.refreshAccount();
    player = FakePlayer();
    final now = DateTime.fromMillisecondsSinceEpoch((Canned.deadline - 1000) * 1000);
    final controller = PlaybackController(
      client: environment.client,
      engine: FakeEngine(),
      player: player,
      clock: ManualClock(10000).clock,
      now: () => now,
      startTimer: FakeTimers().start,
      logger: logger,
    );
    final playback = AppPlayback(() async => controller);
    addTearDown(playback.dispose);
    final services = AppServices(
      environment: environment,
      playback: playback,
      recents: await RecentStore.load(null, logger: logger),
      device: PlayerDevice(orientation: orientation = OrientationController(), controls: NoDeviceControls()),
      loginGate: _NoLogin(),
      pageApi: FakePageApi.demo(now: DateTime(2026, 11, 18)),
    );
    BiliFonts.family = BiliFonts.system;

    PlayerSession makeSession({
      required PlaybackController controller,
      required AppServices services,
      required SessionOpen open,
      required void Function(double seconds) onSeeked,
      required VoidCallback requestLogin,
      required VoidCallback willPlay,
    }) => session = FakePlayerSession(player: player);

    nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      RepaintBoundary(
        key: screen,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: appTheme(),
          navigatorKey: nav,
          navigatorObservers: [pageRoutes],
          builder: (context, child) => AppScope(services: services, child: child!),
          home: const SizedBox(),
        ),
      ),
    );
    unawaited(
      nav.currentState!.push(
        SwipeBackPageRoute<void>(
          builder: (_) => VideoPage(
            route: const VideoRoute(bvid: 'BV1Fk4x7NqTz', cid: 12, start: 0),
            createSession: makeSession,
            createDetails: ({
              required session,
              required services,
              required toast,
              required requestLogin,
              required logins,
              required playSource,
            }) => FakePageDetails(actions: padActions(), uploader: padUploader, tags: padTags, online: '4000+'),
          ),
        ),
      ),
    );
    await tester.runAsync(
      () => precacheImage(const AssetImage('assets/images/dynamic/ic_upper_tv_play.png'), nav.currentContext!),
    );
    await frames(tester);
    session
      ..video = controller.video
      ..detail = padDetail(pubdate: DateTime(2026, 10, 27, 15, 40).millisecondsSinceEpoch ~/ 1000)
      ..related = [...padRelated, for (var i = 0; i < 12; i++) padCard('BV2r$i', '小猫们的下午$i', '午后小狗', 119000, 67, 61)]
      ..changed();
    await frames(tester);
  }

  /// The page as drawn, two pixels a point.
  Future<Color Function(double x, double y)> pixels(WidgetTester tester) async {
    final render = tester.renderObject<RenderRepaintBoundary>(find.byKey(screen));
    late ByteData bytes;
    late int width;
    await tester.runAsync(() async {
      final image = await render.toImage(pixelRatio: 2);
      width = image.width;
      bytes = (await image.toByteData())!;
      image.dispose();
    });
    return (double x, double y) {
      final i = ((y * 2).floor() * width + (x * 2).floor()) * 4;
      return Color.fromARGB(bytes.getUint8(i + 3), bytes.getUint8(i), bytes.getUint8(i + 1), bytes.getUint8(i + 2));
    };
  }

  Future<void> shot(WidgetTester tester, String name) async {
    final shots = Platform.environment['BILIFAST_SHOTS'];
    if (shots != null) await saveShot(tester, find.byKey(screen), '$shots/$name.png', pixelRatio: 2);
  }

  Future<void> close(WidgetTester tester) async {
    unawaited(nav.currentState!.maybePop());
    await frames(tester);
  }

  void tapSwitch(String key) {
    final header = find.byType(PadSwitch).evaluate().single.widget as PadSwitch;
    header.onSelect(key == 'tab-comments' ? 1 : 0);
  }

  CommentOverlays overlays(WidgetTester tester) => tester.widget<CommentOverlays>(find.byType(CommentOverlays));

  bool isIcon(Element element) => switch (element.widget) {
    CustomPaint(:final painter) => painter != null && element.size!.shortestSide > 0 && element.size!.longestSide <= 40,
    Icon() => true,
    Image(:final image) => image is AssetImage && element.size!.longestSide <= 40,
    _ => false,
  };

  /// Every icon under [within] is drawn, lies whole in [corners] and in each clip over it, and draws nothing past its
  /// own box: the ring just outside the box is all one colour but for a neighbour's. Icons a list has only half
  /// scrolled in are left out.
  Future<int> expectWholeIcons(WidgetTester tester, Finder within, RRect corners) async {
    await drawAssets(tester);
    final at = await pixels(tester);
    var checked = 0;
    final icons = find.descendant(of: within, matching: find.byElementPredicate(isIcon)).evaluate().toList();
    for (final icon in icons) {
      final box = icon.renderObject! as RenderBox;
      final rect = MatrixUtils.transformRect(box.getTransformTo(null), Offset.zero & box.size);
      final list = Scrollable.maybeOf(icon)?.context.findRenderObject() as RenderBox?;
      if (list != null && list.attached) {
        final view = MatrixUtils.transformRect(list.getTransformTo(null), Offset.zero & list.size).deflate(2);
        if (!view.overlaps(rect) || !view.contains(rect.topLeft) || !view.contains(rect.bottomRight)) continue;
      }
      checked++;
      final name = '${icon.widget} at $rect';
      for (final corner in [rect.topLeft, rect.topRight, rect.bottomLeft, rect.bottomRight]) {
        expect(corners.contains(corner), isTrue, reason: '$name is cut by the card $corners');
      }
      icon.visitAncestorElements((ancestor) {
        final cuts = switch (ancestor.widget) {
          ClipRect(:final clipBehavior) || ClipRRect(:final clipBehavior) => clipBehavior != Clip.none,
          _ => false,
        };
        if (cuts) {
          final clip = ancestor.renderObject! as RenderBox;
          final cut = MatrixUtils.transformRect(clip.getTransformTo(null), Offset.zero & clip.size).inflate(0.01);
          expect(cut.contains(rect.topLeft) && cut.contains(rect.bottomRight), isTrue, reason: '$name is cut by $cut');
        }
        return ancestor.widget is! VideoPage;
      });
      final ring = rect.inflate(1.25);
      final outside = <Color>{
        for (var x = ring.left; x <= ring.right; x += 0.5) ...[at(x, ring.top), at(x, ring.bottom)],
        for (var y = ring.top; y <= ring.bottom; y += 0.5) ...[at(ring.left, y), at(ring.right, y)],
      };
      expect(outside, hasLength(1), reason: '$name draws past its box');
      final inked = [
        for (var x = rect.left; x < rect.right; x += 0.5)
          for (var y = rect.top; y < rect.bottom; y += 0.5) at(x, y),
      ].any((colour) => colour != outside.single);
      expect(inked, isTrue, reason: '$name draws nothing');
    }
    return checked;
  }

  RRect cardOf(WidgetTester tester, String key) =>
      RRect.fromRectAndRadius(tester.getRect(find.byKey(ValueKey(key))), const Radius.circular(PadIslandTheme.radius));

  const thread = Duration(milliseconds: 600);

  const sizes = [_wide, _tall, Size(1133, 744), Size(744, 1133), Size(1376, 1032), Size(1032, 1376)];
  // The lists' card as the app has it, and sideways as narrow and as wide as its grip makes it.
  for (final (size, side) in [
    for (final size in sizes) ...[
      (size, null),
      if (size.width > size.height) ...[(size, 0.0), (size, double.infinity)],
    ],
  ]) {
    final name =
        '${size.width.toInt()}x${size.height.toInt()}${switch (side) {
          null => '',
          0 => '-narrow',
          _ => '-broad',
        }}';
    testWidgets('$name: both lists, 评论详情, the composer with its emotes, the uploader sheet and full '
        'screen lay out without overflow', (tester) async {
      PlayerPrefs.shared.padSideWidth = side;
      addTearDown(() => PlayerPrefs.shared.padSideWidth = null);
      await open(tester, size);
      final margins = tester.getRect(find.byKey(const ValueKey('pad-lists')));
      expect((size.width - margins.right, size.height - margins.bottom), (12.0, 12.0));
      final box = tester.getRect(find.byKey(const ValueKey('page-player')));
      expect((box.left, box.top), (12.0, 32.0));
      expect(box.height, closeTo(box.width / BiliMetrics.videoAspect, 0.26), reason: '16:9, to the nearest pixel');
      await shot(tester, '$name-first');
      final at = await pixels(tester);
      expect(
        {for (var y = box.bottom - 2; y < box.bottom + 2; y += 0.5) at(box.center.dx, y)},
        {BiliColors.videoBackground, PadIslandTheme.page},
        reason: 'the player ends on a whole pixel, with no line under it',
      );
      tapSwitch('tab-comments');
      await frames(tester);
      expect(find.byType(CommentsTab).hitTestable(), findsOneWidget);
      await shot(tester, '$name-comments');

      final comments = tester.widget<CommentsTab>(find.byType(CommentsTab)).model.comments;
      overlays(tester).callbacks.openThread(comments.firstWhere((comment) => comment.replyCount > 0));
      await frames(tester);
      await tester.pump(thread);
      expect(find.byType(ThreadView), findsOneWidget);
      final bars = find.byKey(const ValueKey('comment-bar'));
      expect(bars, findsNWidgets(2));
      expect(
        tester.getRect(bars.first),
        rectMoreOrLessEquals(tester.getRect(bars.last), epsilon: 0.001),
        reason: '评论详情 writes where 评论 does',
      );
      await shot(tester, '$name-thread');
      overlays(tester).controller.compose(const ReplyToVideo(), emotes: true);
      await frames(tester);
      expect(find.byType(Composer), findsOneWidget);
      await shot(tester, '$name-composer');
      overlays(tester).controller.close();
      await frames(tester);
      await close(tester);

      UploaderTap.maybeOf(tester.element(find.byType(CommentsTab)))!(
        const UploaderRef(mid: 7, name: '山顶小松鼠', face: ''),
      );
      await frames(tester);
      await shot(tester, '$name-uploader');
      await close(tester);

      final ui = tester.widget<PanelLayer>(find.byType(PanelLayer)).ui;
      session
        ..duration.value = 254
        ..scrubbing.value = 24
        ..chapters = _chapters
        ..changed();
      ui.chrome.show();
      await frames(tester);
      await shot(tester, '$name-chrome');
      for (final panel in [PlayerPanel.more, PlayerPanel.speed, PlayerPanel.danmakuSettings, PlayerPanel.chapters]) {
        ui.panels.open(panel);
        await frames(tester);
        await shot(tester, '$name-${panel.name}');
        ui.panels.close();
        await frames(tester);
      }
      orientation.enterLandscape();
      await frames(tester);
      await shot(tester, '$name-full');
      orientation.exitToInline();
      await frames(tester);
      session
        ..ended = true
        ..changed();
      await frames(tester);
      await shot(tester, '$name-end');
      await close(tester);
      expect(find.byType(VideoPage), findsNothing);
    });
  }

  for (final (name, size, dark) in [('sideways', _wide, false), ('upright', _tall, true)]) {
    testWidgets('$name: every icon of the header, 评论, 评论详情 and the composer is whole', (tester) async {
      await open(tester, size, dark: dark);
      tapSwitch('tab-comments');
      await frames(tester);
      await shot(tester, '$name-${dark ? 'night' : 'day'}');
      final card = cardOf(tester, 'pad-lists');
      if (size == _tall) {
        expect(await expectWholeIcons(tester, find.byType(PadListsHeader), card), greaterThan(0));
      }
      expect(await expectWholeIcons(tester, find.byType(CommentsTab), card), greaterThan(5));

      final comments = tester.widget<CommentsTab>(find.byType(CommentsTab)).model.comments;
      overlays(tester).callbacks.openThread(comments.firstWhere((comment) => comment.replyCount > 0));
      await frames(tester);
      await tester.pump(thread);
      expect(await expectWholeIcons(tester, find.byType(ThreadView), card), greaterThan(5));
      overlays(tester).controller.compose(const ReplyToVideo());
      await frames(tester);
      final sheet = tester.getRect(find.byKey(const ValueKey('composer-sheet')));
      expect(
        await expectWholeIcons(
          tester,
          find.byType(Composer),
          RRect.fromRectAndCorners(sheet, topLeft: const Radius.circular(ComposerTheme.sheetRadius)),
        ),
        greaterThan(1),
      );
      overlays(tester).controller.close();
      await frames(tester);
      await close(tester);
      await close(tester);
    });
  }

  testWidgets('upright, the paused bar\'s ‹, ▶ and ⋮ are whole inside its rounded corners', (tester) async {
    await open(tester, _tall);
    player.emit(const StatusChanged(PlayerStatus.playing));
    await frames(tester, 4);
    player.emit(const StatusChanged(PlayerStatus.paused));
    await frames(tester, 4);
    await tester.timedDragFrom(const Offset(400, 1000), const Offset(0, -800), const Duration(milliseconds: 300));
    await frames(tester);
    await shot(tester, 'upright-bar');
    final bar = tester.getRect(find.byKey(const ValueKey('page-player')));
    expect(bar.height, PadPageTheme.barHeight);
    final corners = RRect.fromRectAndRadius(bar, const Radius.circular(PadIslandTheme.playerRadius));
    expect(await expectWholeIcons(tester, find.byType(PadPlayerBar), corners), greaterThanOrEqualTo(2));
    await close(tester);
  });

  for (final dark in [false, true]) {
    testWidgets('${dark ? 'at night' : 'by day'} one tone runs behind the status bar and round the cards, over the '
        'player\'s corners too', (tester) async {
      await open(tester, _wide, dark: dark);
      final at = await pixels(tester);
      final page = dark ? const Color(0xFF0C0D0E) : const Color(0xFFECEEF1);
      for (final (x, y) in [(600.0, 2.0), (2.0, 400.0), (796.0, 200.0), (12.5, 32.5), (789.5, 468.5)]) {
        expect(at(x, y), page, reason: '$x, $y');
      }
      expect(at(400, 500 + 40), BiliColors.card, reason: 'the info card');
      expect(at(1000, 38), BiliColors.card, reason: 'the lists card');
      await close(tester);
    });
  }
}
