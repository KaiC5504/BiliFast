import 'dart:convert';
import 'dart:math' show Random;
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show Hmac, sha256;

import '../shared/protobuf_writer.dart';
import 'app_token.dart';
import 'grpc_frame.dart';
import 'md5.dart';
import 'official_identity.dart';
import 'phone_facts.dart';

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

/// One GetTicket call as the iPhone app makes it (docs/reference/official-iphone-calls.md): its gRPC headers and its
/// signed message. All of it names the account and the phone, so none of it is ever logged.
final class TicketCall {
  TicketCall({
    required this.token,
    required this.buvid,
    required this.fingerprintId,
    required this.sessionId,
    required this.phone,
    required this.userAgent,
    required this.now,
    required this.offset,
    this.idfv,
  });

  static final url = Uri.parse('https://grpc.biliapi.net/bilibili.api.ticket.v1.Ticket/GetTicket');

  static const _keyId = 'ec01';

  /// The app's own key, public and the same for every install.
  static const _key = 'Ezlc3tgtl';

  final AppToken token;
  final String buvid;
  final String fingerprintId;
  final String sessionId;
  final PhoneFacts phone;
  final String userAgent;
  final DateTime now;

  /// The phone's own time from UTC.
  final Duration offset;
  final String? idfv;

  static final _build = int.parse(IphoneLabels.build);

  Uint8List get body => GrpcFrame.encode(message);

  Uint8List get message {
    final context = <(String, Uint8List)>[('x-exbadbasket', Uint8List(0)), ('x-fingerprint', _fingerprint)];
    final writer = ProtobufWriter();
    for (final (key, value) in context) {
      writer.bytes(1, ProtobufWriter.of({1: key, 2: value}).data);
    }
    writer
      ..string(2, _keyId)
      ..bytes(3, sign(_device, context));
    return writer.data;
  }

  /// HMAC-SHA256 over the device header's bytes, then each context entry's key and value.
  static List<int> sign(List<int> device, List<(String, List<int>)> context) =>
      Hmac(sha256, utf8.encode(_key)).convert([
        ...device,
        for (final (key, value) in context) ...[...utf8.encode(key), ...value],
      ]).bytes;

  Map<String, String> get headers => {
    'content-type': 'application/grpc',
    'grpc-encoding': 'gzip',
    'grpc-accept-encoding': 'identity,gzip',
    'te': 'trailers',
    'User-Agent': userAgent,
    'authorization': 'identify_v1 ${token.accessToken}',
    'buvid': buvid,
    'x-bili-mid': '${token.mid}',
    'x-bili-device-bin': _bin(_device),
    'x-bili-fawkes-req-bin': _bin(ProtobufWriter.of({1: 'iphone', 2: 'prod', 3: sessionId}).data),
    'x-bili-metadata-bin': _bin(
      ProtobufWriter.of({
        1: token.accessToken,
        2: 'iphone',
        3: 'phone',
        4: _build,
        5: IphoneLabels.channel,
        6: buvid,
        7: 'ios',
      }).data,
    ),
    'x-bili-locale-bin': _bin(
      ProtobufWriter.of({
        1: _locale(const PhoneLocale(language: 'zh', script: 'Hans', region: 'CN')),
        2: _locale(phone.locale),
        4: phone.timeZone,
        5: utcOffset(offset),
      }).data,
    ),
    // Always Wi-Fi, as the other calls' User-Agent says.
    'x-bili-network-bin': _bin(ProtobufWriter.of({1: 1}).data),
  };

  static String utcOffset(Duration offset) {
    final minutes = offset.inMinutes.abs();
    String two(int value) => '$value'.padLeft(2, '0');
    return '${offset.isNegative ? '-' : '+'}${two(minutes ~/ 60)}:${two(minutes % 60)}';
  }

  /// gRPC's `-bin` headers carry base64 without its padding.
  static String _bin(List<int> bytes) => base64.encode(bytes).replaceAll('=', '');

  static Uint8List _locale(PhoneLocale locale) =>
      ProtobufWriter.of({1: locale.language, 2: locale.script, 3: locale.region}).data;

  late final Uint8List _device = ProtobufWriter.of({
    1: 1,
    2: _build,
    3: buvid,
    4: 'iphone',
    5: 'ios',
    6: 'phone',
    7: IphoneLabels.channel,
    8: 'Apple',
    9: phone.model,
    10: phone.osVersion,
    13: IphoneLabels.version,
    14: fingerprintId,
  }).data;

  Uint8List get _fingerprint => ProtobufWriter.of({
    1: 'iOS',
    2: 1,
    3: phone.osVersion,
    4: now.millisecondsSinceEpoch,
    5: '00000000-0000-0000-0000-000000000000',
    6: idfv?.toUpperCase(),
    7: phone.model,
    8: 'Apple',
    12: 'false',
    14: 'zh-Hans-CN',
    16: 'WIFI',
    17: phone.region,
    18: 'Darwin',
    19: phone.memory,
    20: 'localhost',
    22: 'false',
    23: 1,
    24: IphoneLabels.version,
    25: IphoneLabels.build,
    26: '${token.mid}',
    27: IphoneLabels.channel,
    30: fingerprintId,
  }).data;
}
