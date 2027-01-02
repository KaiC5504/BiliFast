import 'dart:convert';
import 'dart:math' show Random;
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show Hmac, sha256;

import '../shared/protobuf_writer.dart';
import 'grpc_frame.dart';
import 'md5.dart';
import 'official_identity.dart';
import 'phone_call.dart';

/// The id a ticket's request knows this install by, made once and kept.
abstract final class TicketFingerprint {
  static final _shape = RegExp(r'^[0-9A-F]{64}$');

  /// 64 upper-case hex characters: [buvid]'s MD5, the local time [madeAt], 16 random ones and a check byte.
  static String make({required String buvid, required DateTime madeAt, Random? random}) {
    final source = random ?? Random.secure();
    String digits(int value, int width) => '$value'.padLeft(width, '0');
    final body = [
      MD5.hex(buvid).toUpperCase(),
      digits(madeAt.year, 4),
      for (final part in [madeAt.month, madeAt.day, madeAt.hour, madeAt.minute, madeAt.second]) digits(part, 2),
      for (var i = 0; i < 16; i++) source.nextInt(16).toRadixString(16).toUpperCase(),
    ].join();
    return '$body${_check(body)}';
  }

  static bool isValid(String id) => _shape.hasMatch(id) && id.endsWith(_check(id.substring(0, 62)));

  /// The local time written in [id] by [make]; null when it can't be read.
  static DateTime? madeAt(String id) {
    final text = RegExp(r'^\d{14}$').stringMatch(isValid(id) ? id.substring(32, 46) : '');
    if (text == null) return null;
    int part(int start, [int width = 2]) => int.parse(text.substring(start, start + width));
    final (year, month, day, hour, minute, second) = (part(0, 4), part(4), part(6), part(8), part(10), part(12));
    // UTC has every hour, so only a date that doesn't exist comes back as another.
    final real = DateTime.utc(year, month, day, hour, minute, second);
    if ((real.month, real.day, real.hour, real.minute, real.second) != (month, day, hour, minute, second)) return null;
    return DateTime(year, month, day, hour, minute, second);
  }

  static String _check(String body) {
    var sum = 0;
    for (var i = 0; i < body.length; i += 2) {
      sum += int.parse(body.substring(i, i + 2), radix: 16);
    }
    return (sum & 0xFF).toRadixString(16).padLeft(2, '0').toUpperCase();
  }
}

/// One GetTicket call as the iPhone app makes it (docs/reference/official-iphone-calls.md): its signed message. All of it
/// names the account and the phone, so none of it is ever logged.
final class TicketCall {
  TicketCall({required this.call, required this.now, this.idfv});

  static final url = PhoneCall.url('bilibili.api.ticket.v1.Ticket/GetTicket');

  static const _keyId = 'ec01';

  /// The app's own key, public and the same for every install.
  static const _key = 'Ezlc3tgtl';

  final PhoneCall call;
  final DateTime now;
  final String? idfv;

  Map<String, String> get headers => call.headers();

  Uint8List get body => GrpcFrame.encode(message);

  Uint8List get message {
    final context = <(String, Uint8List)>[('x-exbadbasket', Uint8List(0)), ('x-fingerprint', _fingerprint)];
    final writer = ProtobufWriter();
    for (final (key, value) in context) {
      writer.bytes(1, ProtobufWriter.of({1: key, 2: value}).data);
    }
    writer
      ..string(2, _keyId)
      ..bytes(3, sign(call.device, context));
    return writer.data;
  }

  /// HMAC-SHA256 over the device header's bytes, then each context entry's key and value.
  static List<int> sign(List<int> device, List<(String, List<int>)> context) =>
      Hmac(sha256, utf8.encode(_key)).convert([
        ...device,
        for (final (key, value) in context) ...[...utf8.encode(key), ...value],
      ]).bytes;

  Uint8List get _fingerprint => ProtobufWriter.of({
    1: 'iOS',
    2: 1,
    3: call.phone.osVersion,
    4: now.millisecondsSinceEpoch,
    5: '00000000-0000-0000-0000-000000000000',
    6: idfv?.toUpperCase(),
    7: call.phone.model,
    8: 'Apple',
    12: 'false',
    14: 'zh-Hans-CN',
    16: 'WIFI',
    17: call.phone.region,
    18: 'Darwin',
    19: call.phone.memory,
    20: 'localhost',
    22: 'false',
    23: 1,
    24: IphoneLabels.version,
    25: IphoneLabels.build,
    26: '${call.token.mid}',
    27: IphoneLabels.channel,
    30: call.fingerprintId,
  }).data;
}
