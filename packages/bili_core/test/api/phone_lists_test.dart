import 'dart:typed_data';

import 'package:bili_core/api.dart';
import 'package:bili_core/devlog.dart';
import 'package:bili_core/src/api/grpc_frame.dart';
import 'package:bili_core/src/api/phone_lists.dart';
import 'package:bili_core/src/shared/protobuf_message.dart';
import 'package:bili_core/src/shared/protobuf_writer.dart';
import 'package:test/test.dart';

import 'phone_lists_fakes.dart';

void main() {
  late ListsHttp http;
  late MemorySink sink;
  late BiliClient client;

  setUp(() {
    http = ListsHttp();
    sink = MemorySink();
    client = listsClient(http, sink: sink);
  });

  group('历史记录', () {
    final watched = [for (var i = 1; i <= 8; i++) Watched(900 + i, viewAt: 1760000000 - i * 60)];

    /// The whole list, page by page as a screen asks for it.
    Future<List<int>> whole() async {
      final aids = <int>[];
      HistoryCursor? after;
      do {
        final page = await client.history(after: after);
        aids.addAll([for (final item in page.items) item.aid]);
        after = page.next;
      } while (after != null && http.asked.length < 20);
      return aids;
    }

    final all = [for (final row in watched) row.aid];

    test('the whole list comes by the app, each page after the last one', () async {
      http.watched = watched;
      expect(await whole(), all);
      expect(http.paths, List.filled(3, phoneHistory));

      final [first, second, _] = [for (final request in http.asked) ProtobufMessage(GrpcFrame.decode(request.body!))];
      expect(first.message(1)!.number(1), isNull, reason: 'the cursor is there, and empty');
      expect((second.message(1)!.number(1), second.message(1)!.number(2)), (watched[2].viewAt, 3));
      for (final message in [first, second]) {
        expect(message.text(2), 'archive');
        final args = message.message(4)!;
        expect(
          [
            for (final field in [1, 3, 5, 7]) args.number(field),
          ],
          [116, 17364, 1, 1],
        );
        expect(
          {for (final edge in args.messages(8)) edge.text(1): edge.text(2)},
          {'short_edge': '1320', 'long_edge': '2868'},
        );
        expect([message.number(3), message.number(5)], [null, null]);
      }
    });

    for (final failing in [0, 1, 2]) {
      test('page ${failing + 1} by the website, with no row twice and none missing', () async {
        http
          ..watched = watched
          ..instead = (request) {
            final page = http.paths.where((path) => path == phoneHistory).length - 1;
            return request.url.path == phoneHistory && page == failing ? ListsHttp.status(request, 500) : null;
          };
        expect(await whole(), all);
        expect(http.paths, [
          for (var page = 0; page < 3; page++) ...[phoneHistory, if (page == failing) webHistory],
          // The website says the list is over with an empty page.
          if (failing == 2) phoneHistory,
        ]);
      });
    }

    test('risk control: nothing is asked after its refusal, now or later', () async {
      http
        ..watched = watched
        ..instead = (request) => request.url.path == phoneHistory ? ListsHttp.status(request, 412) : null;
      await expectLater(client.history(), throwsA(isA<BiliRiskControlError>()));
      expect(http.paths, [phoneHistory]);
      await client.history();
      expect(http.paths, [phoneHistory, webHistory]);
    });

    test('an Android token keeps the website throughout', () async {
      client = listsClient(http, identity: OfficialIdentity.android);
      http.watched = watched;
      expect(await whole(), all);
      expect(http.paths.toSet(), {webHistory});
    });

    test('a page with no video left still goes on, on either side', () async {
      http.watched = [
        for (var i = 1; i <= 3; i++) Watched(800 + i, viewAt: 1770000000 - i, live: true),
        ...watched.take(2),
      ];
      final page = await client.history();
      expect(page.items, isEmpty);
      expect(page.next, HistoryCursor(max: 803, viewAt: 1770000000 - 3));
      expect((await client.history(after: page.next)).items.map((item) => item.aid), [901, 902]);
      expect(http.paths, [phoneHistory, phoneHistory]);
    });

    test('no history at all', () async {
      final page = await client.history();
      expect(page, const HistoryPage(items: [], next: null));
      expect(http.paths, [phoneHistory]);
    });

    test('a page that says there is more without saying where is left to the website', () async {
      http
        ..watched = watched
        ..instead = (request) =>
            request.url.path == phoneHistory ? ListsHttp.grpc(request, ProtobufWriter.of({3: 1}).data) : null;
      expect((await client.history()).items, hasLength(3));
      expect(http.paths, [phoneHistory, webHistory]);
    });

    test('a cursor without a time, which the app would read as the top, goes to the website', () async {
      http.instead = (request) => ListsHttp.json(request, null);
      await client.history(after: const HistoryCursor(max: 5, viewAt: 0));
      expect(http.paths, [webHistory]);
    });

    test("a row reads as the website's, but for the uploader's face; finished and gone ones too", () async {
      http.watched = const [
        Watched(901, viewAt: 1760000003),
        Watched(902, viewAt: 1760000002, progress: -1),
        Watched(903, viewAt: 1760000001, gone: true),
      ];
      final official = (await client.history()).items;
      http.instead = (request) => request.url.path == phoneHistory ? ListsHttp.status(request, 500) : null;
      final web = (await client.history()).items;
      expect(web, hasLength(3));
      for (final (index, item) in official.indexed) {
        expect(item.ownerFace, '');
        expect(
          item,
          HistoryItem(
            aid: web[index].aid,
            bvid: web[index].bvid,
            cid: web[index].cid,
            title: web[index].title,
            cover: web[index].cover,
            ownerName: web[index].ownerName,
            ownerMid: web[index].ownerMid,
            progress: web[index].progress,
            duration: web[index].duration,
            viewAt: web[index].viewAt,
            device: web[index].device,
            part: web[index].part,
          ),
        );
      }
      expect(official[1].progress, -1);
      expect((official[2].cid, official[2].duration), (0, 0));
    });

    test('the part is its name, when it has one', () {
      Uint8List page(String? part) => ProtobufWriter.of({
        1: ProtobufWriter.of({
          1: ProtobufWriter.of({8: 2, 9: part}).data,
          9: 900,
        }).data,
      }).data;
      final named = PhoneHistory.read(page('第二集')).items.single;
      expect((named.part, named.bvid), ('第二集', avToBv(900)));
      expect(PhoneHistory.read(page(null)).items.single.part, isNull);
    });

    test('every device the app names draws as the website has it; an unknown one as any other', () {
      HistoryDeviceKind kind(int? type) => PhoneHistory.read(
        ProtobufWriter.of({
          1: ProtobufWriter.of({
            1: ProtobufWriter.of({11: 'BV1'}).data,
            9: 900,
            13: type == null ? null : ProtobufWriter.of({1: type}).data,
          }).data,
        }).data,
      ).items.single.deviceKind;
      expect(
        {
          for (final type in [1, 2, 3, 4, 5, 6, 7, 0, 99, null]) type: kind(type),
        },
        {
          1: HistoryDeviceKind.phone,
          2: HistoryDeviceKind.padOrTV,
          3: HistoryDeviceKind.pc,
          // The website's own number for a TV, 33, reads as this.
          4: HistoryDeviceKind.pc,
          5: HistoryDeviceKind.padOrTV,
          6: HistoryDeviceKind.padOrTV,
          7: HistoryDeviceKind.padOrTV,
          0: HistoryDeviceKind.padOrTV,
          99: HistoryDeviceKind.padOrTV,
          null: HistoryDeviceKind.padOrTV,
        },
      );
    });
  });

  group('收藏夹', () {
    final folders = [
      ListsHttp.folder(1000107, '默认收藏夹', count: 0, attr: 0),
      ListsHttp.folder(
        1000207,
        '私密的',
        count: 8,
        attr: 3,
        cover: 'http://i0.hdslb.com/c.jpg',
        videos: [ListsHttp.video(11), ListsHttp.video(12, invalid: true), ListsHttp.video(13)],
      ),
      ListsHttp.folder(1000307, '公开的', count: 1, videos: [ListsHttp.video(14)]),
    ];
    Map<String, Object?> answer({List<Object?>? list, bool more = false, int? count}) => {
      'count': count ?? (list ?? folders).length,
      'has_more': more,
      'list': list ?? folders,
    };
    const web = {
      'count': 1,
      'has_more': false,
      'list': [
        {'id': 5, 'title': '网页的', 'attr': 0, 'media_count': 1},
      ],
    };

    setUp(() => http.data[webFolders] = web);

    test("the account's own come in one call, marked as the website marks them, with their videos", () async {
      http.data[phoneFolders] = answer();
      final page = await client.createdFolders(mid: 7);
      expect(http.paths, [phoneFolders]);
      expect(page.folders, const [
        FavFolder(id: 1000107, title: '默认收藏夹', count: 0, isPrivate: false, contains: false, isDefault: true),
        FavFolder(id: 1000207, title: '私密的', count: 8, isPrivate: true, contains: false, isDefault: false),
        FavFolder(id: 1000307, title: '公开的', count: 1, isPrivate: false, contains: false, isDefault: false),
      ]);
      expect((page.count, page.hasMore), (3, false));
      expect(page.covers, {1000207: 'http://i0.hdslb.com/c.jpg'});
      expect(page.previews.keys, [1000107, 1000207, 1000307]);
      expect(page.previews[1000107], isEmpty);
      final [first, gone, _] = page.previews[1000207]!;
      expect(
        (first.aid, first.bvid, first.title, first.cover, first.duration, first.ownerMid, first.ownerName),
        (11, bvidOf(11), '收藏11', 'http://i2.hdslb.com/11.jpg', 61, 500, 'UP主'),
      );
      expect((first.invalid, gone.invalid), (false, true));
    });

    test('goes out as the older stack sends it, to the host the website is on, without cookies', () async {
      http.data[phoneFolders] = answer();
      await client.createdFolders(mid: 7);
      final request = http.asked.single;
      expect(request.url.host, 'api.bilibili.com');
      expect(request.url.queryParameters.keys.toSet(), {
        'access_key', 'actionKey', 'appkey', 'build', 'c_locale', 'device', 'disable_rcmd', 'mobi_app', 'platform', //
        's_locale', 'sign', 'statistics', 'teenagers_age', 'ts',
      });
      expect(request.url.queryParameters['teenagers_age'], '16');
      expect(request.headers.containsKey('Cookie'), isFalse);
      expect(request.headers['User-Agent'], isNot(contains('ktor')));
    });

    for (final (name, data) in [
      ('more folders than one page', answer(more: true)),
      ('fewer folders than it counts', answer(count: 4)),
      (
        'a folder without its id',
        answer(
          list: [
            ...folders,
            {'id': 10004, 'title': '坏的'},
          ],
        ),
      ),
      ('a folder that is none', answer(list: [...folders, '坏的'])),
      ('no folder at all', answer(list: const [])),
      ('an answer of another form', const ['坏的']),
    ]) {
      test('$name is left to the website', () async {
        http.data[phoneFolders] = data;
        expect((await client.createdFolders(mid: 7)).folders.single.title, '网页的');
        expect(http.paths, [phoneFolders, webFolders]);
        expect([for (final event in sink.events) event.msg], contains('phone call left to the website'));
      });
    }

    test('videos that are not as many as the folder would show, or unreadable, are left for the card to ask', () async {
      http.data[phoneFolders] = answer(
        list: [
          ListsHttp.folder(1, '没有预览', count: 2),
          ListsHttp.folder(2, '少了', count: 5, videos: [ListsHttp.video(1)]),
          ListsHttp.folder(3, '坏的', count: 1, videos: [ListsHttp.video(1)..['title'] = 3]),
          ListsHttp.folder(4, '有音频', count: 2, videos: [ListsHttp.video(1, otype: 12), ListsHttp.video(2)]),
        ],
      );
      final page = await client.createdFolders(mid: 7);
      expect(page.previews.keys, [4]);
      expect([for (final video in page.previews[4]!) video.aid], [2]);
    });

    test("another's folders and a later page are the website's alone", () async {
      http.data[phoneFolders] = answer();
      await client.createdFolders(mid: 8);
      await client.createdFolders(mid: 7, page: 2);
      expect(http.paths, [webFolders, webFolders]);
    });

    test('an Android token asks the website alone', () async {
      client = listsClient(http, identity: OfficialIdentity.android);
      await client.createdFolders(mid: 7);
      expect(http.paths, [webFolders]);
    });

    test('risk control: nothing follows its refusal, whatever data comes with it', () async {
      http.instead = (request) =>
          request.url.path == phoneFolders ? ListsHttp.json(request, {'v_voucher': 'MADE-UP'}, code: -352) : null;
      await expectLater(client.createdFolders(mid: 7), throwsA(const BiliError.riskControl(-352)));
      expect(http.paths, [phoneFolders]);
      await client.history().catchError((_) => const HistoryPage(items: [], next: null));
      expect(http.paths, [phoneFolders, webHistory], reason: "the app's other calls stop with it");
    });

    test('no id, title or cursor in a log line', () async {
      http
        ..data[phoneFolders] = answer()
        ..watched = [for (var i = 1; i <= 5; i++) Watched(900 + i, viewAt: 1760000000 - i)];
      await client.createdFolders(mid: 7);
      final page = await client.history();
      await client.history(after: page.next);
      final log = [for (final event in sink.events) '${event.msg} ${event.toJson()['f']}'].join('\n');
      expect(log, contains('phone call ok'));
      for (final secret in ['10002', '私密的', '视频', '收藏11', '176000000', '1759999', 'MADE-UP', avToBv(901)]) {
        expect(log, isNot(contains(secret)));
      }
    });
  });
}
