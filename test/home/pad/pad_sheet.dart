import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:bili_core/api.dart';
import 'package:bili_core/devlog.dart';
import 'package:bilifast/account/keychain_store.dart';
import 'package:bilifast/app/app_environment.dart';
import 'package:bilifast/app/app_scope.dart';
import 'package:bilifast/app/form_factor.dart';
import 'package:bilifast/home/home_page.dart';
import 'package:bilifast/home/recent_store.dart';
import 'package:bilifast/live/fake_live_api.dart';
import 'package:bilifast/search/fake_search_api.dart';
import 'package:bilifast/shared/image_disk_cache.dart';
import 'package:bilifast/shared/pad_island.dart';
import 'package:bilifast/shared/theme.dart';
import 'package:bilifast/sideload/sideload_model.dart';
import 'package:bilifast/skin/skin.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../app/fake_keychain.dart';
import '../../playback/fakes.dart';
import '../../video/mixed_lines.dart';
import '../fake_login_gate.dart';
import '../feed_fakes.dart';
import '../live/live_support.dart';

/// Every iPad the app lays out for, sideways and upright.
const padScreens = [
  Size(1194, 834),
  Size(834, 1194),
  Size(1133, 744),
  Size(744, 1133),
  Size(1376, 1032),
  Size(1032, 1376),
];

/// The whole screen, for a shot.
const padScreen = ValueKey('pad-screen');

/// The shell's sheet on a screen [size] big.
Rect padSheet(Size size) => Rect.fromLTRB(
  PadIslandTheme.railWidth,
  PadIslandTheme.top,
  size.width - PadIslandTheme.margin,
  size.height - PadIslandTheme.margin,
);

/// 首页 alone in the shell's sheet, which gives it its own size and no insets.
Future<AppServices> showPadHome(
  WidgetTester tester, {
  required HTTPTransport http,
  Size size = const Size(1194, 834),
  bool dark = false,
  FakeLiveApi? live,
  Skin? skin,
  SideloadModel? sideload,
  String word = '搜索词',
  Listenable? reloads,
  Listenable? avatarTaps,
}) async {
  BiliTheme.dark = dark;
  FormFactor.device = FormFactor.pad;
  tester.view
    ..physicalSize = size * 2
    ..devicePixelRatio = 2;
  addTearDown(() {
    tester.view.reset();
    FormFactor.device = FormFactor.phone;
  });
  final logger = Logger(session: 'test');
  final environment = await AppEnvironment.load(
    keychain: FakeKeychain(const StoredCookies(Canned.cookies)),
    http: http,
    logger: logger,
  );
  await environment.refreshAccount();
  final playback = AppPlayback(() => throw StateError('no playback here'));
  addTearDown(playback.dispose);
  final services = AppServices(
    environment: environment,
    playback: playback,
    recents: await RecentStore.load(null, logger: logger),
    searchApi: FakeSearchApi(defaultWord: word),
    loginGate: FakeLoginGate(),
    liveApi: live ?? FakeLiveApi(feedPages: [liveFeedPage()]),
    sideload: sideload,
  );
  await tester.pumpWidget(
    MaterialApp(
      theme: appTheme(),
      builder: (context, child) => RepaintBoundary(
        key: padScreen,
        child: AppScope(services: services, child: child!),
      ),
      home: Builder(
        builder: (context) {
          final sheet = padSheet(size);
          // The smallest iPad's sheet upright is narrower than FormFactor's cut: the screen's size stands in there.
          final given = sheet.size.shortestSide < FormFactor.padShortestSide ? size : sheet.size;
          return ColoredBox(
            color: PadIslandTheme.page,
            child: Padding(
              padding: EdgeInsets.fromLTRB(sheet.left, sheet.top, size.width - sheet.right, size.height - sheet.bottom),
              child: PadIsland(
                overVideo: true,
                radius: PadIslandTheme.sheetRadius,
                child: MediaQuery(
                  data: MediaQuery.of(context).copyWith(size: given),
                  child: HomePage(skin: skin, reloads: reloads, avatarTaps: avatarTaps),
                ),
              ),
            ),
          );
        },
      ),
    ),
  );
  await settlePad(tester, 40);
  return services;
}

