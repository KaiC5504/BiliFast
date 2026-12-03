import 'dart:async';

import 'package:bili_core/api.dart';
import 'package:bili_core/devlog.dart';
import 'package:bili_core/engine.dart';
import 'package:bili_core/shared.dart';
import 'package:bilifast/playback/codec_memory.dart';
import 'package:bilifast/playback/playback_controller.dart';
import 'package:bilifast/player/bili_player.dart';
import 'package:bilifast/player/playback_clock.dart';
import 'package:bilifast/video/page_session.dart';
import 'package:bilifast/video/player_prefs.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_player.dart';
import 'fakes.dart';

const bv = 'BV1GJ411x7h7';
const p1 = 137649199;
const p2 = 137649200;

const iosCapabilities = PlayerCapabilities(pictureInPicture: true, frameCapture: true, fastNeedsFile: true);

String master(String token) => 'load ${FakeEngine.masterOf(token)}';
String fast(String token) => 'load ${FakeEngine.fastOf(token)}';

const _names = {
  127: '超高清 8K',
  126: '杜比视界',
  125: '真彩 HDR',
  120: '超清 4K',
  116: '高清 1080P60',
  112: '高清 1080P+',
  80: '高清 1080P',
  64: '高清 720P',
};

/// A playurl answer offering [ids], one HEVC stream each, signed until [Canned.deadline].
String playUrlOf(List<int> ids) {
  String stream(int id) {
    final codecs = id == 126 ? 'dvh1.08.07' : 'hvc1.1.6.L153.90';
    return '{"id":$id,'
        '"baseUrl":"https://upos-sz-mirrorcos.bilivideo.com/v/$id.m4s?deadline=${Canned.deadline}&upsig=a",'
        '"backupUrl":[],"bandwidth":${id * 100000},"mimeType":"video/mp4","codecs":"$codecs","width":1920,'
        '"height":1080,"SegmentBase":{"Initialization":"0-1000","indexRange":"1001-1600"},"codecid":12}';
  }

  return '{"code":0,"message":"0","ttl":1,"data":{"quality":${ids.first},"accept_quality":[${ids.join(',')}],'
      '"accept_description":[${ids.map((id) => '"${_names[id]}"').join(',')}],'
      '"dash":{"duration":712,"video":[${ids.map(stream).join(',')}],'
      '"audio":[{"id":30280,"baseUrl":"https://upos-sz-mirrorcos.bilivideo.com/a/30280.m4s?deadline=${Canned.deadline}'
      '&upsig=a","backupUrl":[],"bandwidth":320000,"mimeType":"audio/mp4","codecs":"mp4a.40.2",'
      '"SegmentBase":{"Initialization":"0-907","indexRange":"908-1491"},"codecid":0}]}}}';
}

