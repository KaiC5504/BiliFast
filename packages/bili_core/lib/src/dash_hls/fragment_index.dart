import 'dart:typed_data';

/// One DASH segment's samples, as its `moof` lists them: what a plain MP4's sample tables need, read without the
/// segment's media.
final class FragmentSamples {
  const FragmentSamples({
    required this.durations,
    required this.sizes,
    required this.flags,
    required this.compositionOffsets,
    required this.runs,
    required this.moofEnd,
  });

  /// In the track's timescale, one per sample.
  final Uint32List durations;
  final Uint32List sizes;

  /// ISO sample flags; a sample with bit 0x10000 (sample_is_non_sync_sample) set is not a keyframe.
  final Uint32List flags;

  /// Signed, as a version 1 `trun` carries them.
  final Int32List compositionOffsets;

  /// Each `trun` in order: where its first sample's data starts, in bytes from the segment's first byte, and how many
  /// samples it holds. The counts add up to the sample count.
  final List<({int offset, int count})> runs;

  /// Where the `moof` ends, from the segment's first byte.
  final int moofEnd;

  int get length => durations.length;
}

abstract final class FragmentIndex {
  /// How many of a segment's first bytes hold its `moof` (with any `styp`, `sidx`, `prft` or `emsg` before it), read
  /// from [head], the segment's first bytes; null when [head] is too short to tell. Throws [FormatException] when the
  /// segment does not start that way.
  static int? moofEnd(Uint8List head) => throw UnimplementedError('FragmentIndex.moofEnd');

  /// [head] holds the segment's first bytes through at least [moofEnd]. Throws [FormatException] for a `moof` whose
  /// sample data it can't place within the segment (an explicit base offset, more than one `traf`).
  static FragmentSamples parse(Uint8List head) => throw UnimplementedError('FragmentIndex.parse');
}
