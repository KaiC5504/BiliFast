import 'package:bili_core/api.dart';
import 'package:bilifast/search/search_api.dart';
import 'package:bilifast/search/search_filters.dart';
import 'package:flutter_test/flutter_test.dart';

const _empty = SearchPage<SearchVideo>(items: [], page: 1, pages: 1);
const _word = SearchDefaultWord(keyword: '默认', showName: '默认 ·1小时前更新');

/// Answers like [BiliClient]'s search calls, recording what each was asked.
class RecordingCalls {
  final asked = <String>[];
  ({SearchOrder order, SearchDuration duration, DateTime? from, DateTime? to})? videoQuery;

  SearchCalls get calls => SearchCalls(
    defaultWord: () async {
      asked.add('defaultWord');
      return _word;
    },
    homeWords: () {
      asked.add('homeWords');
      return (
        hot: Future.value(const [HotWord(keyword: '热', showName: '热')]),
        discovery: Future.value(const [DiscoveryWord(keyword: '发现', showName: '发现')]),
      );
    },
    discovery: () async {
      asked.add('discovery');
      return const [DiscoveryWord(keyword: '发现', showName: '发现')];
    },
    suggestions: (term) async {
      asked.add('suggestions $term');
      return const [];
    },
    all: ({required keyword, page = 1, after, fromTrackId}) async {
      asked.add(['all', keyword, page, ?after, ?fromTrackId].join(' '));
      return _empty;
    },
    videos:
        ({
          required keyword,
          page = 1,
          order = SearchOrder.totalrank,
          duration = SearchDuration.any,
          publishedFrom,
          publishedTo,
        }) async {
          asked.add('videos $keyword $page');
          videoQuery = (order: order, duration: duration, from: publishedFrom, to: publishedTo);
          return _empty;
        },
    users: ({required keyword, page = 1}) async {
      asked.add('users $keyword $page');
      return const SearchPage(items: [], page: 1, pages: 1);
    },
  );
}

void main() {
  final now = DateTime.utc(2026, 10, 21, 8, 30);
  late RecordingCalls client;
  late ClientSearchApi api;

  setUp(() {
    client = RecordingCalls();
    api = ClientSearchApi.calls(client.calls);
  });

  test('综合 without 筛选 asks the mixed search', () async {
    await api.videos('猫', page: 1, filters: const SearchFilters(), asOf: now, fromTrackId: 'word');
    await api.videos('猫', page: 2, filters: const SearchFilters(), asOf: now, after: 'mark', fromTrackId: 'word');
    expect(client.asked, ['all 猫 1 word', 'all 猫 2 mark word']);
  });

  test('综合 with 筛选 asks the video search with its order and length, and no dates for 不限', () async {
    await api.videos(
      '猫',
      page: 1,
      filters: const SearchFilters(order: FilterOrder.danmaku, length: FilterLength.from10to30),
      asOf: now,
    );
    expect(client.asked, ['videos 猫 1']);
    expect(client.videoQuery, (order: SearchOrder.dm, duration: SearchDuration.from10to30, from: null, to: null));
  });

  test('60-120 and 120+ both ask for over 60 minutes', () async {
    for (final length in [FilterLength.from60to120, FilterLength.over120]) {
      await api.videos(
        '猫',
        page: 1,
        filters: SearchFilters(length: length),
        asOf: now,
      );
      expect(client.videoQuery?.duration, SearchDuration.over60);
    }
  });

  test('发布时间 asks from that long before the moment given until it', () async {
    for (final (published, back) in [
      (FilterPublished.day, const Duration(days: 1)),
      (FilterPublished.week, const Duration(days: 7)),
      (FilterPublished.halfYear, const Duration(days: 182)),
    ]) {
      await api.videos(
        '猫',
        page: 3,
        filters: SearchFilters(published: published),
        asOf: now,
      );
      expect(client.videoQuery, (
        order: SearchOrder.totalrank,
        duration: SearchDuration.any,
        from: now.subtract(back),
        to: now,
      ));
    }
    expect(client.asked, List.filled(3, 'videos 猫 3'));
  });

  test('a later page given the same moment asks the same window, whatever the clock says', () async {
    const week = SearchFilters(published: FilterPublished.week);
    await api.videos('猫', page: 1, filters: week, asOf: now);
    final first = client.videoQuery;
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await api.videos('猫', page: 2, filters: week, asOf: now);
    expect(client.videoQuery, first);
    expect(client.videoQuery?.to, now);
  });

  test('the other calls go straight through', () async {
    expect(await api.defaultWord(), _word);
    final words = api.homeWords();
    expect([await words.hot, await words.discovery], everyElement(hasLength(1)));
    expect(await api.discovery(), hasLength(1));
    await api.suggestions('猫');
    await api.users('猫', page: 4);
    expect(client.asked, ['defaultWord', 'homeWords', 'discovery', 'suggestions 猫', 'users 猫 4']);
  });

  test('a call that throws before its request still fails as a future', () async {
    final throwing = ClientSearchApi.calls(
      SearchCalls(
        defaultWord: () => throw UnimplementedError(),
        homeWords: () => throw UnimplementedError(),
        discovery: () => throw UnimplementedError(),
        suggestions: (_) => throw UnimplementedError(),
        all: ({required keyword, page = 1, after, fromTrackId}) => throw UnimplementedError(),
        videos: ({
          required keyword,
          page = 1,
          order = SearchOrder.totalrank,
          duration = SearchDuration.any,
          publishedFrom,
          publishedTo,
        }) => throw UnimplementedError(),
        users: ({required keyword, page = 1}) => throw UnimplementedError(),
      ),
    );
    final Future<Object?> answer = throwing.suggestions('猫');
    await expectLater(answer, throwsUnimplementedError);
    await expectLater(
      throwing.videos('猫', page: 1, filters: const SearchFilters(), asOf: now),
      throwsUnimplementedError,
    );
  });
}
