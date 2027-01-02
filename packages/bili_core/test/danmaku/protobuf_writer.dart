import 'dart:typed_data';

export 'package:bili_core/src/shared/protobuf_writer.dart';

Uint8List dropLast(Uint8List bytes) => Uint8List.sublistView(bytes, 0, bytes.length - 1);
