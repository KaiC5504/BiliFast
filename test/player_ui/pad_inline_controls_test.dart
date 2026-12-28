import 'package:bili_core/api.dart' show Chapter;
import 'package:bilifast/app/form_factor.dart';
import 'package:bilifast/device/device_controls.dart';
import 'package:bilifast/device/orientation.dart';
import 'package:bilifast/player_ui/chapter_strip.dart';
import 'package:bilifast/player_ui/chrome_state.dart';
import 'package:bilifast/player_ui/panels/panel_controller.dart';
import 'package:bilifast/player_ui/player_ui.dart';
import 'package:bilifast/player_ui/portrait_controls.dart';
import 'package:bilifast/player_ui/seek_bar.dart';
import 'package:bilifast/shared/theme.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_player_session.dart';

/// The page's player sideways on an iPad Pro 11": the left column, 16:9.
const _box = Size(822, 822 * 9 / 16);

const _chapters = [
  Chapter(from: 0, to: 30, title: '开场'),
  Chapter(from: 30, to: 140, title: '寻找好位置'),
  Chapter(from: 140, to: 254, title: '队长出发'),
];

/// The iPad page's player controls over fakes, in a player of the page's own size.
final class PadRig {
  final session = FakePlayerSession();
  final chrome = ChromeState();
  final panels = PanelController();
  bool verticalFullScreen = true;
  late final orientation = OrientationController(verticalFullScreen: () => verticalFullScreen);
  int backs = 0;

  late final ui = PlayerUi(
    session: session,
    chrome: chrome,
    panels: panels,
    orientation: orientation,
    device: NoDeviceControls(),
    onBack: () => backs++,
  );

