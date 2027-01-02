import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:typed_data';

import '../shared/protobuf_writer.dart';
import 'event_models.dart';
import 'official_identity.dart';
import 'phone_facts.dart';

/// An event with the number it keeps however often it is sent.
final class NumberedEvent {
  const NumberedEvent(this.event, {required this.serial, required this.numberedAt});

  final AppEvent event;
  final int serial;
  final DateTime numberedAt;
}

/// The event log's format (docs/reference/official-iphone-calls.md, "The event log"): what one account's events from
/// this phone say beside themselves. All of it names the account and the phone, so none of it is ever logged.
final class EventFrame {
  const EventFrame({
    required this.mid,
    required this.buvid,
    required this.fingerprintId,
    required this.firstLaunch,
    required this.sessionId,
    required this.startSessionId,
    required this.phone,
  });

  static const _logId = '001538';
  static const _topBit = 0x80000000;

  final int mid;
  final String buvid;
  final String fingerprintId;
  final DateTime firstLaunch;

  /// The calls' `session_id`.
  final String sessionId;

  /// The event log's own, 8 hex characters a launch.
  final String startSessionId;
  final PhoneFacts phone;

  /// A batch's body: a frame an event, zipped together.
  Uint8List body(Iterable<NumberedEvent> events, {required DateTime sentAt}) {
    final frames = BytesBuilder(copy: false);
    for (final event in events) {
      frames.add(framed(_frame(event, sentAt)));
    }
    return Uint8List.fromList(gzip.encode(frames.takeBytes()));
  }

  static Uint8List framed(List<int> frame) =>
      Uint8List.fromList([...ascii.encode('RDIO'), ..._length(frame.length), checkByte(frame.length), ...frame]);

  /// A reflected CRC-8 of [length] as 4 little-endian bytes.
  static int checkByte(int length) {
    var crc = 0;
    for (var shift = 0; shift < 32; shift += 8) {
      crc ^= (length >>> shift) & 0xFF;
      for (var bit = 0; bit < 8; bit++) {
        crc = crc.isOdd ? (crc >>> 1) ^ 0xB2 : crc >>> 1;
      }
    }
    return crc ^ 0xA9;
  }

  static Uint8List _length(int length) => Uint8List(4)..buffer.asByteData().setUint32(0, length | _topBit);

  Uint8List _frame(NumberedEvent numbered, DateTime sentAt) {
    final frame = BytesBuilder(copy: false);
    final pairs = {
      'appId': '1',
      'platform': '1',
      'eventId': numbered.event.id,
      'logId': _logId,
      'appVersionCode': IphoneLabels.build,
    };
    for (final MapEntry(:key, :value) in pairs.entries) {
      final name = utf8.encode(key);
      final text = utf8.encode(value);
      frame
        ..addByte(name.length)
        ..add(name)
        ..add(_length(text.length))
        ..add(text);
    }
    frame.add(message(numbered, sentAt: sentAt));
    return frame.takeBytes();
  }

  Uint8List message(NumberedEvent numbered, {required DateTime sentAt}) {
    final event = numbered.event;
    final writer = ProtobufWriter()
      ..string(1, event.id)
      ..bytes(2, _device)
      // Always Wi-Fi, as the other calls say.
      ..bytes(3, ProtobufWriter.of({1: 1, 5: IphoneLabels.version, 6: IphoneLabels.build}).data)
      ..string(4, '$mid')
      ..varint(5, event.at.millisecondsSinceEpoch)
      ..string(6, _logId)
      ..varint(8, numbered.serial)
      ..varint(9, event.kind.code);
    if (event.page case final page?) writer.bytes(10, _stay(page));
    if (event.kind == AppEventKind.show) writer.bytes(12, const []);
    for (final MapEntry(:key, :value) in event.fields.entries) {
      writer.bytes(13, _entry(key, value));
    }
    writer
      ..varint(14, 1)
      ..varint(15, numbered.numberedAt.millisecondsSinceEpoch)
      ..varint(16, sentAt.millisecondsSinceEpoch)
      ..bytes(18, _entry('start_session_id', startSessionId))
      ..bytes(18, _entry('polaris_action_id', ''));
    return writer.data;
  }

  Uint8List get _device => ProtobufWriter.of({
    1: 1,
    2: 1,
    3: buvid,
    4: IphoneLabels.channel,
    5: 'Apple',
    6: buvid,
    7: phone.model,
    8: phone.osVersion,
    9: firstLaunch.millisecondsSinceEpoch,
    14: fingerprintId,
    15: sessionId,
  }).data;

  static Uint8List _stay(PageStay stay) => ProtobufWriter.of({
    1: stay.from.isEmpty ? null : stay.from,
    5: stay.end.difference(stay.start).inMilliseconds,
    6: stay.start.millisecondsSinceEpoch,
    7: stay.end.millisecondsSinceEpoch,
  }).data;

  static Uint8List _entry(String key, String value) => ProtobufWriter.of({1: key, 2: value}).data;
}
