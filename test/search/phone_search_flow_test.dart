import 'dart:async';
import 'dart:typed_data';

import 'package:bili_core/api.dart' hide SearchPage;
import 'package:bili_core/devlog.dart';
import 'package:bilifast/account/keychain_store.dart';
import 'package:bilifast/app/app_environment.dart';
import 'package:bilifast/app/app_scope.dart';
import 'package:bilifast/home/recent_store.dart';
import 'package:bilifast/playback/playback_controller.dart';
import 'package:bilifast/search/search_api.dart';
import 'package:bilifast/search/search_filters.dart';
import 'package:bilifast/search/search_history_store.dart';
import 'package:bilifast/search/search_model.dart';
import 'package:bilifast/search/search_page.dart';
import 'package:bilifast/video/video_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../packages/bili_core/test/api/fake_http.dart';
import '../../packages/bili_core/test/api/phone_search_answer.dart';
import '../app/fake_keychain.dart';
import '../playback/fakes.dart';

typedef _A = PhoneSearchAnswer;

const _all = '/x/web-interface/wbi/search/all/v2';
const _type = '/x/web-interface/wbi/search/type';
const _word = SearchDefaultWord(keyword: '默认词', showName: '默认词 ·2小时前更新', trackId: 'WORD-TRACK');

/// 搜索 over the real client, as the iPhone app or not, with every request it sends listed.
void main() {
  late FakeHTTP http;

  /// What each `SearchAll` in turn answers; a 404 once they run out.
  late List<(int, Uint8List)> answers;

  setUp(() {
    answers = [];
    http = FakeHTTP()
      ..routes[_all] = (200, _A.webVideos([102, 201], page: 2))
      ..routes[_type] = (200, '{"code":0,"data":{"page":1,"numPages":3,"result":[]}}');
    http.answer = (request) {
      if (request.url.path == _A.searchPath) {
        http.dataRoutes[_A.searchPath] = answers.isEmpty ? (404, Uint8List(0)) : answers.removeAt(0);
      }
      return null;
    };
  });

  SearchModel open({OfficialIdentity identity = OfficialIdentity.iphone}) => SearchModel(
    api: ClientSearchApi(_A.client(http, identity: identity)),
    history: SearchHistoryStore.memory(logger: Logger(session: 'test')),
    placeholder: _word,
    searchGap: Duration.zero,
    logger: Logger(session: 'test'),
  );

  Future<void> search(SearchModel model, {String word = '测试', bool grey = false}) async {
    model.search(word, grey: grey);
    await pumpEventQueue();
  }

  List<int> aids(SearchModel model) => [for (final video in model.videos.items) video.aid];
  List<String?> tracks(SearchModel model) => [
    for (final video in model.videos.items) PlaySource.searchResult(video).trackId,
  ];

  /// The mark each `SearchAll` handed back, '' for a first page.
  List<String> marks() => [for (final request in http.requestsTo(_A.searchPath)) _A.sent(request).message(10)!.text(2)];
  Map<String, String> lastQuery() => http.query(http.requests.last);

  test('page after page by the iPhone app, each row with the track of the page it came in, to the last mark', () async {
    answers = [
      _A.framed(_A.page([_A.video(101), _A.other(25), _A.video(102)], next: 'MARK-1')),
      _A.framed(_A.page([_A.video(102, track: 'TRACK-B'), _A.video(103, track: 'TRACK-B')], next: 'MARK-2')),
      _A.framed(_A.page([_A.video(104, track: 'TRACK-C')], track: 'TRACK-C')),
    ];
    final model = open();
    await search(model);
    expect(aids(model), [101, 102]);
    await model.loadMore();
    await model.loadMore();
    expect(aids(model), [101, 102, 103, 104]);
    expect(tracks(model), ['TRACK-A', 'TRACK-A', 'TRACK-B', 'TRACK-C']);
    expect(model.videos.exhausted, isTrue);
    await model.loadMore();
    expect(_A.asked(http), ['SEARCH', 'SEARCH', 'SEARCH'], reason: 'neither the website nor its cookies');
    expect(marks(), ['', 'MARK-1', 'MARK-2']);
  });

  test("a failed page 2 is the website's, without the rows already shown, and so is the rest of the search", () async {
    answers = [
      _A.framed(_A.page([_A.video(101), _A.video(102)], next: 'MARK-1')),
      (500, Uint8List(0)),
    ];
    final model = open();
    await search(model);
    await model.loadMore();
    expect(aids(model), [101, 102, 201]);
    expect(tracks(model), ['TRACK-A', 'TRACK-A', null]);
    expect(_A.asked(http), ['SEARCH', 'SEARCH', 'cookies', 'all']);
    expect(lastQuery()['page'], '1', reason: 'two rows shown are not past the first page of twenty');

    http.routes[_all] = (200, _A.webVideos([202], page: 2, pages: 2));
    await model.loadMore();
    expect(aids(model), [101, 102, 201, 202]);
    expect(_A.asked(http), ['SEARCH', 'SEARCH', 'cookies', 'all', 'all']);
    expect(lastQuery()['page'], '2');
    expect(model.videos.exhausted, isTrue);

    answers = [
      _A.framed(_A.page([_A.video(101)])),
    ];
    await search(model, word: '另一个');
    expect(_A.asked(http).last, 'SEARCH', reason: 'the next search starts with the iPhone app again');
  });

  for (final (results, failing) in [(200, 3), (80, 5)]) {
    test('of $results results none is lost when the iPhone app fails at page $failing', () async {
      final all = [for (var i = 0; i < results; i++) 1001 + i];
      List<int> part(int page, int size) => all.skip((page - 1) * size).take(size).toList();
      answers = [
        for (var page = 1; page < failing; page++)
          _A.framed(_A.page([for (final aid in part(page, 14)) _A.video(aid)], next: 'MARK-$page')),
        (500, Uint8List(0)),
      ];
      final answer = http.answer!;
      http.answer = (request) {
        if (request.url.path == _all) {
          final page = int.parse(http.query(request)['page']!);
          http.routes[_all] = (200, _A.webVideos(part(page, 20), page: page, pages: results ~/ 20));
        }
        return answer(request);
      };
      final model = open();
      await search(model);
      for (var load = 0; load < 20 && !model.videos.exhausted; load++) {
        await model.loadMore();
      }
      expect(aids(model), all);
      expect(_A.asked(http).where((call) => call == 'SEARCH'), hasLength(failing));
    });
  }

  test('a page both refuse is asked again from the same mark', () async {
    answers = [
      _A.framed(_A.page([_A.video(101)], next: 'MARK-1')),
      (500, Uint8List(0)),
      _A.framed(_A.page([_A.video(102)])),
    ];
    http.routes[_all] = (500, '');
    final model = open();
    await search(model);
    await model.loadMore();
    expect(aids(model), [101]);
    expect(model.videos.error, isNotNull);
    await model.retry();
    expect(aids(model), [101, 102]);
    expect(model.videos.exhausted, isTrue);
    expect(marks(), ['', 'MARK-1', 'MARK-1']);
  });

  test('a new word starts without the last search’s mark', () async {
    answers = [
      for (var i = 0; i < 2; i++) _A.framed(_A.page([_A.video(101)], next: 'MARK-1')),
    ];
    final model = open();
    await search(model);
    await search(model, word: '另一个');
    expect(marks(), ['', '']);
  });

  test("the grey word's track goes with its later pages, and with its first again once 筛选 is taken off", () async {
    answers = [
      for (var i = 0; i < 3; i++) _A.framed(_A.page([_A.video(101 + i)], next: 'MARK-$i')),
    ];
    final model = open();
    await search(model, word: '默认词', grey: true);
    await model.loadMore();
    model.setFilters(const SearchFilters(order: FilterOrder.newest));
    await pumpEventQueue();
    model.setFilters(const SearchFilters());
    await pumpEventQueue();
    expect(marks(), ['', 'MARK-0', '']);
    expect([
      for (final request in http.requestsTo(_A.searchPath))
        [for (final pair in _A.sent(request).messages(12)) pair.text(2)],
    ], everyElement(['WORD-TRACK']));
  });

  test('pages without a video are asked on, three a load, and a mark that stays the same ends the search', () async {
    answers = [
      for (final mark in ['MARK-1', 'MARK-2', 'MARK-3', 'MARK-3']) _A.framed(_A.page([_A.other(25)], next: mark)),
    ];
    final model = open();
    await search(model);
    expect(model.videos.stalled, isTrue);
    expect(marks(), ['', 'MARK-1', 'MARK-2']);
    await model.loadMore();
    expect(model.videos.exhausted, isTrue);
    await model.loadMore();
    expect(marks(), ['', 'MARK-1', 'MARK-2', 'MARK-3']);
    expect(_A.asked(http).toSet(), {'SEARCH'});
  });

  test("筛选 and 用户 are the website's, after its cookies; 筛选 taken off asks the iPhone app's first page", () async {
    answers = [
      for (var i = 0; i < 2; i++) _A.framed(_A.page([_A.video(101)], next: 'MARK-1')),
    ];
    final model = open();
    await search(model);
    model.setFilters(const SearchFilters(order: FilterOrder.newest));
    await pumpEventQueue();
    expect(_A.asked(http), ['SEARCH', 'cookies', 'type']);
    expect((lastQuery()['search_type'], lastQuery()['order']), ('video', 'pubdate'));
    model.selectTab(SearchTab.users);
    await pumpEventQueue();
    expect(lastQuery()['search_type'], 'bili_user');
    model
      ..selectTab(SearchTab.all)
      ..setFilters(const SearchFilters());
    await pumpEventQueue();
    expect(_A.asked(http), ['SEARCH', 'cookies', 'type', 'type', 'SEARCH']);
    expect(marks(), ['', '']);
  });

  test('with an Android token it is the website alone', () async {
    final model = open(identity: OfficialIdentity.android);
    await search(model, word: '默认词', grey: true);
    http.routes[_all] = (200, _A.webVideos([202], page: 2));
    await model.loadMore();
    expect(_A.asked(http), ['cookies', 'all', 'all']);
    expect(tracks(model), everyElement(isNull));
  });

  test("risk control's refusal is shown and nothing is asked in its place, on the first page and on a later", () async {
    for (final later in [false, true]) {
      http.requests.clear();
      answers = [
        if (later) _A.framed(_A.page([_A.video(101)], next: 'MARK-1')),
        (412, Uint8List(0)),
      ];
      final model = open();
      await search(model);
      if (later) await model.loadMore();
      expect(model.videos.error, contains('风控'));
      expect(aids(model), later ? [101] : isEmpty);
      expect(_A.asked(http), [if (later) 'SEARCH', 'SEARCH']);
    }
  });

  test('opening 搜索 asks for 热搜 and 搜索发现 once, and 换一换 for 搜索发现 alone', () async {
    http
      ..routes[_A.squarePath] = (200, _A.square())
      ..routes['/x/v2/search/recommend'] = (200, '{"code":0,"data":{"list":[{"keyword":"发现二"}]}}');
    final model = open();
    await model.loadHome();
    expect((model.hotWords.length, model.discovery.single.keyword), (2, '发现一'));
    expect(_A.asked(http), ['SQUARE']);
    expect(await model.refreshDiscovery(), isTrue);
    expect(model.discovery.single.keyword, '发现二');
    expect(_A.asked(http), ['SQUARE', 'discovery']);
  });

  testWidgets("the grey word's track goes with a search of it alone, and a result opens with its answer's", (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(440, 956)
      ..devicePixelRatio = 1
      ..padding = const FakeViewPadding(top: 62, bottom: 34);
    addTearDown(tester.view.reset);
    answers = [
      for (var i = 0; i < 2; i++) _A.framed(_A.page([_A.video(101, track: 'TRACK-P')])),
    ];
    final logger = Logger(session: 'test');
    final playback = AppPlayback(() => Completer<PlaybackController>().future);
    addTearDown(playback.dispose);
    final services = AppServices(
      environment: await AppEnvironment.load(
        keychain: FakeKeychain(const StoredCookies(Canned.cookies)),
        http: Canned.http(),
        logger: logger,
      ),
      playback: playback,
      recents: await RecentStore.load(null, logger: logger),
      searchApi: ClientSearchApi(_A.client(http)),
      searchHistory: SearchHistoryStore.memory(),
    );
    final opened = <VideoRoute>[];
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => AppScope(services: services, child: child!),
        home: SearchPage(placeholder: _word, openVideo: (context, route) => opened.add(route)),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    /// The pairs of field 12, by key.
    Map<String, String> from() => {
      for (final pair in _A.sent(http.requestsTo(_A.searchPath).last).messages(12)) pair.text(1): pair.text(2),
    };

    await settle();
    await tester.tap(find.byKey(const ValueKey('search-submit')));
    await settle();
    expect(from(), {'from_trackid': 'WORD-TRACK'});
    expect(_A.sent(http.requestsTo(_A.searchPath).last).text(1), '默认词');
    await tester.tap(find.byKey(ValueKey('search-video-${avToBv(101)}')));
    expect(opened.single.source.trackId, 'TRACK-P');
    expect((opened.single.source.from, opened.single.source.fromSpmid), ('3', PlaySource.search.fromSpmid));

    await tester.enterText(find.byKey(const ValueKey('search-field')), '默认词');
    await tester.tap(find.byKey(const ValueKey('search-submit')));
    await settle();
    expect(http.requestsTo(_A.searchPath), hasLength(2));
    expect(from(), isEmpty);
  });
}
