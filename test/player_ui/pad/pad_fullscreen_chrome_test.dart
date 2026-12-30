import 'package:bili_core/api.dart' show Chapter, VideoShot;
import 'package:bilifast/player/bili_player.dart' show PlayerStatus, StatusChanged;
import 'package:bilifast/player_ui/landscape_chrome.dart';
import 'package:bilifast/player_ui/pad/pad_fullscreen_chrome.dart';
import 'package:bilifast/player_ui/panels/panel_controller.dart';
import 'package:bilifast/shared/theme.dart';
import 'package:bilifast/video/player_prefs.dart';
import 'package:bilifast/video/player_session.dart' show Episode;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_video_actions.dart';
import '../../support/stand_in_fonts.dart';
import '../seek_preview_test.dart' show testSheets;
import 'pad_rig.dart';

/// The bottom row, left to right, with everything it can show.
const _row = [
  'pad-prev',
  'pad-play',
  'landscape-next',
  'pad-danmaku',
  'pad-danmaku-settings',
  'pad-danmaku-field',
  'pad-episodes',
  'pad-speed',
  'pad-hi-res',
  'pad-quality',
  'pad-pip',
  'pad-exit',
];

void main() {
  /// The system font's stand-ins, whose widths the phone's are.
  Future<void> systemFont(WidgetTester tester) async {
    final saved = BiliFonts.family;
    addTearDown(() => BiliFonts.family = saved);
    await tester.runAsync(loadSystemFontStandIns);
    BiliFonts.family = BiliFonts.system;
  }

  Future<PadRig> mount(WidgetTester tester, {PadRig? rig, bool landscape = true}) async {
    final padRig = rig ?? rig08();
    await padRig.mount(tester, PadFullScreenChrome(ui: padRig.ui), landscape: landscape);
    await tester.pump();
    return padRig;
  }

  FakeVideoActions actionsOf(PadRig rig) => rig.details!.actions! as FakeVideoActions;

  Future<void> tap(WidgetTester tester, String key) async {
    await tester.tap(find.byKey(ValueKey(key)));
    await tester.pump();
  }

  testWidgets('the top row: back, 点赞 with its count, 评论, 收藏, 投币, 充电, 分享 and ⋮ each do their thing', (tester) async {
    final rig = await mount(tester);
    final actions = actionsOf(rig);
    expect(find.text('3959'), findsOneWidget);

    await tap(tester, 'pad-back');
    expect(rig.backs, 1);
    await tap(tester, 'pad-like');
    await tap(tester, 'pad-comments');
    expect(rig.comments, 1);
    await tap(tester, 'pad-favourite');
    await tap(tester, 'pad-coin');
    await tap(tester, 'pad-share');
    expect(actions.calls, ['toggleLike', 'ask favourites', 'ask coin', 'ask share']);
    expect(rig.chrome.shows, 5);
    expect(find.bySemanticsLabel('不喜欢'), findsNothing);

    await tap(tester, 'pad-charge');
    expect(find.text('暂不支持充电'), findsOneWidget);
    await drainToast(tester);

    await tap(tester, 'pad-more');
    expect(rig.panels.value, PlayerPanel.more);
  });

  testWidgets("the iPhone's order, with 评论's count following the page's", (tester) async {
    final rig = await mount(tester);
    final places = [
      for (final key in [
        'pad-like',
        'pad-comments',
        'pad-favourite',
        'pad-coin',
        'pad-charge',
        'pad-share',
        'pad-more',
      ])
        centreOf(tester, key).dx,
    ];
    expect(places, [...places]..sort());
    for (var i = 1; i < 6; i++) {
      expect(places[i] - places[i - 1], closeTo(70, 0.01));
    }

    Finder count(String text) =>
        find.descendant(of: find.byKey(const ValueKey('pad-comments')), matching: find.text(text));
    expect(count('63'), findsNothing);
    rig.replies.value = 63;
    await tester.pump();
    expect(count('63'), findsOneWidget);
  });

  testWidgets('the rows hold their place as the status bar goes and its inset with it, and comes back', (tester) async {
    final rig = await mount(tester);
    const keys = ['pad-back', 'pad-title', 'pad-online', 'pad-uploader', 'pad-like', 'pad-more', 'pad-bar', 'pad-exit'];
    Map<String, Offset> places() => {for (final key in keys) key: centreOf(tester, key)};
    Future<void> inset(double top) async {
      final padding = FakeViewPadding(top: top * 2, bottom: 40);
      tester.view
        ..padding = padding
        ..viewPadding = padding;
      await tester.pumpAndSettle();
    }

    final shown = places();
    expect(shown['pad-back']!.dy, closeTo(52.8, 0.01));
    rig.chrome.hide();
    await inset(0);
    rig.chrome.show();
    await tester.pumpAndSettle();
    expect(places(), shown, reason: 'back on screen before iOS gives the inset back');
    await inset(24);
    expect(places(), shown);

    await inset(32);
    final lower = places();
    expect(lower['pad-back']!.dy, closeTo(60.8, 0.01));
    await inset(0);
    expect(places(), lower, reason: 'the largest seen is kept');
  });

  testWidgets('entered with the status bar already gone, the top row leaves its room', (tester) async {
    final rig = rig08();
    await rig.mount(
      tester,
      Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(padding: EdgeInsets.zero),
          child: PadFullScreenChrome(ui: rig.ui),
        ),
      ),
    );
    expect(centreOf(tester, 'pad-back').dy, closeTo(52.8, 0.01));
  });

  testWidgets('N人正在看 and the uploader chip under the title; + 关注 follows and reads 已关注 after', (tester) async {
    final rig = await mount(tester);
    expect(find.text('4000+人正在看'), findsOneWidget);
    expect(find.text('关注'), findsOneWidget);

    await tap(tester, 'pad-follow');
    expect(actionsOf(rig).calls, ['tapFollow']);
    actionsOf(rig)
      ..following = true
      ..notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text('已关注'), findsOneWidget);
    expect(find.bySemanticsLabel('已关注'), findsOneWidget);
  });

  testWidgets('截图 saves and toasts; the lock turns the rotation lock on and off; no 截图 where frames cannot be taken', (
    tester,
  ) async {
    final rig = await mount(tester);
    await tap(tester, 'pad-capture');
    expect(rig.session.calls, ['captureFrame']);
    await tester.pump();
    expect(find.text('已保存到相册'), findsOneWidget);
    await drainToast(tester);

    expect(find.bySemanticsLabel('锁定屏幕方向'), findsOneWidget);
    await tap(tester, 'pad-lock');
    expect(rig.orientation.locked, isTrue);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('解锁屏幕方向'), findsOneWidget);

    rig.session
      ..canCaptureFrame = false
      ..changed();
    await tester.pump();
    expect(find.byKey(const ValueKey('pad-capture')), findsNothing);
    expect(find.byKey(const ValueKey('pad-lock')), findsOneWidget);
  });

  testWidgets('the bottom row: ▶, 弹, 弹幕设置, the field, 倍速, 1080P with 高码率, 小窗 and 退出全屏', (tester) async {
    final rig = await mount(tester);
    expect(find.byKey(const ValueKey('pad-quality-tag')), findsOneWidget);
    expect(find.text('高码率'), findsOneWidget);
    expect(find.text('1080P'), findsOneWidget);
    expect(find.text('倍速'), findsOneWidget);

    await tap(tester, 'pad-play');
    expect(rig.session.calls, ['togglePlay']);

    await tap(tester, 'pad-danmaku-settings');
    expect(rig.panels.value, PlayerPanel.danmakuSettings);
    rig.panels.close();
    await tester.pumpAndSettle();

    await tap(tester, 'pad-danmaku-field');
    expect(rig.danmaku!.session.sendOpen.value, isTrue);

    await tap(tester, 'pad-speed');
    expect(rig.panels.value, PlayerPanel.speed);
    rig.panels.close();
    await tester.pumpAndSettle();

    await tap(tester, 'pad-quality');
    expect(rig.panels.value, PlayerPanel.quality);
    rig.panels.close();
    await tester.pumpAndSettle();

    await tap(tester, 'pad-pip');
    expect(rig.session.calls.last, 'startPictureInPicture');

    await tap(tester, 'pad-exit');
    expect(rig.backs, 1);

    await tap(tester, 'pad-danmaku');
    expect(rig.session.calls.last, 'setDanmakuOn false');
    await tester.pump();
    // As on the phone (34), danmaku off closes the row up behind the toggle.
    expect(find.byKey(const ValueKey('pad-danmaku-field')), findsNothing);
    expect(find.byKey(const ValueKey('pad-danmaku-settings')), findsNothing);
  });

  testWidgets('a failed 小窗 toasts why; without 小窗 support it stays, faded, and only keeps the controls up', (
    tester,
  ) async {
    final rig = rig08()..session.failure = '小窗播放启动失败';
    await mount(tester, rig: rig);
    await tap(tester, 'pad-pip');
    await tester.pump();
    expect(find.text('小窗播放启动失败'), findsOneWidget);
    await drainToast(tester);

    rig.session
      ..pictureInPictureSupported = false
      ..changed();
    await tester.pump();
    final shows = rig.chrome.shows;
    final calls = rig.session.calls.length;
    await tap(tester, 'pad-pip');
    expect(rig.session.calls.length, calls);
    expect(rig.chrome.shows, shows + 1);
    expect(find.descendant(of: find.byKey(const ValueKey('pad-pip')), matching: find.byType(Opacity)), findsOneWidget);
  });

  testWidgets('⏮ plays the part before; at the first part or a single video it stays, half white, doing nothing', (
    tester,
  ) async {
    final rig = await mount(tester);
    await tap(tester, 'pad-prev');
    expect(rig.session.calls, isEmpty);
    expect(rig.chrome.shows, 1);

    rig.session
      ..episodes = const [
        Episode(bvid: 'BV1', cid: 1, title: 'P1', current: false),
        Episode(bvid: 'BV1', cid: 2, title: 'P2', current: true),
      ]
      ..changed();
    await tester.pump();
    await tap(tester, 'pad-prev');
    expect(rig.session.calls, ['playEpisode BV1 1']);
    // The last part has no next: ⏭ is there, faded.
    await tap(tester, 'landscape-next');
    expect(rig.session.calls, ['playEpisode BV1 1']);
    // With parts, 选集 comes before 倍速 as on the phone.
    await tap(tester, 'pad-episodes');
    expect(rig.panels.value, PlayerPanel.episodes);
  });

  testWidgets("the iPhone's ⏭ comes after ▶ with parts, playing the next; a single video has none", (tester) async {
    final rig = await mount(tester);
    expect(find.byKey(const ValueKey('landscape-next')), findsNothing);
    const next = Episode(bvid: 'BV1', cid: 2, title: 'P2', current: false);
    rig.session
      ..episodes = const [Episode(bvid: 'BV1', cid: 1, title: 'P1', current: true), next]
      ..next = next
      ..changed();
    await tester.pump();
    expect(centreOf(tester, 'landscape-next').dx, greaterThan(centreOf(tester, 'pad-play').dx + 44));
    expect(centreOf(tester, 'pad-danmaku').dx, greaterThan(centreOf(tester, 'landscape-next').dx + 44));
    await tap(tester, 'landscape-next');
    expect(rig.session.calls, ['playEpisode BV1 2']);
  });

  testWidgets('the field reads UP主已关闭弹幕 and opens nothing when the uploader closed danmaku', (tester) async {
    final rig = rig08();
    rig.danmaku!.feed.uploaderClosed = true;
    await mount(tester, rig: rig);
    expect(find.text('UP主已关闭弹幕'), findsOneWidget);
    await tap(tester, 'pad-danmaku-field');
    expect(rig.danmaku!.session.sendOpen.value, isFalse);
  });

  testWidgets('the chapter line names the chapter playing; the times are either side of the bar', (tester) async {
    final rig = await mount(tester);
    expect(find.text('章节 · 开场'), findsOneWidget);
    expect(find.text('00:00'), findsOneWidget);
    expect(find.text('04:14'), findsOneWidget);

    rig.session.clock.jump(100);
    rig.session.readout.refresh();
    await tester.pump();
    expect(find.text('章节 · 队长出发'), findsOneWidget);
    expect(find.text('01:40'), findsOneWidget);

    rig.session
      ..chapters = const []
      ..changed();
    await tester.pump();
    expect(find.byKey(const ValueKey('chapter-words')), findsNothing);
    // The bar keeps its place without chapters.
    expect(centreOf(tester, 'pad-bar').dy, closeTo(732, 1));
  });

  testWidgets("章节 · title › opens the iPhone's 章节 panel, anywhere on the line and just over it", (tester) async {
    final semantics = tester.ensureSemantics();
    final rig = await mount(tester);
    final line = tester.getRect(find.byKey(const ValueKey('chapter-words')));
    for (final place in [line.centerLeft + const Offset(4, 0), line.centerRight - const Offset(2, 0)]) {
      final shows = rig.chrome.shows;
      await tester.tapAt(place);
      expect(rig.panels.value, PlayerPanel.chapters);
      expect(rig.chrome.shows, shows + 1);
      rig.panels.close();
      await tester.pumpAndSettle();
    }
    final target = find.byKey(const ValueKey('pad-chapters'));
    expect(tester.getSize(target).height, greaterThanOrEqualTo(BiliMetrics.chromeButton));
    expect(tester.getRect(target).right, line.right, reason: 'the rest of the row stays the gestures\'');
    expect(
      tester.getRect(target).bottom,
      lessThanOrEqualTo(tester.getRect(find.byKey(const ValueKey('pad-bar'))).top + 0.01),
      reason: 'the bar keeps its own touches',
    );
    expect(tester.getSemantics(target), isSemantics(label: '章节', isButton: true, hasTapAction: true));
    tester.semantics.tap(find.semantics.byLabel('章节'));
    expect(rig.panels.value, PlayerPanel.chapters);
    semantics.dispose();
  });

  testWidgets("a long chapter title gives way before the screen's edge, its › kept", (tester) async {
    final rig = rig08();
    rig.session.chapters = [Chapter(from: 0, to: 254, title: '很长的章节名' * 30)];
    await mount(tester, rig: rig, landscape: false);
    expect(tester.takeException(), isNull);
    final line = tester.getRect(find.byKey(const ValueKey('chapter-words')));
    expect(line.left, PadFullScreenTheme.chapterLeft);
    expect(line.right, closeTo(834 - PadFullScreenTheme.chapterLeft, 0.01));
  });

  testWidgets("章节进度条: the strip along the bottom under the open panel and the bar's ticks, both gone once off", (
    tester,
  ) async {
    final rig = await mount(tester);
    final strip = find.byKey(const ValueKey('chapter-strip'));
    final ticks = find.byKey(const ValueKey('pad-chapter-ticks'));
    expect(strip, findsNothing);
    expect(ticks, findsOneWidget);

    rig.panels.open(PlayerPanel.chapters);
    await tester.pumpAndSettle();
    expect(tester.getRect(strip), const Rect.fromLTRB(0, 834 - ChapterStripTheme.height, 1194, 834));

    rig.session
      ..chapterBar = false
      ..changed();
    await tester.pumpAndSettle();
    expect(strip, findsNothing);
    expect(ticks, findsNothing);
    rig.panels.close();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chapter-words')), findsOneWidget, reason: 'its panel stays in reach');
  });

  testWidgets("Hi-Res无损 shows while the part offers it, between 倍速 and the quality in the row's own size", (
    tester,
  ) async {
    final rig = await mount(tester);
    final hiRes = find.byKey(const ValueKey('pad-hi-res'));
    expect(hiRes, findsNothing);
    final exit = centreOf(tester, 'pad-exit'), quality = centreOf(tester, 'pad-quality');

    rig.session
      ..hiResOffered = true
      ..changed();
    await tester.pump();
    final button = tester.widget<ChromeHiResButton>(hiRes);
    expect(button.fontSize, PadFullScreenTheme.labelText);
    final words = find.descendant(of: hiRes, matching: find.text(HiResButtonTheme.label));
    Color? ink() => tester.widget<Text>(words).style!.color;
    expect(ink(), BiliColors.onVideo);
    expect(tester.getRect(hiRes).left, greaterThan(tester.getRect(find.byKey(const ValueKey('pad-speed'))).right));
    expect(tester.getRect(hiRes).right, lessThan(tester.getRect(find.byKey(const ValueKey('pad-quality'))).left));
    expect(centreOf(tester, 'pad-quality'), quality);
    expect(centreOf(tester, 'pad-exit'), exit);
    // Its 大会员 stands over its words as 高码率 over 1080P's.
    Offset over(Finder tag, Finder words) => tester.getRect(tag).centerRight - tester.getRect(words).centerRight;
    expect(
      over(find.byKey(const ValueKey('landscape-hi-res-tag')), words),
      within(distance: 0.01, from: over(find.byKey(const ValueKey('pad-quality-tag')), find.text('1080P'))),
    );

    await tap(tester, 'pad-hi-res');
    expect(rig.session.calls, ['setHiRes true']);
    expect(rig.chrome.shows, 1);
    await tester.pump();
    expect(ink(), HiResButtonTheme.on);
    rig.session.failure = '切换失败，请稍后重试';
    await tap(tester, 'pad-hi-res');
    await tester.pump();
    expect(rig.session.calls.last, 'setHiRes false');
    expect(find.text('切换失败，请稍后重试'), findsOneWidget);
    await drainToast(tester);
  });

  testWidgets("hidden: the iPhone's N人正在看 in the corner, gone with a panel or 其它设置's switch off", (tester) async {
    final saved = PlayerPrefs.shared;
    addTearDown(() => PlayerPrefs.shared = saved);
    PlayerPrefs.shared = PlayerPrefs.memory();
    final rig = await mount(tester);
    final corner = find.byKey(const ValueKey('landscape-corner-online'));
    expect(corner, findsNothing);

    rig.chrome.hide();
    await tester.pumpAndSettle();
    expect(find.descendant(of: corner, matching: find.text('4000+人正在看')), findsOneWidget);
    final place = tester.getRect(corner);
    expect(place.left, closeTo(LandscapeActionTheme.cornerInset, 0.01));
    expect(place.center.dy, closeTo(834 - LandscapeActionTheme.cornerCentre, 0.01));

    rig.panels.open(PlayerPanel.speed);
    await tester.pumpAndSettle();
    expect(corner, findsNothing);
    rig.panels.open(PlayerPanel.chapters);
    await tester.pumpAndSettle();
    expect(tester.getRect(corner).top, closeTo(place.top - ChapterStripTheme.cornerLift, 0.01), reason: '273');
    rig.panels.close();
    await tester.pumpAndSettle();
    expect(corner, findsOneWidget);

    rig.chrome.show();
    await tester.pumpAndSettle();
    expect(corner, findsNothing);

    PlayerPrefs.shared.showViewers = false;
    rig.chrome.hide();
    await tester.pumpAndSettle();
    expect(corner, findsNothing);
  });

  testWidgets('hidden: the controls fade and take no touches; a panel puts them aside too', (tester) async {
    final rig = await mount(tester);
    IgnorePointer chrome() => tester.widget<IgnorePointer>(find.byKey(const ValueKey('pad-chrome')));
    expect(chrome().ignoring, isFalse);

    rig.chrome.hide();
    await tester.pumpAndSettle();
    expect(chrome().ignoring, isTrue);
    expect(find.text('寻找好位置'), findsNothing);

    rig.chrome.show();
    rig.panels.open(PlayerPanel.speed);
    await tester.pumpAndSettle();
    expect(chrome().ignoring, isTrue);
  });

  testSheets('holding the bar keeps the controls up and shows the preview over the TV', (tester) async {
    final rig = await mount(tester);
    rig.session.seekFrames.value = VideoShot(
      sheets: const ['https://i0.hdslb.com/bfs/videoshot/sheet.jpg'],
      columns: 10,
      rows: 10,
      times: [for (var i = 0; i <= 100; i++) i * 3],
    );
    final bar = find.byKey(const ValueKey('pad-bar'));
    final gesture = await tester.startGesture(tester.getCenter(bar));
    await gesture.moveBy(const Offset(40, 0));
    await gesture.moveBy(const Offset(40, 0));
    await tester.pump(const Duration(milliseconds: 300));
    expect(rig.chrome.barHeld, isTrue);
    expect(rig.session.calls, contains('wantSeekFrames'));
    expect(tester.widget<IgnorePointer>(find.byKey(const ValueKey('pad-chrome'))).ignoring, isFalse);
    expect(tester.widget<AnimatedOpacity>(find.byKey(const ValueKey('seek-preview'))).opacity, 1);
    expect(find.byKey(const ValueKey('seek-preview-time')), findsOneWidget);
    expect(find.byKey(const ValueKey('seek-preview-chapter')), findsOneWidget);
    await gesture.up();
    await tester.pump();
    expect(rig.session.calls.last, startsWith('commitSeek'));
    expect(rig.chrome.barHeld, isFalse);
    // The sheets never load in tests; let the preview's fade finish.
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('the play glyph follows the player', (tester) async {
    final rig = await mount(tester);
    expect(find.bySemanticsLabel('播放'), findsOneWidget);
    rig.session.player.emit(const StatusChanged(PlayerStatus.playing));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('暂停'), findsOneWidget);
    rig.session.player.emit(const StatusChanged(PlayerStatus.buffering));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('暂停'), findsOneWidget, reason: '18 keeps ⏸ while it buffers');
    rig.session.player.emit(const StatusChanged(PlayerStatus.paused));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('播放'), findsOneWidget);
  });

  testWidgets('upright (no screenshot): the same bars at 834 wide, nothing overflowing, the title giving way', (
    tester,
  ) async {
    await mount(tester, landscape: false);
    expect(tester.takeException(), isNull);
    expect(centreOf(tester, 'pad-more').dx, closeTo(834 - 34, 1));
    expect(centreOf(tester, 'pad-like').dx, closeTo(834 - 454, 1));
    expect(centreOf(tester, 'pad-exit').dx, closeTo(834 - 34.2, 1));
    expect(centreOf(tester, 'pad-bar').dy, closeTo(1194 - 102, 1));
    final title = tester.getRect(find.byKey(const ValueKey('pad-title')));
    expect(title.right, lessThan(834 - 454 - 22));
    expect(tester.getSize(find.byKey(const ValueKey('pad-danmaku-field'))).width, greaterThan(200));
  });

  for (final size in const [Size(1133, 744), Size(744, 1133), Size(1376, 1032), Size(1032, 1376)]) {
    testWidgets('laid out without overflow at ${size.width.toInt()} × ${size.height.toInt()}, parts and all', (
      tester,
    ) async {
      final rig = rig08();
      const next = Episode(bvid: 'BV1', cid: 3, title: 'P3', current: false);
      rig.session
        ..episodes = const [
          Episode(bvid: 'BV1', cid: 1, title: 'P1', current: false),
          Episode(bvid: 'BV1', cid: 2, title: 'P2', current: true),
          next,
        ]
        ..next = next
        ..rate = 1.25;
      await mount(tester, rig: rig);
      tester.view.physicalSize = size * 2;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(centreOf(tester, 'pad-exit').dx, closeTo(size.width - 34.2, 1));
      expect(tester.getSize(find.byKey(const ValueKey('pad-danmaku-field'))).width, greaterThan(70));
      final title = tester.getRect(find.byKey(const ValueKey('pad-title')));
      expect(title.width, greaterThan(120));
      expect(title.right, lessThan(tester.getRect(find.byKey(const ValueKey('pad-like'))).left));
    });
  }

  testWidgets('at 744 upright Hi-Res无损, 高码率, 选集, ⏭ and a rate all fit, none overlapping, danmaku on or off', (
    tester,
  ) async {
    await systemFont(tester);
    final rig = rig08();
    const next = Episode(bvid: 'BV1', cid: 3, title: 'P3', current: false);
    rig.session
      ..episodes = const [
        Episode(bvid: 'BV1', cid: 1, title: 'P1', current: false),
        Episode(bvid: 'BV1', cid: 2, title: 'P2', current: true),
        next,
      ]
      ..next = next
      ..hiResOffered = true
      ..rate = 1.25;
    await mount(tester, rig: rig);
    final wide = {for (final key in _row) key: tester.getRect(find.byKey(ValueKey(key)))};
    tester.view.physicalSize = const Size(744, 1133) * 2;
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    List<Rect> placed(List<String> keys) => [for (final key in keys) tester.getRect(find.byKey(ValueKey(key)))];
    void apart(List<Rect> places) {
      expect(places.first.left, closeTo(PadFullScreenTheme.prevLeft, 0.01));
      expect(places.last.right, closeTo(744 - PadFullScreenTheme.exitRight, 0.01));
      for (var i = 1; i < places.length; i++) {
        expect(places[i].left, greaterThanOrEqualTo(places[i - 1].right), reason: _row[i]);
      }
    }

    apart(placed(_row));
    final field = tester.getRect(find.byKey(const ValueKey('pad-danmaku-field')));
    expect(field.width, closeTo(PadFullScreenTheme.fieldLeast, 0.01));
    for (final (tag, beside) in [('landscape-hi-res-tag', 'pad-quality'), ('pad-quality-tag', 'pad-pip')]) {
      expect(
        tester.getRect(find.byKey(ValueKey(tag))).right,
        lessThan(tester.getRect(find.byKey(ValueKey(beside))).left + BiliMetrics.chromeTextPad),
        reason: tag,
      );
    }

    rig.session
      ..danmakuOn = false
      ..changed();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    apart(placed([..._row]..removeWhere({'pad-danmaku-settings', 'pad-danmaku-field'}.contains)));

    rig.session
      ..danmakuOn = true
      ..changed();
    tester.view.physicalSize = const Size(1194, 834) * 2;
    await tester.pumpAndSettle();
    expect({for (final key in _row) key: tester.getRect(find.byKey(ValueKey(key)))}, wide);
    expect(
      wide['pad-danmaku-settings']!.left - wide['pad-danmaku']!.right,
      closeTo(PadFullScreenTheme.danmakuToSettings, 0.01),
      reason: 'the gaps give way only where there is no room',
    );
  });

  testWidgets('the phone keeps LandscapeChrome; the iPad chrome is its own', (tester) async {
    final rig = await mount(tester);
    expect(find.byType(LandscapeChrome), findsNothing);
    expect(find.byKey(const ValueKey('landscape-chrome')), findsNothing);
    expect(rig.ui.session, isNotNull);
  });
}
