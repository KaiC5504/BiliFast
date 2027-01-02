import 'dart:convert';
import 'dart:typed_data';

import '../danmaku/protobuf_reader.dart';
import 'grpc_frame.dart';

/// Bilibili's `x-bili-ticket`, a JWT of a few hours, got with one account's token.
final class OfficialTicket {
  const OfficialTicket({required this.value, required this.expiresAt, required this.mid});

  /// GetTicket's answer to [mid]'s call. Throws when it holds no ticket that can be sent and that outlives [now].
  factory OfficialTicket.answered(Uint8List body, {required int mid, required DateTime now}) {
    final reader = ProtobufReader(GrpcFrame.decode(body));
    var value = '';
    var createdAt = 0;
    var ttl = 0;
    for (var next = reader.next(); next != null; next = reader.next()) {
      switch ((next.field, next.wireType)) {
        case (1, 2):
          value = utf8.decode(reader.lengthDelimited());
        case (2, 0):
          createdAt = reader.varint();
        case (3, 0):
          ttl = reader.varint();
        default:
          reader.skip(next.wireType);
      }
    }
    if (!_sendable.hasMatch(value)) throw const TicketFailure('none');
    final end = _jwtEnd(value) ?? createdAt + ttl;
    final ticket = OfficialTicket(
      value: value,
      expiresAt: DateTime.fromMillisecondsSinceEpoch(end * 1000, isUtc: true),
      mid: mid,
    );
    if (ticket.expired(now)) throw const TicketFailure('already over');
    return ticket;
  }

  /// What [toJson] wrote; null for anything else.
  static OfficialTicket? fromJson(Object? json) {
    if (json case {'value': final String value, 'expires_at': final int seconds, 'mid': final int mid}
        when _sendable.hasMatch(value) && seconds > 0 && seconds <= _lastSecond) {
      return OfficialTicket(
        value: value,
        expiresAt: DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true),
        mid: mid,
      );
    }
    return null;
  }

  /// A header takes nothing else: a line break or a stray byte would fail every call that carries the ticket.
  static final _sendable = RegExp(r'^[\x21-\x7E]+$');

  /// The last one a [DateTime] holds.
  static const _lastSecond = 8640000000000;

  final String value;
  final DateTime expiresAt;

  /// The account whose token it was got with.
  final int mid;

  bool expired(DateTime now) => !now.isBefore(expiresAt);

  /// The JWT's `exp`, in seconds; null when the ticket isn't one or has none.
  static int? _jwtEnd(String value) {
    final parts = value.split('.');
    if (parts.length != 3) return null;
    try {
      final claims = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))));
      return claims is Map<String, Object?> && claims['exp'] is int ? claims['exp'] as int : null;
    } on FormatException {
      return null;
    }
  }

  Map<String, Object> toJson() => {'value': value, 'expires_at': expiresAt.millisecondsSinceEpoch ~/ 1000, 'mid': mid};

  // The ticket is a credential, so it never reaches a log or a test's failure message.
  @override
  String toString() => 'OfficialTicket(expiresAt: ${expiresAt.toIso8601String()})';
}
