part of 'bili_client.dart';

/// Opening a video as the iPhone app does (docs/reference/official-iphone-calls.md, "Opening a video").
extension BiliClientPhoneVideo on BiliClient {
  /// `View/View`, for one of [aid] or [bvid].
  Future<PhoneVideoPage> phoneVideoPage({int? aid, String? bvid, required PlaySource source}) =>
      throw UnimplementedError();

  /// `PlayViewUnite`. Its streams don't say where their init segment and index are ([DashStream.located]).
  Future<PlayURLInfo> phonePlayURL({
    required int aid,
    required int cid,
    required int quality,
    required PlaySource source,
  }) async {
    final message = PhonePlayUrl.request(aid: aid, cid: cid, quality: quality, source: source, phone: phoneFacts);
    return PhonePlayUrl.read(await _phoneCall(PhonePlayUrl.method, message));
  }

  /// `DmSegMobile`: the same message as the website's segment.
  Future<Uint8List> phoneDanmakuSegmentData({
    required int aid,
    required int cid,
    required int index,
    required PlaySource source,
  }) => _phoneCall(
    PhoneDanmakuCall.method,
    PhoneDanmakuCall.message(aid: aid, cid: cid, index: index, spmid: source.spmid),
  );

  /// `PlayerOnline`.
  Future<String> phoneOnlineCount({required int aid, required int cid}) async =>
      PhoneOnlineCall.count(await _phoneCall(PhoneOnlineCall.method, PhoneOnlineCall.message(aid: aid, cid: cid)));
}
