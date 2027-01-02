import 'dart:async';

import 'package:bili_core/api.dart';
import 'package:bilifast/app/app_scope.dart';
import 'package:bilifast/favourites/fake_favourites_api.dart';
import 'package:bilifast/favourites/favourites_glyphs.dart';
import 'package:bilifast/favourites/folder_page.dart';
import 'package:bilifast/favourites/unfavourite_sheet.dart';
import 'package:bilifast/offline/auto/folder_cache.dart';
import 'package:bilifast/offline/offline_models.dart';
import 'package:bilifast/offline/offline_prefs.dart';
import 'package:bilifast/shared/theme.dart';
import 'package:bilifast/video/queue/play_queue.dart';
import 'package:bilifast/video/video_route.dart';
import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../home/fake_login_gate.dart';
import 'favourites_support.dart';

/// Records 缓存全部's runs, each answered at once.
final class _FakeFolderCache implements FolderCache {
  final runs = <OfflineFavFolder>[];

  @override
  bool isRunning(int folderId) => false;

  @override
  Future<FolderCacheOutcome> cacheAll(OfflineFavFolder folder) async {
    runs.add(folder);
    return const FolderCacheOutcome(queued: 2, alreadyCached: 0, invalid: 1, stop: FolderCacheStop.finished);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// [FolderPage] on somebody else's folder (312, 313), and what the account's own keeps beside it.
void main() {
  late FakeLoginGate gate;
  late _FakeFolderCache cache;
  late List<VideoRoute> opened;
  late List<Uri> shared;

  setUp(() {
    gate = FakeLoginGate();
    cache = _FakeFolderCache();
    opened = [];
    shared = [];
  });

  final folder = favFolder(3, '公开的', count: 3);

  FakeFavouritesApi api({int likes = 0, String ownerName = '改名后的创建者'}) => FakeFavouritesApi(
    ownerName: ownerName,
    likes: likes,
    folders: [folder],
    contents: {
      3: [favVideo(1), favVideo(2), favVideo(3, invalid: true)],
    },
  );

  Future<AppServices> show(
    WidgetTester tester,
    FakeFavouritesApi api, {
    String? creator = '创建者甲',
    bool loggedIn = true,
    OfflinePrefs? prefs,
    bool pushed = false,
  }) async {
    tester.view
      ..physicalSize = const Size(440, 956)
      ..devicePixelRatio = 1
      ..padding = const FakeViewPadding(top: 62, bottom: 34);
    addTearDown(tester.view.reset);
    final services = await favouritesServices(
      loggedIn: loggedIn,
      api: api,
      gate: gate,
      folderCache: cache,
      offlinePrefs: prefs,
    );
    final page = FolderPage(
      folder: folder,
      api: api,
      creator: creator,
      loginGate: gate,
      share: (link) async {
        shared.add(link);
        return true;
      },
      open: (context, route) => opened.add(route),
    );
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: services.navigator,
        builder: (context, child) => AppScope(services: services, child: child!),
        home: pushed ? const SizedBox() : page,
      ),
    );
    if (pushed) {
      unawaited(services.navigator.currentState!.push(MaterialPageRoute<void>(builder: (_) => page)));
    }
    await settle(tester);
    return services;
  }

  Finder key(String name) => find.byKey(ValueKey(name));

  Future<void> press(WidgetTester tester, String name) async {
    await tester.tap(key(name));
    await settle(tester);
  }

  testWidgets('创建者 is the name it was opened with until the first page brings the folder’s', (tester) async {
    final calls = api();
    final hold = calls.holds['folderVideos'] = Completer<void>();
    await show(tester, calls);
    expect(find.text('创建者：创建者甲'), findsOneWidget);
    hold.complete();
    await settle(tester);
    expect(find.text('创建者：改名后的创建者'), findsOneWidget);
  });

  testWidgets('收藏 is as dark as the others, and faint on the own folder', (tester) async {
    Color ink() => tester
        .widget<FavGlyphIcon>(find.descendant(of: key('fav-folder-favourite'), matching: find.byType(FavGlyphIcon)))
        .color;
    await show(tester, api());
    expect(ink(), FavouritesTheme.folderActionInk);
    await tester.pumpWidget(const SizedBox());
    await show(tester, api(), creator: null);
    expect(ink(), FavouritesTheme.folderActionFaint);
  });

  for (final creator in ['创建者甲', null]) {
    final whose = creator == null ? 'the own folder' : 'another’s';
    testWidgets('点赞 shows its count on $whose, VoiceOver still saying 点赞', (tester) async {
      final semantics = tester.ensureSemantics();
      await show(tester, api(likes: 21000), creator: creator);
      expect(find.descendant(of: key('fav-folder-like'), matching: find.text('2.1万')), findsOneWidget);
      expect(find.text('点赞'), findsNothing);
      expect(tester.getSemantics(key('fav-folder-like')), isSemantics(label: '点赞 2.1万', hasTapAction: true));
      semantics.dispose();
    });
  }

