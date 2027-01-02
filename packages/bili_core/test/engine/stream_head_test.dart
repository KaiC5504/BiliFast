import 'dart:convert';
import 'dart:typed_data';

import 'package:bili_core/api.dart';
import 'package:bili_core/engine.dart';
import 'package:bili_core/shared.dart';
import 'package:bili_core/src/engine/stream_head.dart';
import 'package:test/test.dart';

import '../dash_hls/mp4_builder.dart';

final _ftyp = MP4Builder.box('ftyp', [...ascii.encode('iso6'), 0, 0, 0, 0]);
final _moov = MP4Builder.box('moov', MP4Builder.zeros(600));
final _initEnd = _ftyp.length + _moov.length - 1;

List<int> _sidx({int segments = 4}) => MP4Builder.sidx(
  version: 0,
  timescale: 1000,
  earliest: 0,
  firstOffset: 0,
  refs: List.filled(segments, (50000, 5000)),
);

/// [type] with its size in the 64-bit field.
List<int> _wide(String type, List<int> payload) => [
  ...MP4Builder.be32(1),
  ...ascii.encode(type),
  ...MP4Builder.be64(16 + payload.length),
  ...payload,
];

Uint8List _file(List<List<int>> boxes, {int media = 200000}) =>
    bytesOf([for (final box in boxes) ...box, ...MP4Builder.box('moof', MP4Builder.zeros(media))]);

DashStream _stream({ByteRange? initialization, ByteRange? indexRange}) => DashStream(
  id: 80,
  baseURL: 'https://upos.invalid/80.m4s',
  backupURLs: const [],
  bandwidth: 1,
  mimeType: 'video/mp4',
  codecs: 'avc1',
  codecid: 7,
  width: 0,
  height: 0,
  frameRate: null,
  initialization: initialization,
  indexRange: indexRange,
);

Matcher _found(ByteRange initialization, ByteRange index) => isA<HeadFound>()
    .having((found) => found.initialization, 'initialization', initialization)
    .having((found) => found.indexRange, 'indexRange', index);

Matcher _cut(int through) => isA<HeadCut>().having((cut) => cut.through, 'through', through);

