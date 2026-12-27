import 'dart:io';

import 'package:bili_core/api.dart' show VideoDetail;
import 'package:bilifast/device/orientation.dart';
import 'package:bilifast/player/bili_player.dart' show PlayerStatus, StatusChanged;
import 'package:bilifast/player_ui/chrome_state.dart';
import 'package:bilifast/player_ui/panels/panel_controller.dart';
import 'package:bilifast/player_ui/player_ui.dart';
import 'package:bilifast/player_ui/seek_bar.dart';
import 'package:bilifast/player_ui/upright_chrome.dart';
import 'package:bilifast/shared/theme.dart';
import 'package:bilifast/video/actions/video_actions.dart';
import 'package:bilifast/video/player_session.dart' show Episode;
import 'package:bilifast/video/video_player_area.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_player_session.dart';
import '../support/fake_video_actions.dart';
import '../support/look_alike.dart' show loadIconFonts, saveShot;
import '../support/stand_in_fonts.dart';
import '../video/mixed_lines.dart' show appTheme;
import 'vertical_chrome_test.dart' show DanmakuRig, centre, opacityOf;

/// The official screenshot's phone: 430 × 932 pt, 59 above for the island and 34 below.
final class Rig {
  Rig() {
    session
      ..title = '01年北京头部艺术院校小美'
      ..isVertical = true
      ..videoShape = (width: 1080, height: 1920)
      ..duration.value = 367
      ..playing = 112
      ..detail = VideoDetail.fromJson({
        'bvid': 'BV1',
        'title': '01年北京头部艺术院校小美',
        'owner': {'mid': 1, 'name': '小美', 'face': 'https://example.com/face.jpg'},
        'stat': {'view': 1, 'reply': 2, 'like': 1483, 'coin': 3, 'favorite': 4, 'share': 5},
      })
      ..episodes = [for (var i = 1; i <= 2; i++) Episode(bvid: 'BV1', cid: i, title: 'P$i', current: i == 1)];
    orientation
      ..begin(this, videoIsVertical: true)
      ..enterFullScreen();
  }

  final session = FakePlayerSession();
  final chrome = ChromeState();
  final panels = PanelController();
  final orientation = OrientationController(verticalFullScreen: () => false);
  final actions = FakeVideoActions(likeCount: 1483);
  late final details = FakePageDetails(actions: actions, online: '104');
  final danmaku = DanmakuRig();
  int backs = 0;

  late final ui = PlayerUi(
    session: session,
    chrome: chrome,
    panels: panels,
    orientation: orientation,
    device: orientation.controls,
    onBack: () => backs += 1,
    details: details,
    danmaku: danmaku.session,
  );

