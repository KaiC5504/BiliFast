import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:typed_data';

import 'package:bili_core/api.dart' hide SearchPage;
import 'package:bili_core/danmaku.dart' show ProtobufReader;
import 'package:bili_core/devlog.dart';
import 'package:bili_core/shared.dart';
import 'package:bilifast/account/app_auth.dart';
import 'package:bilifast/account/keychain_store.dart';
import 'package:bilifast/app/app_environment.dart';
import 'package:bilifast/app/app_scope.dart';
import 'package:bilifast/app/route_observer.dart';
import 'package:bilifast/home/feed_big_card.dart';
import 'package:bilifast/home/feed_exposure.dart';
import 'package:bilifast/home/feed_inline_player.dart';
import 'package:bilifast/home/feed_model.dart';
import 'package:bilifast/home/home_page.dart';
import 'package:bilifast/home/main_shell.dart';
import 'package:bilifast/home/recent_store.dart';
import 'package:bilifast/playback/playback_controller.dart';
import 'package:bilifast/search/fake_search_api.dart';
import 'package:bilifast/video/fake_page_api.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app/fake_keychain.dart';
import '../playback/fakes.dart';
import '../support/fake_player.dart';
import '../support/look_alike.dart';
import 'fake_login_gate.dart';
import 'feed_fakes.dart';

const _frame = Duration(milliseconds: 16);
const _big = 'BV1GJ411x7h7';
const _fingerprint = '00112233445566778899AABBCCDDEEFF202701020304050123456789ABCDEF0E';

const _show = 'tm.recommend.feed-card.0.show';
const _stay = 'tm.recommend.feed-card.duration.show';
const _tap = 'tm.recommend.main-card.0.click';
const _bar = 'tm.recommend.refresh-bar.0.show';
const _page = 'tm.recommend.0.0.pv';

/// An event as it went out: [own] its keys and values, [page] a page's start, end and the page before it.
typedef _Sent = ({
  String id,
  String lane,
  int serial,
  int at,
  int numberedAt,
  int sentAt,
  Map<String, String> own,
  ({int start, int end, String from})? page,
});

