import 'dart:convert';
import 'dart:typed_data';

import 'package:bili_core/api.dart';
import 'package:bili_core/devlog.dart';
import 'package:bili_core/src/api/grpc_frame.dart';
import 'package:bili_core/src/api/phone_play_url.dart';
import 'package:bili_core/src/danmaku/protobuf_reader.dart';
import 'package:test/test.dart';

import '../danmaku/protobuf_writer.dart';
import 'fixtures.dart';
import 'ticket_call_test.dart' show buvid, fingerprintId;

const _aid = 116000000000123;
const _cid = 39000000456;
const _bigCid = 39000000789;

const _website = {
  127: '超高清 8K',
  126: '杜比视界',
  125: '真彩 HDR',
  120: '超清 4K',
  116: '高清 1080P60',
  80: '高清 1080P',
  64: '高清 720P',
};

String _address(Object name) => 'https://cdn.example.com/$name.m4s?deadline=1760000000&sign=MADE-UP';

ProtobufWriter _message(Map<int, Object?> fields) => ProtobufWriter.of(fields);

/// A quality as the answer lists it: [codecid] null for one the account can't have.
Uint8List _stream(int quality, {int? codecid, String? base, List<String> backups = const [], String rate = '59.940'}) {
  final info = _message({
    1: quality,
    2: 'hdflv2',
    3: _website[quality],
    6: codecid == null ? 1 : null,
    11: 'MADE-UP NEW WORDS',
    12: 'MADE-UP SHORT WORDS',
  });
  final writer = ProtobufWriter()..bytes(1, info.data);
  if (codecid == null) return writer.data;
  final video = _message({1: base ?? _address(quality)});
  for (final backup in backups) {
    video.string(2, backup);
  }
  video
    ..varint(3, quality * 100000)
    ..varint(4, codecid)
    ..string(5, 'MADE-UP-MD5')
    ..varint(6, 5000000000)
    ..varint(7, 30280)
    ..string(9, rate)
    ..varint(10, 3840)
    ..varint(11, 2160);
  return (writer..bytes(2, video.data)).data;
}

Uint8List _sound(int id, {String? base, List<String> backups = const []}) {
  final writer = _message({1: id, 2: base ?? _address(id)});
  for (final backup in backups) {
    writer.string(3, backup);
  }
  return (writer
        ..varint(4, id * 10)
        ..varint(7, 3000000))
      .data;
}

/// [strange] puts fields of every wire type that no definition names into the answer.
Uint8List _answer({
  int quality = 80,
  int milliseconds = 213960,
  required List<Uint8List> streams,
  List<Uint8List>? sounds,
  Uint8List? dolby,
  Uint8List? lossless,
  Uint8List? history,
  bool strange = false,
}) {
  final vod = _message({1: quality, 2: 'hdflv2', 3: milliseconds, 4: 12});
  for (final stream in streams) {
    vod.bytes(5, stream);
  }
  for (final sound in sounds ?? [_sound(30216), _sound(30280), _sound(30232)]) {
    vod.bytes(6, sound);
  }
  if (dolby != null) vod.bytes(7, dolby);
  if (strange) {
    vod
      ..fixed64(40, 7)
      ..fixed32(41, 7)
      ..varint(42, 7)
      ..string(43, 'MADE-UP');
  }
  if (lossless != null) vod.bytes(9, lossless);
  final reply = ProtobufWriter();
  if (strange) reply.fixed32(50, 7);
  reply.bytes(1, vod.data);
  if (strange) {
    reply
      ..varint(51, -1)
      ..string(52, 'MADE-UP');
  }
  if (history != null) reply.bytes(8, _message({1: history, 2: _history(9, 9)}).data);
  return reply.data;
}

Uint8List _history(int progress, int cid) => _message({1: progress, 2: cid}).data;

/// Every field of [bytes] in order; a length-delimited one as its bytes.
List<(int, Object)> _fields(Uint8List bytes) {
  final reader = ProtobufReader(bytes);
  return [
    for (var tag = reader.next(); tag != null; tag = reader.next())
      (tag.field, tag.wireType == 0 ? reader.varint() : reader.lengthDelimited()),
  ];
}