Future<void> settlePad(WidgetTester tester, [int frames = 20]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Frames with real time between them, for pictures to be read and decoded.
Future<void> settlePictures(WidgetTester tester, [int rounds = 25]) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
    await tester.pump(const Duration(milliseconds: 20));
  }
}

/// Every network picture answered by a drawn one, light at the top and dark at the bottom, for the test.
Future<void> servePictures(WidgetTester tester) async {
  await tester.runAsync(() async {
    final folder = await Directory.systemTemp.createTemp('pad_pictures');
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawRect(
      const Rect.fromLTWH(0, 0, 320, 240),
      Paint()
        ..shader = ui.Gradient.linear(Offset.zero, const Offset(320, 240), const [
          Color(0xFF7FB7D9),
          Color(0xFFD98F6A),
        ]),
    );
    final image = await recorder.endRecording().toImage(320, 240);
    final Uint8List bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
    image.dispose();
    ImageDiskCache.shared = ImageDiskCache(folder: folder.path, fetch: (_, _) async => bytes);
    addTearDown(() {
      ImageDiskCache.shared = null;
      PaintingBinding.instance.imageCache
        ..clear()
        ..clearLiveImages();
      folder.deleteSync(recursive: true);
    });
  });
}

/// 推荐's and 热门's made-up pages on one line.
final class PadHomeHttp implements HTTPTransport {
  PadHomeHttp(this.feed, {this.hot = 20});

  final FeedHttp feed;
  final int hot;

  static const _path = '/x/web-interface/popular';

  @override
  Future<HTTPResponse> send(HTTPRequest request) async {
    if (request.url.path != _path) return feed.send(request);
    final first = request.url.queryParameters['pn'] == '1';
    return HTTPResponse(
      status: 200,
      headers: {},
      body: utf8.encode(
        jsonEncode({
          'code': 0,
          'data': {
            'no_more': true,
            'list': [
              if (first)
                for (var i = 0; i < hot; i++)
                  {
                    ...feedItem('BV1hot$i', title: i.isOdd ? '热门' : '一个标题很长的热门视频，长到要换行才写得下'),
                    'aid': 9000 + i,
                    'pubdate': DateTime.now().subtract(Duration(hours: 3 + i * 5)).millisecondsSinceEpoch ~/ 1000,
                  },
            ],
          },
        }),
      ),
      finalURL: request.url,
    );
  }
}

/// That all of [icon]'s box is drawn: inside every clip over it, round corners included, and on the screen.
void expectWhole(WidgetTester tester, Finder icon, {String? reason}) {
  final box = tester.renderObject<RenderBox>(icon);
  final corners = [
    Offset.zero,
    Offset(box.size.width, 0),
    Offset(0, box.size.height),
    Offset(box.size.width, box.size.height),
  ];
  RenderObject child = box;
  for (RenderObject? over = box.parent; over != null; child = over, over = over.parent) {
    final to = box.getTransformTo(over);
    final at = [for (final corner in corners) MatrixUtils.transformPoint(to, corner)];
    final clip = over.describeApproximatePaintClip(child)?.inflate(0.01);
    if (clip != null) expect(at.every(clip.contains), isTrue, reason: '$reason: cut by $over');
    if (over is RenderClipRRect) {
      final round = over.borderRadius.resolve(TextDirection.ltr).toRRect(Offset.zero & over.size).inflate(0.01);
      expect(at.every(round.contains), isTrue, reason: '$reason: under a round corner of ${over.size}');
    }
  }
  final screen = Offset.zero & tester.view.physicalSize / tester.view.devicePixelRatio;
  expect(screen.contains(tester.getCenter(icon)), isTrue, reason: '$reason: off the screen');
}
