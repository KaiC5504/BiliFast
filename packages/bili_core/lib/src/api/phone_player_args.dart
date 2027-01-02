import 'dart:typed_data';

import '../shared/protobuf_writer.dart';
import 'official_identity.dart';
import 'phone_facts.dart';

/// What the iPhone app says of its player (`PlayerArgs`) in the gRPC calls whose answers can bring streams.
Uint8List phonePlayerArgs(PhoneFacts phone, {required int quality}) {
  final args = ProtobufWriter()
    ..varint(1, quality)
    ..varint(3, IphoneLabels.fnval)
    ..varint(5, 1)
    ..varint(7, 1);
  for (final MapEntry(:key, :value) in phone.edges.entries) {
    args.bytes(8, ProtobufWriter.of({1: key, 2: value}).data);
  }
  return args.data;
}
