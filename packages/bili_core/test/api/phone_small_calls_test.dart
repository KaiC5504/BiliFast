import 'dart:typed_data';

import 'package:bili_core/api.dart';
import 'package:bili_core/devlog.dart';
import 'package:bili_core/src/api/grpc_frame.dart';
import 'package:bili_core/src/danmaku/protobuf_reader.dart';
import 'package:bili_core/src/shared/protobuf_writer.dart';
import 'package:test/test.dart';

import 'ticket_call_test.dart' show buvid, fingerprintId;

const _bvid = 'BV1GJ411x7h7';
const _aid = 80433022;
const _segment = '/bilibili.community.service.dm.v1.DM/DmSegMobile';
const _webSegment = '/x/v2/dm/web/seg.so';

/// Answers the iPhone app's call with [phone] and the website's with [web].
final class _Http implements HTTPTransport {
  final asked = <HTTPRequest>[];
  Uint8List phone = Uint8List(0);
  Uint8List web = Uint8List(0);

  List<String> get paths => [for (final request in asked) request.url.path];

  @override
  Future<HTTPResponse> send(HTTPRequest request) async {
    asked.add(request);
    final official = request.url.host == 'grpc.biliapi.net';
    return HTTPResponse(status: 200, headers: const {}, body: official ? phone : web, finalURL: request.url);
  }
}

/// [message]'s numbers and texts by field.
Map<int, Object> _fields(Uint8List message) {
  final reader = ProtobufReader(message);
  final fields = <int, Object>{};
  for (var tag = reader.next(); tag != null; tag = reader.next()) {
    fields[tag.field] = tag.wireType == 0 ? reader.varint() : String.fromCharCodes(reader.lengthDelimited());
  }
  return fields;
}

void main() {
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

  group('弹幕', () {
    final message = ProtobufWriter.of({
      1: ProtobufWriter.of({1: 9, 2: 61500, 3: 1, 4: 25, 5: 0xFE0302, 7: '前方高能'}).data,
      3: ProtobufWriter.of({1: 1}).data,
    }).data;

    Future<Uint8List> ask({PlaySource? source = PlaySource.related, int index = 2}) =>
        client.danmakuSegmentData(bvid: _bvid, cid: 137649199, index: index, source: source);

    test('asks for the segment as the app does, and hands the message on as it came', () async {
      http.phone = GrpcFrame.encode(message);
      expect(await ask(), message);
      expect(http.paths, [_segment]);
      expect(_fields(GrpcFrame.decode(http.asked.single.body!)), {
        1: _aid,
        2: 137649199,
        3: 1,
        4: 2,
        8: 1,
        10: 'united.player-video-detail.0.0',
      });
    });

    test('names the page it plays on: 竖屏', () async {
      http.phone = GrpcFrame.encode(message);
      await ask(
        source: const PlaySource(fromSpmid: '', spmid: PlaySource.verticalPage),
      );
      expect(_fields(GrpcFrame.decode(http.asked.single.body!))[10], 'main.ugc-video-detail-vertical.0.0');
    });

    for (final (name, frame) in [
      ('uncompressed', Uint8List(5)),
      ('marked compressed, with no bytes', Uint8List.fromList([1, 0, 0, 0, 0])),
      ('gzip of nothing', GrpcFrame.encode(const [])),
    ]) {
      test('an empty message is an empty segment, no failure: $name', () async {
        http
          ..phone = frame
          ..web = message;
        final data = await ask();
        expect(data, isEmpty);
        expect(BiliClientDanmaku.decodeDanmakuSegment(data, index: 2).elems, isEmpty);
        expect(http.paths, [_segment]);
        expect(sink.events.single.msg, 'phone call ok');
      });
    }

    for (final (name, body) in [
      ('no body at all', Uint8List(0)),
      ('a page instead of a frame', Uint8List.fromList('<html></html>'.codeUnits)),
      ('less than a frame', Uint8List(3)),
      ('a frame cut short', Uint8List.fromList([0, 0, 0, 0, 9, 1])),
    ]) {
      test('$name is a failure, and the website answers', () async {
        http
          ..phone = body
          ..web = message;
        expect(await ask(), message);
        expect(http.paths, [_segment, _webSegment]);
        expect(sink.events.map((event) => event.msg), contains('phone call failed'));
      });
    }

    test('弹幕已关闭 reads as the website\'s does', () async {
      final closed = ProtobufWriter.of({2: 1}).data;
      http
        ..phone = GrpcFrame.encode(closed)
        ..web = closed;
      for (final source in [PlaySource.related, null]) {
        final segment = BiliClientDanmaku.decodeDanmakuSegment(await ask(source: source), index: 2);
        expect(segment.closed, isTrue);
        expect(segment.elems, isEmpty);
      }
      expect(http.paths, [_segment, _webSegment]);
    });
  });

  group('在线人数', () {
    Future<String> ask() => client.phoneOnlineCount(aid: _aid, cid: 137649199);

    for (final count in ['53', '1000+', '1.2万+']) {
      test('$count is read from the answer, and the message names the part as playing', () async {
        http.phone = GrpcFrame.encode(
          ProtobufWriter.of({1: '$count人正在看', 2: 30, 3: 1, 4: 1, 5: 'x', 6: 53, 7: count}).data,
        );
        expect(await ask(), count);
        expect(http.paths, ['/bilibili.app.playeronline.v1.PlayerOnline/PlayerOnline']);
        expect(_fields(GrpcFrame.decode(http.asked.single.body!)), {1: _aid, 2: 137649199, 3: 1});
      });
    }

    for (final (name, fields) in <(String, Map<int, Object?>)>[
      ('nothing', {}),
      ('no count', {1: '53人正在看', 2: 30}),
      ('an empty count', {7: ''}),
    ]) {
      test('an answer with $name throws', () async {
        http.phone = GrpcFrame.encode(ProtobufWriter.of(fields).data);
        await expectLater(ask(), throwsA(isA<BiliDecodingError>()));
      });
    }
  });
}
