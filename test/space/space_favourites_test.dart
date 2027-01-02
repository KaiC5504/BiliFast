import 'dart:async';

import 'package:bili_core/api.dart';
import 'package:bili_core/devlog.dart';
import 'package:bilifast/account/keychain_store.dart';
import 'package:bilifast/app/app_environment.dart';
import 'package:bilifast/app/app_scope.dart';
import 'package:bilifast/app/swipe_back_route.dart';
import 'package:bilifast/favourites/fake_favourites_api.dart';
import 'package:bilifast/favourites/folder_page.dart';
import 'package:bilifast/home/recent_store.dart';
import 'package:bilifast/playback/playback_controller.dart';
import 'package:bilifast/shared/loading_tv.dart';
import 'package:bilifast/space/fake_space_api.dart';
import 'package:bilifast/space/own/own_favourites_tab.dart';
import 'package:bilifast/space/own/own_tab_cards.dart';
import 'package:bilifast/space/space_page.dart';
import 'package:bilifast/space/space_slivers.dart';
import 'package:bilifast/space/uploader_tap.dart';
import 'package:bilifast/video/fake_page_api.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app/fake_keychain.dart';
import '../playback/fakes.dart';

const _mid = 4242;
const _name = '演示UP主';
const _favourite = SpaceTab(kind: SpaceTabKind.favourite, title: '收藏');
const _tabs = [
  SpaceTab(kind: SpaceTabKind.home, title: '主页'),
  SpaceTab(kind: SpaceTabKind.dynamic, title: '动态'),
  SpaceTab(kind: SpaceTabKind.contribute, title: '投稿'),
];

SpaceProfile _profile({
  List<SpaceTab> tabs = const [..._tabs, _favourite],
  SpaceTabKind defaultTab = SpaceTabKind.contribute,
}) => SpaceProfile(mid: _mid, name: _name, face: '', level: 6, tabs: tabs, defaultTab: defaultTab);

FakeFavouritesApi _folders(int count, {int pageSize = 20}) => FakeFavouritesApi(
  folders: [
    for (var i = 0; i < count; i++)
      FavFolder(id: 100 + i, title: '测试收藏夹 $i', count: i, isPrivate: false, contains: false, isDefault: i == 0),
  ],
  folderPageSize: pageSize,
);