/// On iOS a part above 1080P60 plays at it above 2.0× (the file at 4K is past the phone's decoder at 3×), and at the
/// user's quality again at 2.0× and below; Windows and cached parts play what they play.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CannedHttp http;
  late FakeEngine engine;
  late FakePlayer player;
  late ManualClock time;
  late MemorySink logs;
  late DateTime now;
  late List<PlaybackController> made;

  setUp(() {
    http = Canned.http()..routes[Canned.playUrlPath] = (200, playUrlOf([120, 116, 80]));
    engine = FakeEngine();
    player = FakePlayer(capabilities: iosCapabilities);
    time = ManualClock(10000);
    logs = MemorySink();
    now = DateTime.fromMillisecondsSinceEpoch((Canned.deadline - 1000) * 1000);
    made = [];
  });

  tearDown(() {
    for (final controller in made) {
      controller.dispose();
    }
  });

  Logger logger() => Logger(session: 'test')..add(logs);

  BiliClient client() =>
      BiliClient(transport: http, cookies: CookieJar(Canned.cookies), now: () => now, logger: logger());

  PlaybackController make({int quality = 120}) {
    final controller = PlaybackController(
      client: client(),
      engine: engine,
      player: player,
      quality: quality,
      codecMemory: CodecMemory(),
      clock: time.clock,
      now: () => now,
      startTimer: FakeTimers().start,
      logger: logger(),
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

  List<int> preparedQualities() => [for (final request in engine.prepared) request.choice.video.id];

  /// Part 1 playing at [seconds] at the controller's quality, 1.0X.
  Future<PlaybackController> playingAt({int quality = 120, double seconds = 42}) async {
    final controller = make(quality: quality);
    await controller.openVideo(bv, cid: p1);
    playing();
    at(seconds);
    player.calls.clear();
    return controller;
  }

  /// Part 1 from 4K at 1.0X to 3.0X, settled on the 1080P60 file.
  Future<PlaybackController> capped({double seconds = 42}) async {
    final controller = await playingAt(seconds: seconds);
    await controller.setRate(3.0);
    await settle();
    expect(player.loaded!.master, FakeEngine.fastOf('tok2'));
    playing();
    at(seconds);
    player.calls.clear();
    return controller;
  }

  test('4K at 1.0X to 3.0X: one reload at 1080P60 on the playlists at 2.0, then its file; nothing of 4K asked',
      () async {
    final controller = await playingAt();
    expect(controller.playing!.quality, 120);
    final gate = engine.fastGate = Completer<void>();

    await controller.setRate(3.0);
    await settle();
    expect(player.calls, [master('tok2'), 'rate 2.0']);
    expect(player.loaded!.startSeconds, closeTo(42, 1e-9));
    expect(player.loaded!.autoplay, isTrue);
    expect(controller.playing!.quality, 116, reason: 'the label names what plays from the pick on');
    expect(controller.playerRate, 2.0);

    gate.complete();
    await settle();
    expect(player.calls, [master('tok2'), 'rate 2.0', fast('tok2'), 'rate 3.0']);
    expect(engine.fastAsked, ['tok2'], reason: 'never a file of the 4K token');
    expect(preparedQualities(), [120, 116]);
    expect(engine.released, ['tok1']);
    expect(http.to(Canned.playUrlPath), hasLength(1), reason: 'chosen from the answer in hand');
    expect(controller.selectedQuality, 120);
    expect(controller.phase, PlaybackPhase.playing, reason: 'a reload: the picture plays on');
    expect(lines('fast cap'), [
      {'on': true, 'from': 120, 'to': 116},
    ]);
  });

  test('back to 1.0X: the same second at 4K again, at 1.0', () async {
    final controller = await capped(seconds: 50);
    await controller.setRate(1.0);
    await settle();
    expect(player.calls, [master('tok3'), 'rate 1.0']);
    expect(player.loaded!.startSeconds, closeTo(50, 1e-9));
    expect(preparedQualities(), [120, 116, 120]);
    expect(controller.playing!.quality, 120);
    expect(engine.fastAsked, ['tok2']);
    expect(http.to(Canned.playUrlPath), hasLength(1));
    expect(lines('fast cap').last, {'on': false, 'from': 116, 'to': 120});
  });

  test('2.0X from the cap is the user\'s quality too', () async {
    final controller = await capped();
    await controller.setRate(2.0);
    await settle();
    expect(player.calls, [master('tok3'), 'rate 2.0']);
    expect(controller.playing!.quality, 120);
  });

  test('rates above 2.0 on the capped file are only setRates', () async {
    final controller = await capped();
    await controller.setRate(2.5);
    await controller.setRate(3.0);
    await settle();
    expect(player.calls, ['rate 2.5', 'rate 3.0']);
    expect(engine.prepared, hasLength(2));
    expect(lines('fast cap'), hasLength(1));
  });

  test('1080P60 at 3.0X: no reload, the file of the token playing', () async {
    http.routes[Canned.playUrlPath] = (200, playUrlOf([116, 80]));
    final controller = await playingAt();
    await controller.setRate(3.0);
    await settle();
    expect(player.calls, ['rate 2.0', fast('tok1'), 'rate 3.0']);
    await controller.setRate(1.0);
    await settle();
    expect(player.calls, ['rate 2.0', fast('tok1'), 'rate 3.0', master('tok1'), 'rate 1.0']);
    expect(engine.prepared, hasLength(1));
    expect(lines('fast cap'), isEmpty);
  });

  test('a quality chosen under 1080P60 is never touched', () async {
    final controller = await playingAt(quality: 80);
    await controller.setRate(3.0);
    await settle();
    expect(player.calls, ['rate 2.0', fast('tok1'), 'rate 3.0']);
    expect(preparedQualities(), [80]);
  });

  for (final (qn, name) in [(127, '8K'), (126, '杜比视界'), (125, '真彩 HDR')]) {
    test('$name is capped to 1080P60 and comes back', () async {
      http.routes[Canned.playUrlPath] = (200, playUrlOf([qn, 120, 116, 80]));
      final controller = await playingAt(quality: qn);
      expect(controller.playing!.quality, qn);
      await controller.setRate(3.0);
      await settle();
      expect(player.loaded!.master, FakeEngine.fastOf('tok2'));
      expect(preparedQualities(), [qn, 116]);
      expect(lines('fast cap').single, {'on': true, 'from': qn, 'to': 116});
      await controller.setRate(1.0);
      await settle();
      expect(controller.playing!.quality, qn);
      expect(controller.selectedQuality, qn);
    });
  }

  for (final (ids, expected) in [
    ([120, 112, 80], 112),
    ([120, 80, 64], 80),
  ]) {
    test('a part offering ${ids.join('/')} caps to $expected, the next one down', () async {
      http.routes[Canned.playUrlPath] = (200, playUrlOf(ids));
      final controller = await playingAt();
      await controller.setRate(3.0);
      await settle();
      expect(preparedQualities(), [120, expected]);
      expect(player.loaded!.master, FakeEngine.fastOf('tok2'));
      expect(lines('fast cap').single, {'on': true, 'from': 120, 'to': expected});
    });
  }

  test('a new part at 3.0X starts capped, and so does an open at 3.0X: the answer still asked at the user\'s quality',
      () async {
    final controller = await capped();
    await controller.openVideo(bv, cid: p2);
    await settle();
    expect(preparedQualities(), [120, 116, 116]);
    expect(engine.fastAsked, ['tok2', 'tok3']);
    expect(player.calls, containsAllInOrder([master('tok3'), 'rate 2.0', fast('tok3'), 'rate 3.0']));
    expect(http.to(Canned.playUrlPath).last.url.queryParameters['qn'], '120');
    expect(lines('fast cap'), hasLength(2), reason: 'one line for each part it holds down');

    final other = make();
    await other.setRate(3.0);
    await other.openVideo(bv, cid: p1);
    await settle();
    expect(preparedQualities().last, 116);
    expect(engine.fastAsked.last, 'tok4');
    expect(player.loaded!.master, FakeEngine.fastOf('tok4'));
  });

  test('a quality picked at 3.0X is saved as picked and plays capped', () async {
    final controller = await capped();
    await controller.setQuality(125);
    await settle();
    expect(controller.selectedQuality, 125);
    expect(preparedQualities().last, 116);
  });

  group('a rate change while the capped reload prepares ends on the latest rate', () {
    test('back to 1.0X: 4K at 1.0, no file asked', () async {
      final controller = await playingAt();
      final preparing = engine.prepareGate = Completer<void>();
      unawaited(controller.setRate(3.0));
      await settle();
      unawaited(controller.setRate(1.0));
      await settle();
      expect(controller.playing!.quality, 120);
      engine.prepareGate = null;
      preparing.complete();
      await settle();
      expect(preparedQualities(), [120, 116, 120]);
      expect(engine.released, containsAll(['tok1', 'tok2']));
      expect(player.calls, [master('tok3')], reason: 'the player never left 1.0');
      expect(controller.playerRate, 1.0);
      expect(engine.fastAsked, isEmpty);
    });

    test('2.5X: the capped reload goes on to its file at 2.5', () async {
      final controller = await playingAt();
      final preparing = engine.prepareGate = Completer<void>();
      unawaited(controller.setRate(3.0));
      await settle();
      await controller.setRate(2.5);
      await settle();
      engine.prepareGate = null;
      preparing.complete();
      await settle();
      expect(preparedQualities(), [120, 116]);
      expect(engine.fastAsked, ['tok2']);
      expect(player.loaded!.master, FakeEngine.fastOf('tok2'));
      expect(player.calls.last, 'rate 2.5');
    });

    test('3.0X while the initial 4K prepare is out: that prepare is dropped, never switched to a file', () async {
      final controller = make();
      final preparing = engine.prepareGate = Completer<void>();
      unawaited(controller.openVideo(bv, cid: p1));
      await settle();
      expect(preparedQualities(), [120]);
      await controller.setRate(3.0);
      await settle();
      engine.prepareGate = null;
      preparing.complete();
      await settle();
      expect(preparedQualities(), [120, 116]);
      expect(engine.released, ['tok1']);
      expect(engine.fastAsked, ['tok2']);
      expect(player.loaded!.master, FakeEngine.fastOf('tok2'));
    });
  });

  test('Windows plays 4K at 3.0X from the playlists: never capped', () async {
    player = FakePlayer();
    final controller = await playingAt();
    await controller.setRate(3.0);
    await controller.openVideo(bv, cid: p2);
    await settle();
    expect(preparedQualities(), [120, 120]);
    expect(engine.fastAsked, isEmpty);
    expect(controller.playing!.quality, 120);
    expect(lines('fast cap'), isEmpty);
  });

  test('a 离线缓存 part at 4K is never capped: its one stream, to its file', () async {
    final controller = make();
    final stream = DashStream(
      id: 120,
      baseURL: '',
      backupURLs: [],
      bandwidth: 12000000,
      mimeType: 'video/mp4',
      codecs: 'hvc1.1.6.L153.90',
      codecid: 12,
      width: 3840,
      height: 2160,
      frameRate: null,
      initialization: ByteRange(0, 999),
      indexRange: ByteRange(1000, 1999),
    );
    final audio = DashStream(
      id: 30280,
      baseURL: '',
      backupURLs: [],
      bandwidth: 320000,
      mimeType: 'audio/mp4',
      codecs: 'mp4a.40.2',
      codecid: 0,
      width: 0,
      height: 0,
      frameRate: null,
      initialization: ByteRange(0, 999),
      indexRange: ByteRange(1000, 1999),
    );
    const page = VideoPage(cid: 7001, page: 1, part: '', duration: 300);
    final local = LocalVideo(
      view: const VideoView(bvid: 'BV1fake00001', aid: 9001, title: '缓存', owner: 'UP', pages: [page]),
      page: page,
      files: LocalPlaybackRequest(video: stream, audio: audio, videoPath: 'v.m4s', audioPath: 'a.m4s'),
      qualityName: '超清 4K',
    );
    await controller.openLocal(() async => local);
    playing();
    at(20);
    await controller.setRate(3.0);
    await settle();
    expect(player.calls, containsAllInOrder([master('local1'), 'rate 2.0', fast('local1'), 'rate 3.0']));
    expect(engine.localPrepared, hasLength(1));
    expect(engine.prepared, isEmpty);
    expect(controller.playing!.quality, 120);
    expect(controller.choiceCeiling, 120);
    expect(lines('fast cap'), isEmpty);
  });

  group('the page', () {
    late PlayerPrefs prefs;
    late PagePlayerSession session;
    late PlaybackController controller;

    setUp(() {
      http
        ..routes['/x/web-interface/archive/related'] = (200, '{"code":0,"data":[]}')
        ..routes['/x/player/wbi/v2'] = (200, '{"code":0,"data":{}}');
      prefs = PlayerPrefs.memory()..quality = 120;
      controller = make();
      session = PagePlayerSession(
        controller: controller,
        client: client(),
        open: (bvid, {cid, followed = false}) => unawaited(controller.openVideo(bvid, cid: cid)),
        isVip: () => true,
        isLoggedIn: () => true,
        requestLogin: () {},
        prefs: prefs,
        clock: time.clock,
        periodic: FakeTimers().start,
        startTimer: FakeTimers().start,
        logger: logger(),
      );
    });

    tearDown(() => session.dispose());

    test('the label names 1080P60 while capped and 4K after; the saved quality stays 4K', () async {
      await controller.openVideo(bv, cid: p1);
      playing();
      at(40);
      expect(session.playingQuality, 120);
      await session.setRate(3.0);
      await settle();
      expect(session.playingQuality, 116);
      expect(session.quality, 120);
      expect(prefs.quality, 120);
      await session.setRate(1.0);
      await settle();
      expect(session.playingQuality, 120);
      expect(prefs.quality, 120);
    });

    test('a part loading at 3.0X reads the cap, not 4K, until its stream is chosen', () async {
      await session.setRate(3.0);
      final answer = http.gates[Canned.playUrlPath] = Completer<void>();
      unawaited(controller.openVideo(bv, cid: p1));
      await settle();
      expect(controller.playing, isNull);
      expect(session.playingQuality, 116);
      answer.complete();
      await settle();
      expect(session.playingQuality, 116);
      expect(prefs.quality, 120);
    });
  });
}
