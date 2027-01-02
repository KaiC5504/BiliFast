import 'package:bili_core/api.dart';
import 'package:bilifast/favourites/fake_favourites_api.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test("the demo folder's first five rows are real videos, so a queue started there plays on the PC", () async {
    final api = FakeFavouritesApi.demo();
    final page = await api.folderVideos(folderId: 102, page: 1);
    expect(
      [for (final video in page.videos.take(6)) video.bvid],
      ['BV17x411w7KC', 'BV13as367Ebh', 'BV1bXsh6vE1m', 'BV1bmpt6WEom', 'BV1jt421t7XH', bvidOf(9005)],
    );
    for (final video in page.videos.take(6)) {
      expect(bvidOf(video.aid), video.bvid, reason: 'aid and BV id name the same video');
      expect(video.title, startsWith('演示收藏'), reason: 'titles stay made up');
      expect(video.cover, isEmpty, reason: 'nothing is fetched');
    }
  });

  test('the other demo folders keep made-up videos', () {
    final api = FakeFavouritesApi.demo();
    final real = {for (final open in FakeFavouritesApi.demoOpens) open.bvid};
    expect(api.videosIn(102).skip(5).where((video) => real.contains(video.bvid)), isEmpty);
    expect([for (final video in api.videosIn(104)) video.aid], [9060, 9061, 9062]);
    expect(api.videosIn(103).last.bvid, 'BV13as367Ebh', reason: 'it shares the private folder\'s second row');
  });

  test('another mid gets the demo uploader\'s own public folders, one of them empty', () async {
    final api = FakeFavouritesApi.demo();
    final own = await api.folders(mid: 1);
    final theirs = await api.folders(mid: 7);
    expect([for (final folder in own.folders) folder.id], [101, 102, 103, 104]);
    expect(theirs.count, theirs.folders.length);
    expect(theirs.folders.where((folder) => folder.isPrivate), isEmpty);
    expect(theirs.folders.where((folder) => folder.count == 0), hasLength(1));
    expect(theirs.folders.map((f) => f.id).toSet().intersection(own.folders.map((f) => f.id).toSet()), isEmpty);
    expect(theirs.folders.map((f) => f.title).toSet().intersection(own.folders.map((f) => f.title).toSet()), isEmpty);
    expect(theirs.covers, isEmpty);

    final long = theirs.folders.firstWhere((folder) => folder.count > 20);
    final first = await api.folderVideos(folderId: long.id, page: 1);
    final second = await api.folderVideos(folderId: long.id, page: 2);
    expect(first.info!.ownerName, '演示UP主');
    expect(first.info!.ownerMid, isNot(1));
    expect(first.videos.take(5).map((video) => video.bvid), FakeFavouritesApi.demoOpens.map((open) => open.bvid));
    expect((first.hasMore, second.hasMore), (true, false));
    expect(first.videos.length + second.videos.length, long.count);
    expect((await api.folderVideos(folderId: 102, page: 1)).info!.ownerName, '测试账号');
  });

  test("视频 lists only the account's own", () async {
    final api = FakeFavouritesApi.demo();
    final own = {
      for (final folder in api.folderList)
        for (final video in api.videosIn(folder.id)) video.aid,
    };
    expect((await api.allVideos(tabId: 12)).total, own.length);
  });
}