  Future<void> mount(WidgetTester tester) async {
    final saved = BiliFonts.family;
    addTearDown(() => BiliFonts.family = saved);
    await tester.runAsync(loadSystemFontStandIns);
    await tester.runAsync(loadIconFonts);
    await tester.runAsync(SeekBar.precache);
    BiliFonts.family = BiliFonts.system;
    tester.view
      ..physicalSize = const Size(1290, 2796)
      ..devicePixelRatio = 3
      ..padding = const FakeViewPadding(top: 177, bottom: 102);
    addTearDown(tester.view.reset);
    addTearDown(() {
      chrome.dispose();
      panels.dispose();
      orientation.dispose();
      session.dispose();
      details.dispose();
      danmaku.dispose();
    });
    session.clock.jump(4);
    session.readout.refresh();
    session.player.emit(const StatusChanged(PlayerStatus.playing));
    chrome.show();
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        home: RepaintBoundary(
          key: const ValueKey('screen'),
          child: Stack(
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: BiliColors.videoBackground),
              const Positioned(left: 0, right: 0, top: 84, bottom: 84, child: ColoredBox(color: Color(0xFF707E95))),
              UprightChrome(ui: ui),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
  }
}

void main() {
  Matcher at(double x, double y) =>
      isA<Offset>().having((o) => o.dx, 'dx', closeTo(x, 1)).having((o) => o.dy, 'dy', closeTo(y, 1));

  testWidgets("the controls stand where the official app's do", (tester) async {
    final rig = Rig();
    await rig.mount(tester);
    final shots = Platform.environment['BILIFAST_SHOTS'];
    if (shots != null) await saveShot(tester, find.byKey(const ValueKey('screen')), '$shots/upright.png');

    expect(centre(tester, 'upright-back'), at(27, 81));
    expect(centre(tester, 'upright-like'), at(304, 81));
    expect(centre(tester, 'upright-share'), at(356, 81));
    expect(centre(tester, 'upright-more'), at(408, 81));
    expect(tester.getTopLeft(find.byKey(const ValueKey('landscape-online'))).dx, closeTo(55.7, 2.1));
    final chip = tester.getRect(find.byKey(const ValueKey('upright-uploader')));
    expect(chip.left, closeTo(12, 0.5));
    expect(chip.right, closeTo(101, 2));
    expect(chip.center.dy, closeTo(727, 0.7));
    expect(centre(tester, 'upright-play'), at(23, 768));
    expect(centre(tester, 'landscape-next'), at(78, 768));
    expect(tester.getTopLeft(find.byKey(const ValueKey('upright-time'))).dx, closeTo(112.7, 0.5));
    expect(centre(tester, 'upright-bar'), at(215, 816));
    expect(centre(tester, 'upright-danmaku'), at(23, 864));
    final field = tester.getRect(find.byKey(const ValueKey('landscape-danmaku-field')));
    expect(field.left, closeTo(46, 0.5));
    expect(field.right, closeTo(359, 2));
    expect(field.center.dy, closeTo(864, 0.5));
  });

  testWidgets('each control does its own', (tester) async {
    final rig = Rig();
    await rig.mount(tester);
    Future<void> tap(String key) async {
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pump(const Duration(milliseconds: 300));
    }

    await tap('upright-back');
    expect(rig.backs, 1);
    await tap('upright-play');
    expect(rig.session.calls, contains('togglePlay'));
    await tap('upright-danmaku');
    expect(rig.session.danmakuOn, isFalse);
    expect(find.byKey(const ValueKey('landscape-danmaku-field')), findsNothing);
    await tap('upright-share');
    expect(rig.actions.prompt, ActionPrompt.share);
    await tap('upright-more');
    expect(rig.panels.value, PlayerPanel.more);
    rig.panels.close();
    await tester.pump(const Duration(milliseconds: 300));
    await tap('upright-quality');
    expect(rig.panels.value, PlayerPanel.quality);
  });

  testWidgets('they hide with the chrome and under a panel, and all but the bar go while it is dragged', (
    tester,
  ) async {
    final rig = Rig();
    await rig.mount(tester);
    expect(opacityOf(tester, 'upright-play'), 1);

    rig.chrome.holdBar(true);
    await tester.pump(const Duration(seconds: 1));
    expect(opacityOf(tester, 'upright-play'), 0);
    expect(opacityOf(tester, 'upright-title'), 0);
    expect(opacityOf(tester, 'upright-bar'), 1);
    rig.chrome.holdBar(false);

    rig.panels.open(PlayerPanel.more);
    await tester.pump(const Duration(seconds: 1));
    expect(opacityOf(tester, 'upright-bar'), 0);
    rig.panels.close();
    rig.chrome.hide();
    await tester.pump(const Duration(seconds: 1));
    expect(opacityOf(tester, 'upright-play'), 0);
    await tester.tap(find.byKey(const ValueKey('upright-back')), warnIfMissed: false);
    expect(rig.backs, 0);
  });

  testWidgets('a video on its own has no ⏭', (tester) async {
    final rig = Rig()..session.episodes = const [];
    await rig.mount(tester);
    expect(find.byKey(const ValueKey('landscape-next')), findsNothing);
    expect(find.byKey(const ValueKey('upright-time')), findsOneWidget);
  });

  testWidgets('its end screen fills the screen inside the safe areas, dimming all of it', (tester) async {
    final rig = Rig();
    await rig.mount(tester);
    rig.session.ended = true;
    await tester.pumpWidget(
      MaterialApp(
        home: VideoPlayerArea(ui: rig.ui, presentation: Presentation.vertical, onBack: () {}, onRetry: () {}),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    final end = find.byKey(const ValueKey('end-upright'));
    expect(tester.getRect(end), const Rect.fromLTWH(0, 0, 430, 932));
    expect(tester.getTopLeft(find.byKey(const ValueKey('end-back'))).dy, 59);
    expect(tester.getBottomLeft(find.byKey(const ValueKey('end-replay'))).dy, closeTo(898, 0.5));
  });
}