  Future<void> mount(WidgetTester tester, {Size box = _box}) async {
    tester.view
      ..physicalSize = const Size(1194, 834)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(() {
      chrome.dispose();
      panels.dispose();
      orientation.dispose();
      session.dispose();
    });
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(1194, 834)),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Overlay(
            key: ObjectKey(this),
            initialEntries: [
              OverlayEntry(
                builder: (_) => Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox.fromSize(
                    size: box,
                    child: PortraitControls(ui: ui, pad: true),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Rect rect(WidgetTester tester, String key) => tester.getRect(find.byKey(ValueKey(key)));

  double opacity(WidgetTester tester, String key) => tester.widget<AnimatedOpacity>(find.byKey(ValueKey(key))).opacity;
}

void main() {
  testWidgets('back leaves the page, ⋮ opens 更多, play plays, 全屏 enters full screen', (tester) async {
    final rig = PadRig();
    await rig.mount(tester);

    await tester.tap(find.byKey(const ValueKey('video-back')));
    expect(rig.backs, 1);
    await tester.tap(find.byKey(const ValueKey('portrait-more')));
    expect(rig.panels.value, PlayerPanel.more);
    await tester.tap(find.byKey(const ValueKey('portrait-play')));
    expect(rig.session.calls, ['togglePlay']);
    await tester.tap(find.byKey(const ValueKey('portrait-fullscreen')));
    expect(rig.orientation.presentation, Presentation.landscape);
  });

  testWidgets('every control presses through accessibility, as VoiceOver and the Windows driver do', (tester) async {
    final semantics = tester.ensureSemantics();
    final rig = PadRig();
    await rig.mount(tester);
    for (final label in ['返回', '更多', '播放', '进度', '全屏']) {
      expect(find.semantics.byLabel(label), findsOne, reason: label);
    }
    tester.semantics.tap(find.semantics.byLabel('返回'));
    tester.semantics.tap(find.semantics.byLabel('播放'));
    tester.semantics.tap(find.semantics.byLabel('更多'));
    expect(rig.backs, 1);
    expect(rig.session.calls, ['togglePlay']);
    expect(rig.panels.value, PlayerPanel.more);
    semantics.dispose();
  });

  for (final verticalFullScreen in [true, false]) {
    testWidgets('the iPad has no 竖屏: a wide and an upright video both end at 全屏, which enters the ordinary full '
        'screen, with 竖屏模式设置 ${verticalFullScreen ? 'on' : 'off'}', (tester) async {
      FormFactor.device = FormFactor.pad;
      addTearDown(() => FormFactor.device = FormFactor.phone);
      final semantics = tester.ensureSemantics();
      final rig = PadRig()..verticalFullScreen = verticalFullScreen;
      await rig.mount(tester);
      expect(find.text('竖屏'), findsNothing);

      rig.session
        ..isVertical = true
        ..videoShape = (width: 1080, height: 1920)
        ..changed();
      rig.orientation.begin(rig, videoIsVertical: true);
      await tester.pump();
      expect(find.text('竖屏'), findsNothing);
      expect(find.semantics.byLabel('竖屏'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('portrait-fullscreen')));
      expect(rig.orientation.presentation, Presentation.landscape);
      semantics.dispose();
    });
  }

  testWidgets('the rows are set in from the corners, the right-hand controls following the player\'s width', (
    tester,
  ) async {
    for (final width in [_box.width, 720.0, 1006.0]) {
      final rig = PadRig()..session.duration.value = 254;
      final box = Size(width, width * 9 / 16);
      await rig.mount(tester, box: box);
      expect(tester.takeException(), isNull);

      expect(rig.rect(tester, 'video-back').center, within(distance: 0.01, from: const Offset(28, 26)));
      expect(rig.rect(tester, 'portrait-more').center, within(distance: 0.01, from: Offset(width - 28, 26)));
      final row = box.height - 26;
      expect(rig.rect(tester, 'portrait-play').center, within(distance: 0.01, from: Offset(28, row)));
      expect(rig.rect(tester, 'portrait-fullscreen').center, within(distance: 0.01, from: Offset(width - 28, row)));
      final bar = rig.rect(tester, 'portrait-bar');
      expect(bar.center.dy, closeTo(row, 0.01));
      expect(bar.left, 58);
      final time = rig.rect(tester, 'portrait-time');
      expect(time.left - bar.right, closeTo(PadInlineControlsTheme.timeLeading, 0.01));
      expect(time.right, closeTo(width - 56, 0.01));
    }
  });

  testWidgets('hidden, the controls take no touches and the thin line runs between the corners', (tester) async {
    final rig = PadRig()..session.duration.value = 254;
    await rig.mount(tester);
    expect(rig.opacity(tester, 'portrait-hidden-line'), 0);

    rig.chrome.hide();
    await tester.pumpAndSettle();
    expect(rig.opacity(tester, 'portrait-controls'), 0);
    expect(rig.opacity(tester, 'portrait-hidden-line'), 1);
    final line = tester.getRect(find.byType(HiddenProgressLine));
    expect(line.left, PadIslandTheme.playerRadius);
    expect(line.right, _box.width - PadIslandTheme.playerRadius);
    expect(line.bottom, _box.height);

    await tester.tap(find.byKey(const ValueKey('video-back')), warnIfMissed: false);
    expect(rig.backs, 0);
  });

  testWidgets(
    '章节进度条 off, the bar marks no chapters, as on the iPhone; the chapter line stays either way, with no strip',
    (tester) async {
      final rig = PadRig()
        ..session.duration.value = 254
        ..session.chapters = _chapters;
      await rig.mount(tester);
      SeekBar bar() => tester.widget(find.byKey(const ValueKey('portrait-bar')));
      expect(bar().chapters, _chapters);
      expect(find.text('章节 · 开场'), findsOneWidget);

      rig.session
        ..chapterBar = false
        ..changed();
      await tester.pump();
      expect(bar().chapters, isEmpty);
      expect(find.text('章节 · 开场').hitTestable(), findsOneWidget);
      rig.chrome.hide();
      await tester.pumpAndSettle();
      expect(find.textContaining('开场').hitTestable(), findsNothing);
      expect(find.byType(ChapterStrip), findsNothing);
    },
  );

  testWidgets('a tap on a control starts the hide timer again', (tester) async {
    final rig = PadRig();
    await rig.mount(tester);
    rig.chrome.autoHide = true;

    await tester.pump(const Duration(seconds: 2));
    await tester.tap(find.byKey(const ValueKey('portrait-more')));
    await tester.pump(const Duration(seconds: 2));
    expect(rig.chrome.visible, isTrue);
    await tester.pump(const Duration(milliseconds: 1100));
    expect(rig.chrome.visible, isFalse);
  });

  testWidgets('dragging the bar scrubs and commits where it lifts', (tester) async {
    final rig = PadRig()..session.duration.value = 254;
    await rig.mount(tester);
    final bar = rig.rect(tester, 'portrait-bar');

    final gesture = await tester.startGesture(bar.centerLeft + const Offset(20, 0));
    await gesture.moveBy(const Offset(60, 0));
    await tester.pump();
    expect(rig.session.calls.where((call) => call.startsWith('scrub')), isNotEmpty);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(rig.session.calls.last, startsWith('commitSeek'));
  });

  testWidgets('once the video ended the controls are gone', (tester) async {
    final rig = PadRig();
    await rig.mount(tester);
    rig.session
      ..ended = true
      ..changed();
    await tester.pumpAndSettle();
    expect(rig.opacity(tester, 'portrait-controls'), 0);
  });
}
