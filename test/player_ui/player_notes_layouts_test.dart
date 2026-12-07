import 'package:bilifast/device/device_controls.dart';
import 'package:bilifast/device/orientation.dart';
import 'package:bilifast/player/bili_player.dart' show FitMode;
import 'package:bilifast/player_ui/chrome_state.dart';
import 'package:bilifast/player_ui/pad/pad_fullscreen_chrome.dart';
import 'package:bilifast/player_ui/panels/panel_controller.dart';
import 'package:bilifast/player_ui/player_notes.dart';
import 'package:bilifast/player_ui/player_ui.dart';
import 'package:bilifast/player_ui/portrait_controls.dart';
import 'package:bilifast/shared/theme.dart';
import 'package:bilifast/video/video_player_area.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_player_session.dart';
import 'pad/pad_rig.dart' as pad_full;
import 'pad_inline_controls_test.dart' as pad_inline;
import 'portrait_controls_test.dart' as small;
import 'vertical_chrome_test.dart' as vertical;

/// The note's box around [text].
Rect noteBox(WidgetTester tester, String text) =>
    tester.getRect(find.ancestor(of: find.text(text), matching: find.byType(DecoratedBox)).first);

void main() {
  group('over the gesture layer, as the page stacks them', () {
    late FakePlayerSession session;
    late ChromeState chrome;
    late OrientationController orientation;
    late PlayerUi ui;

    Future<void> show(WidgetTester tester, Presentation presentation) async {
      session = FakePlayerSession();
      chrome = ChromeState();
      final panels = PanelController();
      orientation = OrientationController();
      switch (presentation) {
        case Presentation.landscape:
          orientation.enterLandscape();
        case Presentation.vertical:
          orientation.enterVertical();
        case Presentation.inline:
      }
      addTearDown(() {
        session.dispose();
        chrome.dispose();
        panels.dispose();
        orientation.dispose();
      });
      ui = PlayerUi(
        session: session,
        chrome: chrome,
        panels: panels,
        orientation: orientation,
        device: NoDeviceControls(),
        onBack: () {},
      );
      final landscape = presentation == Presentation.landscape;
      tester.view
        ..physicalSize = landscape ? const Size(956, 440) : const Size(440, 956)
        ..devicePixelRatio = 1
        ..padding = landscape
            ? const FakeViewPadding(left: 62, right: 62, bottom: 21)
            : const FakeViewPadding(top: 62, bottom: 34);
      addTearDown(tester.view.reset);
      final area = VideoPlayerArea(
        presentation: presentation,
        onBack: () {},
        ui: ui,
        video: session.player.buildView(),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: presentation == Presentation.inline
              ? Align(
                  alignment: Alignment.topCenter,
                  child: SizedBox(width: 440, height: 440 / BiliMetrics.videoAspect, child: area),
                )
              : area,
        ),
      );
    }

    /// What a tap on the video does in [presentation]: 竖屏 plays or pauses, the others show or hide the controls.
    String reaction(Presentation presentation) => presentation == Presentation.vertical
        ? session.calls.where((call) => call == 'togglePlay').join()
        : '${chrome.visible}';

    for (final presentation in Presentation.values) {
      testWidgets('${presentation.name}: a note with an action takes the tap; one without lets it through', (
        tester,
      ) async {
        await show(tester, presentation);
        var pressed = 0;
        session.notes.add('已跳过恰饭广告', action: NoteAction('撤销', () => pressed += 1), stay: true);
        await tester.pump();
        final before = reaction(presentation);

        await tester.tapAt(noteBox(tester, '已跳过恰饭广告').center);
        await tester.pump(const Duration(milliseconds: 400));
        expect(pressed, 1);
        expect(find.text('已跳过恰饭广告'), findsNothing);
        expect(reaction(presentation), before, reason: 'the press also reached the video');

        session.notes.add('已开启弹幕', stay: true);
        await tester.pump();
        await tester.tapAt(noteBox(tester, '已开启弹幕').center);
        await tester.pump(const Duration(milliseconds: 400));
        expect(reaction(presentation), isNot(before), reason: 'the tap stopped at a note without an action');
        expect(find.text('已开启弹幕'), findsOne);
        await tester.pump(const Duration(seconds: 5));
      });
    }
  });

  group('the small player', () {
    testWidgets("307's note centred, 8 pt over the bottom row at 16:9, the controls up or not", (tester) async {
      final rig = small.Rig();
      rig.session.videoShape = (width: 1920, height: 1080);
      await rig.mount(tester);
      rig.session.notes.add('已成功切换至720P 准高清', stay: true);
      await tester.pump();
      final player = tester.getRect(find.byType(PortraitControls));
      final box = noteBox(tester, '已成功切换至720P 准高清');
      expect(box.center.dx, closeTo(player.center.dx, 0.01));
      expect(player.bottom - box.bottom, closeTo(PlayerNotesTheme.smallRows, 0.01));
      expect(box.height, closeTo(CentredNoteTheme.height, 0.01));
      final row = tester.getRect(find.byKey(const ValueKey('portrait-play')));
      expect(row.top - box.bottom, closeTo(8, 0.01));
      final decoration = tester.widget<DecoratedBox>(
        find.ancestor(of: find.text('已成功切换至720P 准高清'), matching: find.byType(DecoratedBox)).first,
      );
      expect(decoration.decoration, isA<BoxDecoration>().having((box) => box.color, 'fill', CentredNoteTheme.fill));
      expect(tester.widget<Text>(find.text('已成功切换至720P 准高清')).style!.fontSize, CentredNoteTheme.text);

      rig.chrome.hide();
      await tester.pumpAndSettle();
      expect(noteBox(tester, '已成功切换至720P 准高清'), box);
    });

    testWidgets('a picture letterboxed higher than the row brings the note 307 pt-for-pt over its bottom', (
      tester,
    ) async {
      final rig = small.Rig();
      rig.session
        ..videoShape = (width: 3000, height: 1000)
        ..fit = FitMode.fit;
      await rig.mount(tester);
      rig.session.notes.add('已开启弹幕', stay: true);
      await tester.pump();
      final player = tester.getRect(find.byType(PortraitControls));
      final band = (player.height - player.width / 3) / 2;
      expect(player.bottom - noteBox(tester, '已开启弹幕').bottom, closeTo(band + CentredNoteTheme.overVideo, 0.01));
    });
  });

  group('竖屏', () {
    final wideBottom = 956 * verticalBand(upright: false) / 2 + 440 / BiliMetrics.videoAspect / 2;

    testWidgets("307's note centred over a wide video's bottom, staying under a panel", (tester) async {
      final rig = vertical.Rig();
      rig.session.videoShape = (width: 1920, height: 1080);
      await rig.mount(tester);
      rig.session.notes.add('已成功切换至720P 准高清', stay: true);
      await tester.pump();
      final box = noteBox(tester, '已成功切换至720P 准高清');
      expect(box.center.dx, closeTo(220, 0.01));
      expect(wideBottom - box.bottom, closeTo(CentredNoteTheme.overVideo, 0.01));

      rig.panels.open(PlayerPanel.more);
      await tester.pump(const Duration(milliseconds: 300));
      expect(noteBox(tester, '已成功切换至720P 准高清'), box);
    });

    testWidgets('before the shape is known it takes a wide video’s place', (tester) async {
      final rig = vertical.Rig();
      await rig.mount(tester);
      rig.session.notes.add('已开启弹幕', stay: true);
      await tester.pump();
      expect(wideBottom - noteBox(tester, '已开启弹幕').bottom, closeTo(CentredNoteTheme.overVideo, 0.01));
    });

    testWidgets('an upright video reaching under the rows keeps the note 8 pt above them', (tester) async {
      final rig = vertical.Rig();
      rig.session
        ..isVertical = true
        ..videoShape = (width: 1080, height: 1920);
      await rig.mount(tester);
      rig.session.notes.add('已开启弹幕', stay: true);
      await tester.pump();
      final block = tester.getRect(find.byWidgetPredicate((widget) => widget.runtimeType.toString() == '_Block'));
      final picture = 956 * verticalBand(upright: true) / 2 + 440 * 16 / 9 / 2;
      expect(picture - CentredNoteTheme.overVideo, greaterThan(block.top));
      expect(block.top - noteBox(tester, '已开启弹幕').bottom, closeTo(PlayerNotesTheme.verticalRows, 0.01));
    });

    testWidgets("a long note stops short of the action column's room either side", (tester) async {
      final rig = vertical.Rig();
      await rig.mount(tester);
      rig.session.notes.add('切换' * 40, action: NoteAction('撤销', () {}), stay: true);
      await tester.pump();
      final box = noteBox(tester, '撤销');
      expect(box.left, closeTo(CentredNoteTheme.sideRoom, 0.01));
      expect(box.right, closeTo(440 - CentredNoteTheme.sideRoom, 0.01));
      expect(tester.takeException(), isNull);
    });
  });

  group('the iPad', () {
    testWidgets("full screen: 274's note at the bottom left, over the chapter line's room", (tester) async {
      final rig = pad_full.rig08();
      await rig.mount(tester, PadFullScreenChrome(ui: rig.ui));
      rig.session.notes.add('Hi-Res无损音质已开启', stay: true);
      await tester.pump();
      final box = noteBox(tester, 'Hi-Res无损音质已开启');
      expect(box.left, closeTo(PlayerNotesTheme.padFullScreen.left, 0.01));
      expect(834 - 20 - box.bottom, closeTo(PlayerNotesTheme.padFullScreen.bottom, 0.01));
      expect(box.height, closeTo(PlayerNotesTheme.height, 0.01));
      expect(box.bottom, lessThan(tester.getRect(find.byKey(const ValueKey('pad-bar'))).top));

      rig.chrome.hide();
      await tester.pumpAndSettle();
      expect(noteBox(tester, 'Hi-Res无损音质已开启'), box);
    });

    testWidgets("the page's player: 307's note centred over the chapter line's room", (tester) async {
      final rig = pad_inline.PadRig();
      await rig.mount(tester);
      rig.session.notes.add('已成功切换至1080P 高清', stay: true);
      await tester.pump();
      final box = noteBox(tester, '已成功切换至1080P 高清');
      expect(box.center.dx, closeTo(756.5 / 2, 0.01));
      expect(425.5 - box.bottom, closeTo(PlayerNotesTheme.padInlineRows, 0.01));
      expect(box.height, closeTo(CentredNoteTheme.height, 0.01));

      rig.chrome.hide();
      await tester.pumpAndSettle();
      expect(noteBox(tester, '已成功切换至1080P 高清'), box);
    });
  });
}
