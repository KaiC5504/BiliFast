import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:typed_data';

import 'package:bili_core/api.dart';
import 'package:bili_core/src/danmaku/protobuf_reader.dart';

import '../../packages/bili_core/test/api/phone_view_answer.dart';
import 'fakes.dart';

/// Lets [client] make the iPhone app's own calls. Every value is made up.
void asPhone(BiliClient client) {
  client
    ..appBuvid = 'Y0000123456789ABCDEF0123456789ABCDEF'
    ..appToken = AppToken(
      accessToken: 'MADE-UP-ACCESS',
      refreshToken: 'MADE-UP-REFRESH',
      mid: 7,
      expiresAt: DateTime.utc(2099),
      identity: OfficialIdentity.iphone,
    );
  client.ticketStore = TicketStore(
    client,
    fingerprintId: '00112233445566778899AABBCCDDEEFF202701020304050123456789ABCDEF0E',
    saved: OfficialTicket(value: 'MADE-UP-TICKET', expiresAt: DateTime.utc(2099), mid: 7),
  );
}

/// The iPhone app's call for a part's streams (`PlayViewUnite`).
abstract final class PhoneStreams {
  static const path = '/bilibili.app.playerunite.v1.Player/PlayViewUnite';

  /// An answer of one codec id for each quality, which says of no stream where its index is.
  static PlayURLInfo info(Map<int, int> codecs, {String tag = 'a', bool flac = false, String frameRate = '30'}) {
    DashStream stream(int id, int codecid, String codec) => DashStream(
      id: id,
      baseURL:
          'https://upos-sz-mirrorcos.bilivideo.com/p/$id-$codecid.m4s?platform=iphone&deadline=${Canned.deadline}&upsig=$tag',
      backupURLs: const [],
      bandwidth: 2000000,
      mimeType: 'video/mp4',
      codecs: codec,
      codecid: codecid,
      width: id >= 120 ? 3840 : 1920,
      height: id >= 120 ? 2160 : 1080,
      frameRate: frameRate,
    );
    const names = {7: 'avc1', 12: 'hev1', 13: 'av01'};
    return PlayURLInfo(
      quality: codecs.keys.first,
      acceptQuality: codecs.keys.toList(),
      acceptDescription: [for (final id in codecs.keys) '$id'],
      dash: Dash(
        duration: 712,
        video: [for (final MapEntry(:key, :value) in codecs.entries) stream(key, value, names[value]!)],
        audio: [stream(30280, 0, 'mp4a')],
        flac: flac ? stream(30251, 0, 'fLaC') : null,
      ),
      hasDurl: false,
    );
  }

  /// [info] as the server sends it.
  static (int, Uint8List) answer(PlayURLInfo info) {
    final dash = info.dash!;
    List<(int, Object)> track(DashStream stream) => [
      (1, stream.id), (2, stream.baseURL), (4, stream.bandwidth), //
    ];
    final message = PhoneViewAnswer.message([
      (
        1,
        <(int, Object)>[
          (1, info.quality), (3, dash.duration * 1000), //
          for (final stream in dash.video)
            (
              5,
              <(int, Object)>[
                (1, <(int, Object)>[(1, stream.id), (3, '${stream.id}')]),
                (
                  2,
                  <(int, Object)>[
                    (1, stream.baseURL), (3, stream.bandwidth), (4, stream.codecid), (9, stream.frameRate ?? ''), //
                    (10, stream.width), (11, stream.height), //
                  ],
                ),
              ],
            ),
          for (final stream in dash.audio) (6, track(stream)),
          if (dash.flac case final flac?) (9, <(int, Object)>[(1, 1), (2, track(flac))]),
        ],
      ),
    ]);
    final body = gzip.encode(message);
    final frame = Uint8List(5 + body.length)
      ..[0] = 1
      ..setAll(5, body);
    ByteData.sublistView(frame).setUint32(1, body.length);
    return (200, frame);
  }

  /// What [request] named: the quality, the page playing it and the one it came from.
  static ({int quality, String spmid, String fromSpmid}) asked(HTTPRequest request) {
    final fields = _fields(Uint8List.fromList(gzip.decode(Uint8List.sublistView(request.body!, 5))));
    String text(int field) => utf8.decode(fields[field] as Uint8List? ?? const []);
    return (quality: _fields(fields[1]! as Uint8List)[3]! as int, spmid: text(2), fromSpmid: text(3));
  }

  static Map<int, Object> _fields(Uint8List message) {
    final reader = ProtobufReader(message);
    return {
      for (var tag = reader.next(); tag != null; tag = reader.next())
        tag.field: tag.wireType == 0 ? reader.varint() : reader.lengthDelimited(),
    };
  }
}
