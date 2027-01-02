import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:math';
import 'dart:typed_data';

import 'package:bili_core/api.dart' show AppToken, MD5, OfficialIdentity, PhoneFacts, TicketFingerprint;
import 'package:bili_core/src/api/grpc_frame.dart';
import 'package:bili_core/src/api/phone_call.dart';
import 'package:bili_core/src/api/ticket_call.dart';
import 'package:bili_core/src/danmaku/protobuf_reader.dart';
import 'package:test/test.dart';

import '../danmaku/protobuf_writer.dart';

// Every value is made up.
const buvid = 'Y0000123456789ABCDEF0123456789ABCDEF';
const fingerprintId = '00112233445566778899AABBCCDDEEFF202701020304050123456789ABCDEF0E';
const vendorId = 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee';

// Worked out with Python's hmac over a message built there by hand, not with the code under test.
const handMadeDevice =
    '080110acce812c1a2459303030303132333435363738394142434445463031323334353637383941424344454622066970686f6e652a03696f73'
    '320570686f6e653a0d70696e6b5f6f7665727365617342054170706c654a0d6950686f6e652031352050726f520632362e342e316a06392e3233'
    '2e31724030303131323233333434353536363737383839394141424243434444454546463230323730313032303330343035303132333435363738'
    '394142434445463045';
const handMadeSign = '0c043e16aa8b1e6851c0a597d416f48c5b6ff19a8a7a1a190a9557da2a406626';

final now = DateTime.fromMillisecondsSinceEpoch(1702204169000, isUtc: true);

final phone = PhoneFacts.of(
  identifier: 'iPhone16,1',
  osVersion: '26.4.1',
  darwin: '25.4.0',
  shortEdge: 1179,
  longEdge: 2556,
  language: 'en-GB',
  region: 'SG',
  timeZone: 'Asia/Singapore',
  memory: 8000000000,
);

TicketCall callOf({PhoneFacts? from, String? idfv = vendorId, Duration offset = const Duration(hours: 8)}) =>
    TicketCall(
      call: PhoneCall(
        token: AppToken(
          accessToken: 'MADE-UP-ACCESS',
          refreshToken: 'MADE-UP-REFRESH',
          mid: 7,
          expiresAt: DateTime.utc(2027, 4, 1),
          identity: OfficialIdentity.iphone,
        ),
        buvid: buvid,
        fingerprintId: fingerprintId,
        sessionId: '0a1b2c3d',
        phone: from ?? phone,
        userAgent: 'MADE-UP-AGENT',
        offset: offset,
      ),
      now: now,
      idfv: idfv,
    );

/// A message's fields in order: ints as they are, the rest as bytes.
List<(int, Object)> fieldsOf(Uint8List message) {
  final reader = ProtobufReader(message);
  final fields = <(int, Object)>[];
  for (var next = reader.next(); next != null; next = reader.next()) {
    fields.add((next.field, next.wireType == 0 ? reader.varint() : reader.lengthDelimited()));
  }
  return fields;
}

/// The same with its bytes as text.
Map<int, Object> textsOf(Uint8List message) => {
  for (final (field, value) in fieldsOf(message)) field: value is Uint8List ? utf8.decode(value) : value,
};

Uint8List unpadded(String header) {
  expect(header, isNot(contains('=')));
  return base64.decode(base64.normalize(header));
}

String hexOf(List<int> bytes) => [for (final byte in bytes) byte.toRadixString(16).padLeft(2, '0')].join();

