import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:bilifast/player_ui/panels/episodes_panel.dart';
import 'package:bilifast/shared/theme.dart';
import 'package:bilifast/video/intro/collection_row.dart' show PlayingBars;
import 'package:bilifast/video/queue/play_queue.dart';
import 'package:bilifast/video/queue/queue_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_player_session.dart';
import '../../support/look_alike.dart';
import '../../support/stand_in_fonts.dart';
import '../mixed_lines.dart' show appTheme;

// Its own file: the stand-ins replace Roboto and the Cupertino families for every later test in the isolate.

/// 296's folder, its rows as long and in the same scripts as theirs, the second playing.
PlayQueue _folder() => PlayQueue(
  kind: QueueKind.folder,
  title: 'Test',
  creator: 'KaiC5504',
  total: 3,
  items: const [
    QueueItem(
      bvid: 'BV1',
      title: '【明日方舟】本刀客塔垂直入坑！',
      ownerName: '泰拉大陆情报员',
      duration: 42,
      views: 142000,
      danmaku: 49,
      progress: 5,
    ),
    QueueItem(
      bvid: 'BV2',
      title: '为什么是最后一期？影视飓风1800万粉丝Q&A！',
      ownerName: '影视飓风',
      duration: 1140,
      views: 8334000,
      danmaku: 108000,
      progress: 172,
    ),
    QueueItem(
      bvid: 'BV3',
      title: 'Smoggy看球球近90°甩枪爆头当场吓哭：有我24年的风范了！',
      ownerName: '火播君',
      duration: 77,
      views: 47000,
      danmaku: 44,
      progress: 3,
    ),
  ],
  playing: 'BV2',
);

