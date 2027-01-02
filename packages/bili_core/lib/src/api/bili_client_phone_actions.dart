part of 'bili_client.dart';

/// `statistics` as the iPhone app's comment calls write it, without the watch reports' `abtest`.
const _commentStatistics = '{"appId":1,"platform":1,"version":"${IphoneLabels.version}"}';

/// What a tap on the video page does, as the iPhone app does it: 关注, 收藏 and a comment's 点赞.
extension BiliClientPhoneActions on BiliClient {
  /// The id an opened video page names in every 关注 made on it.
  static String newPageId() => _newActionId();

  /// The id an opened comment list names in every 点赞 made in it: a UUID in small letters.
  static String newCommentListId() => _newChatDeviceId().toLowerCase();

  Future<void> _phoneFollow({
    required int mid,
    required bool on,
    required int cid,
    required PlaySource source,
    required String pageId,
  }) async {
    final message = PhoneRelation.message(mid: mid, on: on, cid: cid, source: source, pageId: pageId);
    try {
      await _phoneCall<void>(PhoneRelation.method, message, (_) {});
    } on PhoneCallRefused catch (answer) {
      // The status alone says it was done: the empty answer may come without its frame.
      if (answer.status != 0) rethrow;
    }
  }

  Future<void> _phoneFavourite({required int aid, required List<int> folders, required PlaySource source}) =>
      _phoneRest(
        () => _officialPostVoid('/x/v3/fav/resource/batch-deal', {
          'resources': '$aid:2',
          'add_media_ids': folders.join(','),
          'action_id': _newActionId(),
          'extra': jsonEncode({'spmid': source.spmid, 'from_spmid': source.fromSpmid}),
          'teenagers_age': '16',
        }, host: BiliClient.api),
      );

  Future<void> _phoneUnfavourite({required int aid, required PlaySource source}) => _phoneRest(
    () => _officialPostVoid('/x/v3/fav/resource/unfav-all', {
      'rid': '$aid',
      'type': '2',
      'action_id': _newActionId(),
      'spmid': source.spmid,
      'from_spmid': source.fromSpmid,
      'teenagers_age': '16',
    }, host: BiliClient.api),
  );

  Future<void> _phoneLikeComment({
    required int aid,
    required int rpid,
    required bool on,
    required PlaySource source,
    required String listId,
  }) => _phoneRest(
    () => _officialPostVoid(
      _commentLikePath,
      {
        ..._reaction(aid, rpid, on, 1),
        'scene': 'detail',
        'spmid': source.spmid,
        'from_spmid': source.fromSpmid,
        'track_id': source.trackId ?? '',
        'channel': IphoneLabels.channel,
        'container_uuid': listId,
        'scm_action_id': _newActionId(),
        'statistics': _commentStatistics,
      },
      host: BiliClient.api,
      headers: const {'Accept': 'application/json'},
    ),
  );
}
