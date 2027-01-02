import 'dart:io';

import 'package:bili_core/api.dart' show FavFolder;
import 'package:bilifast/app/app_scope.dart';
import 'package:bilifast/favourites/fake_favourites_api.dart';
import 'package:bilifast/favourites/favourites_glyphs.dart';
import 'package:bilifast/favourites/favourites_page.dart';
import 'package:bilifast/favourites/folder_more_sheet.dart';
import 'package:bilifast/favourites/folder_page.dart';
import 'package:bilifast/favourites/new_folder_page.dart';
import 'package:bilifast/offline/offline_prefs.dart';
import 'package:bilifast/shared/action_glyphs.dart';
import 'package:bilifast/shared/theme.dart';
import 'package:flutter/cupertino.dart' show CupertinoSwitch;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/look_alike.dart';
import '../support/stand_in_fonts.dart';
import '../video/mixed_lines.dart' show appTheme;
import 'favourites_support.dart';

// Its own file: the stand-ins replace Roboto and the Cupertino families for every later test in the isolate.

// Made-up folders and rows shaped like 80's, 81's and 83's: the same lengths and scripts, so lines sit and end where
// theirs do.
final _rows = [
  favVideo(1, title: '每日练习', owner: '甲 NyaKo', duration: 11, play: 8040, danmaku: 0),
  favVideo(2, title: '嗯...就这点本事吗', owner: '鸢鸢喜欢欧尼那', duration: 53, play: 21000, danmaku: 1),
  favVideo(3, title: '春日野穹cos', owner: '一只小猫', duration: 18, play: 2746, danmaku: 1),
  favVideo(4, title: '春日野穹', owner: '翊翊爱吃肉', duration: 12, play: 37000, danmaku: 0),
  favVideo(5, title: '你到底要不要', owner: 'Ykiise', duration: 12, play: 2153, danmaku: 0),
  favVideo(6, title: '在干嘛 还不来找我', owner: '摆烂小瑶 TnT', duration: 12, play: 13000, danmaku: 1),
  favVideo(7, title: '想我了给我打电话我不会接的', owner: '摆烂小瑶 TnT', duration: 8, play: 753, danmaku: 0),
  favVideo(8, title: '打响新年第一次', owner: '猫酱_baby', duration: 18, play: 18000, danmaku: 0),
];

FakeFavouritesApi _api() => FakeFavouritesApi(
  ownerName: 'Demo1234',
  folders: [favFolder(1, '默认收藏夹', isDefault: true), favFolder(2, '二次', count: 8, private: true)],
  contents: {1: const [], 2: _rows},
);

/// 312's folder with its words made up: somebody else's, one video and one like.
FakeFavouritesApi _visitedApi() => FakeFavouritesApi(
  ownerName: '演示创建人',
  likes: 1,
  folders: [favFolder(3, '默认收藏夹', count: 1)],
  contents: {
    3: [favVideo(1, title: '演示视频怎么发口令呢？演示视频发口令呢', owner: '演示', duration: 60, play: 177000, danmaku: 0)],
  },
);

Widget _visitedPage(FakeFavouritesApi api) =>
    FolderPage(folder: favFolder(3, '默认收藏夹', count: 1), api: api, creator: '演示创建人');

