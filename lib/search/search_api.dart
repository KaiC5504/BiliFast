import 'package:bili_core/api.dart';
import 'package:flutter/foundation.dart';

import 'search_filters.dart';

/// 搜索's calls. Following and 稍后再看 go through `PageApi`, as on the video page.
abstract interface class SearchApi {
  Future<SearchDefaultWord?> defaultWord();

  /// 热搜 and 搜索发现 as 搜索 opens, each failing on its own.
  HomeWords homeWords();

  /// 搜索发现's next words, for 换一换.
  Future<List<DiscoveryWord>> discovery();

  Future<List<SearchSuggestion>> suggestions(String term);

  /// 综合: the mixed search with default [filters], the video search otherwise. 发布时间's window ends at [asOf], which
  /// the caller keeps the same for every page of one search and 筛选, so a later page doesn't ask a shifted window.
  /// [after] is the last page's [SearchPage.next], and [fromTrackId] the grey word's own when that is what is searched.
  /// [page] is the website's number, also while [after] is given.
  Future<SearchPage<SearchVideo>> videos(
    String keyword, {
    required int page,
    required SearchFilters filters,
    required DateTime asOf,
    String? after,
    String? fromTrackId,
  });

  Future<SearchPage<SearchUser>> users(String keyword, {required int page});
}

typedef HomeWords = ({Future<List<HotWord>> hot, Future<List<DiscoveryWord>> discovery});

typedef MixedSearchCall = Future<SearchPage<SearchVideo>> Function({
  required String keyword,
  int page,
  String? after,
  String? fromTrackId,
});

typedef VideoSearchCall = Future<SearchPage<SearchVideo>> Function({
  required String keyword,
  int page,
  SearchOrder order,
  SearchDuration duration,
  DateTime? publishedFrom,
  DateTime? publishedTo,
});

/// [BiliClient]'s search calls as they are, so tests can answer them in its place.
@visibleForTesting
final class SearchCalls {
  const SearchCalls({
    required this.defaultWord,
    required this.homeWords,
    required this.discovery,
    required this.suggestions,
    required this.all,
    required this.videos,
    required this.users,
  });

  SearchCalls.of(BiliClient client)
    : defaultWord = client.searchDefaultWord,
      homeWords = client.searchHomeWords,
      discovery = client.discoveryWords,
      suggestions = client.searchSuggestions,
      all = client.searchAll,
      videos = client.searchVideos,
      users = client.searchUsers;

  final Future<SearchDefaultWord?> Function() defaultWord;
  final HomeWords Function() homeWords;
  final Future<List<DiscoveryWord>> Function() discovery;
  final Future<List<SearchSuggestion>> Function(String term) suggestions;
  final MixedSearchCall all;
  final VideoSearchCall videos;
  final Future<SearchPage<SearchUser>> Function({required String keyword, int page}) users;
}

class ClientSearchApi implements SearchApi {
  ClientSearchApi(BiliClient client) : this.calls(SearchCalls.of(client));

  @visibleForTesting
  ClientSearchApi.calls(this._calls);

  final SearchCalls _calls;

  // Every other call is async, so one that throws before its request still fails as a future.

  @override
  Future<SearchDefaultWord?> defaultWord() async => _calls.defaultWord();

  @override
  HomeWords homeWords() => _calls.homeWords();

  @override
  Future<List<DiscoveryWord>> discovery() async => _calls.discovery();

  @override
  Future<List<SearchSuggestion>> suggestions(String term) async => _calls.suggestions(term);

  @override
  Future<SearchPage<SearchVideo>> videos(
    String keyword, {
    required int page,
    required SearchFilters filters,
    required DateTime asOf,
    String? after,
    String? fromTrackId,
  }) async {
    if (filters.isDefault) {
      return _calls.all(keyword: keyword, page: page, after: after, fromTrackId: fromTrackId);
    }
    final within = filters.published.within;
    return _calls.videos(
      keyword: keyword,
      page: page,
      order: filters.order.order,
      duration: filters.length.duration,
      publishedFrom: within == null ? null : asOf.subtract(within),
      publishedTo: within == null ? null : asOf,
    );
  }

  @override
  Future<SearchPage<SearchUser>> users(String keyword, {required int page}) async =>
      _calls.users(keyword: keyword, page: page);
}
