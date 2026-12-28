import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:bili_core/api.dart' show VideoCard;
import 'package:bilifast/player/bili_player.dart' show PlayerStatus, PositionChanged, StatusChanged;
import 'package:bilifast/player_ui/landscape_chrome.dart';
import 'package:bilifast/player_ui/pad/pad_end_fullscreen.dart';
import 'package:bilifast/player_ui/pad/pad_end_inline.dart';
import 'package:bilifast/player_ui/pad/pad_fullscreen_chrome.dart';
import 'package:bilifast/player_ui/portrait_controls.dart';
import 'package:bilifast/player_ui/seek_bar.dart';
import 'package:bilifast/shared/theme.dart';
import 'package:bilifast/video/player_session.dart' show Episode;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_video_actions.dart';
import '../../support/look_alike.dart';
import '../../support/stand_in_fonts.dart';
import '../../video/mixed_lines.dart' show appTheme;
import 'pad_rig.dart';

const _ratio = 4.0;

/// What is drawn over black in the 'screen' boundary: a pixel is ink once it is a third as bright as white.
final class _Ink {
  _Ink(this._bytes, this._width, this._height);

  static Future<_Ink> of(WidgetTester tester) async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('screen')));
    return (await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: _ratio);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      final ink = _Ink(bytes!, image.width, image.height);
      image.dispose();
      return ink;
    }))!;
  }

  final ByteData _bytes;
  final int _width;
  final int _height;

  bool _at(int x, int y) {
    final at = (y * _width + x) * 4;
    return math.max(_bytes.getUint8(at), math.max(_bytes.getUint8(at + 1), _bytes.getUint8(at + 2))) > 85;
  }

  /// The ink's bounds within [area], or null where there is none.
  Rect? within(Rect area) {
    double left = double.infinity, top = double.infinity, right = 0, bottom = 0;
    for (var y = math.max((area.top * _ratio).floor(), 0); y < math.min(area.bottom * _ratio, _height); y++) {
      for (var x = math.max((area.left * _ratio).floor(), 0); x < math.min(area.right * _ratio, _width); x++) {
        if (!_at(x, y)) continue;
        left = math.min(left, x / _ratio);
        top = math.min(top, y / _ratio);
        right = math.max(right, (x + 1) / _ratio);
        bottom = math.max(bottom, (y + 1) / _ratio);
      }
    }
    return left.isFinite ? Rect.fromLTRB(left, top, right, bottom) : null;
  }

  /// How many ink pixels of [box] its corners, rounded by [radius], would cut off.
  int cutBy(double radius, Rect box) {
    final shape = RRect.fromRectAndRadius(box, Radius.circular(radius));
    var cut = 0;
    for (final corner in [
      box.topLeft,
      box.topRight - Offset(radius, 0),
      box.bottomLeft - Offset(0, radius),
      box.bottomRight - Offset(radius, radius),
    ]) {
      final area = corner & Size.square(radius);
      for (var y = (area.top * _ratio).ceil(); y < (area.bottom * _ratio).floor(); y++) {
        for (var x = (area.left * _ratio).ceil(); x < (area.right * _ratio).floor(); x++) {
          if (_at(x, y) && !shape.contains(Offset((x + 0.5) / _ratio, (y + 0.5) / _ratio))) cut++;
        }
      }
    }
    return cut;
  }
}