/// 推荐's counting from the grid to the bytes sent: the real page, log and frames, over made-up cards and a fake network.
void main() {
  late FeedHttp http;
  late _Wire wire;
  late BiliClient reporter;

  setUp(() {
    http = FeedHttp();
    wire = _Wire();
    FeedInlineChoices.reset();
    HomePage.feedMinimumRefresh = Duration.zero;
    HomePage.precacheCover = (context, url, size) async => true;
    HomePage.precacheBigCover = (context, url, size) async => true;
    final exposure = HomePage.feedExposure;
    addTearDown(() {
      HomePage.feedMinimumRefresh = FeedModel.minimumRefresh;
      HomePage.precacheCover = (context, url, size) async => false;
      HomePage.precacheBigCover = FeedBigCardView.precacheCover;
      HomePage.feedExposure = exposure;
      FeedInlineChoices.reset();
    });
  });

  /// [count] cards `BV1<prefix>0` on, all of the answer [track].
  List<Map<String, Object?>> answer(String prefix, int count, String track) => [
    for (var i = 0; i < count; i++) officialItem('BV1$prefix$i', trackId: track),
  ];

  Future<void> show(WidgetTester tester) async {
    showAsPhone(tester);
    final clock = tester.binding.clock;
    final logger = Logger(session: 'test');
    final token = AppToken(
      accessToken: 'ACCESS',
      refreshToken: 'REFRESH',
      mid: 7,
      expiresAt: DateTime.utc(2099),
      identity: OfficialIdentity.iphone,
    );
    // A client of its own for the log, since the page's goes by the PC's clock and not the test's.
    reporter = BiliClient(transport: wire, cookies: CookieJar(), now: clock.now, logger: logger)
      ..appToken = token
      ..appBuvid = 'Y00001234567890ABCDEF0123456789ABCDEF';
    reporter
      ..ticketStore = TicketStore(
        reporter,
        fingerprintId: _fingerprint,
        saved: OfficialTicket(value: 'TICKET', expiresAt: DateTime.utc(2099), mid: 7),
      )
      ..eventLog = EventLog(
        reporter,
        fingerprintId: _fingerprint,
        firstLaunch: DateTime.utc(2027, 1, 2),
        serial: 1,
        onSerial: (_) {},
        wanted: () => true,
      );
    HomePage.feedExposure = (_) => FeedExposure(log: FeedEventLog(reporter), now: clock.now);
    final environment = await AppEnvironment.load(
      keychain: FakeKeychain(const StoredCookies(Canned.cookies)),
      http: http,
      logger: logger,
    );
    environment.client
      ..appToken = token
      ..appBuvid = reporter.appBuvid;
    await environment.refreshAccount();
    final now = DateTime.fromMillisecondsSinceEpoch((Canned.deadline - 1000) * 1000);
    final playback = AppPlayback(
      () async => PlaybackController(
        client: environment.client,
        engine: FakeEngine(),
        player: FakePlayer(),
        clock: ManualClock(10000).clock,
        now: () => now,
        startTimer: FakeTimers().start,
        logger: logger,
      ),
    );
    addTearDown(playback.dispose);
    final services = AppServices(
      environment: environment,
      playback: playback,
      recents: await RecentStore.load(null, logger: logger),
      loginGate: FakeLoginGate(),
      pageApi: FakePageApi(),
      searchApi: FakeSearchApi(defaultWord: '词'),
      appAuth: FakeAppAuth(),
    );
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [pageRoutes],
        builder: (context, child) => AppScope(services: services, child: child!),
        home: const MainShell(),
      ),
    );
  }

  Finder card(String bvid) => find.byKey(ValueKey('feed-card-$bvid'));

  Future<void> frames(WidgetTester tester, [int count = 100]) async {
    for (var i = 0; i < count; i++) {
      await tester.pump(_frame);
    }
  }

  /// A drag at 1500 px/s, held still at the end so nothing flings.
  Future<void> drag(WidgetTester tester, double dy) async {
    final gesture = await tester.startGesture(tester.getCenter(find.byKey(const ValueKey('feed'))));
    final steps = (dy.abs() / 24).round();
    for (var i = 1; i <= steps; i++) {
      await gesture.moveBy(Offset(0, 24 * dy.sign), timeStamp: _frame * i);
      await tester.pump(_frame);
    }
    await gesture.moveBy(Offset.zero, timeStamp: _frame * steps + const Duration(milliseconds: 300));
    await gesture.up(timeStamp: _frame * steps + const Duration(milliseconds: 400));
    await frames(tester);
  }

  Future<void> background(WidgetTester tester, Duration stay) async {
    for (final state in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump(stay);
    for (final state in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
  }

  List<_Sent> sent() => List.of(wire.sent)..sort((a, b) => a.serial.compareTo(b.serial));

  String nameOf(_Sent event) => '${event.own['param']}@${event.own['track_id']}';

  /// What no phone could send otherwise, over every event so far.
  void possible() {
    final shown = <String>{};
    final over = <String, int>{};
    final stays = <({int start, int end})>[];
    var before = (serial: 0, at: 0);
    var pageOver = 0;
    for (final event in sent()) {
      expect(event.serial, before.serial + 1, reason: 'a number missing or used twice');
      expect(event.at, greaterThanOrEqualTo(before.at), reason: '${event.id} out of order');
      before = (serial: event.serial, at: event.at);
      expect(event.numberedAt, greaterThanOrEqualTo(event.at));
      expect(event.sentAt, greaterThanOrEqualTo(event.numberedAt));
      expect(event.lane, event.id.endsWith('.show') ? 'realtime' : 'unrealtime');
      switch (event.id) {
        case _show:
          expect(shown.add(nameOf(event)), isTrue, reason: 'shown twice');
        case _stay:
          final name = nameOf(event);
          final start = int.parse(event.own['card_start_time']!);
          final end = int.parse(event.own['card_end_time']!);
          expect(shown, contains(name), reason: 'a stay with no show');
          expect(end, greaterThan(start));
          expect(start, greaterThanOrEqualTo(over[name] ?? 0), reason: "a card's stays overlap");
          over[name] = end;
          stays.add((start: start, end: end));
        case _page:
          final page = event.page!;
          expect(page.end, greaterThan(page.start));
          expect(page.start, greaterThan(pageOver));
          for (final stay in stays) {
            expect(stay.start, greaterThanOrEqualTo(page.start), reason: 'on screen before 推荐 was');
            expect(stay.end, lessThanOrEqualTo(page.end), reason: 'on screen after 推荐 was');
          }
          stays.clear();
          pageOver = page.end;
      }
    }
    expect(stays, isEmpty, reason: 'a stay outside every page');
  }

  testWidgets('a sitting in 推荐 goes out whole: the first screen, a scroll, a pull, both cards, the background', (
    tester,
  ) async {
    http.officialNext.add([officialItem(_big, goto: 'inline_av_v2', trackId: 't1'), ...answer('a', 20, 't1')]);
    await show(tester);
    await frames(tester, 260);
    final first = sent();
    expect(first.map((event) => event.id).toSet(), {_show}, reason: 'sent by its own timer');
    expect(first.map((event) => event.own['is_shouping']).toSet(), {'1'});
    expect(first.map((event) => event.own['position']), [for (var i = 1; i <= first.length; i++) '$i']);

    await drag(tester, -600);
    await drag(tester, 600);
    await tester.tap(find.descendant(of: card(_big), matching: find.byKey(const ValueKey('big-card-open'))));
    await frames(tester);
    await tester.tap(find.byKey(const ValueKey('video-back')));
    await frames(tester);

    http.officialNext.add(answer('n', 8, 't2'));
    await drag(tester, 300);
    await drag(tester, -900);
    await drag(tester, 900);
    await tester.tap(card('BV1n0'));
    await frames(tester);
    await tester.tap(find.byKey(const ValueKey('video-back')));
    await frames(tester);
    await background(tester, const Duration(hours: 5));
    await frames(tester);
    await background(tester, const Duration(seconds: 1));
    reporter.eventLog!.dispose();

    possible();
    final events = sent();
    expect(
      [
        for (final event in events)
          if (event.id == _tap) event.own['track_id'],
      ],
      ['t1', 't2'],
    );
    expect(events.where((event) => event.id == _bar), isNotEmpty);
    expect(
      [
        for (final event in events)
          if (event.page case final page?) page.from,
      ],
      ['', FeedExposure.videoPage, FeedExposure.videoPage, ''],
    );
    final longest = [
      for (final event in events)
        if (event.page case final page?) page.end - page.start,
    ];
    expect(longest, everyElement(lessThan(60000)), reason: 'five hours away are in no stay');
  });
}

/// Takes the log's batches and reads them without the code that writes them.
class _Wire implements HTTPTransport {
  final sent = <_Sent>[];

  @override
  Future<HTTPResponse> send(HTTPRequest request) async {
    sent.addAll(_read(request.url.pathSegments.last, Uint8List.fromList(gzip.decode(request.body!))));
    return HTTPResponse(status: 200, headers: {}, body: utf8.encode('ok'), finalURL: request.url);
  }

  static List<_Sent> _read(String lane, Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    final events = <_Sent>[];
    int length(int at) => data.getUint32(at) & 0x7FFFFFFF;
    for (var at = 0; at < bytes.length;) {
      final end = at + 9 + length(at + 4);
      at += 9;
      for (var pair = 0; pair < 5; pair++) {
        at += 1 + bytes[at];
        at += 4 + length(at);
      }
      final fields = _fields(Uint8List.sublistView(bytes, at, end));
      final one = Map.fromEntries(fields.map((field) => MapEntry(field.$1, field.$2)));
      final page = one[10] == null ? null : Map.fromEntries(_fields(one[10]!).map((f) => MapEntry(f.$1, f.$2)));
      events.add((
        id: utf8.decode(one[1]! as Uint8List),
        lane: lane,
        serial: one[8]! as int,
        at: one[5]! as int,
        numberedAt: one[15]! as int,
        sentAt: one[16]! as int,
        own: {
          for (final (number, value) in fields)
            if (number == 13)
              if (_fields(value) case [(1, final Uint8List key), (2, final Uint8List text)])
                utf8.decode(key): utf8.decode(text),
        },
        page: page == null
            ? null
            : (
                start: page[6]! as int,
                end: page[7]! as int,
                from: switch (page[1]) {
                  final Uint8List name => utf8.decode(name),
                  _ => '',
                },
              ),
      ));
      at = end;
    }
    return events;
  }

  /// A message's fields in order: ints as they are, the rest as bytes.
  static List<(int, Object)> _fields(Object message) {
    final reader = ProtobufReader(message as Uint8List);
    return [
      for (var next = reader.next(); next != null; next = reader.next())
        (next.field, next.wireType == 0 ? reader.varint() : reader.lengthDelimited()),
    ];
  }
}
