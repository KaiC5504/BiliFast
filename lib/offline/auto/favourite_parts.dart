import 'package:bili_core/api.dart' show VideoDetail;

import '../offline_models.dart';

/// Every part of [detail] as 离线缓存 queues it for [folder], each built as the 缓存 sheet builds a part, with the 合集
/// the video sits in and its place there. Empty for a page the video page can't show (a 番剧's redirect).
List<OfflineRequest> favouriteParts(VideoDetail detail, OfflineFavFolder folder) {
  if (detail.redirectURL != null) return const [];
  final season = detail.season;
  OfflineCollection? collection;
  if (season != null) {
    final episodes = [for (final section in season.sections) ...section.episodes];
    final index = episodes.indexWhere((episode) => episode.bvid == detail.bvid);
    collection = OfflineCollection(id: season.id, title: season.title, index: index < 0 ? null : index);
  }
  final inParts = detail.pages.length > 1;
  return [
    for (final page in detail.pages)
      if (page.cid != 0)
        OfflineRequest(
          bvid: detail.bvid,
          aid: detail.aid,
          cid: page.cid,
          title: detail.title,
          duration: page.duration,
          cover: detail.cover,
          ownerMid: detail.owner.mid,
          ownerName: detail.owner.name,
          ownerFace: detail.owner.face,
          page: page.page,
          partTitle: inParts ? page.part : null,
          collection: collection,
          favFolder: folder,
        ),
  ];
}
