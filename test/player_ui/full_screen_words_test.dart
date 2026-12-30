import 'package:bili_core/api.dart' show UploaderCard, VideoDetail, VideoTag, VideoTagKind;
import 'package:bilifast/player/bili_player.dart' show PlayerStatus, StatusChanged;
import 'package:bilifast/player_ui/chrome_state.dart';
import 'package:bilifast/player_ui/landscape_chrome.dart';
import 'package:bilifast/player_ui/pad/pad_fullscreen_chrome.dart';
import 'package:bilifast/player_ui/player_gestures.dart';
import 'package:bilifast/player_ui/player_ui.dart';
import 'package:bilifast/player_ui/upright_chrome.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_player_session.dart';
import '../support/fake_video_actions.dart';
import 'landscape_chrome_test.dart' as landscape;
import 'pad/pad_rig.dart';
import 'upright_chrome_test.dart' as upright;

typedef Mounted = ({PlayerUi ui, FakePlayerSession session, FakeVideoActions actions});

final _detail = VideoDetail.fromJson({
  'bvid': 'BV1',
  'owner': {'mid': 1, 'name': 'PRORES 8K', 'face': ''},
});

FakePageDetails _details(FakeVideoActions actions) => FakePageDetails(
  actions: actions,
  uploader: const UploaderCard(mid: 1, name: 'PRORES 8K', face: '', fans: 1, videos: 1, isVip: false, following: false),
  tags: const [VideoTag(id: 2, name: '发现《Whatever It Takes》', kind: VideoTagKind.bgm)],
  online: '104',
);

/// The controls over the player's gestures, as the video page stacks them.
Future<void> _mount(WidgetTester tester, PlayerUi ui, Widget chrome, Size size, FakeViewPadding padding) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1
    ..padding = padding;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Stack(
        fit: StackFit.expand,
        children: [
          PlayerGestureLayer(ui: ui),
          chrome,
        ],
      ),
    ),
  );
}

Future<Mounted> _landscape(WidgetTester tester) async {
  final actions = FakeVideoActions();
  final rig = landscape.Rig(details: _details(actions));
  addTearDown(() {
    rig.chrome.dispose();
    rig.panels.dispose();
    rig.orientation.dispose();
    rig.session.dispose();
    rig.details!.dispose();
  });
  rig.session
    ..title = '4K HDR'
    ..detail = _detail;
  await _mount(
    tester,
    rig.ui,
    LandscapeChrome(ui: rig.ui, prefs: rig.prefs),
    const Size(956, 440),
    const FakeViewPadding(left: 62, right: 62, bottom: 21),
  );
  return (ui: rig.ui, session: rig.session, actions: actions);
}

Future<Mounted> _upright(WidgetTester tester) async {
  final rig = upright.Rig();
  addTearDown(() {
    rig.chrome.dispose();
    rig.panels.dispose();
    rig.orientation.dispose();
    rig.session.dispose();
    rig.details.dispose();
    rig.danmaku.dispose();
  });
  await _mount(
    tester,
    rig.ui,
    UprightChrome(ui: rig.ui),
    const Size(430, 932),
    const FakeViewPadding(top: 59, bottom: 34),
  );
  return (ui: rig.ui, session: rig.session, actions: rig.actions);
}

Future<Mounted> _pad(WidgetTester tester) async {
  final actions = FakeVideoActions();
  final rig = PadRig(details: _details(actions));
  rig.session
    ..title = '4K HDR'
    ..detail = _detail;
  await rig.mount(
    tester,
    PadFullScreenChrome(ui: rig.ui),
    background: PlayerGestureLayer(ui: rig.ui),
  );
  return (ui: rig.ui, session: rig.session, actions: actions);
}

