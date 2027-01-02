import 'event_models.dart';
import 'feed_models.dart';
import 'phone_facts.dart';

/// 推荐's events as the iPhone app logs them (docs/reference/official-iphone-calls.md). Every card given has a
/// [FeedCard.mark].
abstract final class FeedEvents {
  static const _modes = {'is_night_follow': '0', 'sys_mode': '1', 'app_mode': '2'};

  /// The card came on screen for the first time; [firstScreen] when a refresh put it there without a scroll.
  static AppEvent shown(FeedCard card, {required DateTime at, required bool firstScreen, required PhoneFacts phone}) =>
      AppEvent(
        id: 'tm.recommend.feed-card.0.show',
        kind: AppEventKind.show,
        at: at,
        fields: {
          ..._card(card, policy: '1'),
          'card_goto': card.mark!.cardGoto,
          'position': '${card.mark!.position}',
          'is_shouping': firstScreen ? '1' : '0',
          'is_background': '2',
          'is_insert_card': '0',
          ..._modes,
          ..._screen(phone),
        },
      );

  /// The card left the screen at [end], on it since [start].
  static AppEvent stayed(FeedCard card, {required DateTime start, required DateTime end}) => AppEvent(
    id: 'tm.recommend.feed-card.duration.show',
    kind: AppEventKind.show,
    at: end,
    fields: {
      ..._card(card, policy: '1'),
      'card_goto': card.mark!.cardGoto,
      'position': '${card.mark!.position + 1}',
      'card_start_time': '${start.millisecondsSinceEpoch}',
      'card_end_time': '${end.millisecondsSinceEpoch}',
    },
  );

  static AppEvent tapped(FeedCard card, {required DateTime at, required PhoneFacts phone}) => AppEvent(
    id: 'tm.recommend.main-card.0.click',
    kind: AppEventKind.click,
    at: at,
    fields: {
      ..._card(card, policy: '0'),
      'title': card.title,
      'up_id': '${card.ownerMid}',
      'tid': '${card.tagId ?? ''}',
      'rid': '0',
      'event': 'card_click',
      'type': 'traffic',
      'page_from': '1',
      'is_recover_card': '0',
      ..._modes,
      ..._screen(phone),
      'event_type': '',
      'state': '',
      'button_text': '',
      'sub_goto': '',
      'sub_param': '',
    },
  );

  /// 刚刚看到这里，点击刷新 came on screen, or was tapped.
  static AppEvent refreshBar({required DateTime at, required bool tapped}) => AppEvent(
    id: 'tm.recommend.refresh-bar.0.${tapped ? 'click' : 'show'}',
    kind: tapped ? AppEventKind.click : AppEventKind.show,
    at: at,
    fields: {
      'refresh_type': '1',
      ..._common(policy: tapped ? '0' : '1'),
    },
  );

  /// 推荐 was left.
  static AppEvent page(PageStay stay) => AppEvent(
    id: 'tm.recommend.0.0.pv',
    kind: AppEventKind.page,
    at: stay.end,
    fields: {
      ..._modes,
      ..._common(policy: '0'),
    },
    page: stay,
  );

  static Map<String, String> _common({required String policy}) => {'event_policy': policy, 'process_name': 'main'};

  /// What every card event names.
  static Map<String, String> _card(FeedCard card, {required String policy}) {
    final mark = card.mark!;
    return {
      'param': mark.param,
      'track_id': card.trackId ?? '',
      'card_type': mark.cardType,
      'goto': mark.goto,
      'rcmd_reason': mark.reason,
      'dalao_feature': mark.feature,
      'card_rel_id': mark.relationId,
      'card_material_id': '',
      'style': '2',
      'tm_card_play_state': '1',
      ..._common(policy: policy),
    };
  }

  static Map<String, String> _screen(PhoneFacts phone) => {
    'screen_width_dp': '${phone.shortPoints}',
    'screen_height_dp': '${phone.longPoints}',
  };
}
