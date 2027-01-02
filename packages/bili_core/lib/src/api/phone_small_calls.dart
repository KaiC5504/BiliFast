import 'dart:convert';
import 'dart:typed_data';

import '../danmaku/protobuf_reader.dart';
import '../shared/protobuf_writer.dart';
import 'bili_error.dart';

/// `DmSegMobile`, whose answer is the website's own segment.
abstract final class PhoneDanmakuCall {
  static const method = 'bilibili.community.service.dm.v1.DM/DmSegMobile';

  /// [index] counts from 1, and [spmid] is the page the video plays on.
  static Uint8List message({required int aid, required int cid, required int index, required String spmid}) =>
      ProtobufWriter.of({1: aid, 2: cid, 3: 1, 4: index, 8: 1, 10: spmid}).data;
}

/// `PlayerOnline`, how many are watching a part.
abstract final class PhoneOnlineCall {
  static const method = 'bilibili.app.playeronline.v1.PlayerOnline/PlayerOnline';

  static Uint8List message({required int aid, required int cid}) => ProtobufWriter.of({1: aid, 2: cid, 3: 1}).data;

  /// The number as the website words it ("53", "1000+").
  static String count(Uint8List answer) {
    final reader = ProtobufReader(answer);
    var count = '';
    for (var tag = reader.next(); tag != null; tag = reader.next()) {
      if (tag case (field: 7, wireType: 2)) {
        count = utf8.decode(reader.lengthDelimited());
      } else {
        reader.skip(tag.wireType);
      }
    }
    if (count.isEmpty) throw const BiliError.decoding('player online: no count');
    return count;
  }
}
