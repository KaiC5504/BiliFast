import 'dart:io';

import 'package:bilifast/app/app_scope.dart';
import 'package:bilifast/settings/playback/autoplay_settings_page.dart';
import 'package:bilifast/settings/playback/danmaku_subtitle_settings_page.dart';
import 'package:bilifast/settings/playback/home_feed_settings_page.dart';
import 'package:bilifast/settings/playback/other_settings_page.dart';
import 'package:bilifast/settings/playback/playback_settings_page.dart';
import 'package:bilifast/settings/playback/quality_settings_page.dart';
import 'package:bilifast/settings/settings_page.dart';
import 'package:bilifast/shared/theme.dart';
import 'package:bilifast/video/player_prefs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/look_alike.dart';
import '../support/stand_in_fonts.dart';
import '../video/mixed_lines.dart' show appTheme;
import 'settings_fakes.dart';

// Its own file: the stand-ins replace Roboto and the Cupertino families for every later test in the isolate.

/// The playback pages as KaiC's iPhone draws them, under the system font, in the states of his screenshots (170-174,
/// 178, 179, 279, 282, 283). Each must fit at 440 pt; with BILIFAST_SHOTS naming a folder outside the repo, the 3× shots are saved
/// there for tools/screen_diff.py (the official bar is 10 pt taller: `--anchor 106:116`).
void main() {
  Future<void> shoot(WidgetTester tester, String name, Widget page) async {
    final saved = BiliFonts.family;
    addTearDown(() => BiliFonts.family = saved);
    BiliFonts.family = BiliFonts.system;
    await tester.runAsync(loadSystemFontStandIns);
    showAsPhone(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        debugShowCheckedModeBanner: false,
        home: RepaintBoundary(key: const ValueKey('shot'), child: page),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'nothing overflows');
    final shots = Platform.environment['BILIFAST_SHOTS'];
    if (shots != null) await saveShot(tester, find.byKey(const ValueKey('shot')), '$shots/$name.png');
  }

  testWidgets('设置 with 首页推荐设置 and 播放设置 (50)', (tester) async {
    final world = await SettingsWorld.create();
    addTearDown(world.dispose);
    await shoot(
      tester,
      '50-settings',
      AppScope(
        services: world.services,
        child: SettingsPage(prefs: PlayerPrefs.memory(), version: '1.3.0 (9)'),
      ),
    );
    final value = find.text('双列/Wi-Fi/免流/移动网络下自动播放');
    expect(tester.getSize(value).width, lessThan(240), reason: 'the whole value shows');
  });

  testWidgets('首页推荐设置 (170)', (tester) async {
    await shoot(tester, '170-home-feed', HomeFeedSettingsPage(prefs: PlayerPrefs.memory()));
  });

  testWidgets('播放设置 (171)', (tester) async {
    await shoot(tester, '171-playback', PlaybackSettingsPage(prefs: PlayerPrefs.memory()));
  });

  testWidgets('自动播放设置 (172)', (tester) async {
    await shoot(tester, '172-autoplay', AutoplaySettingsPage(prefs: PlayerPrefs.memory()));
  });

  testWidgets('竖屏模式设置 (173)', (tester) async {
    await shoot(tester, '173-vertical', VerticalModeSettingsPage(prefs: PlayerPrefs.memory()));
  });

  testWidgets('小窗播放/后台听视频设置 (174)', (tester) async {
    await shoot(tester, '174-pip', PipSettingsPage(prefs: PlayerPrefs.memory()));
  });

  testWidgets('动态视频是否自动播放 (178)', (tester) async {
    await shoot(tester, '178-list-picker', AutoplayChoicePage.list(choice: AutoplayChoice.always, onChanged: (_) {}));
  });

  testWidgets('首页自动播放 (179)', (tester) async {
    await shoot(tester, '179-home-picker', AutoplayChoicePage.home(choice: AutoplayChoice.always, onChanged: (_) {}));
  });

  // The official bar is 10 pt taller than ours, so 3× rows sit 30 px higher than in the screenshots.
  double px(double pt) => pt * 3 + 30;

  testWidgets('其它设置 (279): 音量均衡\'s modes 30 pt in under 2 px hairlines, the ✓ on 标准模式', (tester) async {
    await shoot(tester, '279-other', OtherSettingsPage(prefs: PlayerPrefs.memory()));
    Rect row(String key) => tester.getRect(find.byKey(ValueKey(key)));
    // 279: rows from 390, 520, 651 (under a px of white), 828, 1005, 1135 and 1265 px.
    expect(px(row('other-viewers').top), closeTo(390, 0.5));
    expect(px(row('other-volume').top), closeTo(520, 0.5));
    expect(px(row('other-volume-standard').top), closeTo(651, 0.5));
    expect(px(row('other-volume-dynamic').top), closeTo(828, 0.5));
    expect(px(row('other-eye-care').top), closeTo(1005, 0.5));
    expect(px(row('other-colour-assist').top), closeTo(1135, 0.5));
    expect(px(row('other-https').top), closeTo(1265, 0.5));
    expect(tester.getTopLeft(find.text('标准模式')).dx * 3, closeTo(90, 1));
    final check = tester.getRect(find.byKey(const ValueKey('settings-check')));
    // 279's ✓ ink: 1230-1267 × 723-750 px.
    expect(check.right * 3, closeTo(1268, 1.5));
    expect(px(check.center.dy), closeTo(737, 1.5));
    expect(find.byKey(const ValueKey('settings-check')), findsOneWidget);
  });

  testWidgets('弹幕/字幕设置 (282)', (tester) async {
    await shoot(tester, '282-danmaku-subtitle', DanmakuSubtitleSettingsPage(prefs: PlayerPrefs.memory()));
    // 282: as 174, the labelled sections' hairlines at 440 and 887 px and the rows under them.
    expect(px(tester.getRect(find.byKey(const ValueKey('danmaku-remember'))).top), closeTo(441, 0.5));
    expect(px(tester.getRect(find.byKey(const ValueKey('subtitle-feedback'))).top), closeTo(888, 0.5));
  });

  testWidgets('清晰度设置 (283): its row 12 px under the bar with no hairline over it', (tester) async {
    await shoot(tester, '283-quality', QualitySettingsPage(prefs: PlayerPrefs.memory()));
    final row = tester.getRect(find.byKey(const ValueKey('quality-prefer-hdr')));
    expect(px(row.top), closeTo(360, 0.5));
    expect(row.height * 3, closeTo(176, 0.01));
  });
}