void main() {
  group('the message', () {
    test('is two context entries, the key id and the sign', () {
      final fields = fieldsOf(callOf().message);
      expect(fields.map((field) => field.$1), [1, 1, 2, 3]);
      expect(textsOf(fields[0].$2 as Uint8List), {1: 'x-exbadbasket', 2: ''});
      final print = fieldsOf(fields[1].$2 as Uint8List);
      expect(print.map((field) => field.$1), [1, 2]);
      expect(utf8.decode(print[0].$2 as Uint8List), 'x-fingerprint');
      expect(utf8.decode(fields[2].$2 as Uint8List), 'ec01');
      expect(fields[3].$2, hasLength(32));

      expect(textsOf(print[1].$2 as Uint8List), {
        1: 'iOS',
        2: 1,
        3: '26.4.1',
        4: 1702204169000,
        5: '00000000-0000-0000-0000-000000000000',
        6: 'AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE',
        7: 'iPhone 15 Pro',
        8: 'Apple',
        12: 'false',
        14: 'zh-Hans-CN',
        16: 'WIFI',
        17: 'SG',
        18: 'Darwin',
        19: 8000000000,
        20: 'localhost',
        22: 'false',
        23: 1,
        24: '9.23.1',
        25: '92301100',
        26: '7',
        27: 'pink_overseas',
        30: fingerprintId,
      });
    });

    test('a fact the phone does not give leaves its field out', () {
      final fields = fieldsOf(callOf(from: PhoneFacts.recorded, idfv: null).message);
      final print = textsOf(fieldsOf(fields[1].$2 as Uint8List)[1].$2 as Uint8List);
      expect(print.keys, isNot(anyOf(contains(6), contains(17), contains(19))));
      expect(print[30], fingerprintId);
    });

    test('is signed as worked out by hand', () {
      final call = callOf();
      expect(hexOf(unpadded(call.headers['x-bili-device-bin']!)), handMadeDevice);
      expect(hexOf(fieldsOf(call.message).last.$2 as Uint8List), handMadeSign);
      expect(
        hexOf(
          TicketCall.sign(
            [8, 1],
            [
              ('x-exbadbasket', const []),
              ('x-fingerprint', ProtobufWriter.of({1: 'iOS'}).data),
            ],
          ),
        ),
        'c0c7273d0485688870b046b0d08062d41341f72d79b0c5f65a53c43cc6913d1f',
      );
    });
  });

  test('the headers are the gRPC ones, the account and the phone, with no cookie or Referer', () {
    final headers = callOf().headers;
    final plain = Map.of(headers)..removeWhere((name, _) => name.endsWith('-bin'));
    expect(plain, {
      'content-type': 'application/grpc',
      'grpc-encoding': 'gzip',
      'grpc-accept-encoding': 'identity,gzip',
      'te': 'trailers',
      'User-Agent': 'MADE-UP-AGENT',
      'authorization': 'identify_v1 MADE-UP-ACCESS',
      'buvid': buvid,
      'x-bili-mid': '7',
    });
    expect(textsOf(unpadded(headers['x-bili-fawkes-req-bin']!)), {1: 'iphone', 2: 'prod', 3: '0a1b2c3d'});
    expect(textsOf(unpadded(headers['x-bili-metadata-bin']!)), {
      1: 'MADE-UP-ACCESS',
      2: 'iphone',
      3: 'phone',
      4: 92301100,
      5: 'pink_overseas',
      6: buvid,
      7: 'ios',
    });
    final locale = {
      for (final (field, value) in fieldsOf(unpadded(headers['x-bili-locale-bin']!))) field: value as Uint8List,
    };
    expect(locale.keys, [1, 2, 4, 5]);
    expect(textsOf(locale[1]!), {1: 'zh', 2: 'Hans', 3: 'CN'});
    expect(textsOf(locale[2]!), {1: 'en', 3: 'GB'});
    expect(utf8.decode(locale[4]!), 'Asia/Singapore');
    expect(utf8.decode(locale[5]!), '+08:00');
    expect(textsOf(unpadded(headers['x-bili-network-bin']!)), {1: 1});
  });

  test('a phone that names no time zone leaves it out', () {
    final locale = fieldsOf(unpadded(callOf(from: PhoneFacts.recorded).headers['x-bili-locale-bin']!));
    expect(locale.map((field) => field.$1), [1, 2, 5]);
  });

  test('a UTC offset is written with its sign and two digits a part', () {
    expect(PhoneCall.utcOffset(const Duration(hours: 8)), '+08:00');
    expect(PhoneCall.utcOffset(Duration.zero), '+00:00');
    expect(PhoneCall.utcOffset(-const Duration(hours: 3, minutes: 30)), '-03:30');
  });

  group('the fingerprint id', () {
    test("is the buvid's MD5, the local time, 16 random digits and the check byte", () {
      final id = TicketFingerprint.make(buvid: buvid, madeAt: DateTime(2027, 1, 2, 3, 4, 5), random: Random(1));
      expect(id, matches(RegExp(r'^[0-9A-F]{64}$')));
      expect(id.substring(0, 32), MD5.hex(buvid).toUpperCase());
      expect(id.substring(32, 46), '20270102030405');
      var sum = 0;
      for (var i = 0; i < 31; i++) {
        sum += int.parse(id.substring(i * 2, i * 2 + 2), radix: 16);
      }
      expect(int.parse(id.substring(62), radix: 16), sum % 256);
      expect(TicketFingerprint.isValid(id), isTrue);
      expect(TicketFingerprint.make(buvid: buvid, madeAt: DateTime(2027, 1, 2, 3, 4, 5), random: Random(2)), isNot(id));
    });

    test('is taken back only whole, upper case and with its check byte', () {
      expect(TicketFingerprint.isValid(fingerprintId), isTrue, reason: 'its check byte was worked out by hand');
      expect(TicketFingerprint.isValid(fingerprintId.replaceRange(0, 1, '1')), isFalse);
      expect(TicketFingerprint.isValid(fingerprintId.toLowerCase()), isFalse);
      expect(TicketFingerprint.isValid(fingerprintId.substring(2)), isFalse);
      expect(TicketFingerprint.isValid(''), isFalse);
    });

    test('gives back the local time it was made at', () {
      expect(TicketFingerprint.madeAt(fingerprintId), DateTime(2027, 1, 2, 3, 4, 5));
      final made = DateTime(2028, 2, 29, 23, 59, 58);
      expect(TicketFingerprint.madeAt(TicketFingerprint.make(buvid: buvid, madeAt: made)), made);
    });

    test('gives no time when it is broken or says none', () {
      String withTime(String time) {
        final body = '${fingerprintId.substring(0, 32)}$time${fingerprintId.substring(46, 62)}';
        final sum = [for (var i = 0; i < 62; i += 2) int.parse(body.substring(i, i + 2), radix: 16)];
        return '$body${hexOf([sum.reduce((a, b) => a + b) & 0xFF]).toUpperCase()}';
      }

      expect(TicketFingerprint.madeAt(withTime('20270102030405')), isNotNull, reason: 'the helper makes whole ids');
      for (final time in ['2027010203040A', '20271302030405', '20270230030405', '20270102240405', '20270102036005']) {
        expect(TicketFingerprint.madeAt(withTime(time)), isNull, reason: time);
      }
      for (final id in ['', 'MADE-UP', '${fingerprintId.substring(0, 62)}0F', fingerprintId.toLowerCase()]) {
        expect(TicketFingerprint.madeAt(id), isNull, reason: id);
      }
    });
  });

  group('a gRPC frame', () {
    final message = utf8.encode('a made-up message ' * 20);

    test('goes out compressed behind its flag and length', () {
      final frame = GrpcFrame.encode(message);
      expect(frame[0], 1);
      expect(frame.sublist(1, 5), [0, 0, 0, frame.length - 5]);
      expect(gzip.decode(frame.sublist(5)), message);
      expect(GrpcFrame.decode(frame), message);
    });

    test('is read plain too, and only its own length', () {
      final plain = Uint8List.fromList([0, 0, 0, 0, 3, 7, 8, 9, 99]);
      expect(GrpcFrame.decode(plain), [7, 8, 9]);
    });

    test('a broken one is refused', () {
      void expectFailure(List<int> bytes, Matcher matcher) =>
          expect(() => GrpcFrame.decode(Uint8List.fromList(bytes)), matcher, reason: '$bytes');
      Matcher because(String cause) => throwsA(isA<TicketFailure>().having((failed) => failed.cause, 'cause', cause));
      expectFailure([], because('no message'));
      expectFailure([0, 0, 0, 0], because('no message'));
      expectFailure([0, 0, 0, 0, 3, 7, 8], because('cut short'));
      expectFailure([2, 0, 0, 0, 1, 7], because('unknown flag'));
      expectFailure([1, 0, 0, 0, 3, 7, 8, 9], throwsFormatException);
    });
  });
}
