import 'dart:typed_data';

import 'box_reader.dart';
import 'init_segment_fixer.dart';

/// The RFC 6381 text of a file's codec (`hev1.1.6.L150.90`), from its init segment, as Bilibili's website writes it.
abstract final class CodecText {
  /// Null where the track's sample entry or its configuration can't be read, or is of no codec known here.
  /// [dolbyVision] asks for the `dvh1` text of a plain HEVC entry that carries a Dolby Vision configuration too.
  static String? of(Uint8List init, {bool dolbyVision = false}) {
    final entry = InitSegmentFixer.firstEntry(init);
    if (entry == null) return null;
    final type = entry.type;
    return switch (type) {
      'dvh1' || 'dvhe' => _dolbyVision(init, entry),
      'avc1' || 'avc3' => _avc(type, _config(init, entry, 'avcC')),
      'hev1' || 'hvc1' => (dolbyVision ? _dolbyVision(init, entry) : null) ?? _hevc(type, _config(init, entry, 'hvcC')),
      'av01' => _av1(_config(init, entry, 'av1C')),
      'mp4a' => _aac(_config(init, entry, 'esds', audio: true)),
      // Their names are the whole text.
      'fLaC' || 'ec-3' || 'ac-3' => type,
      _ => null,
    };
  }

  /// The payload of [entry]'s child box of [type]. The sample entry's own fields come before its boxes: 78 bytes of
  /// them for video and 28 for audio.
  static Uint8List? _config(Uint8List bytes, BoxHeader entry, String type, {bool audio = false}) {
    final box = BoxReader.boxes(
      bytes,
      from: entry.payloadStart + (audio ? 28 : 78),
      to: entry.end,
    ).where((box) => box.type == type).firstOrNull;
    return box == null ? null : Uint8List.sublistView(bytes, box.payloadStart, box.end);
  }

  static String _hex(int byte) => byte.toRadixString(16).toUpperCase();

  static String _two(int value) => value.toString().padLeft(2, '0');

  static String? _avc(String type, Uint8List? config) {
    if (config == null || config.length < 4 || config[0] != 1) return null;
    return '$type.${[for (final byte in config.sublist(1, 4)) _hex(byte).padLeft(2, '0')].join()}';
  }

  /// ISO/IEC 14496-15 annex E: the profile space and profile, the compatibility flags in reverse bit order, the tier
  /// and level, then the constraint bytes through the last that isn't 0.
  static String? _hevc(String type, Uint8List? config) {
    if (config == null || config.length < 13 || config[0] != 1) return null;
    final space = const ['', 'A', 'B', 'C'][config[1] >> 6];
    final profile = config[1] & 0x1f;
    final tier = config[1] & 0x20 == 0 ? 'L' : 'H';
    final flags = BoxReader.uint32(config, 2);
    var reversed = 0;
    for (var bit = 0; bit < 32; bit++) {
      reversed = reversed << 1 | flags >> bit & 1;
    }
    final constraints = config.sublist(6, 12).toList();
    while (constraints.isNotEmpty && constraints.last == 0) {
      constraints.removeLast();
    }
    return [
      type,
      '$space$profile',
      _hex(reversed),
      '$tier${config[12]}',
      for (final byte in constraints) _hex(byte),
    ].join('.');
  }

  static String? _dolbyVision(Uint8List bytes, BoxHeader entry) {
    final config = _config(bytes, entry, 'dvcC') ?? _config(bytes, entry, 'dvvC');
    if (config == null || config.length < 4) return null;
    final profile = config[2] >> 1;
    final level = (config[2] & 1) << 5 | config[3] >> 3;
    return 'dvh1.${_two(profile)}.${_two(level)}';
  }

  /// AV1 in ISOBMFF, section 5: the colours are in the sequence header that the configuration carries.
  static String? _av1(Uint8List? config) {
    if (config == null || config.length < 4 || config[0] != 0x81) return null;
    final profile = config[1] >> 5;
    final level = config[1] & 0x1f;
    bool flag(int bit) => config[2] >> bit & 1 == 1;
    final tier = flag(7) ? 'H' : 'M';
    final depth = flag(6) ? (profile == 2 && flag(5) ? 12 : 10) : 8;
    final (across, down) = (flag(3), flag(2));
    final sampling = '${across ? 1 : 0}${down ? 1 : 0}${across && down ? config[2] & 3 : 0}';
    final colours = _Av1Colours.read(Uint8List.sublistView(config, 4));
    if (colours == null) return null;
    return [
      'av01',
      '$profile',
      '${_two(level)}$tier',
      _two(depth),
      flag(4) ? '1' : '0',
      sampling,
      _two(colours.primaries),
      _two(colours.transfer),
      _two(colours.matrix),
      colours.fullRange ? '1' : '0',
    ].join('.');
  }

