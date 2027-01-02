part of 'bili_client.dart';

/// A tap's or a report's id as the iPhone app makes it: 8 upper-case hex digits, new for each call.
String _newActionId() =>
    [for (var i = 0; i < 8; i++) BiliClient._random.nextInt(16).toRadixString(16)].join().toUpperCase();

/// What the iPhone app's 点赞 and 投币 say of the play they were given in.
Map<String, String> _iphoneActionFields(PlaySource source) => {
  'from': source.from,
  'from_spmid': source.fromSpmid,
  'spmid': source.spmid,
  'track_id': source.trackId ?? '',
  'action_id': _newActionId(),
  'source': 'view_vvoucher',
  'goto': '',
};

/// The video page's 点赞, 投币 and 不喜欢 on the official app's calls, which carry the app token.
extension BiliClientActionsOfficial on BiliClient {
  bool get _iphoneToken => appToken?.identity == OfficialIdentity.iphone;

  /// [source] is the play the 点赞 was given in, which only the iPhone identity names.
  Future<void> officialLike({required int aid, required bool on, required PlaySource source}) =>
      _officialPostVoid(_likePath, {
        'aid': '$aid',
        'like': on ? '0' : '1',
        if (_iphoneToken) ...{
          ..._iphoneActionFields(source),
          'channel': IphoneLabels.channel,
          'ogv_type': '0',
          'token': '',
        },
      });

  /// [source] is the play the 投币 was given in, which only the iPhone identity names.
  Future<void> officialCoin({
    required int aid,
    required int multiply,
    required bool alsoLike,
    required PlaySource source,
  }) => _officialPostVoid('/x/v2/view/coin/add', {
    'aid': '$aid',
    'multiply': '$multiply',
    'select_like': alsoLike ? '1' : '0',
    if (_iphoneToken) ...{..._iphoneActionFields(source), 'avtype': '1', 'teenagers_age': '16'},
  });

  /// `on: true` dislikes the video, `on: false` takes it back.
  Future<void> officialDislike({required int aid, required bool on}) =>
      _officialPostVoid('/x/v2/view/dislike', {'aid': '$aid', 'dislike': on ? '0' : '1'});
}
