import 'dart:math';
import 'dart:typed_data';

import '../api/models.dart';
import '../dash_hls/box_reader.dart';
import '../shared/byte_range.dart';
import 'transport.dart';

/// What the first bytes of a file say of where its init segment (`ftyp` and `moov`) and its index (`sidx`) are.
sealed class HeadFinding {
  const HeadFinding();
}

final class HeadFound extends HeadFinding {
  const HeadFound({required this.initialization, required this.indexRange});

  final ByteRange initialization;
  final ByteRange indexRange;
}

/// The bytes stop before the index does: it takes those through [through] to have it.
final class HeadCut extends HeadFinding {
  const HeadCut({required this.through});

  final int through;
}

/// The media comes before any index, or the boxes can't be read.
final class HeadMissing extends HeadFinding {
  const HeadMissing();
}

typedef HeadBytes = ({Uint8List bytes, int total});

/// Finds the head of a [DashStream] that doesn't say where it is ([DashStream.located]).
abstract final class StreamHead {
  /// No `moov` and `sidx` Bilibili makes come near this: a file asking for more is broken or hostile.
  static const most = 1 << 20;

  /// How much of the file is asked for first, [seconds] being how long it plays: one answer should hold the whole
  /// head, so an open makes no second round trip, and stay under the ~14 KB a new connection sends at once where it
  /// can. An init segment is 1 to 2 KB and the index 12 bytes for each ~5 s; half again as many segments fit.
  static int firstPiece({double? seconds}) {
    if (seconds == null || !seconds.isFinite || seconds <= 0) return 16 * 1024;
    return min(most, max(8 * 1024, 4 * 1024 + (seconds / 5).ceil() * 18));
  }

  /// [bytes] are the first of a [total]-byte file.
  static HeadFinding find(Uint8List bytes, {required int total}) {
    BoxHeader? moov;
    var offset = 0;
    HeadFinding cut(int through) => through < min(total, most) ? HeadCut(through: through) : const HeadMissing();
    // What follows a box cut off before the index isn't known, so as much again is asked for after it.
    HeadFinding beyond(int start) => start < total ? cut(min(total, start + firstPiece()) - 1) : const HeadMissing();
    while (true) {
      final box = BoxReader.header(bytes, offset, limit: bytes.length);
      if (box == null) return bytes.length - offset < 16 ? beyond(offset) : const HeadMissing();
      // Size 0 runs to the end of the file, so no index follows.
      if (BoxReader.uint32(bytes, offset) == 0) return const HeadMissing();
      if (box.type == 'sidx') {
        if (moov == null) return const HeadMissing();
        if (box.end > bytes.length) return cut(box.end - 1);
        return HeadFound(initialization: ByteRange(0, moov.end - 1), indexRange: ByteRange(box.start, box.end - 1));
      }
      if (box.type == 'moof' || box.type == 'mdat') return const HeadMissing();
      if (box.type == 'moov') moov = box;
      if (box.end > bytes.length) return beyond(box.end);
      offset = box.end;
    }
  }

  /// [stream]'s bytes 0 through the end of its index, and the file's size. [fetch] gets one range of the file, which
  /// with `mayEndEarly` may reach past its end. A located stream takes one exact range; another one usually takes one
  /// [firstPiece], and a second request only for the rest of an index that runs past it. Bytes with no index come back
  /// as they are, for the caller to refuse.
  static Future<HeadBytes> load(
    DashStream stream, {
    double? seconds,
    required Future<HeadBytes> Function(ByteRange range, {required bool mayEndEarly}) fetch,
  }) async {
    if (stream.indexRange case final index? when stream.located) {
      return fetch(ByteRange(0, index.end), mayEndEarly: false);
    }
    final first = await fetch(ByteRange(0, firstPiece(seconds: seconds) - 1), mayEndEarly: true);
    var head = first;
    var found = find(first.bytes, total: first.total);
    if (found case HeadCut(:final through)) {
      final rest = await fetch(ByteRange(first.bytes.length, through), mayEndEarly: false);
      if (rest.total != first.total) throw const RipperError(RipperErrorKind.totalMismatch);
      final builder = BytesBuilder(copy: false)
        ..add(first.bytes)
        ..add(rest.bytes);
      head = (bytes: builder.takeBytes(), total: first.total);
      found = find(head.bytes, total: head.total);
    }
    return switch (found) {
      HeadFound(:final indexRange) => (bytes: head.bytes.sublist(0, indexRange.end + 1), total: head.total),
      _ => head,
    };
  }
}
