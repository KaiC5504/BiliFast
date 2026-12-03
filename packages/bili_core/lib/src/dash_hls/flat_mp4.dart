import 'dart:typed_data';

import '../shared/byte_range.dart';
import '../shared/media_segment.dart';
import 'fragment_index.dart';

/// One track of a fragmented DASH file, as [FlatMp4.build] needs it.
final class FlatTrack {
  const FlatTrack({required this.init, required this.segments, required this.fragments});

  /// The track's file from its first byte through at least its `moov`, as served (hev1 renamed to hvc1 where the
  /// playlists' copy was); a `sidx` after the `moov` is ignored.
  final Uint8List init;

  /// In time order, with their byte ranges in the track's own file.
  final List<MediaSegment> segments;

  /// One per segment, in the same order.
  final List<FragmentSamples> fragments;
}

/// A segment of one track, whole and unchanged, at [offset] in the plain file.
final class FlatPiece {
  const FlatPiece({required this.video, required this.segment, required this.offset});

  final bool video;
  final MediaSegment segment;
  final int offset;

  int get length => segment.range.length;

  /// Exclusive.
  int get end => offset + length;
}

final class FlatLayout {
  const FlatLayout({required this.head, required this.pieces});

  /// `ftyp`, `moov` and the `mdat` header: the file's first bytes, served from memory.
  final Uint8List head;

  /// In the order they sit in `mdat`, back to back from the end of [head].
  final List<FlatPiece> pieces;

  int get totalSize => pieces.isEmpty ? head.length : pieces.last.end;

  /// The pieces [range] covers past [head], in order, each with the bytes it needs in its own track's file.
  List<({FlatPiece piece, ByteRange source})> slices(ByteRange range) => throw UnimplementedError('FlatLayout.slices');
}

/// A plain (non-fragmented) MP4 over a video and an audio DASH file: AVPlayer plays it above 2.0× with every frame and
/// the sound, where it shows only keyframes from the HLS playlists. Its `moov` holds full sample tables built from the
/// init segments and each segment's `moof`; its `mdat` is the files' own segments laid end to end in time order.
abstract final class FlatMp4 {
  /// Throws [FormatException] when an init segment lacks a box the `moov` needs.
  static FlatLayout build({required FlatTrack video, required FlatTrack audio}) =>
      throw UnimplementedError('FlatMp4.build');
}
