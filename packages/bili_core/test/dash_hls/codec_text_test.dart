import 'dart:typed_data';

import 'package:bili_core/src/dash_hls/codec_text.dart';
import 'package:test/test.dart';

import 'mp4_builder.dart';
import 'real_hev1_init_segment.dart';
import 'real_init_segments.dart';

/// An init segment with one video track of [entry], holding [children].
Uint8List _init(String entry, List<(String, List<int>)> children) {
  final stsd = MP4Builder.box('stsd', [
    ...MP4Builder.zeros(4),
    ...MP4Builder.be32(1),
    ...MP4Builder.box(entry, [
      ...MP4Builder.zeros(78),
      for (final (type, payload) in children) ...MP4Builder.box(type, payload),
    ]),
  ]);
  return bytesOf(
    MP4Builder.box(
      'moov',
      MP4Builder.box('trak', MP4Builder.box('mdia', MP4Builder.box('minf', MP4Builder.box('stbl', stsd)))),
    ),
  );
}

(String, List<int>) _hvcC({
  required int profile,
  required int flags,
  required List<int> constraints,
  required int level,
}) => ('hvcC', [1, profile, ...MP4Builder.be32(flags), ...constraints, level, ...MP4Builder.zeros(10)]);

(String, List<int>) _dolby(String type, {required int profile, required int level}) =>
    (type, [1, 0, profile << 1 | level >> 5, (level & 31) << 3 | 5, ...MP4Builder.zeros(20)]);

void main() {
  test('the heads ffmpeg wrote give the text ffmpeg gives them, in the website\'s capitals', () {
    expect(CodecText.of(avcInit), 'avc1.64000A');
    expect(CodecText.of(av1HdrInit), 'av01.0.00M.10.0.110.09.16.09.0');
    expect(CodecText.of(aacInit), 'mp4a.40.2');
    expect(CodecText.of(flacInit), 'fLaC');
  });

  test('the real hev1 head is Main 4:4:4, with constraint flags past the first byte', () {
    expect(CodecText.of(realHEV1InitSegment), 'hev1.4.10.L30.9E.8');
  });

  test('AV1 without named colours has the website\'s defaults', () {
    expect(CodecText.of(av1Init), 'av01.0.00M.08.0.110.01.01.01.0');
    expect(CodecText.of(av1FullChromaInit), 'av01.1.00M.08.0.000.01.01.01.0');
  });

  test('the website\'s own texts come back from configurations that say the same', () {
    const main = [0x90, 0, 0, 0, 0, 0];
    final cases = {
      'avc1.640032': _init('avc1', [
        ('avcC', [1, 0x64, 0, 0x32, 0xff, 0xe0, 0]),
      ]),
      'avc1.64001F': _init('avc1', [
        ('avcC', [1, 0x64, 0, 0x1f, 0xff, 0xe0, 0]),
      ]),
      'hev1.1.6.L150.90': _init('hev1', [_hvcC(profile: 1, flags: 0x60000000, constraints: main, level: 150)]),
      'hvc1.1.6.L153.90': _init('hvc1', [_hvcC(profile: 1, flags: 0x60000000, constraints: main, level: 153)]),
      'hvc1.2.4.L153.90': _init('hvc1', [_hvcC(profile: 2, flags: 0x20000000, constraints: main, level: 153)]),
      'hvc1.2.4.H156.B0.0.8': _init('hvc1', [
        _hvcC(profile: 0x22, flags: 0x20000000, constraints: [0xb0, 0, 8, 0, 0, 0], level: 156),
      ]),
      'av01.0.08M.08.0.110.01.01.01.0': _init('av01', [
        ('av1C', [0x81, 0x08, 0x0c, 0]),
      ]),
      'av01.0.13H.10.0.110.01.01.01.0': _init('av01', [
        ('av1C', [0x81, 0x0d, 0xcc, 0]),
      ]),
      'dvh1.08.07': _init('dvh1', [
        _hvcC(profile: 2, flags: 0x20000000, constraints: main, level: 153),
        _dolby('dvvC', profile: 8, level: 7),
      ]),
      'dvh1.05.06': _init('dvh1', [
        _hvcC(profile: 2, flags: 0x20000000, constraints: main, level: 150),
        _dolby('dvcC', profile: 5, level: 6),
      ]),
    };
    for (final MapEntry(key: text, value: init) in cases.entries) {
      expect(CodecText.of(init), text);
    }
  });

  test('a plain HEVC entry with a Dolby Vision configuration is dvh1 only where that was asked for', () {
    final hevc = _hvcC(profile: 2, flags: 0x20000000, constraints: [0x90, 0, 0, 0, 0, 0], level: 153);
    final both = _init('hvc1', [hevc, _dolby('dvvC', profile: 8, level: 7)]);
    expect(CodecText.of(both), 'hvc1.2.4.L153.90');
    expect(CodecText.of(both, dolbyVision: true), 'dvh1.08.07');
    expect(CodecText.of(_init('hvc1', [hevc]), dolbyVision: true), 'hvc1.2.4.L153.90');
  });

  test('no readable configuration, no text', () {
    final av1 = av1HdrInit;
    final cut = Uint8List.fromList(av1);
    // The sequence header's OBU type, after av1C's own four bytes.
    final at = String.fromCharCodes(av1).indexOf('av1C') + 8;
    cut[at] = 0x32;
    for (final (name, init) in [
      ('no moov', Uint8List(0)),
      ('no avcC', _init('avc1', const [])),
      (
        'a short avcC',
        _init('avc1', [
          ('avcC', [1, 0x64]),
        ]),
      ),
      (
        'a short hvcC',
        _init('hev1', [
          ('hvcC', [1, 1, 0x60]),
        ]),
      ),
      (
        'dvh1 without its configuration',
        _init('dvh1', [
          _hvcC(profile: 2, flags: 0x20000000, constraints: [0x90, 0, 0, 0, 0, 0], level: 153),
        ]),
      ),
      ('an AV1 configuration of something else', cut),
      ('a codec nobody here knows', _init('vp09', const [])),
    ]) {
      expect(CodecText.of(init), isNull, reason: name);
    }
  });
}