/// 我的收藏 as an iPhone 17 Pro Max draws it, under the system font, against 80-84, 312 and 313 (px / 3). With
/// BILIFAST_SHOTS naming a folder outside the repo, the 3× shots are saved there for tools/screen_diff.py.
void main() {
  Future<void> show(WidgetTester tester, Widget page, FakeFavouritesApi api, {OfflinePrefs? prefs}) async {
    final saved = BiliFonts.family;
    addTearDown(() => BiliFonts.family = saved);
    final AppServices services = await favouritesServices(loggedIn: true, api: api, offlinePrefs: prefs);
    BiliFonts.family = BiliFonts.system;
    await tester.runAsync(loadSystemFontStandIns);
    showAsPhone(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        builder: (context, child) => RepaintBoundary(
          key: const ValueKey('shot'),
          child: AppScope(services: services, child: child!),
        ),
        home: page,
      ),
    );
    await settle(tester);
  }

  Future<void> shoot(WidgetTester tester, String name) async {
    final shots = Platform.environment['BILIFAST_SHOTS'];
    if (shots != null) await saveShot(tester, find.byKey(const ValueKey('shot')), '$shots/$name.png');
  }

  testWidgets('80: the bar, the chips and two folder cards', (tester) async {
    await show(tester, const FavouritesPage(), _api());
    await settle(tester);
    await shoot(tester, '80-favourites-folders-ours');

    expect(tester.getRect(find.byKey(const ValueKey('fav-folder-1'))), const Rect.fromLTRB(12, 166, 428, 304));
    expect(tester.getRect(find.byKey(const ValueKey('fav-folder-2'))), const Rect.fromLTRB(12, 312, 428, 475));
    final chip = tester.getRect(find.byKey(const ValueKey('fav-chip-folders')));
    expect(chip.top, 118);
    expect(chip.left, 12);
    expect(chip.height, 28);
    expect(chip.width, closeTo(164 / 3, 0.5));
    final pill = tester.getRect(find.byKey(const ValueKey('fav-new-folder')));
    expect(pill.top, 533);
    expect(pill.height, 34);
    expect(pill.width, closeTo(305 / 3, 0.5));
  });

  testWidgets('99: the folders as a list', (tester) async {
    favouritesLayout = FavouritesLayout.list;
    addTearDown(() => favouritesLayout = FavouritesLayout.cards);
    await show(tester, const FavouritesPage(), _api());
    await settle(tester);
    await shoot(tester, '99-favourites-folders-list-layout-ours');

    expect(tester.getRect(find.byKey(const ValueKey('fav-folder-1'))), const Rect.fromLTRB(12, 166, 428, 258));
    expect(tester.getRect(find.byKey(const ValueKey('fav-folder-2'))), const Rect.fromLTRB(12, 266, 428, 358));
    expect(tester.getRect(find.byKey(const ValueKey('fav-play-2'))), const Rect.fromLTRB(364, 300, 416, 324));
    expect(tester.getRect(find.byKey(const ValueKey('fav-new-folder'))).top, 416);
    final toggle = tester.getRect(find.byKey(const ValueKey('fav-layout-list')));
    expect(toggle.center.dx, closeTo(418, 0.5));
    expect(toggle.width, 16);
  });

  testWidgets('100 and 101: 创建, then 封面’s sheet', (tester) async {
    Future<FavFolder> create({
      required String title,
      required String intro,
      required bool isPrivate,
      String cover = '',
    }) async => favFolder(9, title);
    Future<String> upload({required List<int> bytes, required String filename}) async => '';
    await show(tester, NewFolderPage(create: create, uploadCover: upload), _api());
    await shoot(tester, '100-favourites-new-folder-ours');

    expect(tester.getRect(find.byKey(const ValueKey('fav-new-cover'))), const Rect.fromLTRB(0, 116, 440, 180));
    final title = tester.getRect(find.byKey(const ValueKey('fav-new-title')));
    expect(title.left, 88);
    expect(title.right, 428);
    expect(title.center.dy, closeTo(211, 0.5));
    final intro = tester.getRect(find.byKey(const ValueKey('fav-new-intro')));
    expect(intro.top, closeTo(244 + 1 / 3 + 68 / 3 - 10 - 1, 0.01));
    final toggle = tester.getRect(find.byType(CupertinoSwitch));
    expect(toggle.center.dx, 404.5);
    expect(toggle.center.dy, closeTo(420 + 1 / 3, 0.01));

    await tester.tap(find.byKey(const ValueKey('fav-new-cover')));
    await settle(tester);
    await shoot(tester, '101-favourites-new-folder-cover-picker-ours');
    final sheet = tester.getRect(find.byKey(const ValueKey('fav-new-cover-sheet')));
    expect(sheet.left, 8);
    expect(sheet.right, 432);
    expect(sheet.bottom, 922);
    expect(sheet.top, closeTo(742 + 2 / 3, 0.01));
  });

  testWidgets('81: a folder', (tester) async {
    final api = _api();
    await show(tester, FolderPage(folder: favFolder(2, '二次', count: 8, private: true), api: api), api);
    await shoot(tester, '81-favourites-folder-inside-ours');
    expect(tester.widget<Text>(find.byKey(const ValueKey('fav-folder-title'))).style!.fontWeight, FontWeight.w400);

    expect(tester.getTopLeft(find.byKey(const ValueKey('fav-folder-row-7001'))).dy + 12, 220);
    expect(tester.getTopLeft(find.byKey(const ValueKey('fav-folder-row-7002'))).dy + 12, 320);
  });

  testWidgets('82: a row’s ⋮ sheet', (tester) async {
    final api = _api();
    await show(tester, FolderPage(folder: favFolder(2, '二次', count: 8, private: true), api: api), api);
    await tester.tap(find.byKey(const ValueKey('fav-folder-more-7001')));
    await settle(tester);
    await shoot(tester, '82-favourites-row-more-menu-ours');

    // 82's band starts 862 down, 取消收藏's section 103 above it.
    expect(tester.getRect(find.byKey(const ValueKey('fav-sheet'))).top, closeTo(759, 0.34));
  });

  Future<void> precacheMoreArt(WidgetTester tester) async {
    await tester.runAsync(() async {
      final context = tester.element(find.byType(FolderPage));
      for (final asset in [
        FolderMoreArt.top,
        FolderMoreArt.clear,
        FolderMoreArt.play,
        FolderMoreArt.cache,
        FolderMoreArt.autoCache,
        FolderMoreArt.edit,
        FolderMoreArt.delete,
        FolderMoreArt.report,
      ]) {
        await precacheImage(AssetImage(asset), context);
      }
    });
    await tester.pump();
  }

  testWidgets('275: the folder’s ⋮ sheet, with 播放全部 and 缓存全部 two rows more than 275', (tester) async {
    final api = _api();
    await show(tester, FolderPage(folder: favFolder(2, '二次', count: 8, private: true), api: api), api);
    await tester.tap(find.byKey(const ValueKey('fav-folder-more')));
    await settle(tester);
    await precacheMoreArt(tester);
    await shoot(tester, '275-favourites-folder-more-sheet-ours');

    // 275's sheet starts 679 down with four rows; ours has six, 106 more.
    const ours = 2 * 53.0;
    expect(tester.getRect(find.byKey(const ValueKey('fav-more-sheet'))), const Rect.fromLTRB(0, 679 - ours, 440, 956));
    expect(
      tester.getRect(find.byKey(const ValueKey('fav-more-top'))),
      const Rect.fromLTRB(16, 698 - ours, 424, 751 - ours),
    );
    expect(tester.getRect(find.byKey(const ValueKey('fav-more-delete'))).bottom, 910);
    expect(tester.getCenter(find.text('清除所有失效视频')).dy, closeTo(751 - ours + 79 / 3, 0.01));
    expect(tester.getRect(find.byKey(const ValueKey('fav-more-play'))).top, 751 - ours + 53);
    expect(tester.getTopLeft(find.text('编辑信息')).dx, 60);
    expect(tester.getTopLeft(find.text('播放全部')).dx, 60);
  });

  testWidgets('275 with 收藏后自动缓存 on: 自动缓存 under 缓存全部, as 置顶收藏夹 with the settings’ switch', (tester) async {
    final api = _api();
    await show(
      tester,
      FolderPage(folder: favFolder(2, '二次', count: 8, private: true), api: api),
      api,
      prefs: OfflinePrefs.memory(autoCacheFavourites: true),
    );
    await tester.tap(find.byKey(const ValueKey('fav-folder-more')));
    await settle(tester);
    await precacheMoreArt(tester);
    await shoot(tester, '275-favourites-folder-more-sheet-auto-cache-ours');

    // Three rows more than 275’s four; 自动缓存 is the fifth.
    const ours = 3 * 53.0;
    expect(tester.getRect(find.byKey(const ValueKey('fav-more-sheet'))), const Rect.fromLTRB(0, 679 - ours, 440, 956));
    const top = 698 - ours + 4 * 53;
    expect(
      tester.getRect(find.byKey(const ValueKey('fav-more-auto-cache'))),
      const Rect.fromLTRB(16, top, 424, top + 53),
    );
    expect(tester.getCenter(find.text('自动缓存')).dy, closeTo(top + 109 / 6, 0.01));
    expect(tester.getCenter(find.text('收藏到这里的视频会自动缓存')).dy, closeTo(top + 36, 0.01));
    expect(tester.getTopLeft(find.text('自动缓存')).dx, 60);
    final toggle = tester.getRect(
      find.descendant(
        of: find.byKey(const ValueKey('fav-more-auto-cache')),
        matching: find.byKey(const ValueKey('settings-switch')),
      ),
    );
    expect(toggle.right, closeTo(424 - 58 / 3, 0.01), reason: '编辑信息’s › ends there');
    expect(toggle.center.dy, closeTo(top + 53 / 2, 0.01));
    expect(toggle.width, closeTo(124 / 3, 0.01));
    expect(toggle.height, closeTo(55 / 3, 0.01));
    expect(tester.getRect(find.byKey(const ValueKey('fav-more-delete'))).bottom, 910);
  });

  testWidgets('312: somebody else’s folder', (tester) async {
    final api = _visitedApi();
    await show(tester, _visitedPage(api), api);
    await shoot(tester, '312-space-favourites-folder-ours');

    // 312's glass bar ends 116 down, ours 106: everything under it sits 10 higher here.
    const bar = 10.0;
    Rect of(String key) => tester.getRect(find.byKey(ValueKey(key)));
    for (final (key, inkMiddle) in [
      ('fav-folder-title', 142.67),
      ('fav-folder-owner', 176.5),
      ('fav-folder-count', 194.83),
    ]) {
      expect(of(key).left, 20, reason: key);
      expect(of(key).center.dy, closeTo(inkMiddle - bar, 0.34), reason: key);
    }
    for (final (key, word, middle) in [
      ('fav-folder-like', '1', 308.0),
      ('fav-folder-favourite', '收藏', 358.0),
      ('fav-folder-share', '分享', 408.0),
    ]) {
      expect(of(key).center.dx, middle, reason: key);
      final label = tester.getCenter(find.descendant(of: find.byKey(ValueKey(key)), matching: find.text(word)));
      expect(label.dx, closeTo(middle, 0.01), reason: key);
      expect(label.dy, closeTo(196.17 - bar, 0.51), reason: key);
    }
    final folderGlyph = tester.getRect(
      find.descendant(of: find.byKey(const ValueKey('fav-folder-favourite')), matching: find.byType(FavGlyphIcon)),
    );
    expect(folderGlyph.left, closeTo(349.67, 0.01));
    expect(folderGlyph.right, closeTo(366.33, 0.01));
    expect(folderGlyph.center.dy, closeTo(174.17 - bar, 0.34));
    Color ink(String key) => tester
        .widget<ActionIcon>(find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(ActionIcon)))
        .color;
    final favourite = tester.widget<FavGlyphIcon>(
      find.descendant(of: find.byKey(const ValueKey('fav-folder-favourite')), matching: find.byType(FavGlyphIcon)),
    );
    expect(
      [ink('fav-folder-like'), favourite.color, ink('fav-folder-share')],
      everyElement(const Color(0xFF797F87)),
      reason: '312 draws all three in one ink',
    );
    expect(of('fav-folder-row-7001').top + 12, 230 - bar, reason: 'the cover’s top');
    final title = tester.getRect(find.text('演示视频怎么发口令呢？演示视频发口令呢'));
    expect(title.width, greaterThanOrEqualTo(266), reason: '19 characters of 14, as on the phone');
    expect(title.height, lessThan(20), reason: '312’s fits one line');
    expect(tester.widget<Text>(find.byKey(const ValueKey('fav-folder-title'))).style!.fontWeight, FontWeight.w500);
    expect(find.byKey(const ValueKey('fav-folder-end')), findsNothing, reason: '312 ends with its last video');
  });

  testWidgets('313: its ⋮ sheet, with 播放全部 and 缓存全部 over 举报', (tester) async {
    final api = _visitedApi();
    await show(tester, _visitedPage(api), api);
    await tester.tap(find.byKey(const ValueKey('fav-folder-more')));
    await settle(tester);
    await precacheMoreArt(tester);
    await shoot(tester, '313-space-favourites-folder-more-ours');

    // 313's one row makes the sheet start 838 down and its card 857; ours are two rows taller.
    const ours = 2 * 53.0;
    Rect of(String key) => tester.getRect(find.byKey(ValueKey(key)));
    expect(of('fav-more-sheet'), const Rect.fromLTRB(0, 838 - ours, 440, 956));
    expect(of('fav-more-play').top, 857 - ours);
    final report = find.byKey(const ValueKey('fav-more-report'));
    expect(of('fav-more-report'), const Rect.fromLTRB(16, 857, 424, 910));
    final words = tester.getRect(find.text('举报'));
    expect(words.left, 60);
    expect(words.center.dy, closeTo(883.5, 0.34));
    final icon = tester.getRect(find.descendant(of: report, matching: find.byType(Image)));
    expect(icon.left, closeTo(33.67, 0.34));
    expect(icon.right, closeTo(50.33, 0.34));
    expect(icon.top, closeTo(875.67, 0.34));
    expect(icon.bottom, closeTo(890.67, 0.51));
    final chevron = tester.getRect(find.descendant(of: report, matching: find.byType(FavGlyphIcon)));
    expect(chevron.left, closeTo(399.33, 0.01));
    expect(chevron.right, closeTo(404.67, 0.01));
    expect(chevron.center.dy, closeTo(883.67, 0.34));
    final grabber = tester.getRect(
      find.byWidgetPredicate(
        (widget) => widget is Container && widget.constraints == const BoxConstraints.tightFor(width: 30, height: 3),
      ),
    );
    expect(grabber, const Rect.fromLTRB(205, 846 - ours, 235, 849 - ours));
  });

  testWidgets('83 and 84: 视频, then its end', (tester) async {
    await show(tester, const FavouritesPage(), _api());
    await tester.tap(find.byKey(const ValueKey('fav-chip-videos')));
    await settle(tester);
    await shoot(tester, '83-favourites-videos-ours');
    expect(tester.getTopLeft(find.byKey(const ValueKey('fav-videos-row-7001'))).dy + 12, 170);
    final list = tester.state<ScrollableState>(
      find.descendant(of: find.byKey(const ValueKey('fav-videos-list')), matching: find.byType(Scrollable)),
    );
    list.position.jumpTo(list.position.maxScrollExtent);
    await settle(tester);
    await shoot(tester, '84-favourites-videos-end-ours');
    // 84's ink is centred 40.5 under the last row; the line's ink sits 0.67 below its box's middle.
    final last = tester.getRect(find.byKey(const ValueKey('fav-videos-row-7008')));
    expect(tester.getCenter(find.byKey(const ValueKey('fav-videos-end'))).dy - last.bottom, closeTo(119.5 / 3, 0.34));
  });
}
