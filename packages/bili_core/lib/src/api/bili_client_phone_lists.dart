part of 'bili_client.dart';

/// 历史记录 and the account's own 收藏夹, as the iPhone app asks for them.
extension BiliClientPhoneLists on BiliClient {
  /// `CursorV2`, its videos alone.
  Future<HistoryPage> _phoneHistory(HistoryCursor? after) =>
      _phoneCall(PhoneHistory.method, PhoneHistory.request(phone: phoneFacts, after: after), PhoneHistory.read);

  /// `my_fav`: every folder of the account's, each with its first three videos. Read once the answer is known to be no
  /// refusal, whose own `data` is of another form.
  Future<FavFolderListPage> _phoneFolders() => _phoneRest(
    () async => PhoneFolders.read(
      await _officialGet<Object>(
        PhoneFolders.path,
        const {'teenagers_age': '16'},
        (json) => json!,
        host: BiliClient.api,
      ),
    ),
  );
}
