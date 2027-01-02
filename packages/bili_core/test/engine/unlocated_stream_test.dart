import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bili_core/api.dart';
import 'package:bili_core/devlog.dart';
import 'package:bili_core/engine.dart';
import 'package:bili_core/shared.dart';
import 'package:bili_core/src/engine/local_source.dart';
import 'package:test/test.dart';

import '../dash_hls/mp4_builder.dart';
import '../dash_hls/playback_fixtures.dart' show CapturedLog;
import '../dash_hls/real_hev1_init_segment.dart';
import '../dash_hls/real_init_segments.dart';
import 'support/fake_flat.dart';

typedef _File = ({Uint8List bytes, ByteRange init, ByteRange index});

/// [init], a sidx and its segments of five seconds each.
_File _file(Uint8List init, {required int seed, int segments = 6, int segmentBytes = 20000}) {
  final sidx = MP4Builder.sidx(
    version: 0,
    timescale: 1000,
    earliest: 0,
    firstOffset: 0,
    refs: List.filled(segments, (segmentBytes, 5000)),
  );
  final media = Uint8List(segments * segmentBytes);
  for (var index = 0; index < media.length; index++) {
    media[index] = (index * 31 + seed) & 0xff;
  }
  return (
    bytes: bytesOf([...init, ...sidx, ...media]),
    init: ByteRange(0, init.length - 1),
    index: ByteRange(init.length, init.length + sidx.length - 1),
  );
}

/// One node on loopback, answering ranges as a CDN does: one past the end of a file stops there.
final class _Node {
  _Node._(this._server);

  static Future<_Node> start() async {
    final node = _Node._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));
    node._server.listen(node._answer);
    return node;
  }

  final HttpServer _server;
  final files = <String, Uint8List>{};
  final asked = <(String, ByteRange)>[];

  int get port => _server.port;

  Future<void> _answer(HttpRequest request) async {
    final file = files[request.uri.path]!;
    final range = ByteRange.parse(request.headers.value('range')!.substring('bytes='.length))!;
    asked.add((request.uri.path, range));
    final end = range.end < file.length ? range.end : file.length - 1;
    request.response
      ..statusCode = 206
      ..headers.set('content-range', 'bytes ${range.start}-$end/${file.length}')
      ..contentLength = end - range.start + 1
      ..add(Uint8List.sublistView(file, range.start, end + 1));
    await request.response.close();
  }

  Future<void> stop() => _server.close(force: true);
}

RangeTransport _transport() => IoRangeTransport();

Future<Uint8List> _get(Uri url) async {
  final client = HttpClient();
  try {
    final response = await (await client.getUrl(url)).close();
    return Uint8List.fromList([await for (final chunk in response) ...chunk]);
  } finally {
    client.close(force: true);
  }
}

