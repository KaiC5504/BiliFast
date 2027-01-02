import 'dart:convert';
import 'dart:typed_data';

import '../shared/protobuf_writer.dart';
import 'play_source.dart';

/// The iPhone app's 关注 on the video page, its message. The answer is an empty one.
abstract final class PhoneRelation {
  static const method = 'bilibili.relation.interface.v1.RelationInterface/ModifyRelation';

  /// The page the call says 关注 was tapped on.
  static const page = PlaySource.videoPage;

  /// The official code for a 关注 on the video page.
  static const _reason = 22;

  /// [cid] is the part playing, and [pageId] the opened page's own id, the same for every tap on it.
  static Uint8List message({
    required int mid,
    required bool on,
    required int cid,
    required PlaySource source,
    required String pageId,
  }) {
    String? named(String? text) => text == null || text.isEmpty ? null : text;
    return ProtobufWriter.of({
      1: mid,
      2: on ? 1 : 2,
      3: _reason,
      4: page,
      5: jsonEncode({'entity': 'video', 'entity_id': '$cid'}),
      6: named(source.fromSpmid),
      7: named(source.trackId),
      8: pageId,
    }).data;
  }
}