Uint8List _request({PlaySource source = PlaySource.search}) => PhonePlayUrl.request(
  aid: _aid,
  cid: _cid,
  quality: 120,
  source: source,
  phone: PhoneFacts.of(
    identifier: 'iPhone16,1',
    osVersion: '26.4.1',
    darwin: '25.4.0',
    shortEdge: 1179,
    longEdge: 2556,
    language: 'zh-Hans-CN',
  ),
);

/// Answers the iPhone app's call with [phone], and the website's with its fixture.
final class _Http implements HTTPTransport {
  final asked = <HTTPRequest>[];
  Uint8List phone = Uint8List(0);

  @override
  Future<HTTPResponse> send(HTTPRequest request) async {
    asked.add(request);
    final body = switch (request.url) {
      Uri(host: 'grpc.biliapi.net') => GrpcFrame.encode(phone),
      Uri(path: '/x/web-interface/nav') => utf8.encode(Fixtures.navLoggedIn),
      _ => utf8.encode(Fixtures.playURLResume),
    };
    return HTTPResponse(status: 200, headers: const {}, body: body, finalURL: request.url);
  }
}

void main() {
  group('the request', () {
    test('field by field, with ids over 32 bits', () {
      final fields = _fields(_request());
      expect([for (final (number, _) in fields) number], [1, 2, 3, 4, 4, 4, 4, 4, 8]);
      expect(_fields(fields.first.$2 as Uint8List), [(1, _aid), (2, _cid), (3, 120), (5, 17364), (8, 1), (10, 1)]);
      String text(Object value) => utf8.decode(value as Uint8List);
      expect(text(fields[1].$2), 'united.player-video-detail.0.0');
      expect(text(fields[2].$2), 'search.search-result.0.0');
      final pairs = [
        for (final (number, value) in fields)
          if (number == 4) [for (final (field, part) in _fields(value as Uint8List)) (field, text(part))],
      ];
      expect(pairs, [
        [(1, 'short_edge'), (2, '1179')],
        [(1, 'long_edge'), (2, '2556')],
        [(1, 'is_need_view_info'), (2, 'true')],
        [(1, 'is_preview'), (2, '0')],
        [(1, 'room_id'), (2, '0')],
      ]);
      expect(text(fields.last.$2), 'normal');
    });

    test('a page before that is not known is left out', () {
      final fields = _fields(_request(source: PlaySource.unknown));
      expect([for (final (number, _) in fields) number], [1, 2, 4, 4, 4, 4, 4, 8]);
    });
  });

  group('the answer', () {
    test('of an account with everything', () {
      final info = PhonePlayUrl.read(
        _answer(
          quality: 126,
          streams: [
            _stream(80, codecid: 7, rate: ''),
            _stream(126, codecid: 12),
            _stream(127, codecid: 13),
            _stream(125, codecid: 12),
            _stream(120, codecid: 12, backups: [_address('b1'), _address('b2')]),
          ],
          dolby: _message({1: 2, 2: _sound(30250)}).data,
          lossless: _message({
            1: 1,
            2: _sound(30251, backups: [_address('b3')]),
          }).data,
          history: _history(65, _bigCid),
        ),
      );
      expect(info.quality, 126);
      expect(info.acceptQuality, [127, 126, 125, 120, 80]);
      expect(info.acceptDescription, ['超高清 8K', '杜比视界', '真彩 HDR', '超清 4K', '高清 1080P']);
      expect(info.hasDurl, isFalse);
      expect(info.lastPlayTimeMs, 65000);
      expect(info.lastPlayCid, _bigCid);
      final dash = info.dash!;
      expect(dash.duration, 214);
      expect(
        {for (final stream in dash.video) stream.id: (stream.codecs, stream.codecid)},
        {80: ('avc1', 7), 126: ('dvh1', 12), 127: ('av01', 13), 125: ('hev1', 12), 120: ('hev1', 12)},
      );
      expect(
        dash.video.last,
        DashStream(
          id: 120,
          baseURL: _address(120),
          backupURLs: [_address('b1'), _address('b2')],
          bandwidth: 12000000,
          mimeType: 'video/mp4',
          codecs: 'hev1',
          codecid: 12,
          width: 3840,
          height: 2160,
          frameRate: '59.940',
        ),
      );
      expect(dash.video.first.frameRate, isNull);
      expect(
        [for (final track in dash.audio) (track.id, track.codecs)],
        [(30216, 'mp4a'), (30280, 'mp4a'), (30232, 'mp4a')],
      );
      expect(
        dash.flac,
        DashStream(
          id: 30251,
          baseURL: _address(30251),
          backupURLs: [_address('b3')],
          bandwidth: 302510,
          mimeType: 'audio/mp4',
          codecs: 'fLaC',
          codecid: 0,
          width: 0,
          height: 0,
          frameRate: null,
        ),
      );
      expect(TrackSelector.choose(dash, quality: 120, codecOrder: VideoCodec.values)?.audio.id, 30280);
      expect(TrackSelector.choose(dash, quality: 120, codecOrder: VideoCodec.values, hiRes: true)?.audio, dash.flac);
    });

    test('without 大会员 lists what it can not have, and has no Hi-Res', () {
      final info = PhonePlayUrl.read(
        _answer(
          streams: [_stream(120), _stream(116), _stream(80, codecid: 12), _stream(64, codecid: 12)],
          lossless: _message({1: 1, 3: 1}).data,
        ),
      );
      expect(info.acceptQuality, [120, 116, 80, 64]);
      expect(info.acceptDescription, ['超清 4K', '高清 1080P60', '高清 1080P', '高清 720P']);
      expect([for (final stream in info.dash!.video) stream.id], [80, 64]);
      expect(info.dash!.flac, isNull);
      expect(info.dash!.flacMalformed, isFalse);
      expect((info.lastPlayTimeMs, info.lastPlayCid), (0, 0));
    });

    test('Hi-Res the answer does not call available is none', () {
      final lossless = _message({2: _sound(30251)}).data;
      final info = PhonePlayUrl.read(_answer(streams: [_stream(80, codecid: 12)], lossless: lossless));
      expect(info.dash!.flac, isNull);
    });

    test('a stream whose address is empty is none, and one with a backup alone plays from it', () {
      final info = PhonePlayUrl.read(
        _answer(
          streams: [
            _stream(120, codecid: 12, base: ''),
            _stream(80, codecid: 12, base: '', backups: ['', _address('backup')]),
          ],
          sounds: [
            _sound(30280, base: ''),
            _sound(30216),
          ],
        ),
      );
      expect(info.acceptQuality, [120, 80]);
      final video = info.dash!.video.single;
      expect((video.id, video.baseURL), (80, _address('backup')));
      expect(video.backupURLs, isEmpty);
      expect(info.dash!.audio.single.id, 30216);
    });

    test('a codec or a sound the app has no name for is left out', () {
      final info = PhonePlayUrl.read(
        _answer(streams: [_stream(80, codecid: 99), _stream(64, codecid: 7)], sounds: [_sound(30299), _sound(30216)]),
      );
      expect(info.dash!.video.single.id, 64);
      expect(info.dash!.audio.single.id, 30216);
    });

    test('addresses are https: a named host is moved to it, a bare IP or a port is dropped', () {
      Uint8List answer(String base, [List<String> backups = const []]) => _answer(
        streams: [_stream(80, codecid: 7, base: base, backups: backups)],
      );
      const named = 'http://cdn.example.com/a.m4s?next=http://cdn.example.com/';
      final video = PhonePlayUrl.read(
        answer('http://192.0.2.7/a.m4s', [named, 'http://cdn.example.com:8082/a.m4s', _address('b')]),
      ).dash!.video.single;
      expect(video.baseURL, 'https://cdn.example.com/a.m4s?next=http://cdn.example.com/');
      expect(video.backupURLs, [_address('b')]);
      expect(
        () => PhonePlayUrl.read(answer('http://192.0.2.7/a.m4s')),
        throwsA(const BiliError.decoding('no https address')),
      );
    });

    test('a quality without the older words goes by the newer ones, then by its number', () {
      Uint8List bare(Map<int, Object?> info) => _message({1: _message(info).data}).data;
      final info = PhonePlayUrl.read(
        _answer(
          streams: [
            _stream(80, codecid: 7),
            bare({1: 74, 11: '720P 60帧'}),
            bare({1: 6}),
          ],
        ),
      );
      expect(info.qualityOptions, const [
        QualityOption(id: 80, name: '高清 1080P'),
        QualityOption(id: 74, name: '720P 60帧'),
        QualityOption(id: 6, name: '6'),
      ]);
    });

    test('a video watched to its end resumes from nowhere', () {
      final info = PhonePlayUrl.read(_answer(streams: [_stream(80, codecid: 7)], history: _history(-1, _bigCid)));
      expect((info.lastPlayTimeMs, info.lastPlayCid), (0, _bigCid));
    });

    test('fields it does not know are skipped', () {
      PlayURLInfo read({required bool strange}) => PhonePlayUrl.read(
        _answer(streams: [_stream(80, codecid: 7)], history: _history(65, _bigCid), strange: strange),
      );
      final info = read(strange: true);
      expect(info.dash, read(strange: false).dash);
      expect(info.lastPlayTimeMs, 65000);
    });

    final segment = _message({
      1: _message({1: 64, 3: _website[64]}).data,
      3: _message({
        1: _message({1: 1, 2: 120000, 4: _address('flv')}).data,
      }).data,
    }).data;
    final whole = _answer(streams: [_stream(80, codecid: 7)]);
    for (final (name, answer, error) in <(String, Uint8List, Object)>[
      ('of segments', _answer(streams: [segment]), BiliError.notDash),
      ('with no video', _answer(streams: [_stream(80)]), const BiliError.decoding('no video')),
      ('with no sound', _answer(streams: [_stream(80, codecid: 7)], sounds: []), const BiliError.decoding('no sound')),
      ('with nothing', Uint8List(0), const BiliError.decoding('no streams')),
      ('cut short', dropLast(whole), const ProtobufError.truncated()),
    ]) {
      test('$name is an error', () => expect(() => PhonePlayUrl.read(answer), throwsA(error)));
    }
  });

  group('playURL', () {
    late _Http http;
    late MemorySink sink;
    late BiliClient client;

    setUp(() {
      http = _Http();
      sink = MemorySink();
      client =
          BiliClient(
              transport: http,
              cookies: CookieJar(),
              logger: Logger(session: 'test')..add(sink),
            )
            ..appBuvid = buvid
            ..appToken = AppToken(
              accessToken: 'MADE-UP-ACCESS',
              refreshToken: 'MADE-UP-REFRESH',
              mid: 7,
              expiresAt: DateTime.utc(2099),
              identity: OfficialIdentity.iphone,
            );
      client.ticketStore = TicketStore(
        client,
        fingerprintId: fingerprintId,
        saved: OfficialTicket(value: 'MADE-UP-TICKET', expiresAt: DateTime.utc(2099), mid: 7),
      );
    });

    Future<PlayURLInfo> ask() => client.playURL(bvid: avToBv(_aid), cid: _cid, quality: 80, source: PlaySource.search);

    test("is the iPhone app's answer alone when it has one", () async {
      http.phone = _answer(streams: [_stream(120), _stream(80, codecid: 12)]);
      final info = await ask();
      expect(info.acceptQuality, [120, 80]);
      expect(info.dash!.video.single.codecs, 'hev1');
      final sent = http.asked.single;
      expect(sent.url.path, '/bilibili.app.playerunite.v1.Player/PlayViewUnite');
      expect(
        GrpcFrame.decode(Uint8List.fromList(sent.body!)),
        PhonePlayUrl.request(aid: _aid, cid: _cid, quality: 80, source: PlaySource.search, phone: PhoneFacts.recorded),
      );
    });

    test("is the website's when the iPhone app's holds nothing to play, and the log names no video", () async {
      http.phone = _answer(streams: [_stream(80, codecid: 12)], sounds: []);
      final info = await ask();
      expect(http.asked.first.url.host, 'grpc.biliapi.net');
      expect(http.asked.last.url.path, '/x/player/wbi/playurl');
      expect(info.dash!.video.single.located, isTrue);
      final log = [for (final event in sink.events) event.toString()].join('\n');
      expect([for (final event in sink.events) event.msg], contains('phone call failed'));
      for (final secret in ['$_aid', '$_cid', 'cdn.example.com', 'MADE-UP']) {
        expect(log, isNot(contains(secret)), reason: secret);
      }
    });
  });
}
