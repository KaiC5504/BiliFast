import 'package:bilifast/app/form_factor.dart';
import 'package:bilifast/device/orientation.dart';
import 'package:bilifast/device/orientation_host.dart';
import 'package:bilifast/player/bili_player.dart';
import 'package:bilifast/player_ui/chrome_state.dart';
import 'package:bilifast/player_ui/end_screen_landscape.dart';
import 'package:bilifast/player_ui/landscape_chrome.dart';
import 'package:bilifast/player_ui/pad/pad_fullscreen_chrome.dart';
import 'package:bilifast/player_ui/panels/panel_controller.dart';
import 'package:bilifast/player_ui/player_gestures.dart';
import 'package:bilifast/player_ui/player_hud.dart';
import 'package:bilifast/player_ui/player_ui.dart';
import 'package:bilifast/video/player_prefs.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show SemanticsAction;
import 'package:flutter_test/flutter_test.dart';

import '../device/fake_orientation_host.dart';
import '../support/fake_player_session.dart';
import 'player_gestures_test.dart' show RecordingDevice;

/// The player as the page stacks it in landscape (the gestures, the chrome, the HUD), on an iPhone 17 Pro Max turned
/// sideways, or on the iPad with its own chrome; or the end screen in the chrome's place.
final class Rig {
  Rig({this.pad = false});

  final bool pad;
  final session = FakePlayerSession()..duration.value = 600;
  final chrome = ChromeState();
  final panels = PanelController();
  final host = FakeOrientationHost();
  final device = RecordingDevice();
  late final orientation = OrientationController(controls: device, host: host);
  final page = Object();
  var backs = 0;

  late final ui = PlayerUi(
    session: session,
    chrome: chrome,
    panels: panels,
    orientation: orientation,
    device: device,
    onBack: () => backs++,
  );

  List<String> get calls => session.calls;

