import 'dart:async';
import 'dart:io';

import 'package:bili_core/api.dart';
import 'package:bilifast/player/bili_player.dart';
import 'package:bilifast/video/history_outbox.dart';
import 'package:bilifast/video/watch_reporter.dart';
import 'package:flutter_test/flutter_test.dart';

import 'watch_reporter_rig.dart';

/// 推荐's card playing where it stands: official plays of its own, then the page's once it is taken over.
void main() {
  useReporterRig();

  const card = PlaySource(
    fromSpmid: 'tm.recommend.0.0',
    from: '76',
    trackId: 'TRACK.1.2.3',
    flowData: '{"flow_card_type":"av"}',
    spmid: 'tm.recommend.0.0',
    historySource: 'tianma-inline',
  );
  WatchReporter inline({HistoryOutbox? outbox, PlaySource? source = card}) =>
      make(outbox: outbox, source: () => recommended, onCard: true, cardSource: source);

  /// The card's rule stops it and plays it again, as FeedInlinePlayback does.
  void stop(WatchReporter reporter) {
    reporter.cardStopped();
    controller.holdAutoplay(true);
  }

  void playAgain(WatchReporter reporter) {
    reporter.cardPlays();
    controller.holdAutoplay(false, play: true);
  }

  Future<String> outboxFile() async {
    final folder = Directory.systemTemp.createTempSync('inline-plays');
    addTearDown(() => folder.deleteSync(recursive: true));
    return '${folder.path}${Platform.pathSeparator}history_outbox.json';
  }

  test('a play of its own: start, end and history with the card\'s labels, and onProgress hears nothing', () async {
    final reporter = inline();
    emit(PlayerStatus.playing);
    playTo(1);
    await pumpEventQueue();
    expect(official(), [mobilePath]);
    expect(times(beats().single), ['0', '0', '0', '0', '0', '0']);
    playTo(20);
    stop(reporter);
    await pumpEventQueue();
    expect(official(), [mobilePath, mobilePath, historyPath]);
    final [start, end] = beats();
    for (final beat in [start, end]) {
      expect(beat['from'], '76');
      expect(beat['from_spmid'], 'tm.recommend.0.0');
      expect(beat['spmid'], 'tm.recommend.0.0');
      expect(beat['track_id'], 'TRACK.1.2.3');
      expect(beat['report_flow_data'], '{"flow_card_type":"av"}');
      expect(beat['auto_play'], '2');
      expect(beat['user_status'], '1');
      expect(beat['is_auto_qn'], '1');
      expect(beat['play_type'], '1');
      expect(beat['play_mode'], '1');
    }
    expect(end['session'], start['session']);
    expect(start['list_play_time'], '0');
    expect(end['list_play_time'], '20');
    expect(end['start_ts'], '${began.millisecondsSinceEpoch ~/ 1000}');
    expect(times(end), ['20', '20', '20', '0', '20', '20']);
    expect(places().single['source'], 'tianma-inline');
    expect(places().single['progress'], '20');
    expect(seen, isEmpty);
    expect(reportLines(), [
      {'kind': 'start', 'from': '76', 'from_spmid': 'tm.recommend.0.0', 'ok': true, 'inline': true},
      {'kind': 'end', 'ok': true, 'played': 20, 'inline': true},
      {'kind': 'history', 'ok': true, 'inline': true},
    ]);
    await reporter.leave();
    expect(official(), hasLength(3));
  });

  test('stopped and played again: two plays, and a position heard while stopped starts none', () async {
    final reporter = inline();
    emit(PlayerStatus.playing);
    playTo(5);
    stop(reporter);
    playTo(6);
    playTo(7);
    emit(PlayerStatus.paused);
    await pumpEventQueue();
    expect(official(), [mobilePath, mobilePath, historyPath]);

    wall = wall.add(const Duration(minutes: 1));
    playAgain(reporter);
    emit(PlayerStatus.playing);
    playTo(10);
    await reporter.leave();
    expect(official(), [mobilePath, mobilePath, historyPath, mobilePath, mobilePath, historyPath]);
    final [start, end, again, last] = beats();
    expect(end['session'], start['session']);
    expect(last['session'], again['session']);
    expect(again['session'], isNot(start['session']));
    expect(times(end), ['5', '5', '5', '0', '5', '5']);
    expect(times(last), ['3', '3', '3', '0', '10', '10'], reason: 'the time stopped belongs to neither');
    expect(places().map((place) => place['progress']), ['5', '10']);
  });

  test('a pause nobody at the card made (a call) is paused time in the same play', () async {
    final reporter = inline();
    emit(PlayerStatus.playing);
    playTo(5);
    emit(PlayerStatus.paused);
    wall = wall.add(const Duration(seconds: 30));
    emit(PlayerStatus.playing);
    playTo(8);
    await reporter.leave();
    expect(official(), hasLength(3));
    expect(times(beats().last), ['8', '8', '38', '30', '8', '8']);
  });

  test('its first end closes the play; the loops report nothing until the card plays anew', () async {
    final reporter = inline();
    emit(PlayerStatus.playing);
    playTo(20);
    emit(PlayerStatus.ended);
    await pumpEventQueue();
    expect(official(), [mobilePath, mobilePath, historyPath]);
    expect(places().single['progress'], '-1');

    for (var lap = 0; lap < 2; lap++) {
      seek(reporter, 0);
      emit(PlayerStatus.playing);
      playTo(20);
      emit(PlayerStatus.ended);
    }
    seek(reporter, 0);
    emit(PlayerStatus.playing);
    playTo(4);
    stop(reporter);
    await pumpEventQueue();
    expect(official(), hasLength(3));

    playAgain(reporter);
    playTo(6);
    playTo(9);
    await pumpEventQueue();
    expect(official(), hasLength(4), reason: 'started while it plays, not only as it stops');
    await reporter.leave();
    expect(official(), hasLength(6));
    expect(places().last['progress'], '9');
    expect(seen, isEmpty);
  });

  test('nothing played, nothing sent: stopped while loading, or right as it starts', () async {
    final reporter = inline();
    stop(reporter);
    playAgain(reporter);
    emit(PlayerStatus.playing);
    playTo(0.3);
    stop(reporter);
    playAgain(reporter);
    playTo(0.5);
    emit(PlayerStatus.ended);
    await reporter.leave();
    expect(official(), isEmpty);
    expect(reportLines(), isEmpty);
  });

  test('under an Android token, none, one lost since, or an account that may not report: never anything', () async {
    for (final (token, later, allowed) in [
      (tokenOf(OfficialIdentity.android), tokenOf(OfficialIdentity.android), true),
      (null, null, true),
      (tokenOf(OfficialIdentity.iphone), null, true),
      (tokenOf(OfficialIdentity.iphone), tokenOf(OfficialIdentity.iphone), false),
    ]) {
      await controller.openVideo(bv, cid: cid, start: 0);
      at = 0;
      http.requests.clear();
      client.appToken = token;
      loggedIn = allowed;
      final outbox = HistoryOutbox.memory(logger: logger, now: () => wall);
      final reporter = inline(outbox: outbox);
      client.appToken = later;
      emit(PlayerStatus.playing);
      playTo(5);
      playTo(20);
      emit(PlayerStatus.paused);
      emit(PlayerStatus.playing);
      playTo(25);
      emit(PlayerStatus.ended);
      await reporter.leave();
      expect(official(), isEmpty, reason: '$token');
      expect(http.to(webPath), isEmpty, reason: '$token');
      expect(outbox.plays, isEmpty, reason: '$token');
      expect(seen, isEmpty, reason: '$token');
    }
  });

  test('taken over, the page\'s start waits for the answers to the card\'s end and history; its source is its own and '
      'its times count from there', () async {
    final reporter = inline();
    emit(PlayerStatus.playing);
    playTo(12);
    await pumpEventQueue();
    expect(official(), [mobilePath]);

    final gate = http.gates[historyPath] = Completer<void>();
    reporter.takenOver();
    playTo(13);
    playTo(14);
    await pumpEventQueue();
    expect(official(), [mobilePath, mobilePath, historyPath], reason: 'the card\'s place still has no answer');
    gate.complete();
    await pumpEventQueue();
    expect(official(), [mobilePath, mobilePath, historyPath, mobilePath]);

    playTo(20);
    await reporter.leave();
    expect(beats().map((beat) => beat['from']), ['76', '76', '7', '7']);
    expect(times(beats()[1]), ['12', '12', '12', '0', '12', '12']);
    expect(times(beats().last), ['7', '7', '7', '0', '20', '20']);
    expect(beats().last['start_ts'], '${began.add(const Duration(seconds: 13)).millisecondsSinceEpoch ~/ 1000}');
    expect(beats().last['session'], isNot(beats().first['session']));
    expect(beats().last['list_play_time'], '0');
    expect(beats().map((beat) => beat['user_status']), ['1', '1', '0', '0']);
    expect(beats().last['is_auto_qn'], '0');
    expect(places().map((place) => place['source']), ['tianma-inline', null]);
    expect(seen, [20, 20], reason: 'the page\'s own, from the schedule kept on the card');
  });

  test('a report still queued at the take-over keeps the card\'s label, and the page\'s has none', () async {
    final reporter = inline();
    emit(PlayerStatus.playing);
    playTo(1);
    reporter.takenOver();
    playTo(2);
    await reporter.leave();
    expect(reportLines().map((line) => '${line['kind']} ${line['inline'] ?? false}'), [
      'start true',
      'end true',
      'history true',
      'start false',
      'end false',
      'history false',
    ]);
  });

  test('a card held or looping when the page takes it over: the page\'s play begins as it plays', () async {
    for (final looping in [true, false]) {
      await controller.openVideo(bv, cid: cid, start: 0);
      at = 0;
      http.requests.clear();
      final reporter = inline();
      emit(PlayerStatus.playing);
      playTo(5);
      if (looping) {
        emit(PlayerStatus.ended);
        seek(reporter, 0);
        emit(PlayerStatus.playing);
        playTo(2);
      } else {
        stop(reporter);
      }
      reporter.takenOver();
      playTo(at + 1);
      await reporter.leave();
      expect(beats().map((beat) => beat['from']), ['76', '76', '7', '7'], reason: 'looping $looping');
      controller.holdAutoplay(false);
    }
  });

  test('a card given no source (动态\'s): nothing until the page takes it over, then the page\'s play', () async {
    final reporter = inline(source: null);
    emit(PlayerStatus.playing);
    playTo(12);
    await pumpEventQueue();
    expect(official(), isEmpty);
    reporter.takenOver();
    playTo(13);
    playTo(20);
    await reporter.leave();
    expect(official(), [mobilePath, mobilePath, historyPath]);
    expect(beats().map((beat) => beat['from']), ['7', '7']);
    expect(times(beats().last), ['7', '7', '7', '0', '20', '20']);
  });

  test('without the iPhone token the page\'s web heartbeats begin at the take-over', () async {
    client.appToken = null;
    final reporter = inline();
    emit(PlayerStatus.playing);
    playTo(12);
    await pumpEventQueue();
    expect(http.to(webPath), isEmpty);
    reporter.takenOver();
    playTo(16);
    await reporter.leave();
    expect([for (final request in http.to(webPath)) form(request)['played_time']], ['16', '16']);
    expect(official(), isEmpty);
  });

  for (final (name, end) in <(String, void Function(WatchReporter))>[
    ('stopped', stop),
    ('taken over', (reporter) => reporter.takenOver()),
    ('left', (reporter) => unawaited(reporter.leave())),
  ]) {
    test('$name between two position events, its play ends where the player is', () async {
      final reporter = inline();
      emit(PlayerStatus.playing);
      playTo(10.5);
      time.advance(800);
      wall = wall.add(const Duration(milliseconds: 800));
      end(reporter);
      await pumpEventQueue();
      expect(times(beats().last), ['11', '11', '11', '0', '11', '11']);
      expect(places().single['progress'], '11', reason: '10 was the last one heard');
    });
  }

  test('an account that may not report by the first second played sends no start', () async {
    final reporter = inline();
    emit(PlayerStatus.playing);
    playTo(0.3);
    loggedIn = false;
    playTo(5);
    stop(reporter);
    await pumpEventQueue();
    expect(official(), isEmpty);
    expect(reportLines(), isEmpty);
  });

  test('paused before a second of it played, nothing is kept for the next launch', () async {
    final path = await outboxFile();
    final outbox = await HistoryOutbox.load(path, logger: logger, now: () => wall);
    inline(outbox: outbox);
    emit(PlayerStatus.playing);
    playTo(0.3);
    emit(PlayerStatus.paused);
    await outbox.settle();
    final next = await HistoryOutbox.load(path, logger: logger, now: () => wall);
    expect(next.plays, isEmpty);
    await flush(next);
    expect(official(), isEmpty);
  });

  test('the app killed mid-play: the next launch sends the end and the history with the card\'s labels', () async {
    final path = await outboxFile();
    final outbox = await HistoryOutbox.load(path, logger: logger, now: () => wall);
    inline(outbox: outbox);
    emit(PlayerStatus.playing);
    playTo(10);
    playTo(20);
    await outbox.settle();
    await flush(outbox);
    expect(official(), [mobilePath], reason: 'still running');

    wall = wall.add(const Duration(minutes: 1));
    final next = await HistoryOutbox.load(path, logger: logger, now: () => wall);
    await flush(next);
    expect(official(), [mobilePath, mobilePath, historyPath]);
    final end = beats().last;
    expect(end['session'], beats().first['session']);
    expect(end['from'], '76');
    expect(end['spmid'], 'tm.recommend.0.0');
    expect(end['auto_play'], '2');
    expect(end['user_status'], '1');
    expect(end['is_auto_qn'], '1');
    expect(end['list_play_time'], '20');
    expect(places().single['source'], 'tianma-inline');
    expect(next.plays, isEmpty);
  });
}
