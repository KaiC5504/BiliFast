part of 'bili_client.dart';

/// PiliPlus's `rcmdVideoListApp` query, less what changes per page, asked as the Android phone app with the APK's
/// inline fields: only that gets the big inline card (`inline_av_v2`), and with the inline fields no ad card comes.
const _officialFeedQuery = {
  'auto_refresh_state': '1',
  'autoplay_card': '11',
  'build': '8430300',
  'c_locale': 'zh_CN',
  'channel': 'master',
  'column': '2',
  'device': 'phone',
  'device_name': 'Pixel 9',
  'device_type': '0',
  'disable_rcmd': '0',
  'flush': '8',
  'fnval': '976',
  'fnver': '0',
  'force_host': '2',
  'fourk': '1',
  'guidance': '1',
  'https_url_req': '1',
  'inline_danmu': '2',
  'inline_sound': '1',
  'mobi_app': 'android',
  'network': 'wifi',
  'platform': 'android',
  'player_net': '1',
  'qn': '32',
  'recsys_mode': '0',
  's_locale': 'zh_CN',
  'splash_id': '',
  'statistics': '{"appId":1,"platform":3,"version":"8.43.0","abtest":""}',
  'voice_balance': '0',
};

/// PiliPlus's own query (38), the iPad's, which shows no big inline card. The server sends that card only to the
/// Android phone app.
const _officialPadFeedQuery = {
  'build': '8430300',
  'c_locale': 'zh_CN',
  'channel': 'master',
  'column': '2',
  'device': 'phone',
  'device_name': 'android',
  'device_type': '0',
  'disable_rcmd': '0',
  'flush': '8',
  'fnval': '976',
  'fnver': '0',
  'force_host': '2',
  'fourk': '1',
  'guidance': '1',
  'https_url_req': '1',
  'mobi_app': 'android_i',
  'network': 'wifi',
  'platform': 'android',
  'player_net': '1',
  'qn': '32',
  'recsys_mode': '0',
  's_locale': 'zh_CN',
  'splash_id': '',
  'statistics': '{"appId":1,"platform":3,"version":"8.43.0","abtest":""}',
  'voice_balance': '0',
};

/// What the iPhone app 9.23.1 sends beside its common fields, less what follows the page, the phone or the viewer
/// (docs/reference/official-iphone-calls.md).
const _iphoneFeedQuery = {
  'auto_refresh_state': '1',
  'autoplay_card': '11',
  'channel': IphoneLabels.channel,
  'client_attr': '1',
  'column': '2',
  'device_form': 'phone',
  'fnval': '${IphoneLabels.fnval}',
  'fnver': '0',
  'force_host': '0',
  'fourk': '1',
  'guidance': '0',
  'https_url_req': '0',
  'inline_danmu': '2',
  'inline_sound': '1',
  'inline_sound_cold_state': '2',
  'network': 'wifi',
  'player_net': '1',
  'qn_policy': '0',
  'recsys_mode': '0',
  'soft_fnval': '0',
  'statistics': '{"appId":1,"platform":1,"version":"${IphoneLabels.version}"}',
  'video_mode': '1',
  'voice_balance': '1',
  'window_size_type': '1',
};

/// The big inline card's fields, which the iPad's request goes without, as the Android iPad query does. A guess: no
/// iPad's request under the iPhone identity has been read.
const _iphoneInlineFields = {'autoplay_card', 'inline_danmu', 'inline_sound', 'inline_sound_cold_state'};

/// What `qn` names while the viewer's 清晰度 is automatic.
const _iphoneAutoQuality = 80;

Map<String, String> _iphoneFeedFields({
  required int index,
  required bool pad,
  required int? firstIdx,
  required FeedFlush flush,
  required int? quality,
  required PhoneFacts phone,
}) => {
  for (final MapEntry(:key, :value) in _iphoneFeedQuery.entries)
    if (!pad || !_iphoneInlineFields.contains(key)) key: value,
  'device_name': phone.model,
  'player_extra_content': phone.screen,
  'idx': '${firstIdx ?? 0}',
  'pull': index == 0 ? '1' : '0',
  'flush': '${flush.code}',
  'open_event': flush == FeedFlush.cold ? 'cold' : '',
  'login_event': flush == FeedFlush.cold ? '2' : '0',
  'qn': '${quality ?? _iphoneAutoQuality}',
};

/// The fixed fingerprints and trace id are PiliPlus's placeholders, the same for everyone.
const _officialFeedHeaders = {
  'fp_local': '1111111111111111111111111111111111111111111111111111111111111111',
  'fp_remote': '1111111111111111111111111111111111111111111111111111111111111111',
  'session_id': '11111111',
  'env': 'prod',
  'app-key': 'android_hd',
  'User-Agent':
      'Mozilla/5.0 BiliDroid/2.0.1 (bbcallen@gmail.com) os/android model/android_hd mobi_app/android_hd '
      'build/2001100 channel/master innerVer/2001100 osVer/15 network/2',
  'x-bili-trace-id': '11111111111111111111111111111111:1111111111111111:0:0',
  'x-bili-aurora-eid': '',
  'x-bili-aurora-zone': '',
  'bili-http-engine': 'cronet',
};

/// Only playable video cards, the big inline one included: ads (`ad_av`, `ad_web_s`, any card [_isAd] names), live
/// rooms, 番剧, banners and the rest are dropped.
FeedCard? _officialFeedItem(Object? json, int position) {
  if (json is! Map<String, Object?>) return null;
  final object = JsonObject(json);
  final goto = object.text('card_goto') ?? object.text('goto');
  if (!const {'av', 'inline_av_v2'}.contains(goto) || _isAd(json, goto) || asInt(json['can_play']) != 1) {
    return null;
  }
  return attempt(() => FeedCard.fromOfficial(json, position: position));
}

