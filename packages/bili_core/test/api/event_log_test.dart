import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:bili_core/api.dart';
import 'package:bili_core/devlog.dart';
import 'package:test/test.dart';

import 'event_frame_test.dart' show SentEvent, firstLaunch, readBatch;
import 'ticket_call_test.dart' show buvid, fingerprintId, phone, textsOf, vendorId;
import 'ticket_store_test.dart' show TicketHTTP, answerOf, jwt, start, ticketHost, tokenOf;

const firstSerial = 880000;
const mid = 70001;

/// The server's answer to a batch it took.
final taken = utf8.encode('ok');

final class FakeTimer implements Timer {
  FakeTimer(this.due, this.run);

  final DateTime due;
  final void Function() run;

  @override
  bool isActive = true;

  @override
  int get tick => 0;

  @override
  void cancel() => isActive = false;
}

void main() {
  late TicketHTTP http;
  late MemorySink sink;
  late DateTime now;
  late BiliClient client;
  late EventLog log;
  late List<FakeTimer> timers;
  late List<int> serials;
  late bool wanted;

  /// Timers made in here wait for [elapse]; one of no length is the event queue's own. Made in the test's own zone, so
  /// an error nothing catches fails the test.
  late Zone zone;

  Future<void> settle() => zone.run(pumpEventQueue);

  Future<void> elapse(Duration time) async {
    final end = now.add(time);
    while (true) {
      final due = timers.where((timer) => timer.isActive && !timer.due.isAfter(end)).toList()
        ..sort((a, b) => a.due.compareTo(b.due));
      if (due.isEmpty) break;
      now = due.first.due;
      due.first.isActive = false;
      zone.run(due.first.run);
      await settle();
    }
    now = end;
    await settle();
  }

  EventLog logFrom(int serial, {void Function(int next)? onSerial, bool Function()? want}) => EventLog(
    client,
    fingerprintId: fingerprintId,
    firstLaunch: firstLaunch,
    serial: serial,
    onSerial: onSerial ?? serials.add,
    wanted: want ?? () => wanted,
  );

  setUp(() {
    zone = Zone.current.fork(
      specification: ZoneSpecification(
        createTimer: (self, parent, zone, duration, run) {
          if (duration == Duration.zero) return parent.createTimer(zone, duration, run);
          final timer = FakeTimer(now.add(duration), run);
          timers.add(timer);
          return timer;
        },
      ),
    );
    http = TicketHTTP()..onCall = (_) => TicketHTTP.reply(taken);
    sink = MemorySink();
    now = start;
    timers = [];
    serials = [];
    wanted = true;
    client =
        BiliClient(
            transport: http,
            cookies: CookieJar({'SESSDATA': 'MADE-UP-SESSION', 'bili_jct': 'MADE-UP-CSRF'}),
            now: () => now,
            logger: Logger(session: 'test')..add(sink),
          )
          ..loginIdentity = OfficialIdentity.iphone
          ..appToken = tokenOf(mid: mid)
          ..appBuvid = buvid
          ..appIdfv = vendorId
          ..phoneFacts = phone;
    client.ticketStore = TicketStore(
      client,
      fingerprintId: fingerprintId,
      saved: OfficialTicket(value: 'MADE-UP-TICKET', expiresAt: start.add(const Duration(hours: 8)), mid: mid),
    );
    log = logFrom(firstSerial);
  });

  List<List<Object?>> logged() => [
    for (final event in sink.events)
      if (event.msg.startsWith('events ')) [event.msg, (jsonDecode(event.encode()) as Map<String, Object?>)['f']],
  ];

  // After every path here.
  tearDown(() {
    final text = [for (final event in sink.events) '${event.msg} ${jsonDecode(event.encode())['f']}'].join('\n');
    for (final leak in ['MADE', 'made', '标题', buvid, fingerprintId, vendorId, 'eyJ', '$mid', '8800', '8802', 'http']) {
      expect(text, isNot(contains(leak)), reason: leak);
    }
  });

  AppEvent eventOf(AppEventKind kind, [String name = '']) => AppEvent(
    id: 'tm.made.up.${kind.name}',
    kind: kind,
    at: now,
    fields: {'track_id': 'MADE-UP-TRACK', 'title': '标题', 'name': name},
    page: kind == AppEventKind.page ? PageStay(start: now, end: now) : null,
  );

  void add([AppEventKind kind = AppEventKind.show, int count = 1]) {
    for (var i = 0; i < count; i++) {
      zone.run(() => log.add(eventOf(kind)));
    }
  }

  Future<void> flush() => zone.run(() => log.flush());

  List<HTTPRequest> sends() => [
    for (final request in http.requests)
      if (request.url.host != ticketHost) request,
  ];
  List<SentEvent> eventsOf(HTTPRequest request) => readBatch(request.body!);
  List<int> serialsOf(HTTPRequest request) => [for (final event in eventsOf(request)) event.fields[8]! as int];
  List<int> numbers(int from, int count) => [for (var i = 0; i < count; i++) firstSerial + from + i];
  String laneOf(HTTPRequest request) => request.url.pathSegments.last;
  const wait = Duration(seconds: 3);

  test('a batch carries the newer calls\' headers, the ticket, the mid and its own count', () async {
    add();
    add();
    await elapse(wait);
    final sent = sends().single;
    expect('${sent.url}', 'https://dataflow.biliapi.com/log/pbmobile/realtime?ios');
    expect(sent.method, 'POST');
    expect(sent.headers, {
      'User-Agent':
          'bili-universal/92301100 CFNetwork/1.0 Darwin/25.4.0 os/ios model/iPhone 15 Pro mobi_app/iphone '
          'build/92301100 osVer/26.4.1 network/2 channel/pink_overseas request_type/ktor',
      'engine': 'ignet_http',
      'Accept-Charset': 'UTF-8',
      'Accept': 'application/json',
      'Content-Type': 'application/octet-stream',
      'Content-Encoding': 'gzip',
      'app-key': 'iphone',
      'env': 'prod',
      'buvid': buvid,
      'session_id': client.appSessionId,
      'x-bili-ticket': 'MADE-UP-TICKET',
      'x-bili-mid': '$mid',
      'neuron-events': '2',
      'is-kmp-neuron': '1',
      'x-bili-redirect': '1',
    });
    expect(logged(), [
      [
        'events sent',
        {'lane': 'realtime', 'count': 2, 'ms': 0},
      ],
    ]);
  });

  test('an event keeps when it was made, numbered and sent, and its launch\'s id', () async {
    final event = eventOf(AppEventKind.click);
    now = now.add(const Duration(milliseconds: 7));
    zone.run(() => log.add(event));
    await elapse(wait);
    add(AppEventKind.click);
    await elapse(wait);
    final [first, second] = sends();
    final fields = eventsOf(first).single.fields;
    final ms = start.millisecondsSinceEpoch;
    expect([fields[5], fields[15], fields[16]], [ms, ms + 7, ms + 3007]);
    expect(eventsOf(first).single.own, event.fields);

    String launchOf(HTTPRequest request) => eventsOf(request).single.launch['start_session_id']!;

    expect(launchOf(first), matches(RegExp(r'^[0-9a-f]{8}$')));
    expect(launchOf(second), launchOf(first));
    for (final request in [first, second]) {
      final device = textsOf(eventsOf(request).single.fields[2]! as Uint8List);
      expect((device[9], device[14]), (firstLaunch.millisecondsSinceEpoch, fingerprintId));
    }
  });

  test('shows go by one address, clicks and pages by the other, each 3 s after its first', () async {
    add();
    await elapse(const Duration(seconds: 1));
    add(AppEventKind.click);
    add();
    await elapse(const Duration(milliseconds: 1999));
    expect(sends(), isEmpty);
    await elapse(const Duration(milliseconds: 1));
    expect(laneOf(sends().single), 'realtime');
    expect(serialsOf(sends().single), [firstSerial, firstSerial + 2]);
    add(AppEventKind.page);
    await elapse(const Duration(seconds: 1));
    expect(sends(), hasLength(2));
    expect(laneOf(sends().last), 'unrealtime');
    expect(serialsOf(sends().last), [firstSerial + 1, firstSerial + 3]);

    await elapse(const Duration(minutes: 1));
    expect(sends(), hasLength(2), reason: 'nothing waits, nothing is sent');
  });

  test('30 go at once and the rest right after, one send at a time', () async {
    for (final kind in [AppEventKind.show, AppEventKind.click]) {
      http.requests.clear();
      final answers = <Completer<HTTPResponse>>[];
      http.onCall = (_) => (answers..add(Completer())).last.future;
      final from = kind == AppEventKind.show ? 0 : 65;
      add(kind, 65);
      await elapse(wait);
      expect(sends(), hasLength(1), reason: 'the next waits for the answer');
      for (var i = 0; i < 3; i++) {
        answers[i].complete(TicketHTTP.reply(taken));
        await settle();
      }
      expect(
        [for (final send in sends()) serialsOf(send)],
        [numbers(from, 30), numbers(from + 30, 30), numbers(from + 60, 5)],
      );
      expect([for (final send in sends()) send.headers['neuron-events']], ['30', '30', '5']);
    }
  });

  test('what comes during a send goes after it, in order', () async {
    final answer = Completer<HTTPResponse>();
    http.onCall = (_) => answer.future;
    add();
    await elapse(wait);
    add();
    await elapse(const Duration(seconds: 1));
    add();
    await elapse(const Duration(seconds: 5));
    expect(sends(), hasLength(1));
    http.onCall = (_) => TicketHTTP.reply(taken);
    answer.complete(TicketHTTP.reply(taken));
    await settle();
    expect([for (final send in sends()) serialsOf(send)], [numbers(0, 1), numbers(1, 2)]);
    expect((logged().first[1]! as Map)['ms'], 6000);
  });

  test("what comes during a send that ends soon still waits its own 3 s", () async {
    final answer = Completer<HTTPResponse>();
    http.onCall = (_) => answer.future;
    add();
    await elapse(wait);
    add();
    answer.complete(TicketHTTP.reply(taken));
    await elapse(const Duration(milliseconds: 2999));
    expect(sends(), hasLength(1));
    await elapse(const Duration(milliseconds: 1));
    expect(serialsOf(sends().last), [firstSerial + 1]);
  });

  test('a batch that failed goes again ahead of what came meanwhile', () async {
    final answer = Completer<HTTPResponse>();
    http.onCall = (_) => answer.future;
    add(AppEventKind.show, 2);
    await elapse(wait);
    add();
    http.onCall = (_) => TicketHTTP.reply(taken);
    answer.completeError(Exception('MADE-UP'));
    await settle();
    await elapse(wait);
    expect(serialsOf(sends().last), numbers(0, 3));
  });

  test('without a ticket what waits is not timed again: the next event or a flush tries', () async {
    http.onTicket = (_) => Completer<HTTPResponse>().future;
    client.ticketStore = TicketStore(client, fingerprintId: fingerprintId);
    void ticketComes() => client.ticketStore = TicketStore(
      client,
      fingerprintId: fingerprintId,
      saved: OfficialTicket(value: 'MADE-UP', expiresAt: start.add(const Duration(hours: 8)), mid: mid),
    );
    bool timed() => timers.any((timer) => timer.isActive);

    add(AppEventKind.click);
    await elapse(wait);
    expect(timed(), isFalse);
    await flush();
    expect(timed(), isFalse);
    expect(http.asks, hasLength(1));

    ticketComes();
    await elapse(const Duration(hours: 1));
    expect(sends(), isEmpty);
    await flush();
    expect(serialsOf(sends().single), [firstSerial]);

    client.ticketStore = TicketStore(client, fingerprintId: fingerprintId);
    add(AppEventKind.click);
    await elapse(wait);
    expect(timed(), isFalse);
    ticketComes();
    add();
    await elapse(wait);
    expect(
      {for (final send in sends().skip(1)) laneOf(send): serialsOf(send)},
      {
        'unrealtime': [firstSerial + 1],
        'realtime': [firstSerial + 2],
      },
      reason: "an event on one lane takes the other's along",
    );
  });

  test('without a ticket a batch waits for one', () async {
    final ticket = Completer<HTTPResponse>();
    http.onTicket = (_) => ticket.future;
    client.ticketStore = TicketStore(client, fingerprintId: fingerprintId);
    add();
    await elapse(const Duration(seconds: 10));
    expect(sends(), isEmpty);
    expect(http.asks, hasLength(1));
    ticket.complete(TicketHTTP.reply(answerOf(jwt(start.add(const Duration(hours: 8))))));
    await settle();
    await flush();
    expect(serialsOf(sends().single), [firstSerial]);
    expect(sends().single.headers['x-bili-ticket'], jwt(start.add(const Duration(hours: 8))));
  });

  test('with no ticket store nothing goes out and nothing breaks', () async {
    client.ticketStore = null;
    add();
    await elapse(const Duration(seconds: 10));
    await flush();
    expect(http.requests, isEmpty);
  });

  test('300 wait at most on both lanes together, the oldest dropped', () async {
    http.onTicket = (_) => Completer<HTTPResponse>().future;
    client.ticketStore = TicketStore(client, fingerprintId: fingerprintId);
    add(AppEventKind.click, 2);
    add(AppEventKind.show, 299);
    add(AppEventKind.click, 4);
    await elapse(wait);
    expect(logged(), [
      [
        'events dropped',
        {'count': 5, 'why': 'too many'},
      ],
    ]);
    client.ticketStore = TicketStore(
      client,
      fingerprintId: fingerprintId,
      saved: OfficialTicket(value: 'MADE-UP', expiresAt: start.add(const Duration(hours: 8)), mid: mid),
    );
    await flush();
    final sent = [for (final send in sends()) ...serialsOf(send)]..sort();
    expect(sent, numbers(5, 300));
  });

  test('300 wait at most after a failed batch goes back too, its own oldest dropped', () async {
    final answer = Completer<HTTPResponse>();
    http.onCall = (_) => answer.future;
    add(AppEventKind.show, 30);
    await elapse(wait);
    expect(serialsOf(sends().single), numbers(0, 30));
    add(AppEventKind.show, 290);
    http.requests.clear();
    http.onCall = (_) => TicketHTTP.reply(taken);
    answer.completeError(Exception('MADE-UP'));
    await settle();
    await elapse(wait);
    expect([for (final send in sends()) ...serialsOf(send)], numbers(20, 300));
    expect(logged()[1], [
      'events dropped',
      {'count': 20, 'why': 'too many'},
    ]);
  });

  test('a network failure keeps the batch for one more try, with the same numbers', () async {
    http.onCall = (request) => throw Exception('MADE-UP ${request.url}');
    add(AppEventKind.show, 2);
    await elapse(wait);
    expect(sends(), hasLength(1));
    http.onCall = (_) => TicketHTTP.reply(taken);
    add();
    await elapse(const Duration(milliseconds: 2999));
    expect(sends(), hasLength(1), reason: 'not before the next timer');
    await elapse(const Duration(milliseconds: 1));
    expect([for (final send in sends()) serialsOf(send)], [numbers(0, 2), numbers(0, 3)]);
    expect(eventsOf(sends().last).first.fields[16], now.millisecondsSinceEpoch);
    expect(logged(), [
      [
        'events failed',
        {'lane': 'realtime', 'count': 2, 'error': '_Exception'},
      ],
      [
        'events sent',
        {'lane': 'realtime', 'count': 3, 'ms': 0},
      ],
    ]);
  });

  test('failing twice drops the batch, and only it', () async {
    http.onCall = (_) => throw StateError('MADE-UP 标题 $buvid');
    add(AppEventKind.click);
    await elapse(wait);
    add(AppEventKind.click);
    await elapse(wait);
    expect(logged(), [
      [
        'events failed',
        {'lane': 'unrealtime', 'count': 1, 'error': 'StateError'},
      ],
      [
        'events failed',
        {'lane': 'unrealtime', 'count': 2, 'error': 'StateError'},
      ],
      [
        'events dropped',
        {'count': 1, 'why': 'network'},
      ],
    ]);
    http.onCall = (_) => TicketHTTP.reply(taken);
    await elapse(wait);
    expect(serialsOf(sends().last), [firstSerial + 1]);
    await elapse(const Duration(minutes: 1));
    expect(sends(), hasLength(3));
  });

  for (final (name, status, body) in [
    for (final status in [204, 403, 412, 500]) ('a $status', status, 'MADE-UP'),
    ('a 412 that says ok', 412, 'ok'),
    ('a 200 with a code', 200, '{"code":-412}'),
    ('a 200 with nothing in it', 200, ''),
    ('a 200 with a page', 200, '<!DOCTYPE html><html><body>MADE-UP</body></html>'),
    ('a 200 with more than ok', 200, 'ok, MADE-UP'),
  ]) {
    test('$name ends it until the next launch', () async {
      http.onCall = (_) => TicketHTTP.reply(utf8.encode(body), status: status);
      add(AppEventKind.show, 31);
      add(AppEventKind.click);
      expect(log.on, isTrue);
      await zone.run(() => log.flush());
      await settle();
      expect(log.on, isFalse);
      // The click was on its way already; the 31st show never left.
      expect(sends(), hasLength(2));
      expect(logged(), [
        [
          'events refused',
          {'lane': 'realtime', 'count': 30, 'status': status, 'bytes': body.length},
        ],
        [
          'events dropped',
          {'count': 1, 'why': 'refused'},
        ],
      ]);

      http.onCall = (_) => TicketHTTP.reply(taken);
      add();
      await elapse(const Duration(hours: 1));
      await flush();
      expect(sends(), hasLength(2));
      expect(logged(), hasLength(2));
      expect(timers.where((timer) => timer.isActive), isEmpty);
      expect(client.ticketStore!.current(), 'MADE-UP-TICKET', reason: "the calls' ticket is not its to drop");
      expect(http.asks, isEmpty);
    });
  }

  test("a network failure answered after the other lane's refusal is not tried again", () async {
    final shows = Completer<HTTPResponse>();
    http.onCall = (request) => laneOf(request) == 'realtime' ? shows.future : TicketHTTP.reply([], status: 403);
    add();
    add(AppEventKind.click);
    await elapse(wait);
    expect(log.on, isFalse);
    shows.completeError(Exception('MADE-UP'));
    await elapse(const Duration(minutes: 1));
    expect(sends(), hasLength(2));
  });

  test("another account's events are never sent under this one", () async {
    add(AppEventKind.show, 2);
    add(AppEventKind.click);
    client.appToken = tokenOf(mid: 70002);
    client.ticketStore = TicketStore(
      client,
      fingerprintId: fingerprintId,
      saved: OfficialTicket(value: 'MADE-UP-TWO', expiresAt: start.add(const Duration(hours: 8)), mid: 70002),
    );
    add();
    await elapse(wait);
    final sent = sends().single;
    expect(serialsOf(sent), [firstSerial + 3]);
    expect(sent.headers['x-bili-mid'], '70002');
    expect(utf8.decode(eventsOf(sent).single.fields[4]! as List<int>), '70002');
    expect(logged().first, [
      'events dropped',
      {'count': 3, 'why': 'account'},
    ]);
  });

  test('logged out before the send, its events are dropped', () async {
    for (final token in [null, tokenOf(mid: mid, identity: OfficialIdentity.android)]) {
      client.appToken = tokenOf(mid: mid);
      add();
      client.appToken = token;
      await elapse(const Duration(minutes: 1));
      expect(logged().last, [
        'events dropped',
        {'count': 1, 'why': 'account'},
      ]);
    }
    expect(http.requests, isEmpty);
  });

  test('switched off by the send, all that waits is dropped; switched on again it goes on', () async {
    add();
    add(AppEventKind.click);
    wanted = false;
    expect(log.on, isFalse);
    add();
    await elapse(wait);
    expect(sends(), isEmpty);
    expect(logged(), [
      [
        'events dropped',
        {'count': 2, 'why': 'switched off'},
      ],
    ]);
    wanted = true;
    add();
    await elapse(wait);
    expect(serialsOf(sends().single), [firstSerial + 2]);
  });

  test('it is on only under an iPhone token with a device id', () async {
    expect(log.on, isTrue);
    client.appBuvid = null;
    expect(log.on, isFalse);
    client.appBuvid = buvid;
    client.appToken = tokenOf(mid: mid, identity: OfficialIdentity.android);
    expect(log.on, isFalse);
    add();
    client.appToken = null;
    expect(log.on, isFalse);
    add();
    await elapse(wait);
    expect(http.requests, isEmpty);
    expect(serials, isEmpty);
    expect(logged(), isEmpty);
  });

  test('numbers are set aside 200 at a time, before the first is used, and never used twice', () async {
    final used = <int>[];
    http.onCall = (request) {
      used.addAll(serialsOf(request));
      return TicketHTTP.reply(taken);
    };
    expect(serials, isEmpty);
    add();
    expect(serials, [firstSerial + 200]);
    add(AppEventKind.click, 199);
    expect(serials, [firstSerial + 200]);
    add();
    expect(serials, [firstSerial + 200, firstSerial + 400]);
    await elapse(wait);

    log = logFrom(serials.last);
    add(AppEventKind.show, 3);
    expect(serials.last, firstSerial + 600);
    await elapse(wait);
    expect(used, hasLength(204));
    expect(used.toSet(), hasLength(204));
    expect(used..sort(), [...numbers(0, 201), ...numbers(400, 3)]);
  });

  test('numbers that cannot be kept end the log: none of the block is used, and nothing tries again', () async {
    var tries = 0;
    void keep(int next) {
      tries += 1;
      if (tries > 1) throw StateError('MADE-UP');
      serials.add(next);
    }

    log = logFrom(firstSerial, onSerial: keep);
    add(AppEventKind.show, 200);
    await elapse(wait);
    add(AppEventKind.show, 3);
    expect(log.on, isFalse);
    await elapse(wait);
    await flush();
    expect([for (final send in sends()) ...serialsOf(send)], numbers(0, 200));
    expect(serials, [firstSerial + 200]);
    expect(tries, 2);
    expect(logged().last, [
      'events dropped',
      {'count': 1, 'why': 'numbers', 'error': 'StateError'},
    ]);
  });

  test('a caller whose own callbacks throw hears nothing of it', () async {
    log = logFrom(firstSerial, onSerial: (_) => throw StateError('MADE-UP'));
    add();
    expect(logged(), [
      [
        'events dropped',
        {'count': 1, 'why': 'numbers', 'error': 'StateError'},
      ],
    ]);
    var broken = false;
    log = logFrom(firstSerial, want: () => broken ? throw StateError('MADE-UP') : true);
    add();
    broken = true;
    expect(log.on, isFalse);
    add();
    await elapse(wait);
    await flush();
    expect(sends(), isEmpty);
    expect(logged().last, [
      'events dropped',
      {'count': 1, 'why': 'error', 'error': 'StateError'},
    ]);
  });

  test('flush sends both lanes at once and ends when they have', () async {
    final answers = <Completer<HTTPResponse>>[];
    http.onCall = (_) => (answers..add(Completer())).last.future;
    add(AppEventKind.show, 31);
    add(AppEventKind.click);
    var ended = false;
    unawaited(flush().then((_) => ended = true));
    await settle();
    expect([for (final send in sends()) laneOf(send)], ['realtime', 'unrealtime']);
    answers[1].complete(TicketHTTP.reply(taken));
    answers[0].complete(TicketHTTP.reply(taken));
    await settle();
    expect(ended, isFalse, reason: 'the 31st show is still out');
    answers[2].complete(TicketHTTP.reply(taken));
    await settle();
    expect(ended, isTrue);
    await elapse(const Duration(minutes: 1));
    expect(sends(), hasLength(3), reason: 'the timers went with it');
  });

  test('flush takes what came during a send too', () async {
    final answer = Completer<HTTPResponse>();
    http.onCall = (_) => answer.future;
    add();
    await elapse(wait);
    add();
    final flushed = flush();
    http.onCall = (_) => TicketHTTP.reply(taken);
    answer.complete(TicketHTTP.reply(taken));
    await flushed;
    expect([for (final send in sends()) serialsOf(send)], [numbers(0, 1), numbers(1, 1)]);
  });

  test('flush ends when a send fails or nothing waits', () async {
    await flush();
    expect(http.requests, isEmpty);
    http.onCall = (_) => throw Exception('MADE-UP');
    add();
    await flush();
    http.onCall = (_) => TicketHTTP.reply(taken);
    await elapse(wait);
    expect(serialsOf(sends().last), [firstSerial]);
  });

  test('disposed of with a send out, nothing follows whatever the answer', () async {
    for (final fails in [true, false]) {
      http.requests.clear();
      log = logFrom(firstSerial);
      final answer = Completer<HTTPResponse>();
      http.onCall = (_) => answer.future;
      add(AppEventKind.show, 31);
      await elapse(wait);
      add(AppEventKind.click);
      log.dispose();
      expect(log.on, isFalse);
      expect(timers.where((timer) => timer.isActive), isEmpty);
      expect(logged().last, [
        'events dropped',
        {'count': 2, 'why': 'disposed'},
      ]);
      fails ? answer.completeError(Exception('MADE-UP')) : answer.complete(TicketHTTP.reply([], status: 403));
      add();
      await elapse(const Duration(minutes: 1));
      await flush();
      expect(sends(), hasLength(1));
      expect(logged().where((line) => line.first == 'events refused'), isEmpty);
      expect(timers.where((timer) => timer.isActive), isEmpty);
    }
  });
}
