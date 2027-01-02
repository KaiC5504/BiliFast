import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bili_core/api.dart';
import 'package:bili_core/devlog.dart';
import 'package:bili_core/src/api/grpc_frame.dart';
import 'package:bili_core/src/shared/protobuf_writer.dart';
import 'package:test/test.dart';

import 'ticket_call_test.dart' show buvid, fingerprintId;

const _bvid = 'BV1GJ411x7h7';
const _online = '/x/player/online/total';
const _rpc = '/bilibili.app.playeronline.v1.PlayerOnline/PlayerOnline';

/// Answers the website's call with `7`, and the iPhone app's as [phone] says.
final class _Http implements HTTPTransport {
  final asked = <HTTPRequest>[];
  bool offline = false;
  FutureOr<HTTPResponse> Function(HTTPRequest request) phone = (request) => answer(request, 200);

  static HTTPResponse answer(
    HTTPRequest request,
    int status, {
    Map<String, String> headers = const {},
    List<int> body = const [],
  }) => HTTPResponse(status: status, headers: headers, body: Uint8List.fromList(body), finalURL: request.url);

  /// The iPhone app's good answer: `53`.
  static HTTPResponse good(HTTPRequest request) =>
      answer(request, 200, body: GrpcFrame.encode(ProtobufWriter.of({2: 30, 6: 53, 7: '53'}).data));

  List<String> get paths => [for (final request in asked) request.url.path];

  @override
  Future<HTTPResponse> send(HTTPRequest request) async {
    asked.add(request);
    if (offline) throw const SocketException('made up');
    if (request.url.host == 'grpc.biliapi.net') return phone(request);
    return HTTPResponse(
      status: 200,
      headers: const {},
      body: utf8.encode('{"code":0,"data":{"total":"7"}}'),
      finalURL: request.url,
    );
  }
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

  Future<String> ask() => client.onlineCount(aid: 80433022, bvid: _bvid, cid: 1);

  List<String> logged() => [for (final event in sink.events) event.msg];

  LogEvent failure() => sink.events.singleWhere((event) => event.msg == 'phone call failed');

  test('bvToAv undoes avToBv, and turns down what is no BV id', () {
    for (final aid in [2, 170001, 80433022, 116000000000000]) {
      expect(bvToAv(avToBv(aid)), aid);
    }
    expect(bvToAv(_bvid), 80433022);
    for (final id in ['', 'BV1', 'av80433022', 'BV1GJ411x7h0', 'BV2GJ411x7h7', 'BV1GJ411x7hZZ']) {
      expect(bvToAv(id), isNull, reason: id);
    }
  });

  test(
    "the iPhone app's call is asked first, naming the phone, with the ticket, and the website's when it fails",
    () async {
      http.phone = (request) => _Http.answer(request, 500);
      expect(await ask(), '7');
      expect(http.paths, [_rpc, _online]);
      final headers = http.asked.first.headers;
      expect(headers['x-bili-ticket'], 'MADE-UP-TICKET');
      expect(headers['authorization'], 'identify_v1 MADE-UP-ACCESS');
      expect(logged(), contains('phone call failed'));
    },
  );

  for (final (name, change) in <(String, void Function(BiliClient client))>[
    ('an Android token', (client) => client.appToken = null),
    ('no ticket store', (client) => client.ticketStore = null),
    ('no device id', (client) => client.appBuvid = null),
    ('the switch off', (client) => client.opensAsPhone = false),
  ]) {
    test('$name: the website alone', () async {
      change(client);
      expect(await ask(), '7');
      expect(http.paths, [_online]);
    });
  }

  test('three failures in a row leave the call to the website', () async {
    for (var i = 0; i < 5; i++) {
      expect(await ask(), '7');
    }
    expect(logged().where((line) => line == 'phone call failed'), hasLength(3));
    expect(http.paths.where((path) => path == _rpc), hasLength(3));
    expect(http.paths.where((path) => path == _online), hasLength(5));
  });

  test('tries without a network are not held against the call', () async {
    http.offline = true;
    for (var i = 0; i < 4; i++) {
      await expectLater(ask(), throwsA(isA<BiliNetworkError>()));
    }
    http
      ..offline = false
      ..phone = _Http.good;
    expect(await ask(), '53');
  });

  test('a success between failures starts the count again', () async {
    final answers = <FutureOr<HTTPResponse> Function(HTTPRequest)>[
      for (final good in [false, false, true, false, false, true])
        good ? _Http.good : (request) => _Http.answer(request, 500),
    ];
    http.phone = (request) => answers.removeAt(0)(request);
    expect([for (var i = 0; i < 6; i++) await ask()], ['7', '7', '53', '7', '7', '53']);
    expect(http.paths.where((path) => path == _rpc), hasLength(6));
  });

