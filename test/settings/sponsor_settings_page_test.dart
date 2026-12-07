import 'dart:io';

import 'package:bili_core/api.dart' show SponsorCategory;
import 'package:bili_core/devlog.dart';
import 'package:bilifast/settings/playback/playback_settings_page.dart';
import 'package:bilifast/settings/playback/sponsor_settings_page.dart';
import 'package:bilifast/settings/settings_page.dart';
import 'package:bilifast/shared/theme.dart';
import 'package:bilifast/sponsor/sponsor_look.dart';
import 'package:bilifast/video/player_prefs.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/look_alike.dart';
import '../support/stand_in_fonts.dart';
import '../video/mixed_lines.dart' show appTheme;

void main() {
  late PlayerPrefs prefs;
  late MemorySink logs;

  setUp(() {
    prefs = PlayerPrefs.memory();
    logs = MemorySink();
    Logger.shared.add(logs);
    addTearDown(() => Logger.shared.remove(logs));
  });

  Finder row(String key) => find.byKey(ValueKey(key));
  Finder categoryRow(SponsorCategory category) => row('sponsor-category-${category.key}');
  Finder modeRow(SkipMode mode) => row('sponsor-mode-${mode.name}');
  Finder checkOf(Finder row) => find.descendant(of: row, matching: find.byKey(const ValueKey('settings-check')));
  Finder textIn(Finder row, String text) => find.descendant(of: row, matching: find.text(text));

  List<String> logged() => [
    for (final event in logs.events.where((event) => event.msg == 'settings playback'))
      '${event.f['key']?.toJson()}=${event.f['value']?.toJson()}',
  ];

  Future<void> show(WidgetTester tester, Widget page) async {
    tester.view
      ..physicalSize = const Size(440, 956) * 3
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: page));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> back(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('settings-back')).last);
    await tester.pumpAndSettle();
  }

  testWidgets('播放设置\'s 空降助手 row opens the page and shows the switch on return', (tester) async {
    await show(tester, PlaybackSettingsPage(prefs: prefs));
    final sponsor = row('playback-sponsor');
    expect(textIn(sponsor, '空降助手'), findsOneWidget);
    expect(textIn(sponsor, '已关闭'), findsOneWidget);
    expect(tester.getRect(sponsor).top, closeTo(tester.getRect(row('playback-other')).bottom + 1 / 3, 0.01));

    await tap(tester, sponsor);
    expect(find.byType(SponsorSettingsPage), findsOneWidget);
    await tap(tester, row('sponsor-on'));
    await back(tester);
    expect(find.byType(SponsorSettingsPage), findsNothing);
    expect(textIn(sponsor, '已开启'), findsOneWidget);

    await tap(tester, sponsor);
    await tap(tester, row('sponsor-on'));
    await back(tester);
    expect(textIn(sponsor, '已关闭'), findsOneWidget);
  });

  testWidgets('each switch starts at its default, saves both ways and logs its key', (tester) async {
    await show(tester, SponsorSettingsPage(prefs: prefs));
    final switches = <String, (String, bool Function())>{
      'sponsor-on': ('sponsorOn', () => prefs.sponsorOn),
      'sponsor-bar': ('sponsorBar', () => prefs.sponsorBar),
      'sponsor-report': ('sponsorReport', () => prefs.sponsorReport),
    };
    expect([for (final (_, read) in switches.values) read()], [false, true, true]);
    expect(textIn(row('sponsor-on'), '自动跳过恰饭等片段'), findsOneWidget);
    expect(textIn(row('sponsor-bar'), '进度条标记片段'), findsOneWidget);
    expect(textIn(row('sponsor-report'), '匿名，帮社区统计'), findsOneWidget);
    final expected = <String>[];
    for (final MapEntry(key: key, value: (name, read)) in switches.entries) {
      final start = read();
      await tap(tester, row(key));
      expect(read(), !start, reason: key);
      await tap(tester, row(key));
      expect(read(), start, reason: key);
      expected.addAll(['$name=${!start}', '$name=$start']);
    }
    expect(logged(), expected);
  });

  testWidgets('the categories follow the enum with their defaults, the credit under them, usable while off', (
    tester,
  ) async {
    await show(tester, SponsorSettingsPage(prefs: prefs));
    expect(prefs.sponsorOn, isFalse);
    var above = double.negativeInfinity;
    for (final category in SponsorCategory.values) {
      final rect = tester.getRect(categoryRow(category));
      expect(rect.top, greaterThan(above), reason: category.key);
      above = rect.top;
      expect(textIn(categoryRow(category), category.label), findsOneWidget);
      expect(textIn(categoryRow(category), category.modeLabel(category.defaultMode)), findsOneWidget);
    }
    expect(textIn(categoryRow(SponsorCategory.sponsor), '自动跳过'), findsOneWidget);
    expect(textIn(categoryRow(SponsorCategory.jumpscare), '自动静音'), findsOneWidget);
    expect(textIn(categoryRow(SponsorCategory.poiHighlight), '提示跳转'), findsOneWidget);
    final credit = find.text('片段由空降助手社区标记');
    expect(credit, findsOneWidget);
    expect(tester.getRect(credit).top, greaterThan(above));

    await tap(tester, categoryRow(SponsorCategory.filler));
    expect(find.byType(SponsorModePage), findsOneWidget);
    expect(find.text('闲聊离题'), findsOneWidget);
  });

  testWidgets('a choice saves, moves the ✓, logs its key and shows on return', (tester) async {
    await show(tester, SponsorSettingsPage(prefs: prefs));
    await tap(tester, categoryRow(SponsorCategory.sponsor));
    expect(find.text('恰饭广告'), findsOneWidget);
    expect(checkOf(modeRow(SkipMode.auto)), findsOneWidget);
    for (final mode in [SkipMode.manual, SkipMode.mark, SkipMode.off, SkipMode.manual]) {
      await tap(tester, modeRow(mode));
      expect(prefs.sponsorMode(SponsorCategory.sponsor), mode);
      for (final other in SkipMode.values) {
        expect(checkOf(modeRow(other)), other == mode ? findsOneWidget : findsNothing, reason: other.name);
      }
      expect(find.byType(SponsorModePage), findsOneWidget, reason: 'the page stays open');
    }
    await tap(tester, modeRow(SkipMode.manual));
    expect(logged(), [
      'sponsorMode.sponsor=manual',
      'sponsorMode.sponsor=mark',
      'sponsorMode.sponsor=off',
      'sponsorMode.sponsor=manual',
    ], reason: 'the chosen mode again changes and logs nothing');

    await back(tester);
    expect(textIn(categoryRow(SponsorCategory.sponsor), '手动跳过'), findsOneWidget);
    for (final category in SponsorCategory.values.skip(1)) {
      expect(prefs.sponsorMode(category), category.defaultMode, reason: category.key);
    }
  });

  testWidgets('each mode reads its own words: the plain modes, 惊吓片段\'s three and 精彩时刻\'s jumps', (tester) async {
    Future<void> expectModes(SponsorCategory category, Map<SkipMode, (String, String?)> words) async {
      await show(tester, SponsorSettingsPage(prefs: prefs));
      await tap(tester, categoryRow(category));
      expect(find.byType(SettingsPickRow), findsNWidgets(words.length), reason: category.key);
      for (final mode in SkipMode.values) {
        final word = words[mode];
        if (word == null) {
          expect(modeRow(mode), findsNothing, reason: '${category.key} ${mode.name}');
          continue;
        }
        final (title, note) = word;
        expect(textIn(modeRow(mode), title), findsOneWidget, reason: '${category.key} ${mode.name}');
        expect(
          find.descendant(of: modeRow(mode), matching: find.byType(Text)),
          findsNWidgets(note == null ? 1 : 2),
          reason: '${category.key} ${mode.name}',
        );
        if (note != null) expect(textIn(modeRow(mode), note), findsOneWidget, reason: '${category.key} ${mode.name}');
      }
      await back(tester);
    }

    await expectModes(SponsorCategory.intro, {
      SkipMode.auto: ('自动跳过', '跳过后可撤销'),
      SkipMode.manual: ('手动跳过', '提示后点按跳过'),
      SkipMode.mark: ('仅标记', '只在进度条标出'),
      SkipMode.off: ('关闭', null),
    });
    await expectModes(SponsorCategory.jumpscare, {
      SkipMode.auto: ('自动静音', '片段内静音'),
      SkipMode.mark: ('仅标记', '只在进度条标出'),
      SkipMode.off: ('关闭', null),
    });
    await expectModes(SponsorCategory.poiHighlight, {
      SkipMode.auto: ('自动跳转', '打开时直接跳到'),
      SkipMode.manual: ('提示跳转', '提示后点按跳转'),
      SkipMode.mark: ('仅标记', '只在进度条标出'),
      SkipMode.off: ('关闭', null),
    });
  });

  testWidgets('惊吓片段\'s choice saves 仅标记 and its row shows it', (tester) async {
    await show(tester, SponsorSettingsPage(prefs: prefs));
    await tap(tester, categoryRow(SponsorCategory.jumpscare));
    await tap(tester, modeRow(SkipMode.mark));
    expect(prefs.sponsorMode(SponsorCategory.jumpscare), SkipMode.mark);
    await back(tester);
    expect(textIn(categoryRow(SponsorCategory.jumpscare), '仅标记'), findsOneWidget);
    expect(logged(), ['sponsorMode.jumpscare=mark']);
  });

  // Last: the stand-ins replace Roboto and the Cupertino families for every later test in the isolate.
  group('at 440 pt under the system font', () {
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
      final cut = [
        for (final paragraph in tester.allRenderObjects.whereType<RenderParagraph>())
          if (paragraph.didExceedMaxLines) paragraph.text.toPlainText(),
      ];
      expect(cut, isEmpty, reason: 'every line shows whole');
      final shots = Platform.environment['BILIFAST_SHOTS'];
      if (shots != null) await saveShot(tester, find.byKey(const ValueKey('shot')), '$shots/$name.png');
    }

    testWidgets('播放设置 with 空降助手', (tester) async {
      prefs.sponsorOn = true;
      await shoot(tester, 'sponsor-1-playback', PlaybackSettingsPage(prefs: prefs));
      expect(textIn(row('playback-sponsor'), '已开启'), findsOneWidget);
    });

    testWidgets('空降助手, all of it above the home indicator', (tester) async {
      prefs.sponsorOn = true;
      await shoot(tester, 'sponsor-2-settings', SponsorSettingsPage(prefs: prefs));
      final credit = tester.getRect(find.text('片段由空降助手社区标记'));
      expect(credit.bottom, lessThan(956 - 34), reason: 'no scroll needed');
    });

    for (final (index, category) in [
      SponsorCategory.sponsor,
      SponsorCategory.jumpscare,
      SponsorCategory.poiHighlight,
    ].indexed) {
      testWidgets('${category.label}\'s choice page', (tester) async {
        await shoot(
          tester,
          'sponsor-3${'abc'[index]}-mode-${category.key}',
          SponsorModePage(category: category, mode: category.defaultMode, onChanged: (_) {}),
        );
      });
    }
  });
}
