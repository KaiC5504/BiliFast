import 'dart:convert';

import 'package:bili_core/api.dart';
import 'package:bili_core/devlog.dart';
import 'package:bili_core/shared.dart';
import 'package:bilifast/playback/playback_controller.dart';
import 'package:bilifast/player/bili_player.dart';
import 'package:bilifast/player/playback_clock.dart';
import 'package:bilifast/video/history_outbox.dart';
import 'package:bilifast/video/watch_reporter.dart';
import 'package:flutter_test/flutter_test.dart';

import '../playback/fakes.dart';
import '../support/fake_player.dart';

const mobilePath = '/x/report/heartbeat/mobile';
const historyPath = '/x/v2/history/report';
const webPath = '/x/click-interface/web/heartbeat';
const recentPath = '/x/web-interface/history/cursor';
const ok = '{"code":0,"message":"0","ttl":1}';
const bv = 'BV1GJ411x7h7';
const cid = 137649199;

const recommended = PlaySource(
  fromSpmid: 'tm.recommend.0.0',
  from: '7',
  trackId: 'TRACK.1.2.3',
  flowData: '{"flow_card_type":"av"}',
);

AppToken tokenOf(OfficialIdentity identity, {int mid = 7}) => AppToken(
  accessToken: 'ACCESS',
  refreshToken: 'REFRESH',
  mid: mid,
  expiresAt: DateTime.utc(2027, 4, 1),
  identity: identity,
);

late CannedHttp http;
late FakePlayer player;
late FakeEngine engine;
late ManualClock time;
late BiliClient client;
late PlaybackController controller;
late MemorySink logs;
late Logger logger;
late DateTime wall;
late double at;
var loggedIn = true;
final began = DateTime.utc(2026, 11, 12, 8);

/// A fresh open of [bv] under an iPhone token before each test, for the official reports' tests.
void useReporterRig() {
  setUp(() async {
    seen.clear();
    loggedIn = true;
    wall = began;
    at = 0;
    http = Canned.http()
      ..routes[mobilePath] = (200, ok)
      ..routes[historyPath] = (200, ok)
      ..routes[webPath] = (200, ok)
      ..routes[recentPath] = (200, '{"code":0,"message":"0","data":{"list":[]}}');
    player = FakePlayer();
    engine = FakeEngine();
    time = ManualClock(10000);
    final now = DateTime.fromMillisecondsSinceEpoch((Canned.deadline - 1000) * 1000);
    logs = MemorySink();
    logger = Logger(session: 'test')..add(logs);
    client = BiliClient(transport: http, cookies: CookieJar(Canned.cookies), now: () => now, logger: logger)
      ..appToken = tokenOf(OfficialIdentity.iphone);
    controller = PlaybackController(
      client: client,
      engine: engine,
      player: player,
      clock: time.clock,
      now: () => now,
      startTimer: FakeTimers().start,
      logger: logger,
    );
    await controller.openVideo(bv, cid: cid, start: 0);
  });
}

final seen = <int>[];

WatchReporter make({
  HistoryOutbox? outbox,
  PlaySource Function()? source,
  bool followed = false,
  bool onCard = false,
  PlaySource? cardSource,
}) => WatchReporter(
  controller: controller,
  client: client,
  loggedIn: () => loggedIn,
  onProgress: (bvid, cid, seconds) => seen.add(seconds),
  outbox: outbox,
  source: source,
  followed: followed,
  onCard: onCard,
  cardSource: cardSource,
  now: () => wall,
  logger: logger,
);

void emit(PlayerStatus status) => player.emit(StatusChanged(status));

/// Plays on to [seconds], the phone's clock moving as far.
void playTo(double seconds) {
  wall = wall.add(Duration(milliseconds: ((seconds - at) * 1000).round()));
  at = seconds;
  time.advance(PlaybackClock.jumpSettleMs);
  player.emit(PositionChanged(seconds: seconds, hostMs: time.clock.nowMs(), rate: 1));
}

/// A seek as the page's session makes it: the controller is told, then the reporter.
void seek(WatchReporter reporter, double seconds) {
  controller.userSeeked(seconds);
  reporter.seeked(seconds);
  at = seconds;
}

Map<String, String> form(HTTPRequest request) => Uri.splitQueryString(utf8.decode(request.body!));
List<Map<String, String>> beats() => [for (final request in http.to(mobilePath)) form(request)];
List<Map<String, String>> places() => [for (final request in http.to(historyPath)) form(request)];
List<String> official() => [
  for (final path in http.paths)
    if (path == mobilePath || path == historyPath) path,
];

/// What the end heartbeat says of the play: played, actually played, total, paused, last and furthest.
List<String?> times(Map<String, String> beat) => [
  beat['played_time'],
  beat['actual_played_time'],
  beat['total_time'],
  beat['paused_time'],
  beat['last_play_progress_time'],
  beat['max_play_progress_time'],
];

List<Map<String, Object>> reportLines() => [
  for (final event in logs.events)
    if (event.msg == 'watch report') {for (final MapEntry(:key, :value) in event.f.entries) key: value.toJson()},
];

Future<void> flush(HistoryOutbox outbox) => outbox.flush(
  client.heartbeat,
  recent: client.history,
  plays: WatchReporter.playSender(client, logger: logger),
);