/// The sheet, its bar and landscape's 选集 as an iPhone 17 Pro Max draws them, under the system font, against 296-298
/// (px / 3). With BILIFAST_SHOTS naming a folder outside the repo, the 3× shots are saved there for
/// tools/screen_diff.py.
void main() {
  setUp(() {
    PlayingBars.debugHoldStill = true;
    addTearDown(() => PlayingBars.debugHoldStill = false);
  });

  const top = 62 + 440 * 9 / 16;

  Future<void> fonts(WidgetTester tester) async {
    final saved = BiliFonts.family;
    addTearDown(() => BiliFonts.family = saved);
    BiliFonts.family = BiliFonts.system;
    await tester.runAsync(loadSystemFontStandIns);
  }

  // Asset pictures decode off the test's clock, so without this the shot misses the UP badge, 👍 and the order glyph.
  Future<void> shoot(WidgetTester tester, String name) async {
    final shots = Platform.environment['BILIFAST_SHOTS'];
    if (shots == null) return;
    final context = tester.element(find.byKey(const ValueKey('shot')));
    await tester.runAsync(() async {
      for (final image in tester.widgetList<Image>(find.byType(Image))) {
        await precacheImage(image.image, context);
      }
    });
    await tester.pump();
    await saveShot(tester, find.byKey(const ValueKey('shot')), '$shots/$name.png');
  }

  Future<QueueSheetController> sheet(WidgetTester tester, PlayQueue queue, {bool folded = false}) async {
    await fonts(tester);
    showAsPhone(tester);
    final controller = QueueSheetController();
    addTearDown(controller.dispose);
    if (folded) controller.fold();
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        home: RepaintBoundary(
          key: const ValueKey('shot'),
          child: Material(
            color: BiliColors.card,
            child: Stack(
              children: [
                const Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: top,
                  child: ColoredBox(color: Colors.black),
                ),
                Positioned.fill(
                  child: QueueSheetLayer(queue: queue, controller: controller, top: top, onPlay: (_) {}),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return controller;
  }

  testWidgets('296: the folder\'s sheet', (tester) async {
    await sheet(tester, _folder());
    await shoot(tester, '296-queue-sheet-ours');
    final title = tester.getRect(find.byKey(const ValueKey('queue-sheet-title')));
    expect(title.left, BiliMetrics.gutter);
    expect(title.center.dy, closeTo(top + QueueTheme.titleCentre, 1));
    final first = tester.getRect(find.byKey(const ValueKey('queue-row-BV1')));
    expect(first.top, closeTo(top + 153, 0.5), reason: '296: the first cover 165 under the sheet\'s top');
    final second = tester.getRect(find.byKey(const ValueKey('queue-row-BV2')));
    expect(second.top - first.top, closeTo(301 / 3, 0.01));
    final section = tester.getCenter(find.text('选集'));
    expect(
      tester.getCenter(find.text('正序')).dy - section.dy,
      closeTo(QueueTheme.orderDrop, 1e-9),
      reason: "296: 正序's glyph from 438.0, a point under 选集's centre",
    );
  });

  /// The 3× shot, read pixel by pixel.
  Future<({int width, ByteData bytes})> pixels(WidgetTester tester) async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
    late ui.Image image;
    late ByteData bytes;
    await tester.runAsync(() async {
      image = await boundary.toImage(pixelRatio: 3);
      bytes = (await image.toByteData())!;
    });
    addTearDown(image.dispose);
    return (width: image.width, bytes: bytes);
  }

  Color at(({int width, ByteData bytes}) shot, int x, int y) {
    final rgba = shot.bytes.getUint32((y * shot.width + x) * 4);
    return Color((rgba & 0xFF) << 24 | rgba >> 8);
  }

  testWidgets('296: each hairline is one whole pixel of the divider grey, though the rows start half a pixel down', (
    tester,
  ) async {
    await sheet(tester, _folder());
    final shot = await pixels(tester);
    for (final bvid in ['BV2', 'BV3']) {
      final top = tester.getRect(find.byKey(ValueKey('queue-row-$bvid'))).top;
      expect((top * 3) % 1, closeTo(0.5, 1e-6), reason: 'the player ends at 309.5');
      final inked = [
        for (var y = (top * 3).floor() - 2; y <= (top * 3).ceil() + 2; y++)
          if (at(shot, 300 * 3, y) != QueueTheme.fill) (y, at(shot, 300 * 3, y)),
      ];
      expect(inked, [((top * 3 - 0.5).round(), BiliColors.divider)], reason: '$bvid: 296 draws one pixel of #E3E5E7');
    }
  });

  testWidgets('296: the order glyph\'s ink from 0.84 into its box, the arrow\'s head to 13.5', (tester) async {
    await sheet(tester, _folder());
    final shot = await pixels(tester);
    final box = tester.getRect(find.byKey(const ValueKey('queue-order-forward')));
    final inked = [
      for (var x = (box.left * 3).floor() - 3; x <= (box.right * 3).ceil() + 4; x++)
        if ([for (var y = (box.top * 3).floor(); y < (box.bottom * 3).ceil(); y++) at(shot, x, y)]
            .any((colour) => (1 - colour.g) * 255 > 30))
          x,
    ];
    // 296: the box at 386.83, the ink 387.67-400.33.
    expect(inked.first / 3 - box.left, closeTo(0.84, 1 / 3));
    expect((inked.last + 1) / 3 - box.left, closeTo(13.5, 1 / 3));
  });

  testWidgets('297: the bar', (tester) async {
    await sheet(tester, _folder(), folded: true);
    await shoot(tester, '297-queue-bar-ours');
    expect(tester.getRect(find.byKey(const ValueKey('queue-bar'))), const Rect.fromLTRB(12, 874, 428, 922));
  });

  testWidgets('304: 稍后再看\'s header', (tester) async {
    final folder = _folder();
    await sheet(
      tester,
      PlayQueue(kind: QueueKind.watchLater, title: '稍后再看', total: 5, items: folder.items, playing: 'BV2'),
    );
    await shoot(tester, '304-queue-watch-later-ours');
    final first = tester.getRect(find.byKey(const ValueKey('queue-row-BV1')));
    expect(first.top, top + QueueTheme.watchLaterListTop);
  });

  /// Landscape's strip over [queue], under [style] when given as the panel layer gives its own.
  Future<void> strip(WidgetTester tester, PlayQueue queue, {TextStyle? style}) async {
    final session = FakePlayerSession()..queue = queue;
    final panel = EpisodesPanel(session: session, close: () {});
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        home: RepaintBoundary(
          key: const ValueKey('shot'),
          child: Material(
            color: Colors.black,
            child: Align(
              alignment: Alignment.centerRight,
              child: SizedBox(
                width: QueueTheme.panelWidth * 956,
                child: ColoredBox(
                  color: QueueTheme.panelFill,
                  child: style == null ? panel : DefaultTextStyle(style: style, child: panel),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets("298: under the panel layer's text style the UP line sits where it does alone", (tester) async {
    await fonts(tester);
    showAsPhone(tester, landscape: true);
    final name = find.descendant(of: find.text('影视飓风'), matching: find.byType(RichText));
    double baseline() =>
        tester.getTopLeft(name).dy +
        tester
            .renderObject<RenderParagraph>(name)
            .getBoxesForSelection(const TextSelection(baseOffset: 0, extentOffset: 1))
            .first
            .bottom;
    await strip(tester, _folder());
    final alone = baseline();
    await strip(
      tester,
      _folder(),
      style: TextStyle(
        fontFamily: BiliFonts.family,
        fontFamilyFallback: BiliFonts.fallback,
        fontSize: BiliMetrics.panelTitleText,
        color: BiliColors.panelText,
        decoration: TextDecoration.none,
      ),
    );
    expect(baseline(), closeTo(alone, 1e-9));
  });

  testWidgets("298: a row scrolled up passes under the header's black", (tester) async {
    await fonts(tester);
    showAsPhone(tester, landscape: true);
    final folder = _folder();
    await strip(
      tester,
      PlayQueue(
        kind: QueueKind.folder,
        title: 'Test',
        creator: 'KaiC5504',
        total: 9,
        items: [
          for (var i = 0; i < 3; i++)
            for (final item in folder.items)
              QueueItem(
                bvid: '${item.bvid}-$i',
                title: item.title,
                ownerName: item.ownerName,
                duration: item.duration,
                views: item.views,
                danmaku: item.danmaku,
              ),
        ],
        playing: 'BV1-0',
      ),
    );
    final list = tester.state<ScrollableState>(
      find.descendant(of: find.byKey(const ValueKey('queue-panel-list')), matching: find.byType(Scrollable)),
    );
    const left = 956 - 444.0;
    for (final offset in [67 / 3, QueueTheme.rowExtent]) {
      list.position.jumpTo(offset);
      await tester.pump();
      final shot = await pixels(tester);
      for (final x in [left + 20, left + 200, left + 400]) {
        expect(at(shot, (x * 3).round(), 119), QueueTheme.panelHeader, reason: 'scrolled $offset, at $x');
      }
    }
  });

  testWidgets('298: landscape\'s 选集 in its strip', (tester) async {
    await fonts(tester);
    showAsPhone(tester, landscape: true);
    final session = FakePlayerSession()..queue = _folder();
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        home: RepaintBoundary(
          key: const ValueKey('shot'),
          child: Material(
            color: Colors.black,
            child: Align(
              alignment: Alignment.centerRight,
              child: SizedBox(
                width: QueueTheme.panelWidth * 956,
                child: ColoredBox(
                  color: QueueTheme.panelFill,
                  child: EpisodesPanel(session: session, close: () {}),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await shoot(tester, '298-queue-panel-ours');
    const strip = 956 - 444.0;
    expect(tester.getRect(find.text('选集')).left, strip + 16, reason: '298: its ink from 528.67');
    final first = tester.getRect(find.byKey(const ValueKey('queue-panel-row-BV1')));
    expect(first.top, closeTo(119 / 3, 1e-9), reason: '298: the first cover 52 down, the hairline under it at 140');
    final shot = await pixels(tester);
    const x = (strip + 200) * 3;
    expect(at(shot, x.round(), 119), QueueTheme.panelHeader, reason: "298's black runs to 40, over the first row");
    expect(at(shot, x.round(), 120), QueueTheme.panelFill);

    final playing = find.byKey(const ValueKey('queue-panel-row-BV2'));
    final bars = find.descendant(of: playing, matching: find.byType(PlayingBars));
    expect(
      tester.widget<PlayingBars>(bars).color,
      const Color(0xFFFB7299),
      reason: '298\'s bars, brighter than the title',
    );
    final title = find.descendant(
      of: playing,
      matching: find.byWidgetPredicate((widget) => widget is RichText && widget.text.toPlainText().contains('最后一期')),
    );
    expect(tester.widget<RichText>(title).text.style?.color, const Color(0xFFD44E7D));
    final up = find.descendant(
      of: playing,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Image &&
            widget.image is AssetImage &&
            (widget.image as AssetImage).assetName == QueueTheme.upAsset,
      ),
    );
    expect(tester.widget<Image>(up).color, const Color(0xFF9499A0), reason: '298\'s UP, lighter than the name');
    final name = find.descendant(of: playing, matching: find.text('影视飓风'));
    expect(tester.widget<Text>(name).style?.color, const Color(0xFF757A81));
  });
}
