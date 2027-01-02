import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:bili_core/api.dart';
import 'package:bili_core/devlog.dart';
import 'package:bili_core/src/api/grpc_frame.dart';
import 'package:test/test.dart';

import '../danmaku/protobuf_writer.dart';
import 'own_space_fixtures.dart';
import 'space_api_test.dart' show spacePath;
import 'ticket_call_test.dart' show buvid, fieldsOf, fingerprintId, phone, textsOf, unpadded, vendorId;

const ticketHost = 'grpc.biliapi.net';
final start = DateTime.utc(2027, 1, 2, 3);

AppToken tokenOf({int mid = 7, OfficialIdentity identity = OfficialIdentity.iphone}) => AppToken(
  accessToken: 'MADE-UP-ACCESS-$mid',
  refreshToken: 'MADE-UP-REFRESH',
  mid: mid,
  expiresAt: DateTime.utc(2027, 4, 1),
  identity: identity,
);

int seconds(DateTime time) => time.millisecondsSinceEpoch ~/ 1000;

/// A made-up JWT ending at [end], told apart by [name].
String jwt(DateTime end, {String name = 'ONE'}) {
  String part(Object json) => base64Url.encode(utf8.encode(jsonEncode(json))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.${part({'exp': seconds(end), 'n': name})}.MADE-UP-$name';
}

Uint8List answerOf(String ticket, {DateTime? createdAt, int? ttl}) => GrpcFrame.encode(
  ProtobufWriter.of({1: ticket, 2: seconds(createdAt ?? start), 3: ttl ?? 28800, 4: Uint8List(0)}).data,
);

/// The official calls answer as [onCall] says, at once and well without it; the ticket's as [onTicket] says.
final class TicketHTTP implements HTTPTransport {
  FutureOr<HTTPResponse> Function(HTTPRequest request)? onTicket;
  FutureOr<HTTPResponse?> Function(HTTPRequest request)? onCall;
  final requests = <HTTPRequest>[];

  List<HTTPRequest> get asks => [
    for (final request in requests)
      if (request.url.host == ticketHost) request,
  ];

  @override
  Future<HTTPResponse> send(HTTPRequest request) async {
    requests.add(request);
    if (request.url.host == ticketHost) return await onTicket!(request);
    return await onCall?.call(request) ?? reply(utf8.encode(OwnSpaceFixtures.space));
  }

  static HTTPResponse refusal({int code = 0, int status = 200}) =>
      reply(utf8.encode('{"code":$code,"message":"MADE-UP","ttl":1}'), status: status);

  static HTTPResponse reply(List<int> body, {int status = 200, Map<String, String> headers = const {}}) =>
      HTTPResponse(status: status, headers: headers, body: Uint8List.fromList(body), finalURL: Uri.https(ticketHost));
}

void main() {
  late TicketHTTP http;
  late MemorySink sink;
  late DateTime now;
  late BiliClient client;
  late List<OfficialTicket?> changes;

  /// The log lines [logged] skips.
  late int before;

  setUp(() {
    http = TicketHTTP();
    sink = MemorySink();
    now = start;
    changes = [];
    before = 0;
    client =
        BiliClient(
            transport: http,
            cookies: CookieJar({'SESSDATA': 'MADE-UP-SESSION', 'bili_jct': 'MADE-UP-CSRF'}),
            now: () => now,
            logger: Logger(session: 'test')..add(sink),
          )
          ..loginIdentity = OfficialIdentity.iphone
          ..appToken = tokenOf()
          ..appBuvid = buvid
          ..appIdfv = vendorId
          ..phoneFacts = phone;
    client.ticketStore = TicketStore(client, fingerprintId: fingerprintId, onChanged: changes.add);
  });

  /// An official call, and the ticket's answer after it; the call's own request.
  Future<HTTPRequest> call({bool account = true}) async {
    account ? await client.ownSpace(mid: 7) : await client.space(mid: 8);
    final sent = http.requests.lastWhere((request) => request.url.path == spacePath);
    await pumpEventQueue();
    return sent;
  }

  List<Map<String, Object?>> logged(String msg) => [
    for (final event in sink.events.skip(before))
      if (event.msg == msg) (jsonDecode(event.encode()) as Map<String, Object?>)['f'] as Map<String, Object?>,
  ];

  void expectPlain(HTTPRequest request) {
    expect(request.headers.keys.where((name) => name.startsWith('x-bili-')), isEmpty);
  }

  void expectNoSecrets() {
    final log = sink.events.map((event) => event.encode()).join('\n');
    for (final leak in ['MADE-UP', buvid, fingerprintId, vendorId, vendorId.toUpperCase(), 'eyJ', 'identify_v1']) {
      expect(log, isNot(contains(leak)), reason: leak);
    }
  }

  test('the first call goes out without one and asks; the next carry it, with the mid only beside the token', () async {
    final ticket = jwt(start.add(const Duration(hours: 8)));
    http.onTicket = (_) => TicketHTTP.reply(answerOf(ticket));
    expectPlain(await call());
    final ask = http.asks.single;
    expect('${ask.url}', 'https://grpc.biliapi.net/bilibili.api.ticket.v1.Ticket/GetTicket');
    expect(ask.method, 'POST');
    expect(ask.headers['User-Agent'], allOf(contains('model/iPhone 15 Pro'), isNot(contains('ktor'))));
    expect(ask.headers.keys.map((name) => name.toLowerCase()), isNot(anyOf(contains('cookie'), contains('referer'))));

    final own = await call();
    expect(own.headers['x-bili-ticket'], ticket);
    expect(own.headers['x-bili-mid'], '7');
    final guest = await call(account: false);
    expect(guest.headers['x-bili-ticket'], ticket);
    expect(guest.headers.containsKey('x-bili-mid'), isFalse);

    expect(http.asks, hasLength(1));
    expect(changes.single!.value, ticket);
    expect(changes.single!.expiresAt, start.add(const Duration(hours: 8)));
    expect(changes.single!.mid, 7);
    expect('${changes.single}', isNot(contains(ticket)));
    expect(logged('ticket ok'), [
      {'hours': 8},
    ]);
    expectNoSecrets();
  });

  test("the end is the JWT's, or created_at and ttl for one without it", () async {
    http.onTicket = (_) => TicketHTTP.reply(answerOf(jwt(start.add(const Duration(hours: 5))), ttl: 60));
    await call();
    expect(changes.single!.expiresAt, start.add(const Duration(hours: 5)));

    client.ticketStore!.clear();
    http.onTicket = (_) =>
        TicketHTTP.reply(answerOf('MADE-UP-OPAQUE', createdAt: start.subtract(const Duration(hours: 1)), ttl: 7200));
    await call();
    expect(changes.last!.expiresAt, start.add(const Duration(hours: 1)));
    expect(changes.last!.value, 'MADE-UP-OPAQUE');
  });

  test('a three-part ticket whose claims say nothing ends by its ttl', () async {
    String claims(List<int> bytes) => 'MADE.${base64Url.encode(bytes).replaceAll('=', '')}.UP';
    for (final ticket in [
      'MADE.*.UP',
      claims([0xFF, 0xFE]),
      claims(utf8.encode('{"exp":')),
      claims(utf8.encode('[1]')),
      claims(utf8.encode('{"exp":"1"}')),
    ]) {
      client.ticketStore!.clear();
      http.onTicket = (_) => TicketHTTP.reply(answerOf(ticket, ttl: 7200));
      await call();
      expect(changes.last?.value, ticket);
      expect(changes.last?.expiresAt, start.add(const Duration(hours: 2)), reason: ticket);
    }
  });

  test("the ask names the store's fingerprint id, the launch's session and the phone's vendor id", () async {
    http.onTicket = (_) => TicketHTTP.reply(const [], status: 503);
    await call();
    final ask = http.asks.single;
    expect(textsOf(unpadded(ask.headers['x-bili-device-bin']!))[14], fingerprintId);
    expect(textsOf(unpadded(ask.headers['x-bili-fawkes-req-bin']!))[3], client.appSessionId);
    final context = fieldsOf(fieldsOf(GrpcFrame.decode(ask.body!))[1].$2 as Uint8List);
    final print = textsOf(context[1].$2 as Uint8List);
    expect((print[30], print[6]), (fingerprintId, vendorId.toUpperCase()));
  });

  test('it is renewed at 30 minutes, the old one sent meanwhile but never past its end', () async {
    final end = start.add(const Duration(hours: 8));
    final first = jwt(end);
    http.onTicket = (_) => TicketHTTP.reply(answerOf(first));
    await call();

    now = end.subtract(const Duration(minutes: 30, seconds: 1));
    expect((await call()).headers['x-bili-ticket'], first);
    expect(http.asks, hasLength(1));

    final gate = Completer<HTTPResponse>();
    http.onTicket = (_) => gate.future;
    now = end.subtract(const Duration(minutes: 30));
    expect((await call()).headers['x-bili-ticket'], first);
    expect(http.asks, hasLength(2));
    now = end.subtract(const Duration(seconds: 1));
    expect((await call()).headers['x-bili-ticket'], first);
    now = end;
    expectPlain(await call());
    expect(http.asks, hasLength(2), reason: 'one ask out at a time');

    final second = jwt(end.add(const Duration(hours: 8)), name: 'TWO');
    gate.complete(TicketHTTP.reply(answerOf(second)));
    await pumpEventQueue();
    expect((await call()).headers['x-bili-ticket'], second);
    expect(http.asks, hasLength(2));
  });

  test('a failed ask waits 10 minutes', () async {
    http.onTicket = (_) => TicketHTTP.reply(const [], status: 503);
    await call();
    now = start.add(const Duration(minutes: 9, seconds: 59));
    await call();
    expect(http.asks, hasLength(1));
    now = start.add(const Duration(minutes: 10));
    await call();
    expect(http.asks, hasLength(2));
  });

  test('a failed renewal keeps the ticket until its end', () async {
    final end = start.add(const Duration(hours: 8));
    http.onTicket = (_) => TicketHTTP.reply(answerOf(jwt(end)));
    await call();
    http.onTicket = (_) => TicketHTTP.reply(const [], status: 503);
    now = end.subtract(const Duration(minutes: 20));
    await call();
    expect(logged('ticket failed'), hasLength(1));
    now = end.subtract(const Duration(seconds: 1));
    expect((await call()).headers['x-bili-ticket'], jwt(end));
    expect(changes, hasLength(1));
    now = end;
    expectPlain(await call());
  });

  test('a wait begun while the clock was a day ahead ends once it is put right', () async {
    http.onTicket = (_) => TicketHTTP.reply(const [], status: 503);
    now = start.add(const Duration(days: 1));
    await call();
    await call();
    expect(http.asks, hasLength(1));
    now = start;
    await call();
    expect(http.asks, hasLength(2));
    await call();
    expect(http.asks, hasLength(2), reason: 'its own wait holds again');
  });

  group('a refused call', () {
    final ticket = jwt(start.add(const Duration(hours: 8)));
    late List<String> rejected;

    List<HTTPRequest> sent() => [
      for (final request in http.requests)
        if (request.url.host != ticketHost) request,
    ];

    /// The ticket held, and every call answered by [answer] while it carries one.
    Future<void> holdTicket(HTTPResponse Function() answer) async {
      http.onCall = null;
      http.onTicket = (_) => TicketHTTP.reply(answerOf(ticket));
      client.ticketStore!.clear();
      await call();
      http.onCall = (request) => request.headers.containsKey('x-bili-ticket') ? answer() : null;
      http.requests.clear();
      changes.clear();
      before = sink.events.length;
    }

    setUp(() {
      rejected = [];
      client.onAppTokenRejected = rejected.add;
    });

    final refusals = <(Map<String, int>, HTTPResponse Function())>[
      for (final code in [-101, -2]) ({'code': code}, () => TicketHTTP.refusal(code: code)),
      for (final status in [401, 403]) ({'status': status}, () => TicketHTTP.refusal(status: status)),
    ];
    final riskControl = <(Map<String, int>, HTTPResponse Function(), Matcher)>[
      for (final code in [-352, -412])
        (
          {'code': code},
          () => TicketHTTP.refusal(code: code),
          isA<BiliAPIError>().having((error) => error.code, 'code', code),
        ),
      ({'status': 412}, () => TicketHTTP.refusal(status: 412), equals(const BiliError.http(412))),
    ];

    for (final (reason, answer) in refusals) {
      test('with $reason drops the ticket and goes out once more without it, a read or a write', () async {
        final calls = <(String, Future<void> Function())>[
          (spacePath, () => client.ownSpace(mid: 7)),
          ('/x/v2/view/like', () => client.officialLike(aid: 1, on: true, source: PlaySource.related)),
        ];
        for (final (path, make) in calls) {
          await holdTicket(answer);
          await make();
          final [first, second] = sent();
          expect((first.url.path, second.url.path), (path, path));
          expect(second.method, first.method);
          expect(first.headers['x-bili-ticket'], ticket);
          expectPlain(second);
          expect(logged('ticket dropped'), [
            {'path': path, ...reason},
          ]);
          expect(logged('app token rejected'), isEmpty);
          expect(rejected, isEmpty);
          expect(client.appToken, isNotNull);
          expect(changes, [null]);
          expect(http.asks, isEmpty);
          expectNoSecrets();
        }
      });
    }

    for (final (reason, answer, error) in riskControl) {
      test('by risk control with $reason is not sent again, and the next goes without the ticket', () async {
        final calls = <(String, Future<void> Function())>[
          (spacePath, () => client.ownSpace(mid: 7)),
          ('/x/v2/view/like', () => client.officialLike(aid: 1, on: true, source: PlaySource.related)),
        ];
        for (final (path, make) in calls) {
          await holdTicket(answer);
          await expectLater(make(), throwsA(error));
          expect(sent().single.headers['x-bili-ticket'], ticket);
          expect(logged('ticket dropped'), [
            {'path': path, ...reason},
          ]);
          expect(rejected, isEmpty);
          expect(changes, [null]);

          await make();
          expect(sent(), hasLength(2));
          expectPlain(sent().last);
          expect(http.asks, isEmpty);
          expectNoSecrets();
        }
      });
    }

    test('refused again without the ticket, the token is reported once', () async {
      await holdTicket(() => TicketHTTP.refusal(code: -101));
      http.onCall = (_) => TicketHTTP.refusal(code: -101);
      await expectLater(client.ownSpace(mid: 7), throwsA(isA<BiliAPIError>()));
      expect(sent(), hasLength(2));
      expect(rejected, ['MADE-UP-ACCESS-7']);

      await expectLater(client.ownSpace(mid: 7), throwsA(isA<BiliAPIError>()));
      expect(sent(), hasLength(3), reason: 'one that carried no ticket goes out once');
      expect(rejected, hasLength(2));
      expectNoSecrets();
    });

    test('for another reason keeps the ticket and goes out once', () async {
      await holdTicket(() => TicketHTTP.refusal(code: -400));
      await expectLater(client.ownSpace(mid: 7), throwsA(isA<BiliAPIError>()));
      http.onCall = (_) => TicketHTTP.refusal(status: 500);
      await expectLater(client.ownSpace(mid: 7), throwsA(const BiliError.http(500)));
      expect(sent(), hasLength(2));
      expect(changes, isEmpty);
      expect(client.ticketStore!.current(), ticket);
    });

    test('beside another with the same ticket drops it once', () async {
      await holdTicket(() => TicketHTTP.refusal(code: -101));
      await Future.wait([client.ownSpace(mid: 7), client.space(mid: 8)]);
      expect(sent(), hasLength(4));
      expect(logged('ticket dropped'), hasLength(1));
      expect(changes, [null]);
    });

    test('whose answer comes late leaves the next ticket alone', () async {
      await holdTicket(() => TicketHTTP.refusal(code: -101));
      final late = Completer<HTTPResponse>();
      http.onCall = (request) => request.headers['x-bili-ticket'] == ticket ? late.future : null;
      final refused = client.ownSpace(mid: 7);
      final next = jwt(start.add(const Duration(hours: 16)), name: 'TWO');
      http.onTicket = (_) => TicketHTTP.reply(answerOf(next));
      now = start.add(const Duration(hours: 7, minutes: 45));
      final renewing = client.space(mid: 8);
      await pumpEventQueue();
      expect(client.ticketStore!.current(), next);
      late.complete(TicketHTTP.refusal(code: -101));
      await Future.wait([refused, renewing]);
      expectPlain(sent().last);
      expect(client.ticketStore!.current(), next);
      expect(changes.map((ticket) => ticket?.value), [next]);
      expect(logged('ticket dropped'), isEmpty);
    });

    test('keeps the next ask an hour away, and lets one on its way go', () async {
      await holdTicket(() => TicketHTTP.refusal(code: -101));
      now = start.add(const Duration(hours: 7, minutes: 45));
      final renewal = Completer<HTTPResponse>();
      http.onTicket = (_) => renewal.future;
      await client.ownSpace(mid: 7);
      expect(http.asks, hasLength(1));
      renewal.complete(TicketHTTP.reply(answerOf(jwt(now.add(const Duration(hours: 8)), name: 'TWO'))));
      await pumpEventQueue();
      expect(changes, [null]);

      final dropped = now;
      now = dropped.add(const Duration(minutes: 59, seconds: 59));
      expectPlain(await call());
      expect(http.asks, hasLength(1));
      now = dropped.add(const Duration(hours: 1));
      await call();
      expect(http.asks, hasLength(2));
    });
  });

  test('a ticket shorter than the renewal is not asked for again with every call', () async {
    http.onTicket = (_) => TicketHTTP.reply(answerOf(jwt(now.add(const Duration(minutes: 20)))));
    for (var i = 0; i < 3; i++) {
      await call();
    }
    expect(http.asks, hasLength(1));
    now = start.add(const Duration(minutes: 10));
    await call();
    expect(http.asks, hasLength(2));
  });

  test('whatever the ask runs into, the calls work, and the log says which', () async {
    final live = start.add(const Duration(hours: 8));
    final cases = <(FutureOr<HTTPResponse> Function(), Map<String, Object?>)>[
      (() => throw Exception('MADE-UP-URL'), {'error': '_Exception'}),
      (() => throw StateError('MADE-UP-BUG'), {'error': 'StateError'}),
      (() => TicketHTTP.reply(const [], status: 401), {'status': 401}),
      (() => TicketHTTP.reply(const [], headers: {'grpc-status': '16'}), {'grpc': 16}),
      (() => TicketHTTP.reply(const [], headers: {'grpc-status': 'MADE-UP'}), {'grpc': 'unreadable'}),
      (
        () => throw Exception('MADE-UP-URL [domain=NSURLErrorDomain, code=-1005]'),
        {'error': '_Exception', 'domain': 'NSURLErrorDomain', 'code': -1005},
      ),
      (() => TicketHTTP.reply(const []), {'cause': 'no status'}),
      (() => TicketHTTP.reply(const [], headers: {'grpc-status': '0'}), {'cause': 'no message'}),
      (() => TicketHTTP.reply(utf8.encode('0000[domain=MADE.UP, code=1]')), {'cause': 'cut short'}),
      (() => TicketHTTP.reply(const [2, 0, 0, 0, 1, 7]), {'cause': 'unknown flag'}),
      (() => TicketHTTP.reply(const [1, 0, 0, 0, 3, 7, 8, 9]), {'error': 'FormatException'}),
      (() => TicketHTTP.reply(GrpcFrame.encode([0x0A, 0x7F, 1])), {'error': 'ProtobufError'}),
      (() => TicketHTTP.reply(answerOf('')), {'cause': 'none'}),
      (() => TicketHTTP.reply(answerOf('MADE-UP\r\nheader: x')), {'cause': 'none'}),
      (() => TicketHTTP.reply(answerOf(jwt(start))), {'cause': 'already over'}),
      (() => TicketHTTP.reply(answerOf('MADE-UP', ttl: 1 << 60)), {'error': 'RangeError'}),
    ];
    for (final (reply, _) in cases) {
      client.ticketStore!.clear();
      http.onTicket = (_) => reply();
      await call();
      expectPlain(await call());
    }
    expect(http.asks, hasLength(cases.length));
    expect(logged('ticket failed'), [for (final (_, fields) in cases) fields]);
    expect(changes, isEmpty);

    client.ticketStore!.clear();
    http.onTicket = (_) => TicketHTTP.reply(answerOf(jwt(live)));
    await call();
    expect((await call()).headers['x-bili-ticket'], jwt(live), reason: 'the same store still gets one');
    expectNoSecrets();
  });

  test('a call does not wait for an ask that never ends', () async {
    http.onTicket = (_) => Completer<HTTPResponse>().future;
    expectPlain(await call());
    expectPlain(await call());
    expect(http.asks, hasLength(1));
  });

  test("another account's token neither sends the ticket nor takes one still on its way", () async {
    final end = start.add(const Duration(hours: 8));
    http.onTicket = (_) => TicketHTTP.reply(answerOf(jwt(end)));
    await call();
    final late = Completer<HTTPResponse>();
    http.onTicket = (_) => late.future;
    client.appToken = tokenOf(mid: 9);
    expectPlain(await call());
    expect(changes.last, isNull);
    expect(http.asks, hasLength(2), reason: "the first account's wait is not this one's");

    client.appToken = tokenOf(mid: 11);
    expectPlain(await call());
    late.complete(TicketHTTP.reply(answerOf(jwt(end, name: 'LATE'))));
    await pumpEventQueue();
    expect(changes, hasLength(2), reason: 'the late answer is let go');

    http.onTicket = (_) => TicketHTTP.reply(answerOf(jwt(end, name: 'THREE')));
    expectPlain(await call());
    final sent = await call();
    expect(sent.headers['x-bili-ticket'], jwt(end, name: 'THREE'));
    expect(sent.headers['x-bili-mid'], '11');
    expect(http.asks.map((ask) => ask.headers['x-bili-mid']), ['7', '9', '11']);
  });

  test("the same account's renewed token keeps the ticket", () async {
    final ticket = jwt(start.add(const Duration(hours: 8)));
    http.onTicket = (_) => TicketHTTP.reply(answerOf(ticket));
    await call();
    client.appToken = AppToken(
      accessToken: 'MADE-UP-RENEWED',
      refreshToken: 'MADE-UP-REFRESH',
      mid: 7,
      expiresAt: DateTime.utc(2027, 7, 1),
      identity: OfficialIdentity.iphone,
    );
    expect((await call()).headers['x-bili-ticket'], ticket);
    expect(http.asks, hasLength(1));
  });

  test('nothing is asked or sent without an iPhone token or a device id', () async {
    final saved = OfficialTicket(value: 'MADE-UP', expiresAt: start.add(const Duration(hours: 1)), mid: 7);
    client.ticketStore = TicketStore(client, fingerprintId: fingerprintId, saved: saved)..current();
    client.appToken = null;
    expectPlain(await call(account: false));
    client.appToken = tokenOf(identity: OfficialIdentity.android);
    expectPlain(await call());
    client.ticketStore = TicketStore(client, fingerprintId: fingerprintId);
    client.appToken = tokenOf();
    client.appBuvid = null;
    expectPlain(await call());
    expect(http.asks, isEmpty);
  });

  test("the last launch's ticket goes with the first call, and is renewed only when due", () async {
    final saved = OfficialTicket(value: 'MADE-UP', expiresAt: start.add(const Duration(minutes: 31)), mid: 7);
    client.ticketStore = TicketStore(client, fingerprintId: fingerprintId, saved: saved)..current();
    expect((await call()).headers['x-bili-ticket'], 'MADE-UP');
    expect(http.asks, isEmpty);

    http.onTicket = (_) => TicketHTTP.reply(answerOf(jwt(start.add(const Duration(hours: 9)))));
    now = start.add(const Duration(minutes: 1));
    client.ticketStore!.current();
    await pumpEventQueue();
    expect(http.asks, hasLength(1));
  });

  test('a kept ticket is read back whole or not at all', () {
    final ticket = OfficialTicket(value: 'MADE-UP', expiresAt: start, mid: 7);
    final back = OfficialTicket.fromJson(jsonDecode(jsonEncode(ticket.toJson())))!;
    expect((back.value, back.expiresAt, back.mid), ('MADE-UP', start, 7));
    for (final broken in [
      null,
      'MADE-UP',
      const <String, Object?>{},
      {...ticket.toJson(), 'value': ''},
      {...ticket.toJson(), 'value': 'a\nb'},
      {...ticket.toJson(), 'expires_at': '1'},
      {...ticket.toJson(), 'expires_at': 1 << 60},
      {...ticket.toJson()}..remove('mid'),
    ]) {
      expect(OfficialTicket.fromJson(broken), isNull, reason: '$broken');
    }
  });
}