void main() {
  late _Node node;
  late IsolatePlaybackEngine engine;
  late _File video;
  late _File audio;

  void serve(_File videoFile, _File audioFile) {
    video = videoFile;
    audio = audioFile;
    node.files
      ..['/v.m4s'] = videoFile.bytes
      ..['/a.m4s'] = audioFile.bytes;
  }

  /// The choice as the website gives it, or without [located] as the iPhone app's answer does.
  TrackChoice choice({
    required bool located,
    required String videoCodecs,
    String audioCodecs = 'mp4a.40.2',
    String? bare,
  }) {
    DashStream stream(String path, _File file, int id, String codecs, String name) => DashStream(
      id: id,
      baseURL: 'http://127.0.0.1:${node.port}/$path',
      backupURLs: const [],
      bandwidth: 1000000,
      mimeType: 'video/mp4',
      codecs: located ? codecs : name,
      codecid: 7,
      width: 1920,
      height: 1080,
      frameRate: '30',
      initialization: located ? file.init : null,
      indexRange: located ? file.index : null,
    );
    return TrackChoice(
      video: stream('v.m4s', video, 80, videoCodecs, bare ?? videoCodecs.split('.').first),
      audio: stream('a.m4s', audio, 30280, audioCodecs, audioCodecs.split('.').first),
    );
  }

  PlaybackRequest request(TrackChoice choice, PlaybackMode mode, {bool warm = false, double? seconds = 30}) =>
      PlaybackRequest(choice: choice, mode: mode, mediaHeaders: const {}, durationSeconds: seconds, warm: warm);

  setUp(() async {
    node = await _Node.start();
    engine = await IsolatePlaybackEngine.start(
      transportFactory: _transport,
      options: EngineOptions(
        nodeMode: CustomNodes([NodeAddress('127.0.0.1', port: node.port)]),
        policy: MediaURLPolicy.any,
        config: const RipperConfig(fixedConcurrency: 8, pieceRounds: 1, firstByteTimeoutMs: 2000),
        flatFormat: fakeFlatFormat,
      ),
    );
  });

  tearDown(() async {
    await engine.dispose();
    await node.stop();
  });

  /// What a player reads of [source]: its three playlists, both heads and the plain file.
  Future<Map<String, Object>> served(PreparedSource source) async {
    final fast = await engine.prepareFast(source.token);
    return {
      for (final name in ['master.m3u8', 'v.m3u8', 'a.m3u8'])
        name: utf8.decode(await _get(source.master.resolve(name))),
      if (source.mode == PlaybackMode.btr) ...{'v.mp4': await _get(source.video), 'a.mp4': await _get(source.audio)},
      'fast.mp4': await _get(fast),
      'entry': '${source.sourceEntry} ${source.rewroteHEV1}',
    };
  }

  group('a stream that doesn\'t say where its head is plays as one that does', () {
    setUp(() => serve(_file(avcInit, seed: 7), _file(aacInit, seed: 11)));

    for (final (name, mode, warm) in [
      ('BTR', PlaybackMode.btr, false),
      ('BTR, warm', PlaybackMode.btr, true),
      ('direct', PlaybackMode.direct, false),
    ]) {
      test('$name: the same playlists, bytes and fast.mp4, from one request a track', () async {
        final website = await engine.prepare(
          request(choice(located: true, videoCodecs: 'avc1.64000A'), mode, warm: warm),
        );
        final located = [...node.asked];
        node.asked.clear();
        final phone = await engine.prepare(
          request(choice(located: false, videoCodecs: 'avc1.64000A'), mode, warm: warm),
        );
        final unlocated = [...node.asked];

        final through = {'/v.m4s': video.index.end, '/a.m4s': audio.index.end};
        // A warm prepare and one that isn't read the start's segments too, which are past the heads.
        List<(String, ByteRange)> heads(List<(String, ByteRange)> asked) =>
            asked.where((each) => each.$2.start <= through[each.$1]!).toList()..sort((a, b) => b.$1.compareTo(a.$1));
        expect(heads(located), [for (final MapEntry(:key, :value) in through.entries) (key, ByteRange(0, value))]);
        expect(heads(unlocated), [for (final path in through.keys) (path, ByteRange(0, 8191))]);
        expect(await served(phone), await served(website));
      });
    }

    test('the fast path\'s own warm reads the same heads', () async {
      await engine.warmFast(request(choice(located: false, videoCodecs: 'avc1.64000A'), PlaybackMode.btr));
      expect(node.asked.where((each) => each.$2.start == 0), hasLength(2));
      await engine.warmFast(request(choice(located: false, videoCodecs: 'avc1.64000A'), PlaybackMode.direct));
      expect(node.asked.where((each) => each.$2 == ByteRange(0, 8191)), hasLength(4));
      final website = await engine.prepare(
        request(choice(located: true, videoCodecs: 'avc1.64000A'), PlaybackMode.btr),
      );
      node.asked.clear();
      await engine.prepareFast(website.token);
      expect(node.asked, isEmpty, reason: 'the warm kept them for the same files, however they were described');
    });
  });

  test('the codec read from each file is logged once, and only for a stream that didn\'t give it', () async {
    serve(_file(realHEV1InitSegment, seed: 7), _file(aacInit, seed: 11));
    final log = CapturedLog();
    addTearDown(log.stop);
    for (final mode in [PlaybackMode.btr, PlaybackMode.direct]) {
      log.events.clear();
      await engine.prepare(request(choice(located: true, videoCodecs: 'hev1.4.10.L30.9E.8'), mode));
      await engine.prepare(request(choice(located: false, videoCodecs: 'hev1.4.10.L30.9E.8'), mode));
      // The engine's isolate sends its lines in batches, in order.
      for (var wait = 0; wait < 100 && log.named('codec read').isEmpty; wait++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(
        [for (final event in log.named('codec read')) event.f.map((key, value) => MapEntry(key, value.toJson()))],
        [
          {'track': 'video', 'codecs': 'hev1.4.10.L30.9E.8'},
          {'track': 'audio', 'codecs': 'mp4a.40.2'},
        ],
      );
    }
  });

  for (final mode in [PlaybackMode.btr, PlaybackMode.direct]) {
    test('${mode.name}: a file shorter than the first read, and an index longer than it', () async {
      // A sound track of a few KB, and a video whose 700 segments say nothing of its length.
      serve(
        _file(avcInit, seed: 7, segments: 700, segmentBytes: 200),
        _file(aacInit, seed: 11, segments: 3, segmentBytes: 1000),
      );
      expect(audio.bytes.length, lessThan(8192));
      expect(video.index.end, greaterThan(8192));
      final website = await engine.prepare(request(choice(located: true, videoCodecs: 'avc1.64000A'), mode));
      node.asked.clear();
      final phone = await engine.prepare(request(choice(located: false, videoCodecs: 'avc1.64000A'), mode));
      expect(
        node.asked,
        unorderedEquals([
          ('/v.m4s', ByteRange(0, 8191)),
          ('/v.m4s', ByteRange(8192, video.index.end)),
          ('/a.m4s', ByteRange(0, 8191)),
        ]),
      );
      expect(await _get(phone.master.resolve('v.m3u8')), await _get(website.master.resolve('v.m3u8')));
      expect(await _get(phone.master.resolve('a.m3u8')), await _get(website.master.resolve('a.m3u8')));
    });

    test(
      '${mode.name}: each codec is declared as for the website\'s text, a hev1 entry renamed the same way',
      () async {
        for (final (init, text, sound, soundText) in [
          (av1HdrInit, 'av01.0.00M.10.0.110.09.16.09.0', aacInit, 'mp4a.40.2'),
          (realHEV1InitSegment, 'hev1.4.10.L30.9E.8', aacInit, 'mp4a.40.2'),
          (avcInit, 'avc1.64000A', flacInit, 'fLaC'),
        ]) {
          serve(_file(init, seed: 7), _file(sound, seed: 11));
          final website = await engine.prepare(
            request(choice(located: true, videoCodecs: text, audioCodecs: soundText), mode),
          );
          final phone = await engine.prepare(
            request(choice(located: false, videoCodecs: text, audioCodecs: soundText), mode),
          );
          final master = utf8.decode(await _get(phone.master));
          expect(master, utf8.decode(await _get(website.master)), reason: text);
          final renamed = mode == PlaybackMode.btr ? text.replaceFirst('hev1', 'hvc1') : text;
          expect(master, contains('CODECS="$renamed,$soundText"'));
          expect(phone.rewroteHEV1, website.rewroteHEV1);
        }
      },
    );

    test('${mode.name}: no index, or a codec that can\'t be read, fails as what it is', () async {
      final bare = bytesOf([...avcInit, ...MP4Builder.box('moof', MP4Builder.zeros(30000))]);
      serve((
        bytes: bare,
        init: ByteRange(0, avcInit.length - 1),
        index: ByteRange(avcInit.length, avcInit.length + 50),
      ), _file(aacInit, seed: 11));
      Matcher fails(PlaybackErrorKind kind) =>
          throwsA(isA<PlaybackError>().having((error) => error.kind, 'kind', kind));
      await expectLater(
        engine.prepare(request(choice(located: false, videoCodecs: 'avc1.64000A'), mode)),
        fails(PlaybackErrorKind.noSidx),
      );
      expect(node.asked.where((each) => each.$1 == '/v.m4s'), hasLength(1), reason: 'nothing more to look for');

      serve(_file(bytesOf(MP4Builder.initSegment(entryType: 'avc1', nalTypes: [])), seed: 7), audio);
      await expectLater(
        engine.prepare(request(choice(located: false, videoCodecs: 'avc1.64000A'), mode)),
        fails(PlaybackErrorKind.codecUnplayable),
      );
    });
  }

  test('the session keeps the head through its index and nothing of what came after it', () async {
    serve(_file(avcInit, seed: 7), _file(aacInit, seed: 11));
    final transport = IoRangeTransport();
    final log = MemorySink();
    final session = RipperSession(
      sources: {TrackKind.video: (primary: 'http://127.0.0.1:${node.port}/v.m4s', backups: const [])},
      mode: CustomNodes([NodeAddress('127.0.0.1', port: node.port)]),
      policy: MediaURLPolicy.any,
      config: const RipperConfig(fixedConcurrency: 2),
      transport: transport,
      logger: Logger(session: 'test')..add(log),
    );
    addTearDown(() {
      session.close();
      transport.close();
    });
    final stream = choice(located: false, videoCodecs: 'avc1.64000A').video;
    final head = await session.loadHead(TrackKind.video, stream, seconds: 30);
    expect(head.bytes, Uint8List.sublistView(video.bytes, 0, video.index.end + 1));
    expect(head.total, video.bytes.length);
    final line = log.events.singleWhere((event) => event.msg == 'headers');
    expect(line.f['bytes'], LogInt(video.index.end + 1));
    expect(line.f['requests'], const LogInt(1));
    expect(line.f['read'], const LogInt(8192));
    final first = await session.readAside(TrackKind.video, ByteRange(0, video.index.end));
    expect(first.fetched, isFalse);
    final after = await session.readAside(TrackKind.video, ByteRange(video.index.end + 1, video.index.end + 50));
    expect(after.fetched, isTrue, reason: 'the bytes past the index belong to the first segment');
  });

  test('a 离线缓存 part can\'t be read back with such a stream', () {
    serve(_file(avcInit, seed: 7), _file(aacInit, seed: 11));
    final website = choice(located: true, videoCodecs: 'avc1.64000A').video;
    expect(DashStream.fromJson(website.toJson()), website);
    final phone = choice(located: false, videoCodecs: 'avc1.64000A').video;
    expect(() => DashStream.fromJson(phone.toJson()), throwsA(isA<DecodeError>()));
  });

  test('a file on the phone is searched the same way', () async {
    serve(_file(avcInit, seed: 7), _file(aacInit, seed: 11, segments: 3, segmentBytes: 1000));
    final folder = Directory.systemTemp.createTempSync('unlocated_');
    addTearDown(() => folder.deleteSync(recursive: true));
    final log = CapturedLog();
    addTearDown(log.stop);
    LocalPlaybackRequest local({required bool located}) {
      final streams = choice(located: located, videoCodecs: 'avc1.64000A');
      return LocalPlaybackRequest(
        video: streams.video,
        audio: streams.audio,
        videoPath: (File('${folder.path}/v')..writeAsBytesSync(video.bytes)).path,
        audioPath: (File('${folder.path}/a')..writeAsBytesSync(audio.bytes)).path,
      );
    }

    final website = await LocalSource.prepare(local(located: true));
    final phone = await LocalSource.prepare(local(located: false));
    expect(phone.video.headers, website.video.headers);
    expect(phone.video.stream, website.video.stream);
    expect(phone.audio.initRange, website.audio.initRange);
    expect(
      LocalSource.assets(phone, local(located: false)).playlists,
      LocalSource.assets(website, local(located: true)).playlists,
    );
    expect(LocalSource.openFiles, 0);
  });
}
