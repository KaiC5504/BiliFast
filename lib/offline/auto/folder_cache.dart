import 'package:bili_core/api.dart';
import 'package:bili_core/devlog.dart';

import '../../app/app_environment.dart';
import '../../favourites/favourites_api.dart';
import '../offline_library.dart';
import '../offline_models.dart';

/// The calls 缓存全部 makes, all with the web login: a folder's videos 20 at a time and a video's parts.
abstract interface class FolderCacheApi {
  Future<FavFolderPage> folderVideos({required int folderId, required int page});

  Future<VideoDetail> video({required int aid});
}

class AppFolderCacheApi implements FolderCacheApi {
  AppFolderCacheApi({required this.favourites, required this.detail});

  final FavouritesApi favourites;
  final Future<VideoDetail> Function(int aid) detail;

  @override
  Future<FavFolderPage> folderVideos({required int folderId, required int page}) =>
      favourites.folderVideos(folderId: folderId, page: page);

  @override
  Future<VideoDetail> video({required int aid}) => detail(aid);
}

/// How a 缓存全部 run ended.
enum FolderCacheStop {
  /// Every video of the folder was looked at.
  finished,

  /// [FolderCache.maxVideos] were looked at; the rest wait for another tap.
  limit,

  /// -101: the account is logged out.
  loggedOut,

  /// -352/-412, or the library held for risk control.
  riskControl,

  /// Any other failure: a lost connection, an answer in an unknown shape.
  failed,
}

/// What a run did, for its toast.
final class FolderCacheOutcome {
  const FolderCacheOutcome({
    required this.queued,
    required this.alreadyCached,
    required this.invalid,
    required this.stop,
  });

  /// Videos with at least one part newly queued.
  final int queued;

  /// Videos whose every part was already in 离线缓存.
  final int alreadyCached;

  /// 已失效 videos (and pages the app can't show), skipped.
  final int invalid;
  final FolderCacheStop stop;
}

/// 缓存全部 on a 收藏夹's ⋮ (275): every video of the folder into 离线缓存, every part at the 缓存 sheet's default
/// quality, on the folder's line (`OfflineRequest.favFolder`) and marked auto-cached, so 仅Wi-Fi下自动缓存 holds them
/// off Wi-Fi. A video with a part cached already gets its other parts on that part's line. Paced: one call per [gap],
/// at most [maxVideos] videos a run, one run per folder at a time; risk control stops the run and nothing is retried.
/// The run outlives the page that started it.
class FolderCache {
  FolderCache({
    required this.api,
    required this.library,
    required this.environment,
    this.gap = const Duration(seconds: 1),
    Logger? logger,
  }) : _logger = logger ?? Logger.shared;

  static const maxVideos = 200;

  final FolderCacheApi api;
  final OfflineLibrary library;
  final AppEnvironment environment;

  /// Between two calls of a run.
  final Duration gap;

  // ignore: unused_field
  final Logger _logger;

  /// Whether a run for [folderId] is under way.
  bool isRunning(int folderId) => false;

  /// Queues every video of [folder]; completes when the run ends. A second call for a folder already running returns
  /// that run's future.
  Future<FolderCacheOutcome> cacheAll(OfflineFavFolder folder) => throw UnimplementedError();
}
