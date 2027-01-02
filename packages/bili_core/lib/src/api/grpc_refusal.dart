import 'dart:convert';

import '../danmaku/protobuf_reader.dart';
import '../shared/protobuf_message.dart';
import 'bili_error.dart';

/// Reads why a gRPC call was turned down. Bilibili puts a code of its own in `grpc-status`, or under a general status
/// in `grpc-message` or `grpc-status-details-bin`.
abstract final class GrpcRefusal {
  /// Risk control's code in the answer's [headers], null when it wasn't risk control. Of the texts only the number is
  /// read.
  static int? riskControl(Map<String, String> headers) {
    final found = {
      int.tryParse(headers['grpc-status'] ?? ''),
      for (final match in _code.allMatches(_decoded(headers['grpc-message'] ?? ''))) int.parse(match[0]!),
      ..._details(headers['grpc-status-details-bin'] ?? ''),
    };
    return BiliRiskControlError.codes.where(found.contains).firstOrNull;
  }

  /// Bilibili's own code for a refusal under a general status, null when the answer's [headers] name none.
  static int? code(Map<String, String> headers) {
    final named = _details(headers['grpc-status-details-bin'] ?? '').skip(1).where((code) => code != 0).firstOrNull;
    return named?.toSigned(32) ?? int.tryParse(_decoded(headers['grpc-message'] ?? ''));
  }

  static final _code = RegExp(r'(?<!\w)-\d{3}(?!\d)');

  /// gRPC escapes the bytes outside plain ASCII, and may escape others; a broken escape stands as it came.
  static String _decoded(String message) => message.replaceAllMapped(
    RegExp('%([0-9A-Fa-f]{2})'),
    (match) => String.fromCharCode(int.parse(match[1]!, radix: 16)),
  );

  /// The codes of a `google.rpc.Status`, whose details (3, each an `Any` with the message in 2) hold Bilibili's own.
  static List<int> _details(String header) {
    if (header.isEmpty) return const [];
    try {
      final status = ProtobufMessage(base64.decode(base64.normalize(header)));
      return [status.integer(1), for (final detail in status.messages(3)) detail.message(2)?.integer(1) ?? 0];
    } on FormatException {
      return const [];
    } on ProtobufError {
      return const [];
    }
  }
}