  testWidgets('without a like 点赞 is the word, and it and 收藏 say 暂未开放', (tester) async {
    await show(tester, api());
    expect(find.descendant(of: key('fav-folder-like'), matching: find.text('点赞')), findsOneWidget);
    for (final name in ['fav-folder-like', 'fav-folder-favourite']) {
      await tester.tap(key(name));
      await tester.pump();
      expect(find.text('暂未开放'), findsOneWidget, reason: name);
      await toastGone(tester);
    }
  });

  group('logged out', () {
    testWidgets('it opens and plays; 缓存全部 asks for the login', (tester) async {
      final calls = api();
      await show(tester, calls, loggedIn: false);
      expect(calls.calls, ['folderVideos folder=3 page=1 size=20']);
      expect(key('fav-folder-row-7001'), findsOneWidget);

      await press(tester, 'fav-folder-more');
      await press(tester, 'fav-more-play');
      expect(opened.single.bvid, bvidOf(7001));
      expect(gate.requests, 0);

      await press(tester, 'fav-folder-more');
      await press(tester, 'fav-more-cache');
      expect(gate.requests, 1);
      expect(key('fav-folder-cache-all-alert'), findsNothing);
    });

    testWidgets('a -101 turns it to the login state', (tester) async {
      final calls = api()..failures['folderVideos'] = const BiliAPIError(code: -101, message: '账号未登录');
      await show(tester, calls, loggedIn: false);
      expect(calls.calls, hasLength(1));
      await press(tester, 'fav-folder-login');
      expect(gate.requests, 1);
    });

    testWidgets('after a -101, a login made elsewhere reloads it', (tester) async {
      final calls = api()..failures['folderVideos'] = const BiliAPIError(code: -101, message: '账号未登录');
      final services = await show(tester, calls, loggedIn: false);
      expect(key('fav-folder-login'), findsOneWidget);
      calls.failures.clear();
      services.environment.useFakeAccount();
      await settle(tester);
      expect(calls.calls, List.filled(2, 'folderVideos folder=3 page=1 size=20'));
      expect(key('fav-folder-login'), findsNothing);
      expect(key('fav-folder-row-7001'), findsOneWidget);
      expect(gate.requests, 0);
    });

    testWidgets('the own folder asks for the login without a call', (tester) async {
      final calls = api();
      await show(tester, calls, creator: null, loggedIn: false);
      expect(calls.calls, isEmpty);
      expect(key('fav-folder-login'), findsOneWidget);
    });
  });

  testWidgets('a row’s ⋮ opens the share panel for that video, never 取消收藏', (tester) async {
    final calls = api();
    await show(tester, calls);
    expect(find.byType(UnfavouriteSheet), findsNothing);
    await press(tester, 'fav-folder-more-7002');
    expect(key('hot-share-sheet'), findsOneWidget);
    expect(find.text('取消收藏'), findsNothing);
    await press(tester, 'hot-share-weChat');
    expect(shared, [Uri.parse('https://www.bilibili.com/video/${bvidOf(7002)}')]);
    expect(calls.calls.where((call) => call.startsWith('remove')), isEmpty);
  });

