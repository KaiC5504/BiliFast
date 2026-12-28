import 'dart:io';

import 'package:bili_core/api.dart' show UploaderCard, OfficialKind;
import 'package:bilifast/shared/theme.dart';
import 'package:bilifast/video/intro/collection_row.dart';
import 'package:bilifast/video/intro/intro_tab.dart';
import 'package:bilifast/video/intro/title_block.dart';
import 'package:bilifast/video/intro/uploader_row.dart';
import 'package:bilifast/video/page_tabs.dart' show DanmakuMark;
import 'package:bilifast/player_ui/end_screen_portrait.dart' show CountGlyph, CountPainter;
import 'package:bilifast/shared/action_glyphs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_video_actions.dart';
import '../../support/look_alike.dart';
import '../mixed_lines.dart' show appTheme;
import 'pad_body_fixtures.dart';
import 'pad_body_ink.dart';

/// The info card and 推荐 under the system font, by day and by night. With BILIFAST_SHOTS naming a folder outside the
/// repo, 2× shots are saved there.
void main() {
  Future<void> render(
    WidgetTester tester, {
    required bool landscape,
    bool dark = false,
    bool on = false,
    String? shot,
  }) async {
    BiliTheme.dark = dark;
    await tester.runAsync(loadIconFonts);
    showAsPad(tester, landscape: landscape);
    final actions = padActions();
    if (on) {
      actions
        ..liked = true
        ..disliked = true
        ..coins = 1
        ..favorited = true;
    }
    const card = UploaderCard(
      mid: 7,
      name: '山顶小松鼠',
      face: '',
      fans: 21000,
      videos: 519,
      isVip: false,
      following: false,
      official: OfficialKind.person,
    );
    final details = FakePageDetails(actions: actions, uploader: card, tags: padTags, online: '4000+');
    addTearDown(actions.dispose);
    addTearDown(details.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        builder: (context, child) => RepaintBoundary(
          key: const ValueKey('screen'),
          child: MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true), child: child!),
        ),
        home: Material(
          child: padCards(
            screen: tester.view.physicalSize / 2,
            content: IntroContent(
              detail: padDetail(
                pubdate: DateTime(2026, 10, 27, 15, 40).millisecondsSinceEpoch ~/ 1000,
                season: padSeason,
                notice: '个人观点，仅供参考',
              ),
              related: padRelated,
              episodes: padEpisodes,
            ),
            details: details,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _save(tester, shot);
  }

  for (final dark in [false, true]) {
    final night = dark ? '-night' : '';
    testWidgets('sideways, closed then opened$night', (tester) async {
      await render(tester, landscape: true, dark: dark, shot: 'sideways$night');
      await tester.tap(find.text(padDetail().title));
      await tester.pumpAndSettle();
      await _save(tester, 'sideways-opened$night');
      expect(find.text('qwnrt?'), findsOneWidget);
    });

    testWidgets('upright, closed then opened$night', (tester) async {
      await render(tester, landscape: false, dark: dark, on: true, shot: 'upright$night');
      await tester.tap(find.text(padDetail().title));
      await tester.pumpAndSettle();
      await _save(tester, 'upright-opened$night');
      expect(find.text('qwnrt?'), findsOneWidget);
    });
  }

  Finder glyph(CountGlyph glyph, {int at = 0}) => find
      .byWidgetPredicate(
        (widget) =>
            widget is CustomPaint && widget.painter is CountPainter && (widget.painter! as CountPainter).glyph == glyph,
      )
      .at(at);

  Finder painted(String painter) =>
      find.byWidgetPredicate((widget) => widget is CustomPaint && '${widget.painter.runtimeType}' == painter);

  Finder named(String type) => find.byWidgetPredicate((widget) => '${widget.runtimeType}' == type);

  testWidgets('the check finds an icon a round corner or a narrow box cuts', (tester) async {
    Widget chevron(Key key) => Chevron(key: key, size: const Size(10, 10), stroke: 2, color: BiliColors.pink);
    await tester.pumpWidget(
      MaterialApp(
        home: Stack(
          children: [
            Positioned(
              left: 0,
              top: 0,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: SizedBox.square(
                  dimension: 60,
                  child: Stack(
                    children: [
                      Positioned(left: 1, top: 1, child: chevron(const ValueKey('corner'))),
                      Positioned(left: 25, top: 25, child: chevron(const ValueKey('middle'))),
                      Positioned(left: 55, top: 25, child: chevron(const ValueKey('edge'))),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    final wrong = await cutParts(
      tester,
      placedIcons(tester, {
        for (final name in ['corner', 'middle', 'edge']) name: find.byKey(ValueKey(name)),
      }),
    );
    expect([for (final line in wrong) line.split(':').first], ['corner', 'edge']);
  });

  for (final landscape in [true, false]) {
    for (final on in [false, true]) {
      testWidgets('every icon shows whole ${landscape ? 'sideways' : 'upright'}, the actions ${on ? 'on' : 'off'}', (
        tester,
      ) async {
        await render(tester, landscape: landscape, on: on);
        final icons = placedIcons(tester, {
          'the ⌄': painted('_ChevronPainter').first,
          'the ▶': glyph(CountGlyph.views),
          'the 弹幕 count': glyph(CountGlyph.danmaku),
          'the viewers': find.byWidgetPredicate((widget) => widget is CustomPaint && widget.painter is OnlinePainter),
          'the notice\'s ⓘ': painted('_NoticePainter'),
          'the badge': find.byType(VerifiedBadge),
          '+ 关注\'s +': painted('_PlusPainter'),
          if (landscape) 'the 弹 toggle': find.byType(DanmakuMark),
          for (final action in ActionGlyph.values)
            if (find.byWidgetPredicate((w) => w is ActionIcon && w.glyph == action) case final icon
                when icon.evaluate().isNotEmpty)
              '$action': icon,
          'the 合集 bars': find.byType(PlayingBars),
          'the 合集 ›': find.byType(Chevron).first,
          'the topic': painted('_TopicPainter'),
          'the topic\'s ›': find.byType(Chevron).at(1),
          'the BGM note': painted('_MusicPainter'),
          'the BGM\'s ›': find.byType(Chevron).at(2),
          'a row\'s UP': named('_UpBadge').first,
          'a row\'s ▶': glyph(CountGlyph.views, at: 1),
          'a row\'s 弹幕': glyph(CountGlyph.danmaku, at: 1),
          'a row\'s ⋮': painted('_DotsPainter').first,
        });
        expect(icons.where((icon) => icon.name.startsWith('ActionGlyph')), hasLength(5));
        await tester.tap(find.text(padDetail().title));
        await tester.pumpAndSettle();
        final opened = placedIcons(tester, {
          'the ⌄ turned': painted('_ChevronPainter').first,
          'the reprint ⊘': painted('_ForbiddenPainter'),
        });
        expect(await cutParts(tester, [...icons, ...opened]), isEmpty);
      });
    }
  }
}

Future<void> _save(WidgetTester tester, String? name) async {
  final shots = Platform.environment['BILIFAST_SHOTS'];
  if (shots == null || name == null) return;
  await saveShot(tester, find.byKey(const ValueKey('screen')), '$shots/$name.png', pixelRatio: 2);
}
