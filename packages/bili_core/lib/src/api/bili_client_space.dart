part of 'bili_client.dart';

const _spacePath = '/x/v2/space';
const _spaceArchivePath = '/x/v2/space/archive/cursor';
const _spaceSeasonPath = '/x/v2/space/season/videos';
const _spaceSeriesPath = '/x/v2/space/series';
const _spaceBangumiPath = '/x/v2/space/bangumi';
const _spacePageCount = 20;
const _spacePageSize = '$_spacePageCount';

const _iphoneSpaceStatistics = '{"appId":1,"platform":1,"version":"${IphoneLabels.version}"}';

/// What the iPhone app sends with a space beside its common fields and the screen.
const _iphoneSpaceQuery = {
  'channel': IphoneLabels.channel,
  'client_attr': '1',
  'fnval': '${IphoneLabels.fnval}',
  'fnver': '0',
  'force_host': '0',
  'fourk': '1',
  'player_net': '1',
  'qn': '116',
  'qn_policy': '0',
  'soft_fnval': '0',
  'statistics': _iphoneSpaceStatistics,
  'voice_balance': '1',
};

/// The same with a space's videos, whose page is a web container with an `fnval` of its own.
const _iphoneSpaceVideosQuery = {
  'channel': IphoneLabels.channel,
  'client_attr': '0',
  'fnval': '66512',
  'fnver': '0',
  'force_host': '0',
  'fourk': '1',
  'player_net': '1',
  'qn': '32',
  'qn_policy': '1',
  'statistics': _iphoneSpaceStatistics,
  'voice_balance': '1',
};

/// A space from the official app's API, signed and labelled as [BiliClient.officialIdentity]. It goes without the
/// account's cookies, as the app's own calls do; the relation to the uploader is the web card's (`uploaderCard`).
extension BiliClientSpace on BiliClient {
  Future<SpaceProfile> space({required int mid}) => _guestGet(_spacePath, _spaceFields(mid), SpaceProfile.fromJson);

  /// The account's own space, asked with the app token so its private folders, 追番 and extras come
  /// ([SpaceProfile.own]).
  Future<SpaceProfile> ownSpace({required int mid}) =>
      _officialGet(_spacePath, _spaceFields(mid), (json) => SpaceProfile.fromJson(json, own: true));

  Map<String, String> _spaceFields(int mid) => {
    'vmid': '$mid',
    if (officialIdentity == OfficialIdentity.iphone) ...{
      ..._iphoneSpaceQuery,
      'player_extra_content': phoneFacts.screen,
    },
  };

  /// Page [page] (from 1) of the account's own 追番.
  Future<SpaceBangumiPage> spaceBangumi({required int mid, required int page}) => _officialGet(_spaceBangumiPath, {
    'vmid': '$mid',
    'pn': '$page',
    'ps': _spacePageSize,
  }, (json) => SpaceBangumiPage.fromJson(json, page: page, pageSize: _spacePageCount));

  /// 投稿's videos by [order]; [next] is the last page's `SpaceVideoPage.next`.
  Future<SpaceVideoPage> spaceVideos({required int mid, required SpaceOrder order, String? next}) =>
      _guestGet(_spaceArchivePath, {
        'vmid': '$mid',
        'ps': _spacePageSize,
        'order': order.value,
        'sort': 'desc',
        'aid': ?next,
        if (officialIdentity == OfficialIdentity.iphone) ..._iphoneSpaceVideosQuery else 'qn': '80',
      }, SpaceVideoPage.fromArchive);

  /// A 合集 or 系列 chip's videos.
  Future<SpaceVideoPage> spaceChipVideos({required int mid, required SpaceChip chip, String? next}) async {
    final (path, list) = switch (chip) {
      SpaceChip(kind: SpaceChipKind.season, :final seasonId?) => (_spaceSeasonPath, {'season_id': '$seasonId'}),
      SpaceChip(kind: SpaceChipKind.series, :final seriesId?) => (_spaceSeriesPath, {'series_id': '$seriesId'}),
      _ => throw ArgumentError.value(chip.kind, 'chip', 'only a 合集 or 系列 chip with its id lists here'),
    };
    return _guestGet(path, {
      'vmid': '$mid',
      ...list,
      'ps': _spacePageSize,
      'qn': '32',
      'sort': 'desc',
      'next': ?next,
    }, SpaceVideoPage.fromArchive);
  }

  /// Anyone's space is asked without the token, even while one is held.
  Future<T> _guestGet<T>(String path, Map<String, String> query, JsonDecode<T> decode) =>
      _officialGet(path, query, decode, account: false);
}
