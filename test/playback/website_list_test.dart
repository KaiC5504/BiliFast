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

const _bv = 'BV1GJ411x7h7';
const _next = 'BV1Nx411c7mD';
const _source = PlaySource(fromSpmid: 'tm.recommend.0.0', from: '7');

const _names = {7: 'avc1', 12: 'hev1', 13: 'av01'};

/// The iPhone app's answer: one codec for each quality, and not where any stream's index is.
PlayURLInfo _phone(Map<int, int> codecs, {String tag = 'a'}) {
  DashStream stream(int id, int codecid, String codec) => DashStream(
    id: id,
    baseURL: 'https://upos-sz-mirrorcos.bilivideo.com/p/$id-$codecid.m4s?deadline=${Canned.deadline}&upsig=$tag',
    backupURLs: const [],
    bandwidth: 2000000,
    mimeType: 'video/mp4',
    codecs: codec,
    codecid: codecid,
    width: 1920,
    height: 1080,
    frameRate: '30',
  );
  return PlayURLInfo(
    quality: codecs.keys.first,
    acceptQuality: codecs.keys.toList(),
    acceptDescription: [for (final id in codecs.keys) '$id'],
    dash: Dash(
      duration: 712,
      video: [for (final MapEntry(:key, :value) in codecs.entries) stream(key, value, _names[value]!)],
      audio: [stream(30280, 0, 'mp4a')],
    ),
    hasDurl: false,
  );
}

