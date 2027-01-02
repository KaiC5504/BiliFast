import 'package:bili_core/api.dart';
import 'package:bili_core/devlog.dart';
import 'package:bili_core/shared.dart';
import 'package:bilifast/dynamic/card/dynamic_card.dart';
import 'package:bilifast/home/feed_inline_player.dart';
import 'package:bilifast/playback/playback_controller.dart';
import 'package:bilifast/player/bili_player.dart';
import 'package:bilifast/player/playback_clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../dynamic/card/card_host.dart';
import '../playback/fakes.dart';
import '../support/fake_player.dart';
import 'feed_fakes.dart' show fakeIphoneToken;

const _ok = '{"code":0,"message":"0","ttl":1}';
const _reports = {'/x/report/heartbeat/mobile', '/x/v2/history/report', '/x/click-interface/web/heartbeat'};

const _video = DynamicVideo(
  aid: 80433022,
  bvid: 'BV1GJ411x7h7',
  title: '投稿的标题',
  cover: '',
  durationText: '11:52',
  duration: 712,
  plays: '47.2万',
  danmaku: '52',
);

void main() {
  testWidgets('a 动态 card\'s inline play reports nothing under the iPhone token, played, paused or let go', (
    tester,
  ) async {
    FeedInlineChoices.reset();
    addTearDown(FeedInlineChoices.reset);
    final time = ManualClock(10000);
    final now = DateTime.fromMillisecondsSinceEpoch((Canned.deadline - 1000) * 1000);
    final players = <FakePlayer>[];
    late FeedInlineHost inline;
    Future<void> frames(int count) async {
      for (var i = 0; i < count; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    final host = await pumpCardHost(
      tester,
      Builder(
        builder: (context) => DynamicCard(
          item: post('1', kind: DynamicKind.video, nodes: const [], major: _video),
          inline: inline,
        ),
      ),
      players: (environment) async {
        environment.client.appToken = fakeIphoneToken;
        final player = FakePlayer();
        players.add(player);
        return PlaybackController(
          client: environment.client,
          engine: FakeEngine(),
          player: player,
          clock: time.clock,
          now: () => now,
          startTimer: FakeTimers().start,
          logger: Logger(session: 'test'),
        );
      },
      before: (services) {
        inline = FeedInlineHost(
          viewport: () => const Rect.fromLTWH(0, 0, 440, 956),
          pip: services.pipKeeper,
          autoplay: InlineAutoplay.list,
        );
        addTearDown(inline.dispose);
      },
    );
    for (final path in _reports) {
      host.http.routes[path] = (200, _ok);
    }
    inline.shown = true;
    await frames(20);
    final player = players.single..emit(const StatusChanged(PlayerStatus.playing));
    for (final seconds in [0.8, 1.6, 2.4]) {
      time.advance(PlaybackClock.jumpSettleMs);
      player.emit(PositionChanged(seconds: seconds, hostMs: time.clock.nowMs(), rate: 1));
      await frames(1);
    }
    inline.shown = false;
    await frames(4);
    await tester.pumpWidget(const SizedBox.shrink());
    await frames(10);
    expect(host.http.paths.where(_reports.contains), isEmpty);
  });
}