/// 收藏 on another person's space (311, 314).
void main() {
  Finder key(String value) => find.byKey(ValueKey(value));
  Finder row(int i) => key('own-favourites-row-${100 + i}');

  Future<void> frames(WidgetTester tester, [int count = 10]) async {
    for (var i = 0; i < count; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> show(
    WidgetTester tester,
    FakeFavouritesApi favourites, {
    SpaceProfile? profile,
    bool loggedIn = true,
  }) async {
    tester.view
      ..physicalSize = const Size(440, 956)
      ..devicePixelRatio = 1
      ..padding = const FakeViewPadding(top: 62, bottom: 34)
      ..viewPadding = const FakeViewPadding(top: 62, bottom: 34);
    addTearDown(tester.view.reset);
    final logger = Logger(session: 'test');
    final environment = await AppEnvironment.load(
      keychain: FakeKeychain(const StoredCookies(Canned.cookies)),
      http: Canned.http(loggedIn: loggedIn),
      logger: logger,
    );
    if (loggedIn) {
      environment.useFakeAccount();
    } else {
      await environment.refreshAccount();
    }
    final playback = AppPlayback(() => Completer<PlaybackController>().future);
    addTearDown(playback.dispose);
    final services = AppServices(
      environment: environment,
      playback: playback,
      recents: await RecentStore.load(null, logger: logger),
      pageApi: FakePageApi(),
      spaceApi: FakeSpaceApi(
        profileFor: (_) => profile ?? _profile(),
        videoList: [
          for (var i = 0; i < 30; i++)
            SpaceVideo(aid: 500 + i, bvid: 'BV1space$i', title: '视频$i', cover: '', duration: 60, play: i),
        ],
      ),
      favouritesApi: favourites,
    );
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        builder: (context, child) => AppScope(services: services, child: child!),
        home: const SizedBox(),
      ),
    );
    unawaited(
      navigator.currentState!.push(
        SwipeBackPageRoute<void>(
          builder: (_) => const SpacePage(uploader: UploaderRef(mid: _mid)),
        ),
      ),
    );
    await frames(tester, 20);
  }

  Future<void> open(WidgetTester tester, String tab) async {
    await tester.tap(key('space-tab-$tab'));
    await frames(tester);
  }

  bool selected(WidgetTester tester, String tab) =>
      tester
          .widget<Semantics>(find.ancestor(of: key('space-tab-$tab'), matching: find.byType(Semantics)).first)
          .properties
          .selected ??
      false;

  ScrollPosition scroll(WidgetTester tester) => tester.state<ScrollableState>(find.byType(Scrollable).first).position;

  String? count(WidgetTester tester) {
    final found = find.byKey(const ValueKey('own-favourites-count'), skipOffstage: false);
    return found.evaluate().isEmpty ? null : tester.widget<Text>(found).data;
  }

  testWidgets('收藏 selects and lists the person\'s folders under TA创建的收藏夹, asked only then', (tester) async {
    final favourites = _folders(3);
    await show(tester, favourites);
    expect(favourites.calls, isEmpty);

    await open(tester, 'favourite');
    expect(selected(tester, 'favourite'), isTrue);
    expect(selected(tester, 'contribute'), isFalse);
    expect(key('toast'), findsNothing);
    expect(find.text('TA创建的收藏夹'), findsOneWidget);
    expect(find.text('我创建的收藏夹'), findsNothing);
    expect(find.semantics.byLabel('TA创建的收藏夹，3'), findsOneWidget);
    expect(find.byType(OwnFolderRow), findsNWidgets(3));
    expect(favourites.calls, ['folders mid=$_mid']);
    expect(tester.widget<OwnFavouritesSliver>(find.byType(OwnFavouritesSliver)).pager.name, 'space favourites');
    final filler = find.descendant(
      of: key('space-view-favourite'),
      matching: find.byType(SpaceTailFiller, skipOffstage: false),
      skipOffstage: false,
    );
    expect(tester.widget<SpaceTailFiller>(filler).color, OwnFavouritesSliver.fill);
  });

  testWidgets('logged out, the folders are listed too', (tester) async {
    final favourites = _folders(2);
    await show(tester, favourites, loggedIn: false);
    await open(tester, 'favourite');
    expect(find.byType(OwnFolderRow), findsNWidgets(2));
    expect(favourites.calls, ['folders mid=$_mid']);
  });

  testWidgets('a space whose default tab is 收藏 opens on it', (tester) async {
    final favourites = _folders(2);
    await show(tester, favourites, profile: _profile(defaultTab: SpaceTabKind.favourite));
    expect(selected(tester, 'favourite'), isTrue);
    expect(find.byType(OwnFolderRow), findsNWidgets(2));
  });

  testWidgets('314: a space without the tab shows none, a default of it opening 投稿', (tester) async {
    final favourites = _folders(2);
    await show(
      tester,
      favourites,
      profile: _profile(tabs: _tabs, defaultTab: SpaceTabKind.favourite),
    );
    expect(key('space-tab-contribute'), findsOneWidget);
    expect(key('space-tab-favourite'), findsNothing);
    expect(find.text('收藏'), findsNothing);
    expect(selected(tester, 'contribute'), isTrue);
    expect(favourites.calls, isEmpty);
  });

  testWidgets('the count is every folder\'s from the first page on, the pages coming near the end', (tester) async {
    final favourites = _folders(45);
    await show(tester, favourites);
    favourites.holds['folders'] = Completer<void>();
    await open(tester, 'favourite');
    expect(find.byType(LoadingTvState), findsOneWidget);
    expect(count(tester), isNull);

    favourites.holds.remove('folders')!.complete();
    await frames(tester);
    expect(count(tester), '45');
    expect(favourites.calls, ['folders mid=$_mid']);

    for (var page = 2; page <= 3; page++) {
      scroll(tester).jumpTo(scroll(tester).maxScrollExtent);
      await frames(tester);
      expect(favourites.calls.last, 'folders mid=$_mid page=$page');
    }
    scroll(tester).jumpTo(scroll(tester).maxScrollExtent);
    await frames(tester);
    expect(favourites.calls, hasLength(3));
    expect(row(44), findsOneWidget);
    expect(count(tester), '45');
  });

  testWidgets('switched away and back, 收藏 keeps its list and its place, asking nothing again', (tester) async {
    final favourites = _folders(18);
    await show(tester, favourites);
    await open(tester, 'favourite');
    scroll(tester).jumpTo(700);
    await frames(tester);
    final place = tester.getRect(row(8));

    await open(tester, 'contribute');
    expect(find.byType(OwnFavouritesSliver), findsNothing);
    await open(tester, 'favourite');
    expect(scroll(tester).pixels, 700);
    expect(tester.getRect(row(8)), place);
    expect(favourites.calls, ['folders mid=$_mid']);
  });

  testWidgets('hidden, a short page asks for no more; shown again, it does', (tester) async {
    final favourites = _folders(6, pageSize: 2);
    await show(tester, favourites);
    final hold = favourites.holds['folders'] = Completer<void>();
    await open(tester, 'favourite');
    await open(tester, 'contribute');
    favourites.holds.clear();
    hold.complete();
    await frames(tester);
    expect(favourites.calls, ['folders mid=$_mid']);

    await open(tester, 'favourite');
    expect(favourites.calls, contains('folders mid=$_mid page=2'));
  });

  testWidgets('the header folds the list, holding the paging back, and unfolds it', (tester) async {
    final favourites = _folders(30, pageSize: 15);
    await show(tester, favourites);
    await open(tester, 'favourite');
    await tester.tap(key('own-favourites-header'));
    await frames(tester);
    expect(find.byType(OwnFolderRow), findsNothing);
    scroll(tester).jumpTo(scroll(tester).maxScrollExtent);
    await frames(tester);
    expect(tester.getRect(key('space-tabs')).top, moreOrLessEquals(62 + 32), reason: 'the tabs still pin');
    expect(favourites.calls, ['folders mid=$_mid']);

    await tester.tap(key('own-favourites-header'));
    await frames(tester);
    expect(row(0), findsOneWidget);
  });

  testWidgets('a row opens its folder as the person\'s', (tester) async {
    final favourites = _folders(3);
    await show(tester, favourites);
    await open(tester, 'favourite');
    await tester.tap(row(1));
    await frames(tester, 20);
    final page = tester.widget<FolderPage>(find.byType(FolderPage));
    expect(page.folder.id, 101);
    expect(page.creator, _name);
    expect(page.api, same(favourites));
  });

  testWidgets('no folders at all says 还没有收藏内容 under the header', (tester) async {
    await show(tester, _folders(0));
    await open(tester, 'favourite');
    expect(find.byType(LoadingTvState), findsNothing);
    expect(key('own-favourites-retry'), findsNothing);
    final words = tester.getRect(find.text('还没有收藏内容'));
    expect(words.top, greaterThan(tester.getRect(key('own-favourites-header')).bottom));
    expect(words.center.dx, moreOrLessEquals(220, epsilon: 0.5));
  });

  testWidgets('a failed first load waits for 点击重试, which lists the folders', (tester) async {
    final favourites = _folders(2)..failures['folders'] = const BiliAPIError(code: -500, message: 'x');
    await show(tester, favourites);
    await open(tester, 'favourite');
    expect(find.text('还没有收藏内容'), findsNothing);
    favourites.failures.clear();
    await tester.tap(key('own-favourites-retry'));
    await frames(tester);
    expect(find.byType(OwnFolderRow), findsNWidgets(2));
    expect(favourites.calls, ['folders mid=$_mid', 'folders mid=$_mid']);
  });
}
