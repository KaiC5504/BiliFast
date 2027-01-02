import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:typed_data';

import 'package:bili_core/api.dart';
import 'package:bili_core/src/api/event_frame.dart';
import 'package:test/test.dart';

import 'ticket_call_test.dart' show buvid, fieldsOf, fingerprintId, hexOf, phone, textsOf;

// Worked out with Python's struct over a message built there by hand, not with the code under test.
const handMadeFrame =
    '5244494f800001c972056170704964800000013108706c6174666f726d8000000131076576656e7449648000000f746d2e6d6164652e'
    '75702e73686f77056c6f674964800000063030313533380e61707056657273696f6e436f64658000000839323330313130300a0f746d'
    '2e6d6164652e75702e73686f7712d001080110011a245930303030313233343536373839414243444546303132333435363738394142'
    '43444546220d70696e6b5f6f766572736561732a054170706c6532245930303030313233343536373839414243444546303132333435'
    '363738394142434445463a0d6950686f6e652031352050726f420632362e342e3148fe8d94ff9c347240303031313232333334343535'
    '363637373838393941414242434344444545464632303237303130323033303430353031323334353637383941424344454630457a08'
    '30613162326333641a1408012a06392e32332e31320839323330313130302201372880f7dba2ad34320630303135333840ac02480362'
    '006a060a01611201316a050a0162120070017885f7dba2ad348001b88edca2ad3492011c0a1073746172745f73657373696f6e5f6964'
    '120830306330666665659201150a11706f6c617269735f616374696f6e5f69641200';

/// One event of a batch as sent.
typedef SentEvent = ({
  Map<String, String> pairs,
  Map<int, Object> fields,
  Map<String, String> own,
  Map<String, String> launch,
});

/// A batch's events, read without the code that writes them. An event's fields leave out its entries: its `own` keys
/// and its `launch`'s.
List<SentEvent> readBatch(Uint8List body) {
  final bytes = Uint8List.fromList(gzip.decode(body));
  final data = ByteData.sublistView(bytes);
  final events = <SentEvent>[];
  var at = 0;
  int length() {
    final raw = data.getUint32(at);
    expect(raw & 0x80000000, isNot(0), reason: 'the top bit');
    at += 4;
    return raw & 0x7FFFFFFF;
  }

  while (at < bytes.length) {
    expect(ascii.decode(bytes.sublist(at, at + 4)), 'RDIO');
    at += 4;
    final size = length();
    expect(bytes[at++], serialCheck(size));
    final end = at + size;
    final pairs = <String, String>{};
    for (var i = 0; i < 5; i++) {
      final name = bytes[at++];
      final key = ascii.decode(bytes.sublist(at, at += name));
      final value = length();
      pairs[key] = utf8.decode(bytes.sublist(at, at += value));
    }
    final all = fieldsOf(bytes.sublist(at, end));
    events.add((
      pairs: pairs,
      fields: {
        for (final (field, value) in all)
          if (field != 13 && field != 18) field: value,
      },
      own: entriesOf(all, 13),
      launch: entriesOf(all, 18),
    ));
    at = end;
  }
  expect(at, bytes.length);
  return events;
}

Map<String, String> entriesOf(List<(int, Object)> fields, int number) {
  final entries = [
    for (final (field, value) in fields)
      if (field == number) fieldsOf(value as Uint8List),
  ];
  for (final entry in entries) {
    expect([for (final (field, _) in entry) field], [1, 2], reason: 'an empty value is written too');
  }
  return {for (final entry in entries) utf8.decode(entry[0].$2 as Uint8List): utf8.decode(entry[1].$2 as Uint8List)};
}

/// The check byte a bit at a time, as the polynomial is defined.
int serialCheck(int length) {
  var crc = 0;
  for (var i = 0; i < 32; i++) {
    final feedback = (crc ^ (length >>> i)) & 1;
    crc >>>= 1;
    if (feedback == 1) crc ^= 0xB2;
  }
  return crc ^ 0xA9;
}

final time = DateTime.utc(2027, 1, 2, 3);

/// Not the time in [fingerprintId]'s own digits, whatever zone they are read in.
final firstLaunch = DateTime.utc(2026, 11, 12, 13, 14, 15, 678);

EventFrame frameOf() => EventFrame(
  mid: 7,
  buvid: buvid,
  fingerprintId: fingerprintId,
  firstLaunch: firstLaunch,
  sessionId: '0a1b2c3d',
  startSessionId: '00c0ffee',
  phone: phone,
);

