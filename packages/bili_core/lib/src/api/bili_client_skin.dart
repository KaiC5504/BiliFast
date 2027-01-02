part of 'bili_client.dart';

const _skinPath = '/x/resource/show/skin';

/// The equipped 装扮 and 加载动画, the official app's own call (no web call reads them), with the app token.
extension BiliClientSkin on BiliClient {
  /// Nothing worn when nothing is equipped, an answer whose `data` is null included (`_officialGet` would throw on
  /// that). An answer of a shape [SkinWorn.fromJson] doesn't know throws [BiliError.decoding].
  Future<SkinWorn> skin() async {
    // The official app asks with 0 unless it is showing a free colour theme; the equipped package is what's wanted.
    const fields = {'is_free_theme': '0'};
    return _succeeded(await _officialCall(_skinPath, fields, _officialToken(true), SkinWorn.fromJson)) ??
        const SkinWorn();
  }
}
