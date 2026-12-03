import 'dart:async';

import 'package:bili_core/api.dart';
import 'package:bili_core/devlog.dart';
import 'package:bili_core/engine.dart';
import 'package:bili_core/shared.dart';
import 'package:bilifast/offline/fake_offline_library.dart';
import 'package:bilifast/offline/page/offline_playback.dart';
import 'package:bilifast/playback/codec_memory.dart';
import 'package:bilifast/playback/playback_controller.dart';
import 'package:bilifast/playback/shared_engine.dart';
import 'package:bilifast/player/bili_player.dart';
import 'package:bilifast/player/playback_clock.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_player.dart';
import 'fakes.dart';

const bv = 'BV1GJ411x7h7';
const p1 = 137649199;
const p2 = 137649200;
const next = 'BV1Nx411c7mD';
const nextCid = 222;

const iosCapabilities = PlayerCapabilities(pictureInPicture: true, frameCapture: true, fastNeedsFile: true);

String master(String token) => 'load ${FakeEngine.masterOf(token)}';
String fast(String token) => 'load ${FakeEngine.fastOf(token)}';

VideoDetail nextDetail() => VideoDetail.fromJson({
  'bvid': next,
  'aid': 2,
  'title': '下一个',
  'owner': {'mid': 3, 'name': 'UP'},
  'pages': [
    {'cid': nextCid, 'page': 1, 'part': '', 'duration': 60},
  ],
});

