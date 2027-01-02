import 'dart:convert';
import 'dart:typed_data';

import '../danmaku/protobuf_reader.dart';
import '../shared/protobuf_writer.dart';
import 'bili_error.dart';
import 'models.dart';
import 'phone_facts.dart';
import 'play_source.dart';

/// The iPhone app's call for a part's streams, `PlayViewUnite` (docs/reference/official-iphone-calls.md, "Opening a
/// video"), read as the website's answer is. The errors say only what was missing, never what the answer held.
abstract final class PhonePlayUrl {
  static const method = 'bilibili.app.playerunite.v1.Player/PlayViewUnite';

  static const _dolbyVision = 126;

  /// The AAC tracks. An id the app can't name is left out: the sound's codec is known by its id alone.
  static const _aac = {30216, 30232, 30280};

  static Uint8List request({
    required int aid,
    required int cid,
    required int quality,
    required PlaySource source,
    required PhoneFacts phone,
  }) {
    final writer = ProtobufWriter()
      ..bytes(1, ProtobufWriter.of({1: aid, 2: cid, 3: quality, 5: 17364, 8: 1, 10: 1}).data)
      ..string(2, source.spmid);
    if (source.fromSpmid.isNotEmpty) writer.string(3, source.fromSpmid);
    final pairs = {
      'short_edge': '${phone.shortEdge}',
      'long_edge': '${phone.longEdge}',
      'is_need_view_info': 'true',
      'is_preview': '0',
      'room_id': '0',
    };
    for (final MapEntry(:key, :value) in pairs.entries) {
      writer.bytes(4, ProtobufWriter.of({1: key, 2: value}).data);
    }
    writer.string(8, 'normal');
    return writer.data;
  }

  /// Throws on an answer the player can't use whole, so that the website is asked instead.
  static PlayURLInfo read(Uint8List answer) {
    final reply = _Message(answer);
    final vod = reply.message(1);
    if (vod == null) throw const BiliError.decoding('no streams');
    final names = <int, String>{};
    final video = <DashStream>[];
    var segmented = false;
    for (final stream in vod.messages(5)) {
      final info = stream.message(1);
      final id = info?.integer(1) ?? 0;
      if (info == null || id == 0) continue;
      names.putIfAbsent(id, () => _words(info, id));
      segmented |= stream.message(3) != null;
      if (_video(id, stream.message(2)) case final found?) video.add(found);
    }
    if (video.isEmpty) throw segmented ? BiliError.notDash : const BiliError.decoding('no video');
    final audio = [
      for (final track in vod.messages(6))
        if (_aac.contains(track.integer(1))) ?_audio(track, 'mp4a'),
    ];
    if (audio.isEmpty) throw const BiliError.decoding('no sound');
    final qualities = names.keys.toList()..sort((a, b) => b.compareTo(a));
    final lossless = vod.message(9);
    final history = reply.message(8)?.message(1);
    final seconds = history?.integer(1) ?? 0;
    return PlayURLInfo(
      quality: vod.integer(1),
      acceptQuality: qualities,
      acceptDescription: [for (final id in qualities) names[id]!],
      dash: Dash(
        duration: (vod.integer(3) / 1000).round(),
        video: video,
        audio: audio,
        flac: lossless == null || lossless.integer(1) == 0 ? null : _audio(lossless.message(2), 'fLaC'),
      ),
      hasDurl: false,
      // -1 is a video watched to its end.
      lastPlayTimeMs: seconds > 0 ? seconds * 1000 : 0,
      lastPlayCid: history?.integer(2) ?? 0,
    );
  }

  /// The website's own words (高清 1080P) are the plain description; the newer ones turn them round (1080P 高清).
  static String _words(_Message info, int id) => [
    for (final field in const [3, 11, 12]) info.text(field),
  ].firstWhere((text) => text.isNotEmpty, orElse: () => '$id');

  static DashStream? _video(int id, _Message? stream) {
    if (stream == null) return null;
    final codecid = stream.integer(4);
    final codecs = id == _dolbyVision ? 'dvh1' : const {7: 'avc1', 12: 'hev1', 13: 'av01'}[codecid];
    final addresses = _addresses(stream.text(1), stream.texts(2));
    if (codecs == null || addresses.isEmpty) return null;
    final rate = stream.text(9);
    return DashStream(
      id: id,
      baseURL: addresses.first,
      backupURLs: addresses.sublist(1),
      bandwidth: stream.integer(3),
      mimeType: 'video/mp4',
      codecs: codecs,
      codecid: codecid,
      width: stream.integer(10),
      height: stream.integer(11),
      frameRate: rate.isEmpty ? null : rate,
    );
  }

  static DashStream? _audio(_Message? track, String codecs) {
    if (track == null) return null;
    final addresses = _addresses(track.text(2), track.texts(3));
    if (addresses.isEmpty) return null;
    return DashStream(
      id: track.integer(1),
      baseURL: addresses.first,
      backupURLs: addresses.sublist(1),
      bandwidth: track.integer(4),
      mimeType: 'audio/mp4',
      codecs: codecs,
      codecid: track.integer(5),
      width: 0,
      height: 0,
      frameRate: null,
    );
  }

  /// A stream's addresses as the website gives them, all https: iOS refuses the rest. A plain http one goes over https
  /// on the same host, which a bare IP or a port of its own doesn't answer. Empty for a stream the account can't have.
  static List<String> _addresses(String base, List<String> backups) {
    final given = [base, ...backups].where((address) => address.isNotEmpty);
    final secure = [for (final address in given) ?_secure(address)];
    if (secure.isEmpty && given.isNotEmpty) throw const BiliError.decoding('no https address');
    return secure;
  }

  static String? _secure(String address) {
    if (address.startsWith('https://')) return address;
    return _plainNamed.hasMatch(address) ? address.replaceFirst('http', 'https') : null;
  }

  static final _plainNamed = RegExp(r'^http://[^/:]*[A-Za-z][^/:]*/');
}

/// A message's fields by number; one that is absent reads as 0, '' or none, as protobuf has it.
final class _Message {
  _Message(Uint8List bytes) {
    final reader = ProtobufReader(bytes);
    for (var tag = reader.next(); tag != null; tag = reader.next()) {
      switch (tag.wireType) {
        case 0:
          _numbers[tag.field] = reader.varint();
        case 2:
          (_chunks[tag.field] ??= []).add(reader.lengthDelimited());
        default:
          reader.skip(tag.wireType);
      }
    }
  }

  final _numbers = <int, int>{};
  final _chunks = <int, List<Uint8List>>{};

  int integer(int field) => _numbers[field] ?? 0;

  List<String> texts(int field) => [
    for (final chunk in _chunks[field] ?? const <Uint8List>[]) utf8.decode(chunk, allowMalformed: true),
  ];

  String text(int field) => texts(field).lastOrNull ?? '';

  List<_Message> messages(int field) => [for (final chunk in _chunks[field] ?? const <Uint8List>[]) _Message(chunk)];

  _Message? message(int field) => messages(field).lastOrNull;
}