/// An ad's `ad_info` names it (`is_ad`, a creative). A big card placed in an ad slot carries only the slot's fields
/// (`is_ad_loc`, as the banner does) and is an ordinary video, which the official app shows unlabelled on top; a small
/// card with any `ad_info` is still dropped.
bool _isAd(Map<String, Object?> json, String? goto) {
  final info = json['ad_info'];
  if (info == null) return false;
  if (goto != 'inline_av_v2' || info is! Map) return true;
  return info['is_ad'] == true || info['creative_id'] != null || info['creative_content'] != null;
}

/// Android lists a page's big card last; the iPhone app shows it first (recording 122), as its own feed lists it.
List<FeedCard> _bigFirst(List<FeedCard> cards) => [
  ...cards.where((card) => card.big != null),
  ...cards.where((card) => card.big == null),
];

/// Each page's cards by `card_goto` and `card_type`, in order: which the server makes big (the official app's full-width
/// inline card) and where, since the app only draws what the answer marks. Names only, never an id or a link.
List<String> _feedCardTypes(Object? json) {
  if (json is! Map<String, Object?>) return const [];
  final items = json['items'];
  if (items is! List) return const [];
  return [
    for (final item in items)
      if (item is Map<String, Object?>)
        '${item['card_goto'] ?? item['goto'] ?? '?'}/${item['card_type'] ?? '?'}'
            '${_adMark(item)}',
  ];
}

/// `/ad` for an ad, `/slot` for a card with only an ad slot's `ad_info`.
String _adMark(Map<String, Object?> item) {
  final info = item['ad_info'];
  if (info == null) return '';
  return info is Map && info['is_ad'] != true && info['creative_id'] == null && info['creative_content'] == null
      ? '/slot'
      : '/ad';
}

/// 推荐 from the official app's feed (`/x/v2/feed/index`), personalised by the app token. Only videos come back:
/// ads, live rooms, 番剧 and other cards are dropped.
extension BiliClientFeedOfficial on BiliClient {
  void _logFeedCardTypes(Object? json) =>
      _logger.info(LogCategory.api, 'feed card types', {'cards': _feedCardTypes(json).join(' ')});

  /// [index] counts the pages of one scroll from 0, and 0 is a pull to refresh. Without the app token it throws
  /// [BiliError.noAppToken] and sends nothing: the feed is generic without it. [pad] asks as the iPad does; a big
  /// card that comes anyway keeps the server's place.
  ///
  /// The iPhone identity asks as its app does, naming what the Android one never does: why it asks ([flush]),
  /// [firstIdx], the `idx` of the list's first card (null with none), and the viewer's own [quality] (null while
  /// automatic). Its answer keeps the server's order, the big card already first.
  Future<List<FeedCard>> officialFeed({
    required int index,
    required FeedFlush flush,
    bool pad = false,
    int? firstIdx,
    int? quality,
  }) async {
    const path = '/x/v2/feed/index';
    final token = _officialToken(true);
    final iphone = (token?.identity ?? officialIdentity) == OfficialIdentity.iphone;
    final fields = iphone
        ? _iphoneFeedFields(
            index: index,
            pad: pad,
            firstIdx: firstIdx,
            flush: flush,
            quality: quality,
            phone: phoneFacts,
          )
        : {...pad ? _officialPadFeedQuery : _officialFeedQuery, 'idx': '$index', 'pull': index == 0 ? 'true' : 'false'};
    final envelope = await _officialCall(path, fields, token, (json) {
      _logFeedCardTypes(json);
      var position = 0;
      final items = JsonObject.from(json).lenientList('items', (item) => _officialFeedItem(item, ++position));
      final cards = items.nonNulls.toList();
      return pad || iphone ? cards : _bigFirst(cards);
    }, headers: iphone ? const {} : _officialFeedHeaders);
    return _succeeded(envelope) ?? const [];
  }

  /// 不感兴趣 on a 推荐 card, or a 反馈, with [reason], one of those its [FeedCard.dislike] offers.
  Future<void> feedDislike(FeedCard card, FeedReason reason) => _feedDislikeCall('/x/feed/dislike', card, reason);

  /// Takes a [feedDislike] back, naming the reason it was sent with.
  Future<void> feedDislikeCancel(FeedCard card, FeedReason reason) =>
      _feedDislikeCall('/x/feed/dislike/cancel', card, reason);

  /// A GET, whose success carries no data: under the Android identity as PiliPlus sends it, with its `build` and
  /// `mobi_app`; under the iPhone's with that app's own fields, those the card names none of left out.
  Future<void> _feedDislikeCall(String path, FeedCard card, FeedReason reason) async {
    final token = _officialToken(true);
    final android = (token?.identity ?? officialIdentity) == OfficialIdentity.android;
    final FeedDislike(:goto, :id) = card.dislike!;
    final reasonField = switch (reason.kind) {
      FeedReasonKind.dislike => android ? 'reason_id' : 'reason_ids',
      FeedReasonKind.feedback => 'feedback_id',
    };
    _succeeded(
      await _officialCall(
        path,
        {
          'goto': goto,
          'id': '$id',
          reasonField: '${reason.id}',
          if (android) ...const {'build': '1', 'mobi_app': 'android'} else ...{
            'track_id': ?card.trackId,
            if (card.ownerMid != 0) 'mid': '${card.ownerMid}',
            'tag_id': ?card.tagId?.toString(),
            'rid': '0',
            'ip_id': ?card.ipId?.toString(),
            'action_id': _newActionId(),
            'from_spmid': PlaySource.recommendPage,
            'spmid': PlaySource.recommendPage,
            'teenagers_age': '16',
          },
        },
        token,
        (_) => null,
      ),
    );
  }
}