void main() {
  final layouts = [
    (
      name: "the iPhone's landscape",
      mount: _landscape,
      chip: 'landscape-uploader',
      avatar: 'landscape-avatar',
      follow: 'landscape-follow',
      words: [
        'landscape-time',
        'landscape-title',
        'landscape-online',
        'landscape-avatar',
        'landscape-uploader-name',
        'landscape-uploader-divider',
        'landscape-bgm',
      ],
    ),
    (
      name: 'the upright full screen',
      mount: _upright,
      chip: 'upright-uploader',
      avatar: 'upright-avatar',
      follow: 'landscape-follow',
      words: ['upright-time', 'upright-title', 'landscape-online', 'upright-avatar'],
    ),
    (
      name: "the iPad's",
      mount: _pad,
      chip: 'pad-uploader',
      avatar: 'pad-avatar',
      follow: 'pad-follow',
      words: ['pad-time', 'pad-duration', 'pad-title', 'pad-online', 'pad-avatar'],
    ),
  ];

  for (final layout in layouts) {
    Future<Mounted> open(WidgetTester tester) async {
      final mounted = await layout.mount(tester);
      mounted.session
        ..duration.value = 600
        ..player.emit(const StatusChanged(PlayerStatus.playing));
      mounted.ui.chrome.show();
      await tester.pump(const Duration(seconds: 1));
      mounted.session.calls.clear();
      return mounted;
    }

    Future<void> expectPlayers(WidgetTester tester, Mounted mounted, Offset at) async {
      final (:ui, :session, actions: _) = mounted;
      Iterable<String> scrubs() => session.calls.where((call) => call.startsWith('scrub'));

      final inward = at.dx < tester.view.physicalSize.width / tester.view.devicePixelRatio / 2 ? 1 : -1;
      final drag = await tester.startGesture(at);
      for (var i = 1; i <= 10; i++) {
        await drag.moveBy(Offset(12.0 * inward, 0), timeStamp: Duration(milliseconds: 16 * i));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(scrubs(), isNotEmpty, reason: 'a sideways drag seeks');
      await drag.up();
      await tester.pump(const Duration(seconds: 1));

      final down = at.dy < tester.view.physicalSize.height / tester.view.devicePixelRatio / 2 ? 1 : -1;
      final level = await tester.startGesture(at);
      for (var i = 1; i <= 10; i++) {
        await level.moveBy(Offset(0, 12.0 * down), timeStamp: Duration(milliseconds: 16 * i));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(ui.chrome.hud.value, isA<LevelHud>(), reason: 'a drag up or down sets the level');
      await level.up();
      await tester.pump(const Duration(seconds: 1));

      session.calls.clear();
      ui.chrome.show();
      await tester.pump(const Duration(milliseconds: 400));
      final hold = await tester.startGesture(at);
      await tester.pump(const Duration(milliseconds: 400));
      expect(session.calls, contains('speedUp true'), reason: 'a hold plays at 2×');
      await hold.up();
      await tester.pump(const Duration(seconds: 1));

      ui.chrome.show();
      await tester.pump(const Duration(milliseconds: 400));
      expect(ui.chrome.visible, isTrue);
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 300));
      expect(ui.chrome.visible, isFalse, reason: 'a tap hides the controls');
      await tester.pump(const Duration(milliseconds: 400));

      session.calls.clear();
      ui.chrome.show();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 400));
      expect(session.calls, contains('togglePlay'), reason: 'a double tap plays or pauses');
    }

    group('${layout.name}:', () {
      for (final word in layout.words) {
        testWidgets("every touch on $word is the player's", (tester) async {
          final mounted = await open(tester);
          await expectPlayers(tester, mounted, tester.getCenter(find.byKey(ValueKey(word))));
        });
      }

      testWidgets("the capsule round the uploader is the player's too", (tester) async {
        final mounted = await open(tester);
        // Above the avatar: the capsule's left end is in the strip the gestures leave to the system.
        final avatar = tester.getCenter(find.byKey(ValueKey(layout.avatar)));
        final top = tester.getRect(find.byKey(ValueKey(layout.chip))).top;
        await expectPlayers(tester, mounted, Offset(avatar.dx, top + 0.5));
      });

      testWidgets('关注 keeps its tap, and the controls stay up', (tester) async {
        final mounted = await open(tester);
        await tester.tap(find.byKey(ValueKey(layout.follow)));
        await tester.pump(const Duration(milliseconds: 300));
        expect(mounted.actions.calls, ['tapFollow']);
        expect(mounted.ui.chrome.visible, isTrue);
      });
    });
  }
}
