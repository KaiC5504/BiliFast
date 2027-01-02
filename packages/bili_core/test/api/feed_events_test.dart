import 'package:bili_core/api.dart';
import 'package:test/test.dart';

import 'ticket_call_test.dart' show phone;

final at = DateTime.fromMillisecondsSinceEpoch(1798858800123, isUtc: true);

/// A card as the iPhone's answer sends it; every value made up.
FeedCard cardOf({required bool big, String? reason, int position = 4}) => FeedCard.fromOfficial({
  'card_goto': big ? 'inline_av_v2' : 'av',
  'card_type': big ? 'large_cover_v9' : 'small_cover_v2',
  'goto': 'av',
  'param': '1001',
  'title': '标题',
  'cover': 'https://i0.hdslb.com/made-up.jpg',
  'bvid': 'BV1xx411c7mD',
  'track_id': 'MADE-UP-TRACK',
  'dalao_feature': 'MADE-UP-FEATURE',
  'pos_rec_unique_id': 'MADE-UP-REL',
  'rcmd_reason': ?reason,
  'player_args': {'aid': 1001, 'cid': 2002, 'duration': 60},
  'args': {'up_id': 3003, 'up_name': 'UP', 'tid': 4004},
}, position: position);

void main() {
  final small = cardOf(big: false, reason: '1万点赞');
  final plain = cardOf(big: false);
  final big = cardOf(big: true, reason: '已关注', position: 1);

  Map<String, String> common(FeedCard card) => {
    'param': '1001',
    'track_id': 'MADE-UP-TRACK',
    'card_type': identical(card, big) ? 'large_cover_v9' : 'small_cover_v2',
    'goto': 'av',
    'rcmd_reason': identical(card, big)
        ? '已关注'
        : identical(card, small)
        ? '1万点赞'
        : '',
    'dalao_feature': 'MADE-UP-FEATURE',
    'card_rel_id': 'MADE-UP-REL',
    'card_material_id': '',
    'style': '2',
    'tm_card_play_state': '1',
    'process_name': 'main',
  };
  String gotoOf(FeedCard card) => identical(card, big) ? 'inline_av_v2' : 'av';
  int placeOf(FeedCard card) => identical(card, big) ? 1 : 4;

  for (final (name, card) in [('small card', small), ('big card', big), ('card with no reason', plain)]) {
    test('a $name shown', () {
      for (final firstScreen in [true, false]) {
        final event = FeedEvents.shown(card, at: at, firstScreen: firstScreen, phone: phone);
        expect((event.id, event.kind, event.at), ('tm.recommend.feed-card.0.show', AppEventKind.show, at));
        expect(event.page, isNull);
        expect(event.fields, {
          ...common(card),
          'card_goto': gotoOf(card),
          'position': '${placeOf(card)}',
          'event_policy': '1',
          'is_shouping': firstScreen ? '1' : '0',
          'is_background': '2',
          'is_insert_card': '0',
          'is_night_follow': '0',
          'sys_mode': '1',
          'app_mode': '2',
          'screen_width_dp': '393',
          'screen_height_dp': '852',
        });
      }
    });

    test("a $name's stay", () {
      final end = at.add(const Duration(milliseconds: 1500));
      final event = FeedEvents.stayed(card, start: at, end: end);
      expect((event.id, event.kind, event.at), ('tm.recommend.feed-card.duration.show', AppEventKind.show, end));
      expect(event.fields, {
        ...common(card),
        'card_goto': gotoOf(card),
        'position': '${placeOf(card) + 1}',
        'event_policy': '1',
        'card_start_time': '1798858800123',
        'card_end_time': '1798858801623',
      });
    });

    test('a $name tapped', () {
      final event = FeedEvents.tapped(card, at: at, phone: phone);
      expect((event.id, event.kind, event.at), ('tm.recommend.main-card.0.click', AppEventKind.click, at));
      expect(event.fields, {
        ...common(card),
        'event_policy': '0',
        'title': '标题',
        'up_id': '3003',
        'tid': '4004',
        'rid': '0',
        'event': 'card_click',
        'type': 'traffic',
        'page_from': '1',
        'is_recover_card': '0',
        'is_night_follow': '0',
        'sys_mode': '1',
        'app_mode': '2',
        'screen_width_dp': '393',
        'screen_height_dp': '852',
        'event_type': '',
        'state': '',
        'button_text': '',
        'sub_goto': '',
        'sub_param': '',
      });
    });
  }

  test('the recorded phone is 440 by 956', () {
    final fields = FeedEvents.tapped(small, at: at, phone: PhoneFacts.recorded).fields;
    expect((fields['screen_width_dp'], fields['screen_height_dp']), ('440', '956'));
  });

  test('a phone that is no true 3x names its own points', () {
    for (final (identifier, pixels, points) in [
      ('iPhone12,1', (828, 1792), (414, 896)),
      ('iPhone14,4', (1080, 2340), (375, 812)),
    ]) {
      final phone = PhoneFacts.of(
        identifier: identifier,
        osVersion: '26.4.1',
        darwin: '25.4.0',
        shortEdge: pixels.$1,
        longEdge: pixels.$2,
        shortPoints: points.$1,
        longPoints: points.$2,
        language: 'zh-Hans-CN',
      );
      for (final event in [
        FeedEvents.shown(small, at: at, firstScreen: true, phone: phone),
        FeedEvents.tapped(small, at: at, phone: phone),
      ]) {
        final fields = event.fields;
        expect((fields['screen_width_dp'], fields['screen_height_dp']), ('${points.$1}', '${points.$2}'));
      }
      expect(phone.screen, '{"short_edge":"${pixels.$1}","long_edge":"${pixels.$2}"}');
    }
  });

  test('the refresh bar', () {
    final shown = FeedEvents.refreshBar(at: at, tapped: false);
    expect((shown.id, shown.kind, shown.at), ('tm.recommend.refresh-bar.0.show', AppEventKind.show, at));
    expect(shown.fields, {'refresh_type': '1', 'process_name': 'main', 'event_policy': '1'});
    final tapped = FeedEvents.refreshBar(at: at, tapped: true);
    expect((tapped.id, tapped.kind, tapped.at), ('tm.recommend.refresh-bar.0.click', AppEventKind.click, at));
    expect(tapped.fields, {'refresh_type': '1', 'process_name': 'main', 'event_policy': '0'});
  });

  test('the page', () {
    final stay = PageStay(start: at.subtract(const Duration(seconds: 9)), end: at);
    final event = FeedEvents.page(stay);
    expect((event.id, event.kind, event.at, event.page), ('tm.recommend.0.0.pv', AppEventKind.page, at, stay));
    expect(event.fields, {
      'app_mode': '2',
      'sys_mode': '1',
      'is_night_follow': '0',
      'process_name': 'main',
      'event_policy': '0',
    });
  });
}
