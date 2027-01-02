import 'dart:convert';
import 'dart:typed_data';

import '../danmaku/protobuf_reader.dart';

/// A message's fields by number. One that is absent reads as 0, '' or none, and a repeated one's last value stands for
/// it, as protobuf has it.
final class ProtobufMessage {
  ProtobufMessage(Uint8List data) {
    final reader = ProtobufReader(data);
    for (var tag = reader.next(); tag != null; tag = reader.next()) {
      final (:field, :wireType) = tag;
      switch (wireType) {
        case 0:
          _numbers[field] = reader.varint();
        case 2:
          (_bytes[field] ??= []).add(reader.lengthDelimited());
        default:
          reader.skip(wireType);
      }
    }
  }

  final _numbers = <int, int>{};
  final _bytes = <int, List<Uint8List>>{};

  /// Null when absent.
  int? number(int field) => _numbers[field];

  int integer(int field) => _numbers[field] ?? 0;

  List<String> texts(int field) => [
    for (final bytes in _bytes[field] ?? const <Uint8List>[]) utf8.decode(bytes, allowMalformed: true),
  ];

  String text(int field) {
    final bytes = _bytes[field]?.last;
    return bytes == null ? '' : utf8.decode(bytes, allowMalformed: true);
  }

  ProtobufMessage? message(int field) {
    final bytes = _bytes[field]?.last;
    return bytes == null ? null : ProtobufMessage(bytes);
  }

  List<ProtobufMessage> messages(int field) => [
    for (final bytes in _bytes[field] ?? const <Uint8List>[]) ProtobufMessage(bytes),
  ];
}
