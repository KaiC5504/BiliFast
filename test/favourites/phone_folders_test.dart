import 'package:bili_core/api.dart';
import 'package:bili_core/devlog.dart';
import 'package:bilifast/app/app_scope.dart';
import 'package:bilifast/favourites/fake_favourites_api.dart';
import 'package:bilifast/favourites/favourites_api.dart';
import 'package:bilifast/favourites/favourites_model.dart';
import 'package:bilifast/favourites/favourites_page.dart';
import 'package:bilifast/shared/remote_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../packages/bili_core/test/api/phone_lists_fakes.dart';
import 'favourites_support.dart';

/// The mid [favouritesServices] is logged in as.
const _mid = 12345;

void main() {
  late ListsHttp http;
  late List<Map<String, Object?>> listed;

  setUp(() {
    http = ListsHttp();
    listed = [
      ListsHttp.folder(1000145, '默认收藏夹', count: 0, attr: 0),
      ListsHttp.folder(
        1000245,
        '甲',
        count: 5,
        cover: 'http://i2.hdslb.com/11.jpg',
        videos: [ListsHttp.video(11), ListsHttp.video(12), ListsHttp.video(13)],
      ),
      ListsHttp.folder(1000345, '乙', count: 1, attr: 3, videos: [ListsHttp.video(14)]),
    ];
    http.data[phoneFolders] = {'count': 3, 'has_more': false, 'list': listed};
    http.data[webFolders] = {
      'count': 1,
      'has_more': false,
      'list': [
        {'id': 5, 'title': '网页的', 'attr': 0, 'media_count': 1},
      ],
    };
    http.data[webFolderVideos] = {
      'has_more': false,
      'medias': [
        {'id': 21, 'type': 2, 'title': '网页的视频', 'cover': ''},
      ],
    };
  });

  FavouriteFoldersModel model({OfficialIdentity identity = OfficialIdentity.iphone}) {
    final model = FavouriteFoldersModel(
      api: ClientFavouritesApi(listsClient(http, mid: _mid, identity: identity)),
      mid: () => _mid,
      isLoggedIn: () => true,
      logger: Logger(session: 'test'),
    );
    addTearDown(model.dispose);
    return model;
  }

  List<int> shown(FavouriteFoldersModel model, int folder) => [
    for (final video in (model.preview(folder)! as PreviewReady).videos) video.aid,
  ];

  /// As the cards do when they come on screen.
  Future<void> allOnScreen(FavouriteFoldersModel model) async {
    model.folders.forEach(model.wantPreview);
    await pumpEventQueue();
  }

  testWidgets('收藏夹 opens with every card’s covers by one call', (tester) async {
    favouritesLayout = FavouritesLayout.cards;
    tester.view
      ..physicalSize = const Size(440, 956)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final services = await favouritesServices(loggedIn: true, api: FakeFavouritesApi());
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => AppScope(services: services, child: child!),
        home: FavouritesPage(api: ClientFavouritesApi(listsClient(http, mid: _mid))),
      ),
    );
    await settle(tester);
    expect(http.paths, [phoneFolders]);
    for (final text in ['默认收藏夹', '甲', '乙', '收藏11', '收藏12', '收藏13', '收藏14']) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(
      [for (final image in tester.widgetList<RemoteImage>(find.byType(RemoteImage))) image.url],
      containsAll([
        for (final oid in [11, 12, 13, 14]) 'http://i2.hdslb.com/$oid.jpg',
      ]),
    );
  });

  test('播放 opens the first video without a call', () async {
    final folders = model();
    await folders.start();
    expect((await folders.firstVideo(folders.folders[1]))?.aid, 11);
    expect(http.paths, [phoneFolders]);
  });

  test('播放 asks for the folder once its card has lost all its videos', () async {
    final folders = model();
    await folders.start();
    for (final aid in [11, 12, 13]) {
      final video = (folders.preview(1000245)! as PreviewReady).videos.first;
      expect(video.aid, aid);
      folders.removedFrom(1000245, FavouriteRow.fromFolder(video));
    }
    expect(folders.folders[1].count, 2);
    expect((await folders.firstVideo(folders.folders[1]))?.aid, 21);
    expect(http.paths, [phoneFolders, webFolderVideos]);
  });

  test('after 取消收藏 on a video the cards take the covers of the new answer', () async {
    final folders = model();
    await folders.start();
    await allOnScreen(folders);
    folders.removedEverywhere(11);
    expect(shown(folders, 1000245), [12, 13]);
    listed[1] = ListsHttp.folder(
      1000245,
      '甲',
      count: 4,
      videos: [ListsHttp.video(12), ListsHttp.video(13), ListsHttp.video(16)],
    );
    await folders.refreshIfStale();
    expect(shown(folders, 1000245), [12, 13, 16]);
    expect(http.paths, [phoneFolders, phoneFolders]);
  });

  test('a pull brings the folders and their new covers by one call more', () async {
    final folders = model();
    await folders.start();
    await allOnScreen(folders);
    listed[1] = ListsHttp.folder(
      1000245,
      '甲',
      count: 6,
      cover: 'http://i2.hdslb.com/15.jpg',
      videos: [ListsHttp.video(15), ListsHttp.video(11), ListsHttp.video(12)],
    );
    expect(await folders.reload(), isNull);
    await allOnScreen(folders);
    expect(http.paths, [phoneFolders, phoneFolders]);
    expect(shown(folders, 1000245), [15, 11, 12]);
    expect((folders.cover(1000245), folders.folders[1].count), ('http://i2.hdslb.com/15.jpg', 6));
  });

  test('a removal, and a new folder, change the cards without a call', () async {
    final folders = model();
    await folders.start();
    await allOnScreen(folders);
    final videos = (folders.preview(1000245)! as PreviewReady).videos;
    folders.removedFrom(1000245, FavouriteRow.fromFolder(videos[0]), newest: FavouriteRow.fromFolder(videos[1]));
    expect(shown(folders, 1000245), [12, 13]);
    expect((folders.cover(1000245), folders.folders[1].count), ('http://i2.hdslb.com/12.jpg', 4));
    folders.added(favFolder(9, '新的'));
    await allOnScreen(folders);
    expect([for (final folder in folders.folders) folder.id], [1000145, 9, 1000245, 1000345]);
    expect(shown(folders, 9), isEmpty);
    expect(http.paths, [phoneFolders]);
  });

  test('on the website the cards ask for their own covers', () async {
    for (final (identity, refused) in [(OfficialIdentity.android, false), (OfficialIdentity.iphone, true)]) {
      http
        ..asked.clear()
        ..instead = (request) => refused && request.url.path == phoneFolders ? ListsHttp.status(request, 500) : null;
      final folders = model(identity: identity);
      await folders.start();
      await allOnScreen(folders);
      expect(shown(folders, 5), [21]);
      expect(http.paths, [if (refused) phoneFolders, webFolders, webFolderVideos]);
    }
  });

  test('risk control: nothing is asked after it, and the page says so', () async {
    http.instead = (request) => ListsHttp.json(request, null, code: -352);
    final folders = model();
    await folders.start();
    expect(folders.error, const BiliError.riskControl(-352).userMessage);
    expect(http.paths, [phoneFolders]);
  });
}
