import 'dart:async';

import 'package:bili_core/api.dart';
import 'package:bili_core/devlog.dart';
import 'package:bili_core/shared.dart';
import 'package:bilifast/playback/playback_controller.dart';
import 'package:bilifast/player/bili_player.dart';
import 'package:bilifast/player_ui/bar_marks.dart';
import 'package:bilifast/shared/theme.dart';
import 'package:bilifast/video/page_session.dart';
import 'package:bilifast/video/player_prefs.dart';
import 'package:flutter_test/flutter_test.dart';

import '../playback/fakes.dart';
import '../support/fake_player.dart';
import '../support/fake_sponsor_api.dart';

const bv = 'BV1GJ411x7h7';
const p1 = 137649199;
const p2 = 137649200;

SkipSegment sponsorSegment(String uuid, int cid, double start, double end) => SkipSegment(
  uuid: uuid,
  cid: cid,
  category: SponsorCategory.sponsor,
  action: SponsorAction.skip,
  start: start,
  end: end,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakePlayer player;
  late ManualClock time;
  late PlayerPrefs prefs;
  late FakeSponsorApi sponsor;
  late PlaybackController controller;
  late PagePlayerSession session;

  setUp(() {
    player = FakePlayer();
    time = ManualClock(10000);
    prefs = PlayerPrefs.memory()..sponsorOn = true;
    sponsor = FakeSponsorApi(
      byPart: {
        '$bv/$p1': [sponsorSegment('a', p1, 1, 5)],
      },
    );
    final now = DateTime.fromMillisecondsSinceEpoch((Canned.deadline - 1000) * 1000);
    final logger = Logger(session: 'test');
    final client = BiliClient(
      transport: Canned.http(),
      cookies: CookieJar(Canned.cookies),
      now: () => now,
      logger: logger,
    );
    controller = PlaybackController(
      client: client,
      engine: FakeEngine(),
      player: player,
      clock: time.clock,
      now: () => now,
      startTimer: FakeTimers().start,
      logger: logger,
    );
    session = PagePlayerSession(
      controller: controller,
      client: client,
      open: (bvid, {cid, followed = false}) => unawaited(controller.openVideo(bvid, cid: cid)),
      isVip: () => false,
      isLoggedIn: () => true,
      requestLogin: () {},
      prefs: prefs,
      sponsorApi: sponsor,
      clock: time.clock,
      startTimer: FakeTimers().start,
      logger: logger,
    );
  });

  tearDown(() {
    session.dispose();
    controller.dispose();
  });

  test('off, opening a part asks the nodes nothing and marks nothing', () async {
    prefs.sponsorOn = false;
    await controller.openVideo(bv, cid: p1);
    await settle();
    expect(sponsor.lookups, isEmpty);
    expect(session.barMarks.value, isEmpty);
  });

  test('each part opened is looked up once and marked on the bar; the next part drops the marks at once', () async {
    await controller.openVideo(bv, cid: p1);
    await settle();
    expect(sponsor.lookups, ['$bv/$p1']);
    expect(session.barMarks.value, [const BarMark(1, 5, SponsorTheme.sponsor)]);

    session.playEpisode(session.episodes[1]);
    await settle();
    expect(controller.page?.cid, p2);
    expect(sponsor.lookups, ['$bv/$p1', '$bv/$p2']);
    expect(session.barMarks.value, isEmpty);
  });

  test('turned on while the page was covered, the page shown again looks its part up', () async {
    prefs.sponsorOn = false;
    await controller.openVideo(bv, cid: p1);
    await settle();
    session.active = false;
    prefs.sponsorOn = true;
    await settle();
    expect(sponsor.lookups, isEmpty);
    session.active = true;
    await settle();
    expect(sponsor.lookups, ['$bv/$p1']);
    expect(session.barMarks.value, hasLength(1));
  });

  test('playing into an auto segment seeks the page\'s player precisely to its end and says so', () async {
    await controller.openVideo(bv, cid: p1);
    player
      ..emit(const StatusChanged(PlayerStatus.playing))
      ..emit(const DurationChanged(712));
    await settle();
    time.advance(1050);
    player.emit(PositionChanged(seconds: 1.05, hostMs: time.clock.nowMs(), rate: 1));
    await settle();
    expect(player.calls, contains('seek 5.0 precise'));
    expect([for (final note in session.notes.shown) note.text], ['已跳过恰饭广告']);
    expect(sponsor.reported, ['a']);
  });
}
