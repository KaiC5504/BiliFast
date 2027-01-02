import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:bili_core/api.dart';
import 'package:bili_core/devlog.dart';
import 'package:test/test.dart';

import 'ticket_call_test.dart' show buvid, fingerprintId;

const _bvid = 'BV1GJ411x7h7';
const _online = '/x/player/online/total';
const _rpc = '/bilibili.app.playeronline.v1.PlayerOnline/PlayerOnline';

/// Answers the website's call with `7`, and the iPhone app's as [phone] says.
final class _Http implements HTTPTransport {
  final asked = <HTTPRequest>[];
  FutureOr<HTTPResponse> Function(HTTPRequest request) phone = (request) => answer(request, 200);

  static HTTPResponse answer(HTTPRequest request, int status, {Map<String, String> headers = const {}}) =>
      HTTPResponse(status: status, headers: headers, body: Uint8List(0), finalURL: request.url);

  List<String> get paths => [for (final request in asked) request.url.path];

  @override
  Future<HTTPResponse> send(HTTPRequest request) async {
    asked.add(request);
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
    skip: 'waits for PlayerOnline',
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
  });
}