/// Above 2.0× a player that needs the file (iOS) plays `prepareFast`'s plain file, and the playlists at 2.0× and
/// below; Windows plays every rate from the playlists.
void main() {
  late CannedHttp http;
  late FakeEngine engine;
  late FakePlayer player;
  late ManualClock time;
  late CodecMemory memory;
  late MemorySink logs;
  late DateTime now;
  late List<PlaybackController> made;

  setUp(() {
    http = Canned.http();
    engine = FakeEngine();
    player = FakePlayer(capabilities: iosCapabilities);
    time = ManualClock(10000);
    memory = CodecMemory();
    logs = MemorySink();
    now = DateTime.fromMillisecondsSinceEpoch((Canned.deadline - 1000) * 1000);
    made = [];
  });

  tearDown(() {
    for (final controller in made) {
      controller.dispose();
    }
  });

  PlaybackController make({PlaybackEngine? on, Future<PlaybackEngine> Function()? startEngine}) {
    final logger = Logger(session: 'test')..add(logs);
    final client = BiliClient(transport: http, cookies: CookieJar(Canned.cookies), now: () => now, logger: logger);
    final controller = PlaybackController(
      client: client,
      engine: on ?? engine,
      startEngine: startEngine,
      player: player,
      codecMemory: memory,
      clock: time.clock,
      now: () => now,
      startTimer: FakeTimers().start,
      logger: logger,
    );
    made.add(controller);
    return controller;
  }

  List<Map<String, Object?>> lines(String msg) => [
    for (final event in logs.events)
      if (event.msg == msg) {for (final MapEntry(:key, :value) in event.f.entries) key: value.toJson()},
  ];

  void at(double seconds) {
    time.advance(PlaybackClock.jumpSettleMs);
    player.emit(PositionChanged(seconds: seconds, hostMs: time.clock.nowMs(), rate: 1));
  }

  void playing() => player.emit(const StatusChanged(PlayerStatus.playing));

  /// Playing part 1 at [seconds], from its file at 3.0×.
  Future<PlaybackController> onFile({double seconds = 42}) async {
    final controller = make();
    await controller.openVideo(bv, cid: p1);
    playing();
    at(seconds);
    await controller.setRate(3.0);
    await settle();
    expect(player.loaded!.master, FakeEngine.fastOf('tok1'));
    playing();
    at(seconds);
    player.calls.clear();
    return controller;
  }

  group('the switch', () {
    test('3.0X on the playlists: 2.0 at once and the file asked, then the same second on the file at 3.0', () async {
      final controller = make();
      await controller.openVideo(bv, cid: p1);
      playing();
      at(42);
      player.calls.clear();
      final gate = engine.fastGate = Completer<void>();

      await controller.setRate(3.0);
      expect(player.calls, ['rate 2.0']);
      expect(engine.fastAsked, ['tok1']);
      expect(controller.rate, 3.0, reason: 'the panel shows the rate chosen');
      expect(controller.playerRate, 2.0);

      gate.complete();
      await settle();
      expect(player.calls, ['rate 2.0', fast('tok1'), 'rate 3.0']);
      expect(player.loaded!.startSeconds, closeTo(42, 1e-9));
      expect(player.loaded!.autoplay, isTrue);
      expect(controller.playerRate, 3.0);
      expect(engine.prepared, hasLength(1), reason: 'the same source: nothing is prepared again');
      expect(engine.released, isEmpty);
      expect(lines('load').last['file'], isTrue);
      expect(lines('fast file').single['switch'], isTrue);
    });

    test('a rate above 2.0 on the file is only a setRate', () async {
      final controller = await onFile();
      await controller.setRate(2.5);
      await controller.setRate(3.0);
      await settle();
      expect(player.calls, ['rate 2.5', 'rate 3.0']);
      expect(engine.fastAsked, ['tok1']);
    });

    for (final rate in [1.0, 2.0]) {
      test('${rate}X from the file: the playlists at the same second and that rate, put on the player', () async {
        final controller = await onFile(seconds: 50);
        await controller.setRate(rate);
        await settle();
        expect(player.calls, [master('tok1'), 'rate $rate'], reason: 'AVPlayer would keep 3.0 for the playlists');
        expect(player.loaded!.startSeconds, closeTo(50, 1e-9));
        expect(player.loaded!.autoplay, isTrue);
        expect(controller.playerRate, rate);
        expect(lines('load').last['file'], isFalse);
        expect(engine.prepared, hasLength(1));
      });
    }

    test('the next load at 1.0X puts nothing more: the player is back at 1.0', () async {
      final controller = await onFile();
      await controller.setRate(1.0);
      await settle();
      player.calls.clear();
      await controller.setQuality(80);
      await settle();
      expect(player.calls.last, master('tok2'));
    });

    test('a paused video stays paused through a switch either way', () async {
      final controller = make();
      await controller.openVideo(bv, cid: p1);
      playing();
      player.emit(const StatusChanged(PlayerStatus.paused));
      at(30);
      await controller.setRate(3.0);
      await settle();
      expect(player.loaded!.master, FakeEngine.fastOf('tok1'));
      expect(player.loaded!.autoplay, isFalse);
      expect(player.loaded!.startSeconds, closeTo(30, 1e-9));
      player.emit(const StatusChanged(PlayerStatus.paused));
      await controller.setRate(1.0);
      await settle();
      expect(player.loaded!.master, FakeEngine.masterOf('tok1'));
      expect(player.loaded!.autoplay, isFalse);
      expect(player.calls, isNot(contains('play')));
    });

    test('a switch is a reload: no new first frame, and the danmaku clock starts at the second', () async {
      final marks = <PlaybackMark>[];
      final controller = make();
      controller.marks.listen(marks.add);
      await controller.openVideo(bv, cid: p1);
      playing();
      at(42);
      await controller.setRate(3.0);
      await settle();
      expect(controller.clock.seconds, closeTo(42, 1e-9));
      playing();
      expect(controller.hasPlayed, isTrue);
      expect(lines('first frame'), hasLength(1));
      expect(marks.whereType<FirstFrame>(), hasLength(1));
      expect(controller.phase, PlaybackPhase.playing);
    });

    test('a known address loads the file directly, asked once for the token', () async {
      final controller = await onFile();
      await controller.setRate(1.0);
      await settle();
      player.calls.clear();
      await controller.setRate(3.0);
      await settle();
      expect(player.calls, [fast('tok1'), 'rate 3.0']);
      expect(engine.fastAsked, ['tok1']);
    });
  });

  group('the file not to be had', () {
    test('a failed ask: one warn line, the playlists stay at 2.0 for the token and it is not asked again', () async {
      engine.fastErrors.add(const PlaybackError(PlaybackErrorKind.noSource));
      final controller = make();
      await controller.openVideo(bv, cid: p1);
      playing();
      player.calls.clear();
      await controller.setRate(3.0);
      await settle();
      expect(player.calls, ['rate 2.0']);
      expect(lines('fast file failed, staying at 2x'), hasLength(1));
      expect(controller.playerRate, 2.0);
      expect(controller.rate, 3.0);

      await controller.setRate(1.0);
      await controller.setRate(3.0);
      await settle();
      expect(player.calls, ['rate 2.0', 'rate 1.0', 'rate 2.0']);
      expect(engine.fastAsked, ['tok1']);
      expect(lines('fast file failed, staying at 2x'), hasLength(1));
    });

    test('the file failing in the player: back to the playlists at 2.0, no codec blamed, not asked again', () async {
      final controller = await onFile(seconds: 60);
      player.emit(const PlayerFailed('解码失败', formatRejected: true));
      await settle();
      expect(player.calls, [master('tok1'), 'rate 2.0']);
      expect(player.loaded!.startSeconds, closeTo(60, 1e-9));
      expect(memory.failedKinds, isEmpty);
      expect(controller.phase, isNot(PlaybackPhase.failed));
      expect(lines('fast file failed, back to the playlists'), hasLength(1));
      expect(lines('codec failed'), isEmpty);

      await controller.setRate(1.0);
      await controller.setRate(3.0);
      await settle();
      expect(player.calls.last, 'rate 2.0');
      expect(engine.fastAsked, ['tok1']);
    });
  });

  group('a stale answer', () {
    test('after the part changed: the old file is never loaded, the new part asks its own', () async {
      final controller = make();
      await controller.openVideo(bv, cid: p1);
      playing();
      final gate = engine.fastGate = Completer<void>();
      await controller.setRate(3.0);
      await controller.openVideo(bv, cid: p2);
      expect(engine.fastAsked, ['tok1', 'tok2']);
      gate.complete();
      await settle();
      expect(player.calls, isNot(contains(fast('tok1'))));
      expect(player.loaded!.master, FakeEngine.fastOf('tok2'));
      expect(lines('fast file failed, staying at 2x'), isEmpty, reason: 'the released token\'s answer is no one\'s');
    });

    test('after the rate came down: nothing loads, and the address serves the next 3.0X', () async {
      final controller = make();
      await controller.openVideo(bv, cid: p1);
      playing();
      final gate = engine.fastGate = Completer<void>();
      await controller.setRate(3.0);
      await controller.setRate(1.0);
      player.calls.clear();
      gate.complete();
      await settle();
      expect(player.calls, isEmpty);
      expect(lines('fast file').single['switch'], isFalse);
      await controller.setRate(3.0);
      await settle();
      expect(player.calls, [fast('tok1'), 'rate 3.0']);
    });
  });

  group('every load path at 3.0X: the playlists at 2.0, then the file', () {
    test('a new part', () async {
      final controller = await onFile();
      final gate = engine.fastGate = Completer<void>();
      await controller.openVideo(bv, cid: p2);
      expect(player.calls, containsAllInOrder([master('tok2'), 'rate 2.0']));
      expect(player.calls, isNot(contains('rate 3.0')));
      expect(engine.released, contains('tok1'));
      expect(controller.playerRate, 2.0);
      gate.complete();
      await settle();
      expect(player.calls.sublist(player.calls.length - 2), [fast('tok2'), 'rate 3.0']);
    });

    test('a quality change', () async {
      final controller = await onFile();
      await controller.setQuality(80);
      await settle();
      expect(player.calls, containsAllInOrder([master('tok2'), 'rate 2.0', fast('tok2'), 'rate 3.0']));
      expect(engine.fastAsked, ['tok1', 'tok2']);
    });

    test('a mode change', () async {
      final controller = await onFile();
      await controller.setMode(PlaybackMode.direct);
      await settle();
      expect(engine.prepared.last.mode, PlaybackMode.direct);
      expect(player.calls, containsAllInOrder([master('tok2'), 'rate 2.0', fast('tok2'), 'rate 3.0']));
    });

    test('a direct source hears its playhead only while its file plays: the engine paces the file by it', () async {
      final controller = await onFile();
      await controller.setMode(PlaybackMode.direct);
      await settle();
      expect(player.loaded!.master, FakeEngine.fastOf('tok2'));
      engine.playheads.clear();
      time.advance(PlaybackController.engineFeedMs);
      at(50);
      expect(engine.playheads.map((reading) => (reading.token, reading.seconds)), [('tok2', 50.0)]);
      expect(engine.buffers.where((report) => report.token == 'tok2'), isEmpty);
      await controller.setRate(1.0);
      await settle();
      expect(player.loaded!.master, FakeEngine.masterOf('tok2'));
      engine.playheads.clear();
      time.advance(PlaybackController.engineFeedMs);
      at(55);
      expect(engine.playheads, isEmpty);
    });

    test('the local server restarted', () async {
      final controller = await onFile();
      engine.restartOnEnsure = true;
      await controller.appResumed();
      await settle();
      expect(player.calls, containsAllInOrder([master('tok2'), 'rate 2.0', fast('tok2'), 'rate 3.0']));
    });

    test('BTR failing on the playlists goes direct, and the direct source is asked for its file', () async {
      final controller = make();
      await controller.openVideo(bv, cid: p1);
      playing();
      final gate = engine.fastGate = Completer<void>();
      await controller.setRate(3.0);
      player.emit(const PlayerFailed('网络连接失败', domain: 'NSURLErrorDomain', code: -1005));
      await settle();
      expect(controller.fellBack, isTrue);
      expect(player.loaded!.master, FakeEngine.masterOf('tok2'));
      expect(engine.fastAsked, ['tok1', 'tok2']);
      gate.complete();
      await settle();
      expect(player.loaded!.master, FakeEngine.fastOf('tok2'));
      expect(player.calls.last, 'rate 3.0');
    });

    test('a story warm taken by its open', () async {
      now = DateTime.fromMillisecondsSinceEpoch((Canned.deadline - 3 * 3600) * 1000);
      final controller = await onFile();
      await controller.warm(next, cid: nextCid, detail: nextDetail());
      await controller.openVideo(next, cid: nextCid);
      await settle();
      expect(lines('load').where((line) => line['warm'] == 'hit'), hasLength(1));
      expect(player.calls, containsAllInOrder([master('tok2'), 'rate 2.0', fast('tok2'), 'rate 3.0']));
    });

    test('a 离线缓存 part', () async {
      final library = FakeOfflineLibrary.demo();
      final controller = make();
      await controller.setRate(3.0);
      await controller.openLocal(() async => localVideoOf((await library.playback(7003))!));
      await settle();
      expect(player.calls, containsAllInOrder([master('local1'), 'rate 2.0', fast('local1'), 'rate 3.0']));
    });
  });

  test('a player that plays 3× from the playlists (Windows) never asks for the file', () async {
    player = FakePlayer();
    final controller = make();
    await controller.openVideo(bv, cid: p1);
    playing();
    await controller.setRate(3.0);
    await controller.openVideo(bv, cid: p2);
    await settle();
    expect(player.calls, containsAllInOrder(['rate 3.0', master('tok2'), 'rate 3.0']));
    expect(player.calls, isNot(contains('rate 2.0')));
    expect(engine.fastAsked, isEmpty);
    expect(controller.playerRate, 3.0);
    expect(lines('load').last.containsKey('file'), isFalse);
  });

  group('on the shared engine', () {
    late SharedEngine shared;

    setUp(() {
      shared = SharedEngine(() async => engine, logger: Logger(session: 'test')..add(logs));
    });

    test('a token released while its file is made leaves the engine running for the other pages', () async {
      final controller = make(on: await shared.lease(), startEngine: shared.lease);
      await controller.openVideo(bv, cid: p1);
      playing();
      final gate = engine.fastGate = Completer<void>();
      await controller.setRate(3.0);
      await controller.openVideo(bv, cid: p2);
      expect(engine.released, contains('tok1'));
      gate.complete();
      await settle();
      expect(shared.running, same(engine));
      expect(engine.disposed, isFalse);
      expect(player.loaded!.master, FakeEngine.fastOf('tok2'));
    });

    test('a lease let go while its file is made leaves the engine running', () async {
      final controller = make(on: await shared.lease(), startEngine: shared.lease);
      await controller.openVideo(bv, cid: p1);
      playing();
      final gate = engine.fastGate = Completer<void>();
      await controller.setRate(3.0);
      made.remove(controller);
      controller.dispose();
      await settle();
      gate.complete();
      await settle();
      expect(shared.running, same(engine));
      expect(engine.disposed, isFalse);
    });

    test('an engine that is gone is still taken for gone', () async {
      final controller = make(on: await shared.lease(), startEngine: shared.lease);
      await controller.openVideo(bv, cid: p1);
      playing();
      engine.closed = true;
      await controller.setRate(3.0);
      await settle();
      expect(shared.running, isNull);
    });
  });
}
