import 'dart:convert';
import 'dart:typed_data';

import '../shared/protobuf_writer.dart';
import 'app_token.dart';
import 'official_identity.dart';
import 'phone_facts.dart';

/// An official answer that is whole but is for a video the website has to answer for, [why] in fixed words. The call itself
/// worked.
final class LeftToWebsite implements Exception {
  const LeftToWebsite(this.why);

  final String why;

  @override
  String toString() => 'LeftToWebsite($why)';
}

/// Who and what a gRPC call of the iPhone app names, in its headers (docs/reference/official-iphone-calls.md). All of it
/// names the account and the phone, so none of it is ever logged.
final class PhoneCall {
  PhoneCall({
    required this.token,
    required this.buvid,
    required this.fingerprintId,
    required this.sessionId,
    required this.phone,
    required this.userAgent,
    required this.offset,
  });

  static const _host = 'https://grpc.biliapi.net';

  /// [method] with its service, as `bilibili.app.viewunite.v1.View/View`.
  static Uri url(String method) => Uri.parse('$_host/$method');

  final AppToken token;
  final String buvid;
  final String fingerprintId;
  final String sessionId;
  final PhoneFacts phone;
  final String userAgent;

  /// The phone's own time from UTC.
  final Duration offset;

  static final _build = int.parse(IphoneLabels.build);

  Map<String, String> headers({String? ticket}) => {
    'content-type': 'application/grpc',
    'grpc-encoding': 'gzip',
    'grpc-accept-encoding': 'identity,gzip',
    'te': 'trailers',
    'User-Agent': userAgent,
    'authorization': 'identify_v1 ${token.accessToken}',
    'buvid': buvid,
    'x-bili-mid': '${token.mid}',
    'x-bili-ticket': ?ticket,
    'x-bili-device-bin': _bin(device),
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

  late final Uint8List device = ProtobufWriter.of({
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
}