NumberedEvent numbered(
  AppEventKind kind, {
  int serial = 300,
  Map<String, String> fields = const {'a': '1', 'b': ''},
  PageStay? page,
}) => NumberedEvent(
  AppEvent(id: 'tm.made.up.${kind.name}', kind: kind, at: time, fields: fields, page: page),
  serial: serial,
  numberedAt: time.add(const Duration(milliseconds: 5)),
);

Uint8List bodyOf(List<NumberedEvent> events) => frameOf().body(events, sentAt: time.add(const Duration(seconds: 3)));

void main() {
  test('a whole frame is the one made by hand', () {
    expect(hexOf(gzip.decode(bodyOf([numbered(AppEventKind.show)]))), handMadeFrame);
  });

  test("the check byte is the length's", () {
    const byHand = {
      0: 0xA9,
      1: 0x0B,
      2: 0x88,
      128: 0x6E,
      255: 0x4D,
      256: 0x42,
      300: 0x5E,
      65536: 0x69,
      0x01020304: 0x68,
    };
    for (final MapEntry(key: length, value: check) in byHand.entries) {
      expect(EventFrame.checkByte(length), check, reason: '$length');
      expect(serialCheck(length), check, reason: '$length');
    }
  });

  test('a length is four big-endian bytes with the top bit set, short or long', () {
    expect(hexOf(EventFrame.framed([1, 2])), '5244494f80000002880102');
    final long = EventFrame.framed(List.filled(65536, 0));
    expect(hexOf(long.sublist(0, 10)), '5244494f800100006900');
    expect(long, hasLength(9 + 65536));
  });

  test('every field of a show is where the reference puts it', () {
    final event = readBatch(bodyOf([numbered(AppEventKind.show)])).single;
    expect(event.pairs, {
      'appId': '1',
      'platform': '1',
      'eventId': 'tm.made.up.show',
      'logId': '001538',
      'appVersionCode': '92301100',
    });
    expect(event.fields.keys, [1, 2, 3, 4, 5, 6, 8, 9, 12, 14, 15, 16]);
    expect(event.own, {'a': '1', 'b': ''});
    expect(event.launch, {'polaris_action_id': '', 'start_session_id': '00c0ffee'});
    final ms = time.millisecondsSinceEpoch;
    expect(textsOf(event.fields[2]! as Uint8List), {
      1: 1,
      2: 1,
      3: buvid,
      4: 'pink_overseas',
      5: 'Apple',
      6: buvid,
      7: 'iPhone 15 Pro',
      8: '26.4.1',
      9: 1794489255678,
      14: fingerprintId,
      15: '0a1b2c3d',
    });
    expect(textsOf(event.fields[3]! as Uint8List), {1: 1, 5: '9.23.1', 6: '92301100'});
    String text(int field) => utf8.decode(event.fields[field]! as Uint8List);
    expect((text(1), text(4), text(6), text(12)), ('tm.made.up.show', '7', '001538', ''));
    expect(
      [
        for (final field in [5, 8, 9, 14, 15, 16]) event.fields[field],
      ],
      [ms, 300, 3, 1, ms + 5, ms + 3000],
    );
  });

  test('a click has neither the page nor the empty field; a page has its stay', () {
    final start = time.subtract(const Duration(milliseconds: 4200));
    final [click, page, first] = readBatch(
      bodyOf([
        numbered(AppEventKind.click),
        numbered(
          AppEventKind.page,
          serial: 301,
          page: PageStay(start: start, end: time, from: 'tm.made.up.pv'),
        ),
        numbered(
          AppEventKind.page,
          serial: 302,
          page: PageStay(start: start, end: time),
        ),
      ]),
    );
    expect(click.fields[9], 2);
    expect(click.fields.keys, isNot(anyOf(contains(10), contains(12))));
    final ends = {5: 4200, 6: start.millisecondsSinceEpoch, 7: time.millisecondsSinceEpoch};
    expect((page.fields[8], page.fields[9]), (301, 1));
    expect(page.fields.containsKey(12), isFalse);
    expect(textsOf(page.fields[10]! as Uint8List), {1: 'tm.made.up.pv', ...ends});
    expect(textsOf(first.fields[10]! as Uint8List), ends, reason: 'no page before it is known');
  });

  test("a value outside ASCII is measured in its bytes", () {
    final fields = {'title': '标题' * 60};
    final [one, two] = readBatch(
      bodyOf([numbered(AppEventKind.click, fields: fields), numbered(AppEventKind.show, serial: 301)]),
    );
    expect(one.own, fields);
    expect(two.fields[8], 301);
  });
}
