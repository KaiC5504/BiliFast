import 'package:bili_core/api.dart';

/// 我的收藏's calls, the website's, but for an iPhone identity's own folders. 视频 has no web list, so it is the official
/// app's own on the same host (`/x/v3/fav/tab/fav`), sent with the cookies like the rest.
abstract interface class FavouritesApi {
  /// Page [page] (from 1) of [mid]'s folders, the default first, with their covers: all of the account's own, another's
  /// public ones. The account's own may bring each card's three covers too (`FavFolderListPage.previews`).
  Future<FavFolderListPage> folders({required int mid, int page = 1});

  /// Page [page] (from 1) of a folder's videos; a card's covers ask for 3.
  Future<FavFolderPage> folderVideos({required int folderId, required int page, int pageSize = 20});

  /// Takes the video [aid] out of the folder [folderId].
  Future<void> removeFromFolder({required int folderId, required int aid});

  /// 视频's tab id, null when the answer has none.
  Future<int?> videosTab();

  /// A page of 视频; [after] is the last page's `FavTabPage.next`.
  Future<FavTabPage> allVideos({required int tabId, FavTabCursor? after});

  /// Takes the video [aid] out of every folder.
  Future<void> removeEverywhere({required int aid});

  /// 创建 (100); [cover] is an address [uploadCover] gave.
  Future<FavFolder> createFolder({
    required String title,
    required String intro,
    required bool isPrivate,
    String cover = '',
  });

  /// Uploads a picture for 创建's 封面 and answers its address.
  Future<String> uploadCover({required List<int> bytes, required String filename});
}

class ClientFavouritesApi implements FavouritesApi {
  ClientFavouritesApi(this._client);

  final BiliClient _client;

  @override
  Future<FavFolderListPage> folders({required int mid, int page = 1}) => _client.createdFolders(mid: mid, page: page);

  @override
  Future<FavFolderPage> folderVideos({required int folderId, required int page, int pageSize = 20}) =>
      _client.favFolderVideos(folderId: folderId, page: page, pageSize: pageSize);

  @override
  Future<void> removeFromFolder({required int folderId, required int aid}) =>
      _client.updateFavourites(aid: aid, add: const [], remove: [folderId]);

  @override
  Future<int?> videosTab() => _client.favVideosTab();

  @override
  Future<FavTabPage> allVideos({required int tabId, FavTabCursor? after}) =>
      _client.favAllVideos(tabId: tabId, after: after);

  @override
  Future<void> removeEverywhere({required int aid}) => _client.unfavouriteEverywhere(aid: aid);

  @override
  Future<FavFolder> createFolder({
    required String title,
    required String intro,
    required bool isPrivate,
    String cover = '',
  }) => _client.createFolder(title: title, intro: intro, isPrivate: isPrivate, cover: cover);

  @override
  Future<String> uploadCover({required List<int> bytes, required String filename}) =>
      _client.uploadFolderCover(bytes: bytes, filename: filename);
}