  Future<void> mount(WidgetTester tester, {bool ended = false}) async {
    if (pad) {
      FormFactor.device = FormFactor.pad;
      addTearDown(() => FormFactor.device = FormFactor.phone);
    }
    tester.view
      ..physicalSize = pad ? const Size(1194, 834) : const Size(956, 440)
      ..devicePixelRatio = 1
      ..padding = pad
          ? const FakeViewPadding(top: 24, bottom: 20)
          : const FakeViewPadding(left: 62, right: 62, bottom: 21);
    addTearDown(tester.view.reset);
    addTearDown(() {
      chrome.dispose();
      panels.dispose();
      orientation.dispose();
      session.dispose();
    });
    orientation.begin(page, videoIsVertical: false);
    orientation.enterLandscape();
    session.player.emit(const StatusChanged(PlayerStatus.playing));
    await tester.pumpWidget(
      MaterialApp(
        home: ColoredBox(
          color: Colors.black,
          child: Stack(
            fit: StackFit.expand,
            children: ended
                ? [EndScreenLandscape(ui: ui, share: (_) async => true)]
                : [
                    PlayerGestureLayer(ui: ui),
                    if (pad) PadFullScreenChrome(ui: ui) else LandscapeChrome(ui: ui, prefs: PlayerPrefs.memory()),
                    PlayerHud(ui: ui),
                  ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Locks through the chrome's padlock, as a finger does.
  Future<void> lock(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('landscape-lock')));
    await tester.pumpAndSettle();
  }
}

const _controls = [
  'landscape-back',
  'landscape-more',
  'landscape-capture',
  'landscape-lock',
  'landscape-play',
  'landscape-bar',
  'landscape-danmaku',
  'landscape-speed',
];

Finder _padlock(String side) => find.byKey(ValueKey('screen-lock-$side'));

bool _padlocksShown(WidgetTester tester) =>
    tester
        .widget<AnimatedOpacity>(
          find.descendant(of: find.byKey(const ValueKey('screen-lock')), matching: find.byType(AnimatedOpacity)).first,
        )
        .opacity ==
    1;

/// The labels of everything VoiceOver or the test driver can press.
List<String> _pressable() =>
    [for (final node in find.semantics.byAction(SemanticsAction.tap).evaluate()) node.label]..sort();

void main() {
  testWidgets('locking hides every control at once and leaves two closed padlocks, one inside each safe edge', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final rig = Rig();
    await rig.mount(tester);
    expect(_pressable(), contains('锁定屏幕'));
    expect(_padlocksShown(tester), isFalse);

    await rig.lock(tester);
    expect(rig.orientation.locked, isTrue);
    expect(rig.ui.screenLocked(FormFactor.phone), isTrue);
    for (final key in _controls) {
      expect(find.byKey(ValueKey(key)).hitTestable(), findsNothing, reason: key);
    }
    expect(_padlocksShown(tester), isTrue);
    expect(_pressable(), ['视频画面', '解锁屏幕', '解锁屏幕']);
    // 308: the glyphs centred 91.85 from each screen edge, 10.5 above the middle, on 43 pt squares.
    expect(tester.getCenter(_padlock('left')), within(distance: 0.1, from: const Offset(91.85, 209.5)));
    expect(tester.getCenter(_padlock('right')), within(distance: 0.1, from: const Offset(956 - 91.85, 209.5)));
    expect(tester.getSize(_padlock('left')), const Size.square(43));
    expect(rig.calls, isEmpty, reason: 'the video plays on as it was');
    semantics.dispose();
  });

  testWidgets('locked, a tap, double tap, sideways drag, up and down drags and a hold change nothing', (tester) async {
    final rig = Rig();
    await rig.mount(tester);
    await rig.lock(tester);
    rig.chrome.hide();
    await tester.pumpAndSettle();

    await tester.tapAt(const Offset(478, 220));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(const Offset(478, 220));
    await tester.pump(const Duration(milliseconds: 400));

    await tester.timedDragFrom(const Offset(300, 220), const Offset(300, 0), const Duration(milliseconds: 200));
    await tester.pump(const Duration(seconds: 1));
    await tester.timedDragFrom(const Offset(300, 300), const Offset(0, -150), const Duration(milliseconds: 100));
    await tester.timedDragFrom(const Offset(700, 300), const Offset(0, -150), const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 1));

    final hold = await tester.startGesture(const Offset(478, 220));
    await tester.pump(const Duration(seconds: 1));
    expect(rig.chrome.hud.value, isNull);
    await hold.up();
    await tester.pump(const Duration(seconds: 1));

    expect(rig.calls, isEmpty, reason: 'no pause, seek, scrub or 2×');
    expect(rig.device.sets, isEmpty, reason: 'no brightness or volume');
    expect(rig.device.views.where((view) => view == 'leave'), isEmpty);
    expect(rig.chrome.hud.value, isNull);
    expect(rig.orientation.locked, isTrue);
  });

  testWidgets('locked, a tap shows the padlocks at once and they hide after the chrome\'s delay; a tap hides them', (
    tester,
  ) async {
    final rig = Rig();
    await rig.mount(tester);
    await tester.tap(find.byKey(const ValueKey('landscape-lock')));
    await tester.pump();
    expect(rig.orientation.locked, isTrue);
    expect(rig.chrome.autoHide, isFalse, reason: 'the padlocks hide whether or not the controls would');

    await tester.pump(rig.chrome.hideDelay - const Duration(milliseconds: 100));
    expect(rig.chrome.visible, isTrue);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(rig.chrome.visible, isFalse);
    expect(_padlocksShown(tester), isFalse);
    expect(_padlock('left').hitTestable(), findsNothing);

    await tester.tapAt(const Offset(478, 220));
    await tester.pump();
    expect(rig.chrome.visible, isTrue, reason: 'no double tap to wait for');
    await tester.pumpAndSettle();
    expect(_padlocksShown(tester), isTrue);
    for (final key in _controls) {
      expect(find.byKey(ValueKey(key)).hitTestable(), findsNothing, reason: key);
    }

    await tester.tapAt(const Offset(478, 220));
    await tester.pumpAndSettle();
    expect(rig.chrome.visible, isFalse);
    expect(rig.calls, isEmpty);
  });

  for (final side in ['left', 'right']) {
    testWidgets('the $side padlock unlocks and the controls come back with the open padlock', (tester) async {
      final semantics = tester.ensureSemantics();
      final rig = Rig();
      await rig.mount(tester);
      await rig.lock(tester);

      await tester.tap(_padlock(side));
      await tester.pumpAndSettle();
      expect(rig.orientation.locked, isFalse);
      expect(rig.chrome.visible, isTrue);
      expect(_padlocksShown(tester), isFalse);
      for (final key in _controls) {
        expect(find.byKey(ValueKey(key)).hitTestable(), findsOneWidget, reason: key);
      }
      expect(_pressable(), contains('锁定屏幕'));
      expect(_pressable(), isNot(contains('解锁屏幕')));
      semantics.dispose();
    });
  }

  testWidgets('locked, only the picture and the padlocks answer VoiceOver; the padlocks press like a finger', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final rig = Rig();
    await rig.mount(tester);
    expect(_pressable(), contains('锁定屏幕'));

    await rig.lock(tester);
    expect(_pressable(), ['视频画面', '解锁屏幕', '解锁屏幕']);
    rig.chrome.hide();
    await tester.pumpAndSettle();
    expect(_pressable(), ['视频画面']);

    tester.semantics.tap(find.semantics.byLabel('视频画面'));
    await tester.pumpAndSettle();
    expect(rig.chrome.visible, isTrue);
    tester.semantics.tap(find.semantics.byLabel('解锁屏幕').first);
    await tester.pumpAndSettle();
    expect(rig.orientation.locked, isFalse);
    expect(_pressable(), containsAll(['返回', '锁定屏幕']));
    semantics.dispose();
  });

  testWidgets('locking mid-hold ends the 2×', (tester) async {
    final rig = Rig();
    await rig.mount(tester);
    final hold = await tester.startGesture(const Offset(478, 220));
    await tester.pump(const Duration(milliseconds: 500));
    expect(rig.calls, ['speedUp true']);

    rig.orientation.toggleLock();
    await tester.pumpAndSettle();
    expect(rig.calls, ['speedUp true', 'speedUp false']);
    expect(rig.chrome.hud.value, isNull);
    await hold.up();
    await tester.pumpAndSettle();
    expect(rig.calls, ['speedUp true', 'speedUp false']);
  });

  testWidgets('locked, turning the phone upright keeps landscape', (tester) async {
    final rig = Rig();
    await rig.mount(tester);
    await rig.lock(tester);
    rig.host.turn(PhoneOrientation.portrait);
    await tester.pumpAndSettle();
    expect(rig.orientation.presentation, Presentation.landscape);
    expect(rig.orientation.locked, isTrue);
  });

  testWidgets('the page ending, or another page beginning, clears the lock', (tester) async {
    final rig = Rig();
    await rig.mount(tester);
    await rig.lock(tester);
    rig.orientation.end(rig.page);
    await tester.pump();
    expect(rig.orientation.locked, isFalse);
    expect(rig.ui.screenLocked(FormFactor.phone), isFalse);

    rig.orientation
      ..begin(rig.page, videoIsVertical: false)
      ..enterLandscape();
    await tester.pumpAndSettle();
    await rig.lock(tester);
    expect(rig.ui.screenLocked(FormFactor.phone), isTrue);
    rig.orientation.begin(Object(), videoIsVertical: false);
    await tester.pumpAndSettle();
    expect(rig.orientation.locked, isFalse);
    expect(rig.ui.screenLocked(FormFactor.phone), isFalse);
  });

  testWidgets('the video ending while locked keeps the lock: the end screen is deaf, a tap shows the padlocks', (
    tester,
  ) async {
    final rig = Rig();
    rig.orientation.toggleLock();
    rig.chrome.hide();
    await rig.mount(tester, ended: true);
    expect(rig.orientation.locked, isTrue);
    expect(find.byKey(const ValueKey('end-replay')), findsOneWidget);
    expect(find.byKey(const ValueKey('end-replay')).hitTestable(), findsNothing);
    expect(_padlocksShown(tester), isFalse);

    await tester.tap(find.byKey(const ValueKey('end-replay')), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(rig.calls, isEmpty);
    expect(_padlocksShown(tester), isTrue);

    await tester.pump(rig.chrome.hideDelay);
    await tester.pumpAndSettle();
    expect(_padlocksShown(tester), isFalse);

    await tester.tapAt(const Offset(478, 220));
    await tester.pumpAndSettle();
    await tester.tap(_padlock('right'));
    await tester.pumpAndSettle();
    expect(rig.orientation.locked, isFalse);
    expect(find.byKey(const ValueKey('end-replay')).hitTestable(), findsOneWidget);
    expect(_padlocksShown(tester), isFalse);
  });

  testWidgets('the iPad\'s padlock locks only the rotation: its controls and gestures all answer', (tester) async {
    final rig = Rig(pad: true);
    await rig.mount(tester);
    expect(find.bySemanticsLabel('锁定屏幕方向'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('pad-lock')));
    await tester.pumpAndSettle();
    expect(rig.orientation.locked, isTrue);
    expect(rig.ui.screenLocked(FormFactor.pad), isFalse);
    expect(find.bySemanticsLabel('解锁屏幕方向'), findsOneWidget);
    expect(find.byKey(const ValueKey('screen-lock')), findsNothing);
    expect(find.byKey(const ValueKey('pad-lock')).hitTestable(), findsOneWidget);

    await tester.tapAt(const Offset(597, 417));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(const Offset(597, 417));
    await tester.pumpAndSettle();
    expect(rig.calls, ['togglePlay'], reason: 'a double tap still plays or pauses');

    await tester.timedDragFrom(const Offset(400, 417), const Offset(300, 0), const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(rig.calls.where((call) => call.startsWith('commitSeek')), hasLength(1));
  });
}
