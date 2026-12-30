import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:bili_core/api.dart' show Chapter;
import 'package:bilifast/player/bili_player.dart' show PlayerStatus, StatusChanged;
import 'package:bilifast/player_ui/panels/panel_controller.dart';
import 'package:bilifast/player_ui/panels/panel_layer.dart';
import 'package:bilifast/player_ui/portrait_controls.dart';
import 'package:bilifast/player_ui/seek_bar.dart';
import 'package:bilifast/shared/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/look_alike.dart';
import '../support/stand_in_fonts.dart';
import '../video/mixed_lines.dart' show appTheme;
import 'portrait_controls_test.dart' show Rig;

/// The iPhone's small player with chapters: 277's line over the row, and the official list under the player, measured
/// at 3× against the screenshots in pt. With BILIFAST_SHOTS naming a folder outside the repo, the shots are saved there.
const _line = [Chapter(from: 0, to: 300, title: '技能机制详解+操作手法'), Chapter(from: 300, to: 582, title: '收尾')];

const _list = [
  Chapter(from: 0, to: 58, title: '前言'),
  Chapter(from: 58, to: 195, title: '旅行地图'),
  Chapter(from: 195, to: 390, title: '工作台介绍'),
  Chapter(from: 390, to: 574, title: '审图软件'),
  Chapter(from: 574, to: 652, title: 'AI知识地图'),
  Chapter(from: 652, to: 730, title: '助理机器人'),
  Chapter(from: 730, to: 820, title: '健身网站'),
];