/// Every icon of the iPad's player drawn whole: its ink clear of its button's edges and of the player's rounded corners,
/// and as large as the iPhone's own against the scale it takes, so no part of it is missing.
void main() {
  Future<void> fonts(WidgetTester tester) async {
    final saved = BiliFonts.family;
    addTearDown(() => BiliFonts.family = saved);
    await tester.runAsync(loadSystemFontStandIns);
    await tester.runAsync(SeekBar.precache);
    BiliFonts.family = BiliFonts.system;
  }

  Future<void> mount(WidgetTester tester, Widget child) => tester.pumpWidget(
    MaterialApp(
      theme: appTheme(),
      home: RepaintBoundary(
        key: const ValueKey('screen'),
        child: Material(
          color: Colors.black,
          child: Align(alignment: Alignment.topLeft, child: child),
        ),
      ),
    ),
  );

  PadRig rigWithParts() {
    const next = Episode(bvid: 'BV1', cid: 3, title: 'P3', current: false);
    final rig = PadRig(
      details: FakePageDetails(actions: FakeVideoActions(likeCount: 0, favCount: 0)),
      danmaku: rig08().danmaku,
    );
    rig.session
      ..episodes = const [
        Episode(bvid: 'BV1', cid: 1, title: 'P1', current: false),
        Episode(bvid: 'BV1', cid: 2, title: 'P2', current: true),
        next,
      ]
      ..next = next
      ..duration.value = 254;
    addTearDown(rig.dispose);
    return rig;
  }

  /// The ink in each of [keys]' buttons, checked to be clear of the button's edges.
  Future<Map<String, Size>> inkOf(WidgetTester tester, List<String> keys) async {
    final ink = await _Ink.of(tester);
    final sizes = <String, Size>{};
    for (final key in keys) {
      final button = tester.getRect(find.byKey(ValueKey(key)));
      final drawn = ink.within(button);
      expect(drawn, isNotNull, reason: '$key draws nothing');
      expect(
        button.deflate(1).expandToInclude(drawn!),
        button.deflate(1),
        reason: '$key: $drawn reaches the edge of $button',
      );
      sizes[key] = drawn.size;
    }
    return sizes;
  }

  for (final (state, playing, danmaku, locked, active) in [
    ('paused, 弹幕 on, unlocked, nothing given', false, true, false, false),
    ('playing, 弹幕 off, locked, all given', true, false, true, true),
  ]) {
    testWidgets("full screen: the iPhone's icons whole at the iPad's size ($state)", (tester) async {
      await fonts(tester);
      const icons = {
        'back': 'back',
        'like': 'like',
        'comments': 'comments',
        'favourite': 'favourite',
        'coin': 'coin',
        'charge': 'charge',
        'share': 'share',
        'more': 'more',
        'capture': 'capture',
        'lock': 'lock',
        'play': 'play',
        'danmaku': 'danmaku',
      };
      Future<void> set(PadRig rig) async {
        final actions = rig.details!.actions! as FakeVideoActions;
        actions
          ..liked = active
          ..favorited = active
          ..coins = active ? 1 : 0;
        rig.session.danmakuOn = danmaku;
        if (locked) rig.orientation.toggleLock();
        if (playing) rig.session.player.emit(const StatusChanged(PlayerStatus.playing));
        rig.session.changed();
        await tester.pumpAndSettle();
      }

      showAsPad(tester, landscape: true);
      final pad = rigWithParts();
      await mount(tester, PadFullScreenChrome(ui: pad.ui));
      await set(pad);
      final onPad = await inkOf(tester, [
        for (final key in icons.keys) 'pad-$key',
        if (danmaku) 'pad-danmaku-settings',
        'pad-prev',
        'landscape-next',
        'pad-pip',
        'pad-exit',
      ]);
      // ⏮ is ⏭ pointing back.
      expect(onPad['pad-prev']!.width, closeTo(onPad['landscape-next']!.width, 0.5));
      expect(onPad['pad-prev']!.height, closeTo(onPad['landscape-next']!.height, 0.5));
      await tester.pumpWidget(const SizedBox());

      // The iPhone's lock takes its controls away, so its closed padlock has no place to be measured beside them.
      showAsPhone(tester, landscape: true);
      final phone = rigWithParts();
      await mount(tester, LandscapeChrome(ui: phone.ui));
      await set(phone);
      if (locked) phone.orientation.toggleLock();
      await tester.pumpAndSettle();
      final onPhone = await inkOf(tester, [
        for (final key in icons.values)
          if (key != 'lock' || !locked) 'landscape-$key',
        if (danmaku) 'landscape-danmaku-settings',
        'landscape-next',
      ]);
      for (final MapEntry(:key, value: phone) in onPhone.entries) {
        final pad = onPad[key] ?? onPad[key.replaceFirst('landscape', 'pad')]!;
        expect(pad.width, closeTo(phone.width * PadFullScreenTheme.glyphScale, 0.8), reason: key);
        expect(pad.height, closeTo(phone.height * PadFullScreenTheme.glyphScale, 0.8), reason: key);
      }
    });
  }

  const page = Size(822, 822 * 9 / 16);
  final player = Offset.zero & page;

  testWidgets("the page: the iPhone's icons whole at the iPad's size, clear of the rounded corners", (tester) async {
    await fonts(tester);
    const keys = ['video-back', 'portrait-more', 'portrait-play', 'portrait-fullscreen'];
    showAsPad(tester, landscape: true);
    for (final playing in [false, true]) {
      Future<Map<String, Size>> shown({required bool pad}) async {
        final rig = rigWithParts();
        await mount(
          tester,
          SizedBox.fromSize(
            key: ObjectKey(rig),
            size: page,
            child: PortraitControls(ui: rig.ui, pad: pad),
          ),
        );
        if (playing) rig.session.player.emit(const StatusChanged(PlayerStatus.playing));
        await tester.pumpAndSettle();
        final sizes = await inkOf(tester, keys);
        if (pad) expect((await _Ink.of(tester)).cutBy(PadIslandTheme.playerRadius, player), 0);
        return sizes;
      }

      final onPad = await shown(pad: true);
      final onPhone = await shown(pad: false);
      for (final key in keys) {
        final scaled = onPhone[key]! * PadInlineControlsTheme.glyphScale;
        // The lines keep the iPhone's thickness.
        expect(onPad[key]!.width, closeTo(scaled.width, 0.8), reason: key);
        expect(onPad[key]!.height, closeTo(scaled.height, 0.8), reason: key);
      }
    }
  });

  testWidgets('the page: the hidden line and a note stay clear of the rounded corners, as the iPhone\'s line would '
      'not', (tester) async {
    await fonts(tester);
    showAsPad(tester, landscape: true);
    Future<int> cut({required bool pad}) async {
      final rig = rigWithParts();
      await mount(
        tester,
        SizedBox.fromSize(
          key: ObjectKey(rig),
          size: page,
          child: PortraitControls(ui: rig.ui, pad: pad),
        ),
      );
      const end = PositionChanged(seconds: 254, hostMs: 0, rate: 1);
      rig.session.clock.handle(end);
      rig.session.player.emit(end);
      rig.session.notes.add('已成功切换至1080P 高清' * 8, stay: true);
      rig.chrome.hide();
      await tester.pumpAndSettle();
      final ink = await _Ink.of(tester);
      expect(ink.within(Rect.fromLTWH(page.width / 2, page.height - 3, 20, 3)), isNotNull, reason: 'the line draws');
      return ink.cutBy(PadIslandTheme.playerRadius, player);
    }

    expect(await cut(pad: false), greaterThan(0));
    expect(await cut(pad: true), 0);
  });

  const card = VideoCard(
    aid: 1,
    bvid: 'BV1next',
    cid: 2,
    title: '小猫们跳房子大会',
    cover: '',
    duration: 255,
    ownerMid: 3,
    ownerName: '木子_',
    views: 1703000,
    danmaku: 679,
    likes: 0,
  );

  testWidgets("the page's end screen: its icons whole, everything clear of the rounded corners", (tester) async {
    await fonts(tester);
    showAsPad(tester, landscape: true);
    final rig = rigWithParts();
    rig.session
      ..ended = true
      ..shareLink = Uri.parse('https://b23.tv/BV1')
      ..related = const [card];
    await mount(
      tester,
      SizedBox.fromSize(
        size: page,
        child: PadEndInline(ui: rig.ui),
      ),
    );
    await tester.pumpAndSettle();
    await inkOf(tester, ['end-back', 'end-more']);
    expect((await _Ink.of(tester)).cutBy(PadIslandTheme.playerRadius, player), 0);
    for (final painter in find.byType(CustomPaint).evaluate()) {
      final box = painter.renderObject! as RenderBox;
      final paint = painter.widget as CustomPaint;
      if (paint.size.width < 20 || paint.size.height < 18 || paint.size.width > 40) continue;
      final rect = box.localToGlobal(Offset.zero) & box.size;
      final drawn = (await _Ink.of(tester)).within(rect.inflate(3))!;
      expect(rect.inflate(0.6).expandToInclude(drawn), rect.inflate(0.6), reason: '${paint.painter}: $drawn in $rect');
    }
  });

  testWidgets("full screen's end: its icons whole inside their columns", (tester) async {
    await fonts(tester);
    showAsPad(tester, landscape: true);
    final rig = rigWithParts();
    rig.session
      ..ended = true
      ..shareLink = Uri.parse('https://b23.tv/BV1')
      ..related = const [card];
    await mount(tester, PadEndFullScreen(ui: rig.ui));
    await tester.pumpAndSettle();
    final ink = await _Ink.of(tester);
    await inkOf(tester, ['pad-end-back']);
    for (final key in ['replay', 'like', 'dislike', 'coin', 'favourite', 'share']) {
      final column = tester.getRect(find.byKey(ValueKey('pad-end-$key')));
      final icon = Rect.fromLTWH(column.left, column.top - 6, column.width, 40);
      final drawn = ink.within(icon)!;
      expect(drawn.left, greaterThan(column.left + 1), reason: key);
      expect(drawn.right, lessThan(column.right - 1), reason: key);
      expect(drawn.top, greaterThan(column.top - 2), reason: key);
      expect(drawn.height, inInclusiveRange(18, 27), reason: key);
    }
  });
}