  test("a good answer makes no website call and logs 'phone call ok'", () async {
    http.phone = _Http.good;
    expect(await ask(), '53');
    expect(http.paths, [_rpc]);
    final event = sink.events.single;
    expect(event.msg, 'phone call ok');
    expect(event.f.keys, ['call', 'ms']);
    expect(event.f['call'], const LogString('online'));
  });

  test(
    'HTTP 412 is followed by no call, reaches the caller, and leaves every call to the website from then on',
    () async {
      http.phone = (request) => _Http.answer(request, 412);
      await expectLater(ask(), throwsA(const BiliError.riskControl(412)));
      expect(http.paths, [_rpc]);
      http.phone = _Http.good;
      expect(await ask(), '7');
      expect(await ask(), '7');
      expect(http.paths, [_rpc, _online, _online]);
    },
  );

  test('HTTP 401 drops the ticket and falls back; the next try goes without one', () async {
    http.phone = (request) => _Http.answer(request, 401);
    expect(await ask(), '7');
    expect(http.paths, [_rpc, _online]);
    expect(logged(), contains('ticket dropped'));
    http.phone = _Http.good;
    expect(await ask(), '53');
    expect(http.asked.last.headers, isNot(contains('x-bili-ticket')));
  });

  test('HTTP 500 keeps the ticket', () async {
    http.phone = (request) => _Http.answer(request, 500);
    await ask();
    await ask();
    expect(http.asked.where((request) => request.url.path == _rpc).last.headers['x-bili-ticket'], 'MADE-UP-TICKET');
  });

  for (final late in ['an answer', 'an error']) {
    test('after 4 s the website is asked instead, and $late coming later changes nothing', () async {
      final gate = Completer<HTTPResponse>();
      late HTTPRequest asked;
      http.phone = (request) {
        asked = request;
        return gate.future;
      };
      final waits = <Duration>[];
      // Every wait is noted and over at once.
      final answer = runZoned(
        ask,
        zoneSpecification: ZoneSpecification(
          createTimer: (self, parent, zone, duration, run) {
            waits.add(duration);
            return parent.createTimer(zone, Duration.zero, run);
          },
        ),
      );
      expect(await answer, '7');
      expect(waits, [const Duration(seconds: 4)]);
      expect(http.paths, [_rpc, _online]);
      expect(failure().f['error'], const LogString('TimeoutException'));

      late == 'an answer' ? gate.complete(_Http.good(asked)) : gate.completeError(StateError('gone'));
      await pumpEventQueue();
      expect(http.paths, [_rpc, _online]);
      expect(logged(), ['phone call failed', _online]);
    });
  }

  group('an answer with no message is refused, and the website asked', () {
    for (final (name, headers, body, why) in <(String, Map<String, String>, List<int>, String)>[
      ('no body and no status', {}, [], 'none'),
      ('a status alone', {'grpc-status': '16'}, [], '16'),
      ('a status beside a message', {'grpc-status': '5'}, [0, 0, 0, 0, 0], '5'),
    ]) {
      test(name, () async {
        http.phone = (request) => _Http.answer(request, 200, headers: headers, body: body);
        expect(await ask(), '7');
        expect(http.paths, [_rpc, _online]);
        expect('${failure().f['grpc']}', contains(why));
      });
    }
  });

  test('no account, device, video or address in a log line or in what reaches the caller', () async {
    const secrets = ['MADE-UP', '80433022', '137649199', _bvid, buvid, fingerprintId, 'grpc.biliapi.net', 'https:'];
    final answers = <FutureOr<HTTPResponse> Function(HTTPRequest)>[
      _Http.good,
      (request) => _Http.answer(request, 401),
      (request) => throw StateError('no route to ${request.url} for MADE-UP-ACCESS, aid 80433022'),
      _Http.good,
      (request) => _Http.answer(request, 200, body: utf8.encode('<html>80433022 MADE-UP-ACCESS</html>')),
      (request) => _Http.answer(request, 200, body: GrpcFrame.encode(utf8.encode('80433022'))),
      _Http.good,
      (request) => _Http.answer(request, 412),
    ];
    http.phone = (request) => answers.removeAt(0)(request);
    final told = <String>[];
    while (answers.isNotEmpty) {
      try {
        await client.onlineCount(aid: 80433022, bvid: _bvid, cid: 137649199);
      } catch (error) {
        told.add('$error');
      }
    }
    expect(told, hasLength(1), reason: 'only the 412 is the caller\'s');
    final lines = [for (final event in sink.events) '${event.msg} ${event.f.entries.map((e) => '$e').join(' ')}'];
    expect(lines, hasLength(8 + 4 + 2), reason: 'one a try, one a website call, the ticket dropped, all given up');
    expect(lines.join(), allOf(contains('online'), contains('StateError'), contains('TicketFailure')));
    for (final text in [...lines, ...told]) {
      for (final secret in secrets) {
        expect(text, isNot(contains(secret)));
      }
    }
  });
}