void main() {
  Future<_Shot> render(WidgetTester tester, String name, {required bool list, bool dark = false}) async {
    final rig = Rig();
    addTearDown(() {
      rig.chrome.dispose();
      rig.panels.dispose();
      rig.orientation.dispose();
      rig.session.dispose();
    });
    rig.session
      ..chapters = list ? _list : _line
      ..duration.value = list ? 820 : 582
      ..scrubbing.value = list ? 20 : 39;
    rig.session.player.emit(const StatusChanged(PlayerStatus.paused));
    final saved = BiliFonts.family;
    addTearDown(() => BiliFonts.family = saved);
    await tester.runAsync(loadSystemFontStandIns);
    await tester.runAsync(SeekBar.precache);
    showAsPhone(tester, dark: dark);
    BiliFonts.family = BiliFonts.system;
    const bottom = 62 + 440 / BiliMetrics.videoAspect;
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: appTheme(),
        builder: (context, child) => RepaintBoundary(key: const ValueKey('screen'), child: child!),
        home: Material(
          color: BiliColors.pageGrey,
          child: Stack(
            children: [
              const Positioned(
                left: 0,
                top: 0,
                right: 0,
                height: bottom,
                child: ColoredBox(color: BiliColors.videoBackground),
              ),
              Positioned(
                left: 0,
                top: 62,
                right: 0,
                bottom: 956 - bottom,
                child: ColoredBox(
                  color: const Color(0xFF2B3A33),
                  child: PortraitControls(ui: rig.ui),
                ),
              ),
              Positioned.fill(
                child: PanelLayer(ui: rig.ui, playerBottom: bottom),
              ),
            ],
          ),
        ),
      ),
    );
    if (list) rig.panels.open(PlayerPanel.chapters);
    await tester.pumpAndSettle();
    await drawAssets(tester);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final shots = Platform.environment['BILIFAST_SHOTS'];
    if (shots != null) await saveShot(tester, find.byKey(const ValueKey('screen')), '$shots/$name.png');
    return _Shot.take(tester);
  }

  bool white(Color c) => c.r > 0.78 && c.g > 0.78 && c.b > 0.78;
  bool notWhite(Color c) => c.r < 0.92 || c.g < 0.92 || c.b < 0.92;

  /// Each edge within [by] of [expected]'s.
  void expectInk(Rect ink, Rect expected, String what, {double by = 1.01}) {
    for (final (side, a, b) in [
      ('left', ink.left, expected.left),
      ('top', ink.top, expected.top),
      ('right', ink.right, expected.right),
      ('bottom', ink.bottom, expected.bottom),
    ]) {
      expect(a, closeTo(b, by), reason: "$what's $side: $ink, not $expected");
    }
  }

  testWidgets("277: the line's words and › where the official player has them", (tester) async {
    final shot = await render(tester, 'line-light', list: false);
    expectInk(
      shot.ink(const Rect.fromLTRB(5, 246, 182, 268), white),
      const Rect.fromLTRB(12.67, 253, 177, 263.67),
      '章节 · 技能机制详解+操作手法',
    );
    expectInk(
      shot.ink(const Rect.fromLTRB(182, 246, 215, 268), white),
      const Rect.fromLTRB(188, 253, 194.33, 264),
      '›',
    );
  });

  testWidgets("the list: its header, hairlines, frames and rows on the official's pixels", (tester) async {
    final shot = await render(tester, 'list-light', list: true);
    // The bars stand still at heights of their own, so only their columns compare.
    final bars = shot.ink(const Rect.fromLTRB(145, 380, 164, 401), notWhite);
    expect(bars.left, closeTo(151.67, 0.34));
    expect(bars.right, closeTo(160.33, 0.34));
    for (final (what, within, expected) in const [
      ('章节', Rect.fromLTRB(5, 314, 100, 350), Rect.fromLTRB(12.67, 325.33, 38.67, 338)),
      ('✕', Rect.fromLTRB(390, 314, 439, 350), Rect.fromLTRB(410, 324.67, 424, 338.67)),
      ('旅行地图', Rect.fromLTRB(142, 470, 300, 495), Rect.fromLTRB(150.33, 477.33, 204.67, 490.33)),
      ('the first frame', Rect.fromLTRB(2, 356, 142, 440), Rect.fromLTRB(12, 363.67, 140, 435.67)),
      ('the second frame', Rect.fromLTRB(2, 448, 142, 532), Rect.fromLTRB(12, 455.67, 140, 527.67)),
    ]) {
      expectInk(shot.ink(within, notWhite), expected, what);
    }
    final playing = shot.ink(const Rect.fromLTRB(165, 380, 300, 402), notWhite);
    expect(playing.left, closeTo(168.67, 0.5));
    expect(playing.top, closeTo(385.33, 1.01));
    expect(playing.bottom, closeTo(398.33, 1.01));
    // The stand-in's digits are set closer than SF's, so only the range's start compares.
    final range = shot.ink(const Rect.fromLTRB(142, 404, 300, 420), notWhite);
    expect(range.left, closeTo(150.67, 0.34));
    expect(range.top, closeTo(407.33, 0.34));
    expect(range.bottom, closeTo(416.33, 0.34));

    // Down the right end: white from the player's bottom, the header's line, the rows' lighter ones.
    expect(shot.pixel(1310, 927), isNot(const Color(0xFFFFFFFF)));
    expect(shot.pixel(0, 928), const Color(0xFFFFFFFF), reason: 'a square corner');
    for (final (y, colour) in const [
      (928, Color(0xFFFFFFFF)),
      (1059, Color(0xFFFFFFFF)),
      (1060, Color(0xFFE3E5E7)),
      (1061, Color(0xFFFFFFFF)),
      (1336, Color(0xFFEBECEE)),
      (1337, Color(0xFFFFFFFF)),
      (1612, Color(0xFFEBECEE)),
    ]) {
      expect(shot.pixel(1310, y), colour, reason: 'row $y');
      expect(shot.pixel(1319, y), colour, reason: "row $y at the screen's edge");
    }
    expect(shot.pixel(0, 1060), const Color(0xFFE3E5E7));
    expect(shot.pixel(35, 1336), const Color(0xFFFFFFFF), reason: "the rows' start 12 in");
    expect(shot.pixel(36, 1336), const Color(0xFFEBECEE));
  });

  testWidgets('at night the list is in the night tones, the line over the video as by day', (tester) async {
    await render(tester, 'line-dark', list: false, dark: true);
    await tester.pumpWidget(const SizedBox());
    final shot = await render(tester, 'list-dark', list: true, dark: true);
    expect(shot.pixel(1310, 940), const Color(0xFF202123));
    expect(shot.pixel(1310, 1060), const Color(0xFF2F3134));
    expect(shot.pixel(1310, 1336), const Color(0xFF2F3134));
    expect(shot.pixel(1251, 995), const Color(0xFFA2A7AE), reason: "✕'s crossing");
  });
}

/// A 3× shot's pixels, asked for and answered in points.
final class _Shot {
  _Shot(this._rgba, this._width);

  final ByteData _rgba;
  final int _width;

  static Future<_Shot> take(WidgetTester tester) async {
    final render = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('screen')));
    final shot = await tester.runAsync(() async {
      final image = await render.toImage(pixelRatio: 3);
      final rgba = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      final shot = _Shot(rgba!, image.width);
      image.dispose();
      return shot;
    });
    return shot!;
  }

  Color pixel(int x, int y) {
    final i = (y * _width + x) * 4;
    return Color.fromARGB(255, _rgba.getUint8(i), _rgba.getUint8(i + 1), _rgba.getUint8(i + 2));
  }

  /// The box of the pixels in [within] that pass [lit].
  Rect ink(Rect within, bool Function(Color) lit) {
    int? left, top, right, bottom;
    for (var y = (within.top * 3).round(); y < (within.bottom * 3).round(); y++) {
      for (var x = (within.left * 3).round(); x < (within.right * 3).round(); x++) {
        if (!lit(pixel(x, y))) continue;
        left = left == null || x < left ? x : left;
        right = right == null || x > right ? x : right;
        top ??= y;
        bottom = y;
      }
    }
    if (left == null) return Rect.zero;
    return Rect.fromLTRB(left / 3, top! / 3, (right! + 1) / 3, (bottom! + 1) / 3);
  }
}
