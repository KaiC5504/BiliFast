part of 'bili_client.dart';

const _squarePath = '/x/v2/search/square';

/// 搜索, as the iPhone app asks for it.
extension BiliClientPhoneSearch on BiliClient {
  Future<SearchPage<SearchVideo>> _phoneSearchAll({
    required String keyword,
    required int page,
    String? after,
    String? fromTrackId,
  }) => _phoneCall(
    PhoneSearch.method,
    PhoneSearch.request(
      keyword: keyword,
      phone: phoneFacts,
      offset: now().toLocal().timeZoneOffset,
      after: after,
      fromTrackId: fromTrackId,
    ),
    (answer) => PhoneSearch.read(answer, page: page, after: after),
  );

  Future<SearchDefaultWord> _phoneDefaultWord() =>
      _phoneCall(PhoneDefaultWord.method, PhoneDefaultWord.message(), PhoneDefaultWord.read);

  /// 热搜 and 搜索发现 in one answer, a list of groups named by `type`; a group that is missing is left empty.
  Future<({List<HotWord> hot, List<DiscoveryWord> discovery})> _phoneSquare() => _phoneRest(
    () => _officialGet(
      _squarePath,
      const {'from': '0', 'show': '0', 'limit': '$_hotWordCount', 'query': '', 'avid': '', 'teenagers_age': '16'},
      (json) {
        if (json is! List) throw const DecodeError('not a list of groups');
        final groups = lossy(json, JsonObject.from);
        List<T> words<T>(String type, T Function(Object? json) decode) =>
            groups
                .where((group) => group.text('type') == type)
                .firstOrNull
                ?.nested('data')
                ?.lossyList('list', decode) ??
            const [];
        final hot = words('trending', HotWord.fromJson);
        final discovery = words('recommend', DiscoveryWord.fromJson);
        if (hot.isEmpty && discovery.isEmpty) throw const DecodeError('no words');
        return (hot: hot.take(_hotWordCount).toList(), discovery: discovery);
      },
    ),
  );
}
