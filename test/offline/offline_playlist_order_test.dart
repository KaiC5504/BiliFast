import 'dart:io';
import 'dart:math';

import 'package:bili_core/devlog.dart';
import 'package:bilifast/offline/fake_offline_library.dart';
import 'package:bilifast/offline/offline_models.dart';
import 'package:bilifast/offline/offline_prefs.dart';
import 'package:bilifast/offline/page/offline_playback.dart';
import 'package:bilifast/offline/pages/offline_shelf.dart';
import 'package:bilifast/video/queue/play_queue.dart' show QueueOrder;
import 'package:flutter_test/flutter_test.dart';

const _folder = OfflineFavFolder(id: 7, title: '默认收藏夹');

OfflineCollection _episode(int index) => OfflineCollection(id: 8, title: '测试合集', index: index);

OfflineItem _part(
  int cid, {
  OfflineState state = OfflineState.done,
  String? bvid,
  String? title,
  int page = 1,
  OfflineCollection? collection,
  OfflineFavFolder? favFolder,
  int minute = 0,
}) => OfflineItem(
  request: OfflineRequest(
    bvid: bvid ?? 'BV1part$cid',
    aid: cid,
    cid: cid,
    title: title ?? '视频$cid',
    duration: 120,
    cover: '',
    ownerMid: cid,
    ownerName: '测试UP',
    page: page,
    collection: collection,
    favFolder: favFolder,
  ),
  state: state,
  addedAt: DateTime(2026, 10, 30, 17, minute),
);

/// A 收藏夹 line (1, 2; 2 added last), a 合集 line (3, 4), a multi-part video (5, 6) and a part alone (9).
FakeOfflineLibrary _lines() => FakeOfflineLibrary(
  items: [
    _part(1, favFolder: _folder, minute: 0),
    _part(2, favFolder: _folder, minute: 1),
    _part(3, collection: _episode(0), minute: 2),
    _part(4, collection: _episode(1), minute: 3),
    _part(5, bvid: 'BV1multi', title: '多P视频', minute: 4),
    _part(6, bvid: 'BV1multi', title: '多P视频', page: 2, minute: 5),
    _part(9, minute: 6),
  ],
);