  testWidgets('back closes the share panel, keeping the page', (tester) async {
    await show(tester, api());
    await press(tester, 'fav-folder-more-7001');
    expect(key('hot-share-sheet'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(key('hot-share-sheet'), findsNothing);
    expect(find.byType(FolderPage), findsOneWidget);
  });

  testWidgets('on the own folder a row’s ⋮ still removes it through 取消收藏', (tester) async {
    final calls = api();
    await show(tester, calls, creator: null);
    await press(tester, 'fav-folder-more-7002');
    expect(key('hot-share-sheet'), findsNothing);
    await tester.tap(find.text('取消收藏'));
    await settle(tester);
    expect(calls.calls.last, 'removeFromFolder folder=3 aid=7002');
    expect(key('fav-folder-row-7002'), findsNothing);
  });

  testWidgets('⋮ holds 播放全部, 缓存全部 and 举报 alone, 收藏后自动缓存 on or not', (tester) async {
    await show(tester, api(), prefs: OfflinePrefs.memory(autoCacheFavourites: true));
    await press(tester, 'fav-folder-more');
    final words = tester.widgetList<Text>(find.descendant(of: key('fav-more-sheet'), matching: find.byType(Text)));
    expect([for (final word in words) word.data], ['播放全部', '缓存全部', '举报']);
    expect(
      find.descendant(of: key('fav-more-report'), matching: find.byType(FavGlyphIcon)),
      findsOneWidget,
      reason: 'the chevron',
    );
  });

  testWidgets('back closes the ⋮ sheet, keeping the page', (tester) async {
    await show(tester, api(), pushed: true);
    await press(tester, 'fav-folder-more');
    expect(key('fav-more-sheet'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await settle(tester, 20);
    expect(key('fav-more-sheet'), findsNothing);
    expect(find.byType(FolderPage), findsOneWidget);
    await tester.binding.handlePopRoute();
    await settle(tester, 20);
    expect(find.byType(FolderPage), findsNothing, reason: 'with no sheet open, back leaves');
  });

  Future<void> cacheAll(WidgetTester tester) async {
    await press(tester, 'fav-folder-more');
    await press(tester, 'fav-more-cache');
    expect(find.text('缓存全部 3 个视频?'), findsOneWidget);
    await press(tester, 'fav-folder-cache-all-alert-缓存');
  }

  testWidgets('缓存全部 caches it under its creator’s name, asking and saving nothing more', (tester) async {
    final calls = api();
    final prefs = OfflinePrefs.memory(autoCacheFavourites: true);
    var writes = 0;
    prefs.addListener(() => writes++);
    await show(tester, calls, prefs: prefs);
    await cacheAll(tester);
    expect(cache.runs, [const OfflineFavFolder(id: 3, title: '改名后的创建者的公开的')]);
    expect(writes, 0);
    expect(prefs.autoCachesFolder(3), isTrue);
    expect(calls.calls, everyElement(startsWith('folderVideos ')));
    expect(gate.requests, 0);
    expect(tester.widget<Text>(key('fav-folder-title')).data, '公开的');
    await toastGone(tester);
  });

  for (final (creator, title, which) in [
    ('创建者甲', '创建者甲的公开的', 'the name it was opened with when its page names nobody'),
    ('', '公开的', 'its title alone when nobody is named'),
    (null, '公开的', 'its title alone on the own folder'),
  ]) {
    testWidgets('缓存全部 caches under $which', (tester) async {
      await show(tester, api(ownerName: ''), creator: creator);
      await cacheAll(tester);
      expect(cache.runs, [OfflineFavFolder(id: 3, title: title)]);
      await toastGone(tester);
    });
  }

  for (final creator in ['创建者甲', null]) {
    final whose = creator == null ? 'the own folder' : 'another’s';
    testWidgets('the end of $whose: ${creator == null ? '仅展示本App中可查看的稿件' : 'nothing after the last video'}', (
      tester,
    ) async {
      await show(tester, api(), creator: creator);
      expect(key('fav-folder-row-7003'), findsOneWidget);
      expect(find.text('仅展示本App中可查看的稿件'), creator == null ? findsOneWidget : findsNothing);
    });
  }

  testWidgets('another’s long folder still shows the spinner and 加载失败，点击重试 under its rows', (tester) async {
    final calls = FakeFavouritesApi(
      folders: [folder],
      contents: {
        3: [for (var i = 1; i <= 30; i++) favVideo(i)],
      },
    );
    await show(tester, calls);
    final hold = calls.holds['folderVideos'] = Completer<void>();
    calls.failures['folderVideos'] = const BiliError.http(500);
    Future<void> toEnd() async {
      final list = tester.state<ScrollableState>(
        find.descendant(of: key('fav-folder-list'), matching: find.byType(Scrollable)),
      );
      list.position.jumpTo(list.position.maxScrollExtent);
      await settle(tester);
    }

    await toEnd();
    expect(find.byType(CupertinoActivityIndicator), findsOneWidget);
    hold.complete();
    await settle(tester);
    expect(key('fav-folder-footer-retry'), findsOneWidget);
    calls.failures.clear();
    await press(tester, 'fav-folder-footer-retry');
    await toEnd();
    expect(key('fav-folder-row-7030'), findsOneWidget);
    expect(find.byType(CupertinoActivityIndicator), findsNothing);
    expect(find.text('仅展示本App中可查看的稿件'), findsNothing);
  });

  testWidgets('举报 closes the sheet and says 暂未开放', (tester) async {
    await show(tester, api());
    await press(tester, 'fav-folder-more');
    await tester.tap(key('fav-more-report'));
    await tester.pump();
    expect(find.text('暂未开放'), findsOneWidget);
    await settle(tester);
    expect(key('fav-more-sheet'), findsNothing);
    await toastGone(tester);
  });

  testWidgets('a row and 播放全部 open with the folder as the queue, under its creator’s name', (tester) async {
    await show(tester, api());
    await press(tester, 'fav-folder-row-7002');
    await press(tester, 'fav-folder-more');
    await press(tester, 'fav-more-play');
    expect([for (final route in opened) route.bvid], [bvidOf(7002), bvidOf(7001)]);
    for (final route in opened) {
      final queue = route.queue!;
      expect((queue.kind, queue.title, queue.creator, queue.total), (QueueKind.folder, '公开的', '改名后的创建者', 3));
      expect([for (final item in queue.items) item.bvid], [bvidOf(7001), bvidOf(7002)]);
    }
  });

  testWidgets('a folder whose page names no creator plays under the name it was opened with', (tester) async {
    await show(tester, api(ownerName: ''));
    await press(tester, 'fav-folder-row-7001');
    expect(opened.single.queue!.creator, '创建者甲');
  });
}
