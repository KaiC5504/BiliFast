import 'dart:async';
import 'dart:typed_data';

import 'package:bili_core/api.dart';
import 'package:bili_core/devlog.dart';
import 'package:bili_core/engine.dart';
import 'package:bili_core/shared.dart';
import 'package:bilifast/playback/codec_memory.dart';
import 'package:bilifast/playback/playback_controller.dart';
import 'package:bilifast/player/bili_player.dart';
import 'package:bilifast/player/playback_clock.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_player.dart';
import 'fakes.dart';
import 'phone_streams.dart';

const _bv = 'BV1GJ411x7h7';
const _next = 'BV1Nx411c7mD';
const _source = PlaySource(fromSpmid: 'tm.recommend.0.0', from: '7');

const _p1 = 137649199;
const _p2 = 137649200;

/// A signed view of [_bv] in one part of the size given.
String _view({int width = 3840, int height = 2160}) =>
    '{"code":0,"data":{"bvid":"$_bv","aid":1,"title":"单P","owner":{"mid":1,"name":"UP"},'
    '"dimension":{"width":$width,"height":$height,"rotate":0},'
    '"pages":[{"cid":$_p1,"page":1,"part":"","duration":712}]}}';

/// The iPhone app's answer has one codec a quality, where the website's list has up to three: what makes the controller
/// ask for that list, and what it does with it.
void main() {
  late CannedHttp http;
  late FakeEngine engine;
  late FakePlayer player;
  late FakeTimers timers;
  late ManualClock time;
  late CodecMemory memory;
  late MemorySink logs;
  final made = <PlaybackController>[];

  void phoneGives(PlayURLInfo info) => http.dataRoutes[PhoneStreams.path] = PhoneStreams.answer(info);
  void phoneFails() => http.dataRoutes[PhoneStreams.path] = (500, Uint8List(0));
  void phoneRefuses() => http.dataRoutes[PhoneStreams.path] = (412, Uint8List(0));
  void websiteFails() => http.routes[Canned.playUrlPath] = (500, '');

  /// Who was asked for streams since the requests were last cleared, in order.
  List<String> asked() => [
    for (final path in http.paths) ?const {PhoneStreams.path: 'phone', Canned.playUrlPath: 'web'}[path],
  ];

  setUp(() {
    http = Canned.http()..routes[Canned.signedViewPath] = (200, _view());
    engine = FakeEngine();
    player = FakePlayer();
    timers = FakeTimers();
    time = ManualClock(10000);
    memory = CodecMemory();
    logs = MemorySink();
    phoneGives(PhoneStreams.info({120: 12, 80: 12}));
  });

  tearDown(() {
    for (final controller in made) {
      controller.dispose();
    }
    made.clear();
  });

  PlaybackController make({PlaybackMode mode = PlaybackMode.btr}) {
    final logger = Logger(session: 'test')..add(logs);
    DateTime now() => DateTime.fromMillisecondsSinceEpoch((Canned.deadline - 1000) * 1000);
    final client = BiliClient(transport: http, cookies: CookieJar(Canned.cookies), now: now, logger: logger);
    asPhone(client);
    final controller = PlaybackController(
      client: client,
      engine: engine,
      player: player,
      codecMemory: memory,
      mode: mode,
      clock: time.clock,
      now: now,
      startTimer: timers.start,
      logger: logger,
    )..sourceOf = (_) => _source;
    made.add(controller);
    return controller;
  }

  List<Map<String, Object?>> lines(String msg) => [
    for (final event in logs.events)
      if (event.msg == msg) {for (final MapEntry(:key, :value) in event.f.entries) key: value.toJson()},
  ];

  List<String> prepared() => [
    for (final request in engine.prepared)
      '${request.choice.video.id} ${request.choice.video.codecid} ${request.choice.video.located ? 'web' : 'phone'}',
  ];

  int views() => http.to(Canned.signedViewPath).length;
  int unsignedViews() => http.to(Canned.viewPath).length;
  int danmaku() => http.to(Canned.segmentPath).length;

  void networkFails() => player.emit(const PlayerFailed('timed out', code: -1001, domain: 'NSURLErrorDomain'));

  Future<void> refuse() async {
    player.emit(const PlayerFailed('cannot decode', formatRejected: true));
    await settle();
  }

  test('an ordinary open asks once, plays the iPhone app\'s stream and logs where it came from', () async {
    final controller = make();
    await controller.open(_bv);
    expect(asked(), ['phone']);
    expect(prepared(), ['120 12 phone']);
    expect(engine.prepared.single.durationSeconds, 712);
    expect(lines('playurl').single, allOf(containsPair('via', 'phone'), containsPair('streams', '120:hev1,80:hev1')));
    expect(lines('choice').single, allOf(containsPair('codecs', 'hev1'), containsPair('quality', 120)));
    expect(lines('playurl from the website'), isEmpty);
    expect(controller.stats.value.stream, '4K 超高清 · HEVC · 2.0 Mbps');
  });

  test('an H.264 answer under the default preference is played, with no second call', () async {
    phoneGives(PhoneStreams.info({120: 7}));
    final controller = make();
    await controller.open(_bv);
    expect(asked(), ['phone']);
    expect(prepared(), ['120 7 phone']);
    expect(controller.phase, PlaybackPhase.loading);
  });

  test('a refused codec goes on with the next one of the website\'s list, where it was', () async {
    final controller = make();
    await controller.open(_bv);
    time.advance(PlaybackClock.jumpSettleMs);
    player.emit(PositionChanged(seconds: 42, hostMs: time.clock.nowMs(), rate: 1));
    await refuse();

    expect(asked(), ['phone', 'web']);
    expect(prepared(), ['120 12 phone', '120 7 web']);
    expect(player.loaded!.startSeconds, closeTo(42, 1e-9));
    expect(lines('playurl from the website').single, {'why': 'refused'});
    expect([for (final line in lines('playurl')) line['via']], ['phone', 'web']);
    expect(lines('choice').last, containsPair('codecs', 'avc1.640034'));
    expect(controller.stats.value.stream, '4K 超高清 · H.264 · 15.0 Mbps');
    expect(controller.qualities.map((option) => option.id), [126, 125, 120, 80], reason: 'the website\'s list');

    await refuse();
    expect(asked(), hasLength(2), reason: 'the list is in hand now');
  });

  test('an unplayable file the engine turned down does the same', () async {
    engine.prepareErrors.add(const PlaybackError(PlaybackErrorKind.codecUnplayable, 'codec unreadable'));
    final controller = make();
    await controller.open(_bv);
    expect(asked(), ['phone', 'web']);
    expect(prepared(), ['120 12 phone', '120 7 web']);
    expect(controller.error, isNull);
  });

  test('a codec this phone refused before is not tried: the open asks the website before it prepares', () async {
    memory.markFailed('hevc');
    final controller = make();
    await controller.open(_bv);
    expect(asked(), ['phone', 'web']);
    expect(prepared(), ['120 7 web']);
  });

  test('a quality whose codec is refused is not given up for a lower one that plays', () async {
    phoneGives(PhoneStreams.info({120: 12, 80: 7}));
    memory.markFailed('hevc');
    final controller = make();
    await controller.open(_bv);
    expect(prepared(), ['120 7 web']);
  });

  test('a refused 杜比视界 falls to the next quality with no second call', () async {
    phoneGives(PhoneStreams.info({126: 12, 120: 12}));
    memory.markFailed('dolby');
    final controller = make();
    await controller.setQuality(126);
    await controller.open(_bv);
    expect(asked(), ['phone']);
    expect(prepared(), ['120 12 phone']);
  });

  test('direct mode, where hev1 can\'t be played, takes the website\'s other codec', () async {
    engine.sourceEntry = 'hev1';
    final controller = make(mode: PlaybackMode.direct);
    await controller.open(_bv);
    expect(asked(), ['phone', 'web']);
    expect(prepared(), ['120 12 phone', '120 7 web']);
    expect(engine.released, ['tok1']);
    expect(memory.hev1LabelsHoldHEV1, isFalse, reason: "the website's own labels are still to be tried");
    expect(memory.phoneFilesHoldHEV1, isTrue);
  });

  test('direct mode plays an HEVC file that holds hvc1 with one call, whatever the website\'s labels held', () async {
    memory.noteHEV1Entry();
    final controller = make(mode: PlaybackMode.direct);
    await controller.open(_bv);
    expect(asked(), ['phone']);
    expect(prepared(), ['120 12 phone']);
  });

  group('the codec picked in 设置', () {
    test('is asked for on the website from the start, with one call', () async {
      for (final codec in [VideoCodec.avc, VideoCodec.av1]) {
        http.requests.clear();
        final controller = make();
        await controller.setCodec(codec);
        await controller.openVideo(_bv, cidHint: _p1);
        expect(asked(), ['web'], reason: codec.label);
        expect(views(), 1);
        expect(lines('playurl from the website').last, {'why': 'codec'});
        expect(lines('load').last['parallel'], 'kept', reason: 'asked beside the view, and played');
        http.requests.clear();
      }
      expect(prepared(), ['120 7 web', '120 12 web']);
    });

    test('back on HEVC, the default, asks as if none had been picked', () async {
      phoneGives(PhoneStreams.info({120: 7}));
      final controller = make();
      await controller.setCodec(VideoCodec.avc);
      await controller.setCodec(VideoCodec.hevc);
      await controller.openVideo(_bv, cidHint: _p1);
      expect(asked(), ['phone']);
      expect(prepared(), ['120 7 phone']);
    });

    test('refused by this phone before, it changes nothing', () async {
      memory.markFailed('av1');
      final controller = make();
      await controller.setCodec(VideoCodec.av1);
      await controller.open(_bv);
      expect(asked(), ['phone']);
      expect(prepared(), ['120 12 phone']);
    });
  });

  group('an ordinary open makes one playurl call and one view call', () {
    for (final hint in [null, _p1]) {
      test(hint == null ? 'with no part known' : 'with its part named by the card', () async {
        final controller = make();
        await controller.openVideo(_bv, cidHint: hint);
        expect(asked(), ['phone']);
        expect((views(), unsignedViews()), (1, 0));
        expect(prepared(), ['120 12 phone']);
        expect(lines('load').single['parallel'], hint == null ? isNull : 'kept');
      });
    }
  });

  group('直连', () {
    test('learns what each kind of HEVC file holds: the third open makes one call and prepares once', () async {
      engine.sourceEntry = 'hev1';
      final controller = make(mode: PlaybackMode.direct);
      await controller.openVideo(_bv, cidHint: _p1);
      expect(asked(), ['phone', 'web']);
      expect(prepared(), ['120 12 phone', '120 7 web']);

      http.requests.clear();
      engine.prepared.clear();
      await controller.openVideo(_bv, cidHint: _p1);
      expect(asked(), ['web'], reason: 'its HEVC is known to hold hev1');
      expect(prepared(), ['120 12 web', '120 7 web']);
      expect(lines('playurl from the website').last, {'why': 'hev1'});

      http.requests.clear();
      engine.prepared.clear();
      await controller.openVideo(_bv, cidHint: _p1);
      expect(asked(), ['web']);
      expect(prepared(), ['120 7 web']);
      expect(views(), 1);
    });

    test('BTR, which renames them, still takes the iPhone app\'s files', () async {
      memory.notePhoneHEV1Entry();
      final controller = make();
      await controller.open(_bv);
      expect(asked(), ['phone']);
      expect(prepared(), ['120 12 phone']);
    });

    test('a switch from BTR to it leaves files known to hold hev1 for the website\'s', () async {
      memory.notePhoneHEV1Entry();
      engine.sourceEntry = 'hev1';
      final controller = make();
      await controller.open(_bv);
      await controller.setMode(PlaybackMode.direct);
      expect(asked(), ['phone', 'web']);
      expect(prepared(), ['120 12 phone', '120 7 web']);
    });

    test('a step for the speed whose file can\'t be played is not tried again', () async {
      phoneGives(PhoneStreams.info({120: 12, 80: 12}, frameRate: '60'));
      player = FakePlayer(
        capabilities: const PlayerCapabilities(pictureInPicture: true, frameCapture: true, fastNeedsFile: true),
      );
      final controller = make(mode: PlaybackMode.direct);
      await controller.open(_bv);
      player.emit(const StatusChanged(PlayerStatus.playing));
      engine.sourceEntry = null;
      await controller.setRate(3);
      await settle();
      expect(prepared(), ['120 12 phone', '80 12 phone']);
      expect(engine.prepared.last.durationSeconds, 712, reason: 'it sizes the read that finds the file\'s index');
      expect(lines('fast cap step dropped').single['why'], 'hev1');
      await controller.setRate(1);
      await controller.setRate(3);
      await settle();
      expect(prepared(), hasLength(2));
    });
  });

  test('直连 fetches each answer\'s files as the app they are signed for', () async {
    final controller = make(mode: PlaybackMode.direct);
    await controller.open(_bv);
    expect(prepared(), ['120 12 phone']);
    expect(player.loaded!.headers, {'User-Agent': 'Bilibili Freedoooooom/MarkII'});

    engine.prepareErrors.add(const PlaybackError(PlaybackErrorKind.noSource));
    await controller.open(_bv);
    expect(prepared().last, '120 12 web');
    expect(player.loaded!.headers, BiliClient.mediaHeaders);
  });

  group('files that can\'t be prepared', () {
    for (final (name, mode, error) in [
      ('no index', PlaybackMode.btr, const PlaybackError(PlaybackErrorKind.noSidx)),
      ('every address refused', PlaybackMode.btr, const RipperError.badResponse(403)),
      ('no index in 直连', PlaybackMode.direct, const PlaybackError(PlaybackErrorKind.noSidx)),
      ('every address refused in 直连', PlaybackMode.direct, const PlaybackError(PlaybackErrorKind.noSource)),
    ]) {
      test('$name: the website\'s list takes over, in the same mode', () async {
        engine.prepareErrors.add(error);
        final controller = make(mode: mode);
        await controller.open(_bv);
        expect(asked(), ['phone', 'web']);
        expect(prepared(), ['120 12 phone', '120 12 web']);
        expect(lines('playurl from the website').single, {'why': 'unusable'});
        expect((controller.fellBack, controller.error), (false, null));
        expect(player.loaded, isNotNull);

        await controller.setQuality(80);
        expect(asked(), ['phone', 'web', 'web'], reason: 'the part\'s files are known to be of no use');
      });
    }

    test('found beside the view: the website\'s list is asked without trying the files again', () async {
      engine.prepareErrors.add(const PlaybackError(PlaybackErrorKind.noSource));
      final controller = make();
      await controller.openVideo(_bv, cidHint: _p1);
      expect(asked(), ['phone', 'web']);
      expect(prepared(), ['120 12 phone', '120 12 web']);
      expect(lines('playurl from the website').single, {'why': 'unusable'});
      expect(player.loaded, isNotNull);
    });

    test('found beside the view, with no website: the files get their second try, the website no second ask', () async {
      websiteFails();
      engine.prepareErrors.add(const PlaybackError(PlaybackErrorKind.noSource));
      final controller = make();
      await controller.openVideo(_bv, cidHint: _p1);
      expect(asked(), ['phone', 'web']);
      expect(prepared(), ['120 12 phone', '120 12 phone']);
      expect(player.loaded, isNotNull);
    });

    test('with no website either, BTR goes 直连, then the open fails; 重试 asks the website alone', () async {
      websiteFails();
      engine.prepareErrors.addAll(List.filled(2, const PlaybackError(PlaybackErrorKind.noSidx)));
      final controller = make();
      await controller.openVideo(_bv);
      expect(asked(), ['phone', 'web']);
      expect(prepared(), ['120 12 phone', '120 12 phone']);
      expect(controller.phase, PlaybackPhase.failed);

      http.routes[Canned.playUrlPath] = (200, Canned.playUrl());
      http.requests.clear();
      await controller.openVideo(_bv, cidHint: _p1);
      expect(asked(), ['web']);
      expect(prepared().skip(2), ['120 12 web']);
      expect(controller.phase, PlaybackPhase.loading);
    });

    test('the website\'s own files failing ask nothing more', () async {
      phoneFails();
      engine.prepareErrors.addAll(List.filled(2, const PlaybackError(PlaybackErrorKind.noSidx)));
      final controller = make();
      await controller.open(_bv);
      expect(asked(), ['phone', 'web'], reason: 'the client\'s own way to the website, and no second one');
      expect(controller.phase, PlaybackPhase.failed);
    });

    test('a FLAC track is dropped first; AAC failing too clears it, and the website\'s is taken', () async {
      phoneGives(PhoneStreams.info({120: 12}, flac: true));
      engine.prepareErrors.add(const PlaybackError(PlaybackErrorKind.noSidx));
      final controller = make();
      await controller.setHiRes(true);
      await controller.open(_bv);
      expect(asked(), ['phone'], reason: 'the FLAC track took the blame');
      expect([for (final request in engine.prepared) request.choice.audio.id], [30251, 30280]);

      http.requests.clear();
      engine.prepared.clear();
      engine.prepareErrors.addAll(List.filled(2, const PlaybackError(PlaybackErrorKind.noSidx)));
      await controller.open(_bv);
      expect(asked(), ['phone', 'web']);
      expect([for (final request in engine.prepared) request.choice.audio.id], [30251, 30280, 30280]);
      expect(prepared().last, '120 12 web');
      expect(lines('flac refusal withdrawn'), hasLength(1));
    });

    test('直连 giving up after its fresh addresses failed goes on with the website\'s, where it was', () async {
      final controller = make(mode: PlaybackMode.direct);
      await controller.open(_bv);
      player.emit(const StatusChanged(PlayerStatus.playing));
      time.advance(PlaybackClock.jumpSettleMs);
      player.emit(PositionChanged(seconds: 42, hostMs: time.clock.nowMs(), rate: 1));
      networkFails();
      await settle();
      expect(asked(), ['phone', 'phone']);
      player.emit(const StatusChanged(PlayerStatus.loading));
      networkFails();
      networkFails();
      await settle();
      expect(asked(), ['phone', 'phone', 'web']);
      expect(prepared().last, '120 12 web');
      expect(player.loaded!.startSeconds, closeTo(42, 1e-9));
      expect(controller.error, isNull);

      player.emit(const StatusChanged(PlayerStatus.loading));
      networkFails();
      await settle();
      expect(asked(), hasLength(3));
      expect(controller.phase, PlaybackPhase.failed);
    });
  });

  group('risk control', () {
    const refused = BiliRiskControlError(412);
    final message = refused.userMessage;

    test('in the view ends the open: no unsigned view, no playurl', () async {
      http.errors[Canned.signedViewPath] = refused;
      final controller = make();
      await controller.openVideo(_bv);
      expect((views(), unsignedViews(), danmaku()), (1, 0, 0));
      expect(asked(), isEmpty);
      expect((controller.phase, controller.error), (PlaybackPhase.failed, message));
    });

    test('in the playurl ends the open, asked once', () async {
      phoneRefuses();
      final controller = make();
      await controller.openVideo(_bv);
      await settle();
      expect(asked(), ['phone']);
      expect((views(), unsignedViews()), (1, 0));
      expect(engine.prepared, isEmpty);
      expect((controller.phase, controller.error), (PlaybackPhase.failed, message));
    });

    test('in the playurl asked beside the view: nothing is asked once the view is in', () async {
      phoneRefuses();
      http.routes[Canned.signedViewPath] = (200, Canned.view);
      final view = http.gates[Canned.signedViewPath] = Completer<void>();
      final controller = make();
      final opening = controller.openVideo(_bv, cidHint: _p2);
      await settle();
      expect(asked(), ['phone']);
      final before = http.requests.length;
      view.complete();
      await opening;
      controller
        ..inBackground = true
        ..inBackground = false;
      player.emit(const PositionChanged(seconds: 1, hostMs: 0, rate: 1));
      await settle();
      expect(asked(), ['phone']);
      expect(http.requests, hasLength(before), reason: 'not the part seen last, not the danmaku');
      expect((controller.phase, controller.error), (PlaybackPhase.failed, message));
      expect(lines('open warm').single, containsPair('code', 412));

      await controller.openVideo(_bv, cid: _p1);
      expect(asked(), ['phone', 'web'], reason: '重试 is an open of its own, and the iPhone app\'s calls are over');
      expect(controller.error, isNull);
    });

    test('in the playurl asked beside the view: a quality picked then plays with its danmaku', () async {
      phoneRefuses();
      final controller = make();
      await controller.openVideo(_bv, cidHint: _p1);
      await settle();
      expect((controller.phase, asked().length, danmaku()), (PlaybackPhase.failed, 1, 0));
      expect(controller.danmaku.cid, _p1);

      await controller.setQuality(64);
      player
        ..emit(const StatusChanged(PlayerStatus.loading))
        ..emit(const StatusChanged(PlayerStatus.playing));
      expect(danmaku(), 0);
      player.emit(const PositionChanged(seconds: 1, hostMs: 0, rate: 1));
      await settle();
      expect((controller.phase, asked().length, views()), (PlaybackPhase.playing, 2, 1));
      expect([for (final request in http.to(Canned.segmentPath)) request.url.queryParameters['oid']], ['$_p1']);
    });

    test('in a video loaded ahead: its open shows it and asks for no stream', () async {
      final controller = make();
      await controller.open(_bv);
      http.requests.clear();
      phoneRefuses();
      final detail = VideoDetail.fromJson({
        'bvid': _next,
        'aid': 2,
        'pages': [
          {'cid': 222, 'page': 1, 'part': '', 'duration': 60},
        ],
      });
      await expectLater(controller.warm(_next, detail: detail), throwsA(refused));
      await controller.openVideo(_next, detail: detail);
      expect(asked(), ['phone']);
      expect(controller.error, message);
    });

    test('ends the detail\'s retries, its own refusal and the playurl\'s alike', () async {
      const view = VideoView(
        bvid: _bv,
        aid: 1,
        title: '',
        pages: [VideoPage(cid: _p1, page: 1, part: '', duration: 712)],
      );
      http.errors[Canned.signedViewPath] = refused;
      final own = make();
      await own.openVideo(_bv, view: view);
      await settle();
      expect(views(), 1);
      expect(timers.activeWith(PlaybackController.detailRetryGaps.first), isNull);
      expect(own.detailFailed, isTrue);
      await own.appResumed();
      await settle();
      expect(views(), 1);

      http.errors[Canned.signedViewPath] = TimeoutException('no answer');
      http.requests.clear();
      phoneRefuses();
      final other = make();
      await other.openVideo(_bv, view: view);
      await settle();
      expect(views(), 1);
      timers.activeWith(PlaybackController.detailRetryGaps.first)?.fire();
      await settle();
      expect(views(), 1);
      expect((other.detailFailed, other.error), (true, message));
    });

    test('of refreshed addresses is not asked again', () async {
      final controller = make();
      await controller.open(_bv);
      phoneRefuses();
      timers.activeWith(const Duration(seconds: 700))!.fire();
      await settle();
      expect(asked(), ['phone', 'phone']);
      expect(timers.active, isEmpty);
      engine.fatalController.add(const FatalReport(token: 'tok1', message: 'badResponse(403)'));
      await settle();
      expect(asked(), ['phone', 'phone']);
    });
  });

  group('8K, which the iPhone app\'s call never asks for', () {
    test('comes from the website\'s list when the part has it and the quality takes it', () async {
      for (final (width, height) in [(7680, 4320), (4320, 7680)]) {
        http.requests.clear();
        http.routes[Canned.signedViewPath] = (200, _view(width: width, height: height));
        final controller = make();
        await controller.setQuality(127);
        await controller.openVideo(_bv);
        expect(asked(), ['phone', 'web']);
        expect(lines('playurl from the website').last, {'why': '8k'});
        expect(prepared().last, '120 12 web');
      }
    });

    test('a 4K part, a lower ceiling, and an answer that has it cost no second call', () async {
      final ordinary = make();
      await ordinary.setQuality(127);
      await ordinary.openVideo(_bv);
      expect(asked(), ['phone']);

      http.routes[Canned.signedViewPath] = (200, _view(width: 7680, height: 4320));
      http.requests.clear();
      final lower = make();
      await lower.openVideo(_bv);
      expect(asked(), ['phone']);
      expect([for (final option in lower.qualities) option.id], [127, 120, 80], reason: '清晰度 still offers the 8K');
      expect(lower.qualities, same(lower.qualities));
      await lower.setQuality(127);
      expect(asked(), ['phone', 'phone', 'web']);

      phoneGives(PhoneStreams.info({127: 12, 120: 12}));
      http.requests.clear();
      final has = make();
      await has.setQuality(127);
      await has.openVideo(_bv);
      expect(asked(), ['phone']);
      expect(prepared().last, '127 12 phone');
    });
  });

  group('warm', () {
    VideoDetail detail() => VideoDetail.fromJson({
      'bvid': _next,
      'aid': 2,
      'title': '下一个',
      'owner': {'mid': 3, 'name': 'UP'},
      'pages': [
        {'cid': 222, 'page': 1, 'part': '', 'duration': 60},
      ],
    });

    test('a video loaded ahead is warmed from the website\'s list, and its open plays that warm', () async {
      final controller = make();
      await controller.open(_bv);
      memory.markFailed('hevc');
      http.requests.clear();
      await controller.warm(_next, detail: detail());
      expect(asked(), ['phone', 'web']);
      expect(engine.warmed.single.choice.video.codecs, 'avc1.640034');
      expect(engine.warmed.single.durationSeconds, 60);
      await controller.openVideo(_next, detail: detail());
      expect(asked(), hasLength(2));
      expect(engine.promoted.single.token, 'tok2');
      expect(lines('playurl').last, containsPair('via', 'web'));
    });

    test('a list the warm could not get is not asked for again by the open', () async {
      websiteFails();
      phoneGives(PhoneStreams.info({120: 12, 80: 7}));
      memory.markFailed('hevc');
      final controller = make();
      await controller.warm(_next, detail: detail());
      expect(asked(), ['phone', 'web']);
      await controller.openVideo(_next, detail: detail());
      expect(asked(), hasLength(2));
      expect(engine.promoted.single.token, 'tok1');
    });
  });

  group('the file made ahead for a speed', () {
    setUp(() {
      phoneGives(PhoneStreams.info({120: 12, 80: 12}, frameRate: '60'));
      player = FakePlayer(
        capabilities: const PlayerCapabilities(pictureInPicture: true, frameCapture: true, fastNeedsFile: true),
      );
    });

    test('is asked for with the part\'s length', () async {
      final controller = make();
      await controller.openVideo(_bv, cid: _p1);
      player.emit(const StatusChanged(PlayerStatus.playing));
      time.advance(PlaybackClock.jumpSettleMs);
      player
        ..emit(PositionChanged(seconds: 42, hostMs: time.clock.nowMs(), rate: 1))
        ..emit(const BufferedChanged([(start: 30, end: 60)]));
      final ahead = engine.warmedFast.single;
      expect((ahead.choice.video.id, ahead.choice.video.located, ahead.durationSeconds), (80, false, 712));
    });

    test('a video loaded ahead is picked again for the speed, and the website that gave nothing isn\'t asked '
        'again', () async {
      websiteFails();
      phoneGives(PhoneStreams.info({120: 12, 80: 12, 64: 7}, frameRate: '60'));
      memory.markFailed('hevc');
      final detail = VideoDetail.fromJson(const {
        'bvid': _next,
        'aid': 2,
        'pages': [
          {'cid': 222, 'page': 1, 'part': '', 'duration': 60},
        ],
      });
      final controller = make();
      await controller.warm(_next, detail: detail);
      expect(asked(), ['phone', 'web']);
      for (final rate in [3.0, 1.0]) {
        await controller.setRate(rate);
        await controller.warm(_next, detail: detail);
      }
      expect(engine.warmed, hasLength(3), reason: 'picked again');
      expect(asked(), ['phone', 'web']);
      await controller.openVideo(_next, detail: detail);
      expect(asked(), ['phone', 'web'], reason: 'nor by its open');
      expect(prepared().toSet(), {'64 7 phone'});
    });
  });

  group('refreshed addresses', () {
    Future<void> refresh() async {
      timers.activeWith(const Duration(seconds: 700))!.fire();
      await settle();
    }

    test('come from the iPhone app\'s call while its files play', () async {
      final controller = make();
      await controller.open(_bv);
      phoneGives(PhoneStreams.info({120: 12, 80: 12}, tag: 'fresh'));
      await refresh();
      expect(asked(), ['phone', 'phone']);
      expect(engine.replaced.first.primary, allOf(contains('/p/120-12.m4s'), contains('upsig=fresh')));
    });

    test('add no second ask of a website that gave nothing, and no line to the log', () async {
      websiteFails();
      phoneGives(PhoneStreams.info({120: 12, 80: 7}));
      memory.markFailed('hevc');
      final controller = make();
      await controller.open(_bv);
      expect(prepared(), ['80 7 phone']);
      await refresh();
      expect(engine.replaced, hasLength(2));
      await refuse();
      expect(asked(), ['phone', 'web', 'phone']);
      expect(lines('playurl'), hasLength(1));
      expect(controller.phase, PlaybackPhase.failed);
    });

    test('come from the website once its list is the one playing', () async {
      memory.markFailed('hevc');
      final controller = make();
      await controller.open(_bv);
      http.requests.clear();
      await refresh();
      expect(asked(), ['web']);
      expect(engine.replaced.first.primary, contains('/v/120-avc.m4s'));
      await controller.setQuality(80);
      expect(asked(), ['web', 'phone', 'web'], reason: 'a new start begins with the iPhone app\'s call again');
    });

    test('of the website\'s files, its call having failed, load again where it was: they are other files', () async {
      final controller = make();
      await controller.open(_bv);
      time.advance(PlaybackClock.jumpSettleMs);
      player.emit(PositionChanged(seconds: 75, hostMs: time.clock.nowMs(), rate: 1));
      phoneFails();
      await refresh();
      expect(engine.replaced, isEmpty);
      expect(prepared(), ['120 12 phone', '120 12 web']);
      expect(player.loaded!.startSeconds, closeTo(75, 1e-9));
      expect(engine.released, ['tok1']);
    });

    test('of the website\'s files are the website\'s from then on, and load nothing again', () async {
      final controller = make();
      await controller.open(_bv);
      phoneFails();
      await refresh();
      phoneGives(PhoneStreams.info({120: 12, 80: 12}));
      http.requests.clear();
      await refresh();
      expect(asked(), ['web']);
      expect(prepared(), ['120 12 phone', '120 12 web']);
      expect(engine.replaced, hasLength(2));
    });

    test('of the website\'s files, asked for after a failed range, leave the next failure heard', () async {
      final controller = make();
      await controller.open(_bv);
      phoneFails();
      engine.fatalController.add(const FatalReport(token: 'tok1', message: 'range failed'));
      await settle();
      expect(prepared(), ['120 12 phone', '120 12 web']);
      expect(controller.fellBack, isFalse);
      engine.fatalController.add(const FatalReport(token: 'tok2', message: 'failed again'));
      await settle();
      expect(controller.fellBack, isTrue);
    });
  });

  group('a file known to hold hev1 is not prepared for direct mode', () {
    setUp(() => engine.sourceEntry = 'hev1');

    test('when BTR gives up', () async {
      final controller = make();
      await controller.open(_bv);
      for (var i = 0; i < 2; i++) {
        engine.fatalController.add(const FatalReport(token: 'tok1', message: 'range failed'));
        await settle();
      }
      expect(controller.fellBack, isTrue);
      expect(asked(), ['phone', 'phone', 'web']);
      expect(prepared(), ['120 12 phone', '120 7 web']);
    });
  });
}