/// An offline page's list over its line's order (GitHub issues 28 and 30): the line's title, its order kept with
/// 离线缓存's page for that line, and 随机 for the page alone.
void main() {
  late OfflinePrefs prefs;

  setUp(() => prefs = OfflinePrefs.memory());

  OfflinePlaylist playlist(FakeOfflineLibrary library, int cid, {Random? random}) {
    final playlist = OfflinePlaylist(library, cid: cid, prefs: prefs, random: random);
    addTearDown(playlist.dispose);
    return playlist;
  }

  List<int> cids(OfflinePlaylist playlist) => [for (final episode in playlist.episodes) episode.cid];

  String state(OfflinePlaylist playlist) => '${playlist.line!.order.name} ${cids(playlist).join(',')}';

  test('takes the title 已缓存视频 gives its line; a part alone has no line', () {
    final library = _lines();
    expect(playlist(library, 1).line?.title, '默认收藏夹');
    expect(playlist(library, 3).line?.title, '测试合集');
    expect(playlist(library, 5).line?.title, '多P视频');
    expect(playlist(library, 9).line, isNull);
    for (final entry in OfflineShelf.of(library).done.whereType<GroupEntry>()) {
      expect(playlist(library, entry.cids.last).line?.title, entry.title, reason: entry.key);
    }
  });

  test("takes its line's saved order, a 收藏夹 without one 收藏夹默认排序; a part alone is itself", () async {
    final library = _lines();
    prefs = OfflinePrefs.memory(folderOrder: LineOrder.reverse);
    await prefs.setLineOrder('c8', LineOrder.reverse);

    final folder = playlist(library, 1);
    expect(folder.line!.order, QueueOrder.reverse);
    expect(cids(folder), [1, 2], reason: 'oldest favourite first');
    final season = playlist(library, 3);
    expect(season.line!.order, QueueOrder.reverse);
    expect(cids(season), [4, 3]);
    final video = playlist(library, 6);
    expect(video.line!.order, QueueOrder.forward, reason: 'a video ignores 收藏夹默认排序');
    expect(cids(video), [5, 6]);

    final alone = playlist(library, 9);
    expect(alone.line, isNull);
    expect(cids(alone), [9]);
  });

  test("正序 and 倒序 are kept as the line's own: it turns round and tells once", () async {
    final season = playlist(_lines(), 3);
    var told = 0;
    season.addListener(() => told++);
    expect(state(season), 'forward 3,4');

    await season.line!.setOrder(QueueOrder.reverse);
    expect(state(season), 'reverse 4,3');
    expect(prefs.lineOrder('c8'), LineOrder.reverse);
    expect(told, 1);

    await season.line!.setOrder(QueueOrder.reverse);
    expect(told, 1, reason: 'the same order again changes nothing');

    await season.line!.setOrder(QueueOrder.forward);
    expect(state(season), 'forward 3,4');
    expect(prefs.lineOrder('c8'), LineOrder.forward);
    expect(told, 2);
  });

  test("follows its line's order turned elsewhere, and 收藏夹默认排序 for a 收藏夹 without its own", () async {
    final library = _lines();
    final folder = playlist(library, 1);
    final season = playlist(library, 3);
    var folderTold = 0;
    var seasonTold = 0;
    folder.addListener(() => folderTold++);
    season.addListener(() => seasonTold++);
    expect(cids(folder), [2, 1]);

    await prefs.setFolderOrder(LineOrder.reverse);
    expect(state(folder), 'reverse 1,2');
    expect((folderTold, seasonTold), (1, 0), reason: '合集 ignore 收藏夹默认排序');

    await prefs.setLineOrder('c8', LineOrder.reverse);
    expect(state(season), 'reverse 4,3');
    expect((folderTold, seasonTold), (1, 1));

    await prefs.setLineOrder('f7', LineOrder.forward);
    expect(state(folder), 'forward 2,1');
    await prefs.setFolderOrder(LineOrder.forward);
    await prefs.setFolderOrder(LineOrder.reverse);
    await prefs.setAutoCacheFolder(7, false);
    await prefs.setLineOrder('c99', LineOrder.reverse);
    expect((folderTold, seasonTold), (2, 1), reason: 'its own order wins over the default; other lines are not its');
  });

  test('随机 starts from the playing part, saves nothing and holds against an order turned elsewhere', () async {
    final library = FakeOfflineLibrary(
      items: [for (var i = 0; i < 8; i++) _part(11 + i, collection: _episode(i), minute: i)],
    );
    final season = playlist(library, 13, random: Random(4));
    var told = 0;
    season.addListener(() => told++);

    await season.line!.setOrder(QueueOrder.shuffle);
    final shuffled = cids(season);
    expect(season.line!.order, QueueOrder.shuffle);
    expect(told, 1);
    expect(shuffled.first, 13);
    expect(shuffled.toSet(), {for (var i = 11; i < 19; i++) i});
    expect(shuffled, hasLength(8));
    expect(shuffled, isNot([13, 11, 12, 14, 15, 16, 17, 18]));
    expect(prefs.lineOrder('c8'), isNull);

    await season.line!.setOrder(QueueOrder.shuffle);
    await prefs.setLineOrder('c8', LineOrder.reverse);
    expect(state(season), 'shuffle ${shuffled.join(',')}');
    expect(told, 1, reason: '随机 keeps until it is turned on the page');

    await season.line!.setOrder(QueueOrder.forward);
    expect(state(season), 'forward 11,12,13,14,15,16,17,18');
    expect(prefs.lineOrder('c8'), LineOrder.forward);
    expect(told, 2);
  });

  test(
    'under 随机 a part that finishes goes after the playing one, a deleted part goes, progress tells nothing',
    () async {
      final library = FakeOfflineLibrary(
        items: [
          for (var i = 0; i < 4; i++) _part(11 + i, collection: _episode(i), minute: i),
          for (var i = 4; i < 8; i++)
            _part(11 + i, collection: _episode(i), state: OfflineState.downloading, minute: i),
        ],
      );
      final season = playlist(library, 12, random: Random(7));
      await season.line!.setOrder(QueueOrder.shuffle);
      var told = 0;
      season.addListener(() => told++);

      library.put(library.item(15)!.copyWith(bytes: 100));
      expect(told, 0);

      for (final cid in [15, 16, 17, 18]) {
        final before = cids(season);
        library.put(library.item(cid)!.copyWith(state: OfflineState.done));
        final after = cids(season);
        expect(after.first, 12);
        expect(
          [
            for (final kept in after)
              if (kept != cid) kept,
          ],
          before,
          reason: 'the others keep their places',
        );
      }
      expect(told, 4);
      expect(season.line!.order, QueueOrder.shuffle);

      final before = cids(season);
      await library.delete([before[2]]);
      expect(cids(season), [...before.take(2), ...before.skip(3)]);
      expect(season.line!.order, QueueOrder.shuffle);
    },
  );

  test('a refused save puts the old order back and logs it once, then throws for the list to say so', () async {
    final folder = Directory.systemTemp.createTempSync('offline_playlist_order');
    addTearDown(() => folder.deleteSync(recursive: true));
    File('${folder.path}${Platform.pathSeparator}blocked').writeAsStringSync('a file where the folder should be');
    final sink = MemorySink();
    prefs = await OfflinePrefs.load(
      [folder.path, 'blocked', 'offline_prefs.json'].join(Platform.pathSeparator),
      logger: Logger(session: 'test')..add(sink),
    );
    final season = playlist(_lines(), 3);
    final heard = <String>[];
    season.addListener(() => heard.add(state(season)));

    final save = season.line!.setOrder(QueueOrder.reverse);
    expect(heard, ['reverse 4,3']);
    await expectLater(save, throwsA(isA<FileSystemException>()));
    expect(heard, ['reverse 4,3', 'forward 3,4'], reason: 'turned back before it throws');
    expect(prefs.lineOrder('c8'), isNull);
    expect([for (final event in sink.events) event.msg], ['offline prefs not saved']);
  });
}