void main() {
  group('find', () {
    HeadFinding find(Uint8List file, [int? bytes]) =>
        StreamHead.find(Uint8List.sublistView(file, 0, bytes), total: file.length);

    test('moov and sidx inside the piece', () {
      final sidx = _sidx();
      final file = _file([_ftyp, _moov, sidx]);
      final index = ByteRange(_initEnd + 1, _initEnd + sidx.length);
      expect(find(file, 8192), _found(ByteRange(0, _initEnd), index));
      expect(find(file, index.end + 1), _found(ByteRange(0, _initEnd), index), reason: 'to the last byte');
    });

    test('a sidx cut by the end of the piece says where it ends', () {
      final sidx = _sidx(segments: 1000);
      final file = _file([_ftyp, _moov, sidx]);
      expect(find(file, 8192), _cut(_initEnd + sidx.length));
      expect(find(file, _initEnd + 1 + 8), _cut(_initEnd + sidx.length), reason: 'only its header is in');
      expect(find(file, _initEnd + sidx.length), _cut(_initEnd + sidx.length), reason: 'one byte short');
    });

    test('a sidx past the piece is looked for in as much again', () {
      final file = _file([_ftyp, _moov, _sidx()]);
      final more = StreamHead.firstPiece();
      expect(find(file, _initEnd + 1), _cut(_initEnd + more), reason: 'the piece ends with the moov');
      expect(find(file, _initEnd + 5), _cut(_initEnd + more), reason: 'half of its header is in');
      expect(find(file, 300), _cut(_initEnd + more), reason: 'the moov is cut');
    });

    test('a 64-bit box size, and a free box between', () {
      final sidx = _sidx();
      final wideMoov = _wide('moov', MP4Builder.zeros(600));
      final initEnd = _ftyp.length + wideMoov.length - 1;
      final free = MP4Builder.box('free', MP4Builder.zeros(20));
      expect(
        find(_file([_ftyp, wideMoov, free, sidx]), 8192),
        _found(ByteRange(0, initEnd), ByteRange(initEnd + 1 + free.length, initEnd + free.length + sidx.length)),
      );
    });

    test('no sidx before the media, no moov before the sidx, or boxes that can\'t be read', () {
      final file = _file([_ftyp, _moov]);
      expect(find(file, 8192), isA<HeadMissing>());
      expect(find(_file([_ftyp, _sidx()]), 8192), isA<HeadMissing>());
      expect(find(bytesOf([..._ftyp, 0, 0, 0, 3, ...MP4Builder.zeros(100)])), isA<HeadMissing>());
      expect(find(bytesOf([..._ftyp, ..._moov])), isA<HeadMissing>(), reason: 'the file ends there');
      final endless = bytesOf([..._ftyp, 0, 0, 0, 0, ...ascii.encode('moov'), ...MP4Builder.zeros(9000)]);
      expect(find(endless, 8192), isA<HeadMissing>(), reason: 'a moov to the end of the file leaves no index');
    });

    test('an index longer than the file or than any real one is not asked for', () {
      final cut = bytesOf([..._ftyp, ..._moov, ..._sidx(segments: 100)]);
      expect(StreamHead.find(Uint8List.sublistView(cut, 0, 800), total: cut.length - 1), isA<HeadMissing>());
      final huge = [..._ftyp, ..._moov, ...MP4Builder.be32(StreamHead.most), ...ascii.encode('sidx')];
      expect(StreamHead.find(bytesOf([...huge, ...MP4Builder.zeros(8)]), total: 1 << 30), isA<HeadMissing>());
      final hostile = [..._ftyp, ...MP4Builder.be32(1), ...ascii.encode('moov'), 0x7f, ...List.filled(7, 0xff)];
      expect(StreamHead.find(bytesOf([...hostile, ...MP4Builder.zeros(8)]), total: 1 << 30), isA<HeadMissing>());
    });
  });

  test('the first piece holds a usual head with room to spare, and stays small', () {
    expect(StreamHead.firstPiece(seconds: 214), 8192);
    expect(StreamHead.firstPiece(), 16384);
    expect(StreamHead.firstPiece(seconds: 0), 16384);
    for (final seconds in [1, 400, 3600, 12 * 3600]) {
      final head = 2048 + 32 + 12 * (seconds / 5).ceil();
      expect(StreamHead.firstPiece(seconds: seconds.toDouble()), greaterThan(head), reason: '$seconds s');
    }
    expect(StreamHead.firstPiece(seconds: 3600), lessThan(20000));
  });

  group('load', () {
    late List<(ByteRange, bool)> asked;
    setUp(() => asked = []);

    Future<HeadBytes> load(Uint8List file, {DashStream? stream, double? seconds, int? otherTotal}) => StreamHead.load(
      stream ?? _stream(),
      seconds: seconds,
      fetch: (range, {required mayEndEarly}) async {
        asked.add((range, mayEndEarly));
        final end = range.end < file.length ? range.end + 1 : file.length;
        return (
          bytes: Uint8List.sublistView(file, range.start, end),
          total: asked.length > 1 ? otherTotal ?? file.length : file.length,
        );
      },
    );

    test('one request for a usual file, and what comes back ends with the index', () async {
      final sidx = _sidx(segments: 43);
      final file = _file([_ftyp, _moov, sidx]);
      final head = await load(file, seconds: 214);
      expect(asked, [(ByteRange(0, 8191), true)]);
      expect(head.bytes, Uint8List.sublistView(file, 0, _initEnd + 1 + sidx.length));
      expect(head.total, file.length);
    });

    test('a located stream asks for exactly its own range', () async {
      final sidx = _sidx();
      final file = _file([_ftyp, _moov, sidx]);
      final index = ByteRange(_initEnd + 1, _initEnd + sidx.length);
      final head = await load(
        file,
        stream: _stream(initialization: ByteRange(0, _initEnd), indexRange: index),
      );
      expect(asked, [(ByteRange(0, index.end), false)]);
      expect(head.bytes, hasLength(index.end + 1));
    });

    test('an index that runs past the piece takes one more request, for the rest alone', () async {
      final sidx = _sidx(segments: 1000);
      final file = _file([_ftyp, _moov, sidx]);
      final end = _initEnd + sidx.length;
      final head = await load(file, seconds: 60);
      expect(asked, [(ByteRange(0, 8191), true), (ByteRange(8192, end), false)]);
      expect(head.bytes, Uint8List.sublistView(file, 0, end + 1));
    });

    test('a file shorter than the piece answers with what it has', () async {
      final sidx = _sidx();
      final file = _file([_ftyp, _moov, sidx], media: 1000);
      expect(file.length, lessThan(8192));
      final head = await load(file, seconds: 20);
      expect(asked, hasLength(1));
      expect(head.bytes, Uint8List.sublistView(file, 0, _initEnd + 1 + sidx.length));
      expect(head.total, file.length);
    });

    test('a file with no index asks once and hands its bytes back', () async {
      final head = await load(_file([_ftyp, _moov]), seconds: 60);
      expect(asked, hasLength(1));
      expect(head.bytes, hasLength(8192));
    });

    test('a rest from a file of another size is refused', () async {
      final file = _file([_ftyp, _moov, _sidx(segments: 1000)]);
      await expectLater(
        load(file, seconds: 60, otherTotal: file.length + 1),
        throwsA(const RipperError(RipperErrorKind.totalMismatch)),
      );
    });
  });

  test('a range is answered by itself, or by its start through the end of the file where that is allowed', () {
    final asked = ByteRange(0, 8191);
    final short = ContentRange(ByteRange(0, 4999), 5000);
    expect(ContentRange(asked, 9000).answers(asked), isTrue);
    expect(short.answers(asked), isFalse);
    expect(short.answers(asked, mayEndEarly: true), isTrue);
    for (final (name, answer) in [
      ('cut before the end of the file', ContentRange(ByteRange(0, 4999), 9000)),
      ('no size', ContentRange(ByteRange(0, 4999), null)),
      ('another start', ContentRange(ByteRange(1, 4999), 5000)),
      ('more than asked', ContentRange(ByteRange(0, 8192), 8193)),
    ]) {
      expect(answer.answers(asked, mayEndEarly: true), isFalse, reason: name);
    }
  });
}
