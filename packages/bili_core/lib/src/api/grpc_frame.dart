import 'dart:io' show gzip;
import 'dart:typed_data';

/// Why GetTicket's answer holds no ticket, in fixed words, so a log line can carry them.
final class TicketFailure implements Exception {
  const TicketFailure(this.cause);

  final String cause;

  @override
  String toString() => 'TicketFailure($cause)';
}

/// gRPC's framing of a message: one byte saying whether it is compressed, its length in four, then the message.
abstract final class GrpcFrame {
  static const _header = 5;

  static Uint8List encode(List<int> message) {
    final body = gzip.encode(message);
    final frame = Uint8List(_header + body.length)..[0] = 1;
    ByteData.sublistView(frame).setUint32(1, body.length);
    return frame..setAll(_header, body);
  }

  /// The first message of [body], which the server may leave uncompressed.
  static Uint8List decode(Uint8List body) {
    if (body.length < _header) throw const TicketFailure('no message');
    final end = _header + ByteData.sublistView(body).getUint32(1);
    if (end > body.length) throw const TicketFailure('cut short');
    final message = Uint8List.sublistView(body, _header, end);
    return switch (body[0]) {
      0 => message,
      1 => Uint8List.fromList(gzip.decode(message)),
      _ => throw const TicketFailure('unknown flag'),
    };
  }
}