  /// `mp4a.40.` and the audio object type, from the elementary stream descriptor.
  static String? _aac(Uint8List? esds) {
    if (esds == null) return null;
    // A full box: its version and flags come first.
    final reader = _Bits(esds)..skip(32);
    try {
      if (reader.descriptor() != 3) return null;
      reader.skip(16);
      final (depends, url, clock) = (reader.flag(), reader.flag(), reader.flag());
      reader.skip(5);
      if (depends) reader.skip(16);
      if (url) reader.skip(8 * reader.bits(8));
      if (clock) reader.skip(16);
      if (reader.descriptor() != 4) return null;
      final object = reader.bits(8);
      if (object != 0x40) return 'mp4a.${_hex(object).padLeft(2, '0')}';
      reader.skip(12 * 8);
      if (reader.descriptor() != 5) return null;
      final type = reader.bits(5);
      return 'mp4a.40.${type == 31 ? 32 + reader.bits(6) : type}';
    } on RangeError {
      return null;
    }
  }
}

/// `color_config` of an AV1 sequence header. One that names no colours, or calls them unspecified, has the text's
/// defaults, BT.709 (1).
final class _Av1Colours {
  const _Av1Colours({this.primaries = 1, this.transfer = 1, this.matrix = 1, this.fullRange = false});

  final int primaries;
  final int transfer;
  final int matrix;
  final bool fullRange;

  /// From [units], the OBUs after an `av1C`'s four bytes; the defaults where it carries none, null where the sequence
  /// header can't be read.
  static _Av1Colours? read(Uint8List units) {
    if (units.isEmpty) return const _Av1Colours();
    final reader = _Bits(units);
    try {
      reader.skip(1);
      if (reader.bits(4) != 1) return null;
      final (extended, sized) = (reader.flag(), reader.flag());
      reader.skip(1);
      if (extended) reader.skip(8);
      if (sized) reader.skipLength();
      return _sequence(reader);
    } on RangeError {
      return null;
    }
  }

  /// AV1 specification, 5.5.1 and 5.5.2.
  static _Av1Colours _sequence(_Bits reader) {
    final profile = reader.bits(3);
    reader.skip(1);
    final reduced = reader.flag();
    if (reduced) {
      reader.skip(5);
    } else {
      var decoderModel = false;
      var delayLength = 0;
      if (reader.flag()) {
        reader.skip(64);
        if (reader.flag()) reader.uvlc();
        decoderModel = reader.flag();
        if (decoderModel) {
          delayLength = reader.bits(5) + 1;
          reader.skip(42);
        }
      }
      final initialDelay = reader.flag();
      final points = reader.bits(5) + 1;
      for (var point = 0; point < points; point++) {
        reader.skip(12);
        if (reader.bits(5) > 7) reader.skip(1);
        if (decoderModel && reader.flag()) reader.skip(2 * delayLength + 1);
        if (initialDelay && reader.flag()) reader.skip(4);
      }
    }
    final (widthBits, heightBits) = (reader.bits(4) + 1, reader.bits(4) + 1);
    reader.skip(widthBits + heightBits);
    if (!reduced && reader.flag()) reader.skip(7);
    // use_128x128_superblock, enable_filter_intra, enable_intra_edge_filter.
    reader.skip(3);
    if (!reduced) {
      // enable_interintra_compound, enable_masked_compound, enable_warped_motion, enable_dual_filter.
      reader.skip(4);
      final orderHint = reader.flag();
      if (orderHint) reader.skip(2);
      // seq_choose_screen_content_tools, else seq_force_screen_content_tools; either leads to the integer mv's two.
      if ((reader.flag() || reader.flag()) && !reader.flag()) reader.skip(1);
      if (orderHint) reader.skip(3);
    }
    // enable_superres, enable_cdef, enable_restoration.
    reader.skip(3);
    final highDepth = reader.flag();
    if (profile == 2 && highDepth) reader.skip(1);
    final mono = profile != 1 && reader.flag();
    final (primaries, transfer, matrix) = reader.flag()
        ? (reader.bits(8), reader.bits(8), reader.bits(8))
        : (_unspecified, _unspecified, _unspecified);
    int named(int value) => value == _unspecified ? 1 : value;
    return _Av1Colours(
      primaries: named(primaries),
      transfer: named(transfer),
      matrix: named(matrix),
      // sRGB is full range without saying so.
      fullRange: (!mono && primaries == 1 && transfer == 13 && matrix == 0) || reader.flag(),
    );
  }

  static const _unspecified = 2;
}

/// Reads bits from the front, and throws a [RangeError] past the end.
final class _Bits {
  _Bits(this._bytes);

  final Uint8List _bytes;
  int _at = 0;

  int bits(int count) {
    var value = 0;
    for (var i = 0; i < count; i++) {
      value = value << 1 | _bytes[_at >> 3] >> (7 - (_at & 7)) & 1;
      _at += 1;
    }
    return value;
  }

  bool flag() => bits(1) == 1;

  void skip(int count) => _at += count;

  /// Seven bits a byte, the top one saying another follows: MPEG-4's descriptor lengths and AV1's `leb128()`.
  void skipLength() {
    while (flag()) {
      skip(7);
    }
    skip(7);
  }

  /// A descriptor's tag, its length skipped.
  int descriptor() {
    final tag = bits(8);
    skipLength();
    return tag;
  }

  /// An AV1 `uvlc()`, skipped.
  void uvlc() {
    var zeros = 0;
    while (!flag()) {
      zeros += 1;
    }
    if (zeros < 32) skip(zeros);
  }
}
