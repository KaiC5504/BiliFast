import 'action_models.dart';
import 'video_models.dart';

/// What the iPhone app's one call for a video page (`View/View`) brings, which the website answers in five.
final class PhoneVideoPage {
  const PhoneVideoPage({
    required this.detail,
    required this.relation,
    required this.uploader,
    required this.tags,
    required this.related,
  });

  final VideoDetail detail;
  final VideoRelation relation;
  final UploaderCard uploader;
  final List<VideoTag> tags;
  final List<VideoCard> related;
}