/// The iPhone app's answer has one codec a quality, where the website's list has up to three: what makes the controller
/// ask for that list, and what it does with it.
void main() {
  late FakeEngine engine;
  late FakePlayer player;
  late FakeTimers timers;
  late ManualClock time;
  late CodecMemory memory;
  late MemorySink logs;
  late PlayURLInfo phone;

  /// The sources of the playurl calls: a null one is the website's.
  late List<PlaySource?> asked;
  Object? websiteError;
  Object? phoneError;
  final made = <PlaybackController>[];

  setUp(() {
    engine = FakeEngine();
    player = FakePlayer();
    timers = FakeTimers();
    time = ManualClock(10000);
    memory = CodecMemory();
    logs = MemorySink();
    asked = [];
    phone = _phone({120: 12, 80: 12});
    websiteError = phoneError = null;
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
    final client = BiliClient(transport: Canned.http(), cookies: CookieJar(Canned.cookies), now: now, logger: logger);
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
      playURL: ({required bvid, required cid, required quality, required source}) async {
        asked.add(source);
        final web = source == null || phoneError != null;
        if (source == null && websiteError != null) throw websiteError!;
        if (!web) return phone;
        return client.playURL(bvid: bvid, cid: cid, quality: quality, source: null);
      },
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

  Future<void> refuse() async {
    player.emit(const PlayerFailed('cannot decode', formatRejected: true));
    await settle();
  }

  test('an ordinary open asks once, plays the iPhone app\'s stream and logs where it came from', () async {
    final controller = make();
    await controller.open(_bv);
    expect(asked, [_source]);
    expect(prepared(), ['120 12 phone']);
    expect(engine.prepared.single.durationSeconds, 712);
    expect(lines('playurl').single, allOf(containsPair('via', 'phone'), containsPair('streams', '120:hev1,80:hev1')));
    expect(lines('choice').single, allOf(containsPair('codecs', 'hev1'), containsPair('quality', 120)));
    expect(lines('playurl from the website'), isEmpty);
    expect(controller.stats.value.stream, '4K 超高清 · HEVC · 2.0 Mbps');
  });

  test('an H.264 answer under the default preference is played, with no second call', () async {
    phone = _phone({120: 7});
    final controller = make();
    await controller.open(_bv);
    expect(asked, [_source]);
    expect(prepared(), ['120 7 phone']);
    expect(controller.phase, PlaybackPhase.loading);
  });

  test('a refused codec goes on with the next one of the website\'s list, where it was', () async {
    final controller = make();
    await controller.open(_bv);
    time.advance(PlaybackClock.jumpSettleMs);
    player.emit(PositionChanged(seconds: 42, hostMs: time.clock.nowMs(), rate: 1));
    await refuse();

    expect(asked, [_source, null]);
    expect(prepared(), ['120 12 phone', '120 7 web']);
    expect(player.loaded!.startSeconds, closeTo(42, 1e-9));
    expect(lines('playurl from the website').single, {'why': 'refused'});
    expect([for (final line in lines('playurl')) line['via']], ['phone', 'web']);
    expect(lines('choice').last, containsPair('codecs', 'avc1.640034'));
    expect(controller.stats.value.stream, '4K 超高清 · H.264 · 15.0 Mbps');
    expect(controller.qualities.map((option) => option.id), [126, 125, 120, 80], reason: 'the website\'s list');

    await refuse();
    expect(asked, hasLength(2), reason: 'the list is in hand now');
  });

  test('an unplayable file the engine turned down does the same', () async {
    engine.prepareErrors.add(const PlaybackError(PlaybackErrorKind.codecUnplayable, 'codec unreadable'));
    final controller = make();
    await controller.open(_bv);
    expect(asked, [_source, null]);
    expect(prepared(), ['120 12 phone', '120 7 web']);
    expect(controller.error, isNull);
  });

  test('a codec this phone refused before is not tried: the open asks the website before it prepares', () async {
    memory.markFailed('hevc');
    final controller = make();
    await controller.open(_bv);
    expect(asked, [_source, null]);
    expect(prepared(), ['120 7 web']);
  });

  test('a quality whose codec is refused is not given up for a lower one that plays', () async {
    phone = _phone({120: 12, 80: 7});
    memory.markFailed('hevc');
    final controller = make();
    await controller.open(_bv);
    expect(prepared(), ['120 7 web']);
  });

  test('a refused 杜比视界 falls to the next quality with no second call', () async {
    phone = _phone({126: 12, 120: 12});
    memory.markFailed('dolby');
    final controller = make();
    await controller.setQuality(126);
    await controller.open(_bv);
    expect(asked, [_source]);
    expect(prepared(), ['120 12 phone']);
  });

  test('direct mode, where hev1 can\'t be played, takes the website\'s other codec', () async {
    engine.sourceEntry = 'hev1';
    final controller = make(mode: PlaybackMode.direct);
    await controller.open(_bv);
    expect(asked, [_source, null]);
    expect(prepared(), ['120 12 phone', '120 7 web']);
    expect(engine.released, ['tok1']);
    expect(memory.hev1LabelsHoldHEV1, isFalse, reason: "the website's own labels are still to be tried");
  });

  test('direct mode plays an HEVC file that holds hvc1 with one call, whatever the website\'s labels held', () async {
    memory.noteHEV1Entry();
    final controller = make(mode: PlaybackMode.direct);
    await controller.open(_bv);
    expect(asked, [_source]);
    expect(prepared(), ['120 12 phone']);
  });

  group('the codec picked in 设置', () {
    test('is looked for on the website when the answer has another', () async {
      final controller = make();
      await controller.setCodec(VideoCodec.avc);
      await controller.open(_bv);
      expect(asked, [_source, null]);
      expect(prepared(), ['120 7 web']);
      expect(lines('playurl from the website').single, {'why': 'preferred'});
    });

    test('costs no second call when the answer has it, when it was refused before, or for HDR', () async {
      phone = _phone({120: 7});
      final has = make();
      await has.setCodec(VideoCodec.avc);
      await has.open(_bv);
      expect(asked, [_source]);

      asked.clear();
      phone = _phone({120: 12});
      memory.markFailed('av1');
      final refused = make();
      await refused.setCodec(VideoCodec.av1);
      await refused.open(_bv);
      expect(asked, [_source]);

      asked.clear();
      phone = _phone({125: 12, 120: 12});
      final hdr = make();
      await hdr.setQuality(125);
      await hdr.setCodec(VideoCodec.avc);
      await hdr.open(_bv);
      expect(asked, [_source]);
      expect(prepared().last, '125 12 phone');
    });

    test('a website that doesn\'t answer leaves the iPhone app\'s stream playing', () async {
      websiteError = BiliError.http(500);
      final controller = make();
      await controller.setCodec(VideoCodec.avc);
      await controller.open(_bv);
      expect(asked, [_source, null]);
      expect(prepared(), ['120 12 phone']);
      expect(lines('no playurl from the website').single, containsPair('code', 500));
      expect(controller.phase, PlaybackPhase.loading);
      await refuse();
      expect(asked, hasLength(2), reason: 'asked once a start, whatever came of it');
      expect(controller.phase, PlaybackPhase.failed);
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
      asked.clear();
      await controller.warm(_next, detail: detail());
      expect(asked, [_source, null]);
      expect(engine.warmed.single.choice.video.codecs, 'avc1.640034');
      expect(engine.warmed.single.durationSeconds, 60);
      await controller.openVideo(_next, detail: detail());
      expect(asked, hasLength(2));
      expect(engine.promoted.single.token, 'tok2');
      expect(lines('playurl').last, containsPair('via', 'web'));
    });

    test('a list the warm could not get is not asked for again by the open', () async {
      websiteError = BiliError.http(500);
      final controller = make();
      await controller.setCodec(VideoCodec.avc);
      await controller.warm(_next, detail: detail());
      expect(asked, [_source, null]);
      await controller.openVideo(_next, detail: detail());
      expect(asked, hasLength(2));
      expect(engine.promoted.single.token, 'tok1');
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
      phone = _phone({120: 12, 80: 12}, tag: 'fresh');
      await refresh();
      expect(asked, [_source, _source]);
      expect(engine.replaced.first.primary, allOf(contains('/p/120-12.m4s'), contains('upsig=fresh')));
    });

    test('come from the website once its list is the one playing', () async {
      memory.markFailed('hevc');
      final controller = make();
      await controller.open(_bv);
      asked.clear();
      await refresh();
      expect(asked, [null]);
      expect(engine.replaced.first.primary, contains('/v/120-avc.m4s'));
      await controller.setQuality(80);
      expect(asked, [null, _source, null], reason: 'a new start begins with the iPhone app\'s call again');
    });

    test('of the website\'s files, its call having failed, load again where it was: they are other files', () async {
      final controller = make();
      await controller.open(_bv);
      time.advance(PlaybackClock.jumpSettleMs);
      player.emit(PositionChanged(seconds: 75, hostMs: time.clock.nowMs(), rate: 1));
      phoneError = BiliError.http(500);
      await refresh();
      expect(engine.replaced, isEmpty);
      expect(prepared(), ['120 12 phone', '120 12 web']);
      expect(player.loaded!.startSeconds, closeTo(75, 1e-9));
      expect(engine.released, ['tok1']);
    });
  });
}
