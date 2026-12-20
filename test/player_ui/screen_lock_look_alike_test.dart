import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:bilifast/device/orientation.dart';
import 'package:bilifast/player_ui/chrome_state.dart';
import 'package:bilifast/player_ui/landscape_chrome.dart';
import 'package:bilifast/player_ui/panels/panel_controller.dart';
import 'package:bilifast/player_ui/player_ui.dart';
import 'package:bilifast/shared/theme.dart';
import 'package:bilifast/video/player_prefs.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_player_session.dart';
import '../support/look_alike.dart';
import '../video/mixed_lines.dart' show appTheme;

/// 锁屏 as an iPhone 17 Pro Max draws it over a black and a bright frame, against 308, measured in px at 3×. With
/// BILIFAST_SHOTS naming a folder outside the repo, the shots are saved there.
void main() {
  Future<_Shot> render(WidgetTester tester, Color frame, String name) async {
    final session = FakePlayerSession()..duration.value = 600;
    final chrome = ChromeState();
    final panels = PanelController();
    final orientation = OrientationController()
      ..enterLandscape()
      ..toggleLock();
    addTearDown(() {
      session.dispose();
      chrome.dispose();
      panels.dispose();
      orientation.dispose();
    });
    final playerUi = PlayerUi(
      session: session,
      chrome: chrome,
      panels: panels,
      orientation: orientation,
      device: orientation.controls,
      onBack: () {},
    );
    showAsPhone(tester, landscape: true);
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        builder: (context, child) => RepaintBoundary(key: const ValueKey('screen'), child: child!),
        home: ColoredBox(
          color: frame,
          child: LandscapeChrome(ui: playerUi, prefs: PlayerPrefs.memory()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final render = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('screen')));
    return (await tester.runAsync(() async {
      final image = await render.toImage(pixelRatio: 3);
      final rgba = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      final shot = _Shot(rgba!, image.width, image.height);
      image.dispose();
      if (Platform.environment['BILIFAST_SHOTS'] case final shots?) {
        File('$shots/screen-lock-$name.png')
          ..parent.createSync(recursive: true)
          ..writeAsBytesSync(png!.buffer.asUint8List());
      }
      return shot;
    }))!;
  }

  testWidgets('308: nothing but the two closed padlocks, 83 pt in from each edge', (tester) async {
    final shot = await render(tester, BiliColors.videoBackground, 'black');
    // 308's glyphs: columns 249-302 and 2565-2618, rows 600-658; nothing else is lit, the squares unseen over black.
    final left = shot.ink(const Rect.fromLTRB(0, 0, 1434, 1320));
    final right = shot.ink(const Rect.fromLTRB(1434, 0, 2868, 1320));
    expect(left.left, closeTo(249, 1.5));
    expect(left.right, closeTo(302, 1.5));
    expect(left.top, closeTo(600, 1.5));
    expect(left.bottom, closeTo(658, 1.5));
    expect(right.left, closeTo(2565, 1.5));
    expect(right.right, closeTo(2618, 1.5));
    expect(right.top, left.top);
    expect(right.bottom, left.bottom);
  });

  testWidgets('308: over a bright frame each padlock sits on a darker square, rows 564-693, to column 340', (
    tester,
  ) async {
    final shot = await render(tester, const Color(0xFFE8E8E8), 'bright');
    // 308: the frame's 232 reads 196 on the square, which ends at column 340 and spans rows 564-693.
    expect(shot.red(330, 585), closeTo(197, 3));
    expect(shot.red(346, 585), closeTo(232, 3));
    expect(shot.red(330, 558), closeTo(232, 3));
    expect(shot.red(330, 680), closeTo(197, 3));
    expect(shot.red(330, 699), closeTo(232, 3));
    expect(shot.red(2868 - 331, 585), closeTo(197, 3));
  });
}

final class _Shot {
  _Shot(this.rgba, this.width, this.height);

  final ByteData rgba;
  final int width;
  final int height;

  int red(int x, int y) => rgba.getUint8((y * width + x) * 4);

  /// The box around every pixel brighter than mid grey inside [area].
  Rect ink(Rect area) {
    var left = width, top = height, right = -1, bottom = -1;
    for (var y = area.top.toInt(); y < area.bottom.toInt(); y++) {
      for (var x = area.left.toInt(); x < area.right.toInt(); x++) {
        if (red(x, y) < 128) continue;
        if (x < left) left = x;
        if (x > right) right = x;
        if (y < top) top = y;
        if (y > bottom) bottom = y;
      }
    }
    return Rect.fromLTRB(left.toDouble(), top.toDouble(), right + 1.0, bottom + 1.0);
  }
}
