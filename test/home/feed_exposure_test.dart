import 'package:bili_core/api.dart';
import 'package:bilifast/home/feed_exposure.dart';
import 'package:flutter_test/flutter_test.dart';

/// What the counter decided, a line each: `show a0 first`, `stay a0 1000-2500`, `tap a0`, `bar`, `bar tap`,
/// `page 0-3000`, `flush`. A card goes by its param and, past the first answer, its track id.
class RecordedExposure implements FeedExposureLog {
  RecordedExposure(this.epoch);

  /// What the times are counted from, in ms.
  final DateTime epoch;
  final lines = <String>[];

  /// Every line, those [take] took too.
  final all = <String>[];
  final stays = <({String card, int start, int end})>[];
  final pages = <({int start, int end, String from})>[];

  @override
  bool on = true;

  static String name(FeedCard card) {
    final track = card.trackId ?? '';
    return track == 't1' || track.isEmpty ? card.bvid : '${card.bvid}@$track';
  }

  void _add(String line) {
    lines.add(line);
    all.add(line);
  }

  int _ms(DateTime at) => at.difference(epoch).inMilliseconds;

  List<String> starting(String word) => [
    for (final line in lines)
      if (line.startsWith('$word ')) line,
  ];

  Set<String> get shownCards => {for (final line in starting('show')) line.split(' ')[1]};

  /// The lines since the last call.
  List<String> take() {
    final taken = List.of(lines);
    lines.clear();
    return taken;
  }

  @override
  void shown(FeedCard card, {required DateTime at, required bool firstScreen}) =>
      _add('show ${name(card)}${firstScreen ? ' first' : ''}');

  @override
  void stayed(FeedCard card, {required DateTime start, required DateTime end}) {
    stays.add((card: name(card), start: _ms(start), end: _ms(end)));
    _add('stay ${name(card)} ${_ms(start)}-${_ms(end)}');
  }

  @override
  void tapped(FeedCard card, {required DateTime at}) => _add('tap ${name(card)}');

  @override
  void refreshBar({required DateTime at, required bool tapped}) => _add(tapped ? 'bar tap' : 'bar');

  @override
  void page(PageStay stay) {
    pages.add((start: _ms(stay.start), end: _ms(stay.end), from: stay.from));
    _add('page ${_ms(stay.start)}-${_ms(stay.end)}${stay.from.isEmpty ? '' : ' from ${stay.from}'}');
  }

  @override
  void flush() => _add('flush');
}

FeedCard _card(String bvid, {String track = 't1', bool official = true}) => FeedCard(
  aid: 1,
  bvid: bvid,
  cid: 1,
  title: '',
  cover: '',
  duration: 1,
  views: 1,
  danmaku: 1,
  ownerName: '',
  ownerMid: 1,
  reason: null,
  isVertical: false,
  trackId: track,
  mark: official ? FeedCardMark(position: 1, param: bvid, cardType: '', cardGoto: 'av', goto: 'av') : null,
);

void main() {
  final epoch = DateTime.utc(2027);
  late DateTime now;
  late RecordedExposure log;
  late FeedExposure exposure;

  setUp(() {
    now = epoch;
    log = RecordedExposure(epoch);
    exposure = FeedExposure(log: log, now: () => now);
  });

  void look(int ms, List<FeedCard> cards, {bool bar = false}) {
    now = epoch.add(Duration(milliseconds: ms));
    exposure.beginLook();
    for (final card in cards) {
      exposure.see(FeedExposure.keyOf(card), card);
    }
    if (bar) exposure.seeBar();
    exposure.endLook();
  }

  void leave(int ms) {
    now = epoch.add(Duration(milliseconds: ms));
    exposure.leave();
  }

  final (a, b, c) = (_card('a'), _card('b'), _card('c'));

  /// Each look's cards from 0 ms on, 100 ms apart; 推荐 left at the end.
  final table = <String, (List<List<FeedCard>>, List<String>)>{
    'a card standing there': (
      [
        [a],
        [a],
      ],
      ['show a', 'stay a 0-200', 'page 0-200'],
    ),
    'one goes, another comes: the stay first': (
      [
        [a],
        [b],
      ],
      ['show a', 'stay a 0-100', 'show b', 'stay b 100-200', 'page 0-200'],
    ),
    'back again: a new stay, no new show': (
      [
        [a, b],
        [b],
        [a, b],
      ],
      ['show a', 'show b', 'stay a 0-100', 'stay b 0-300', 'stay a 200-300', 'page 0-300'],
    ),
    'the same video in a later answer is a new card': (
      [
        [a],
        [_card('a', track: 't2')],
      ],
      ['show a', 'stay a 0-100', 'show a@t2', 'stay a@t2 100-200', 'page 0-200'],
    ),
    'as many gone as come': (
      [
        [a, b],
        [b, c],
      ],
      ['show a', 'show b', 'stay a 0-100', 'show c', 'stay b 0-200', 'stay c 100-200', 'page 0-200'],
    ),
    'nothing there': ([[], []], ['page 0-200']),
  };
  for (final MapEntry(key: name, value: (looks, lines)) in table.entries) {
    test(name, () {
      exposure.enter();
      for (final (index, cards) in looks.indexed) {
        look(index * 100, cards);
      }
      leave(looks.length * 100);
      expect(log.lines, lines);
    });
  }

  test("a refresh's cards are the first screen until the list is scrolled", () {
    final late = _card('late');
    exposure
      ..enter()
      ..refreshed([a, b, c]);
    look(0, [a]);
    // The TV's room closing brings up the row below.
    look(100, [a, b, late]);
    exposure.scrolled();
    look(200, [a, b, c]);
    expect(log.starting('show'), ['show a first', 'show b first', 'show late', 'show c']);
  });

  test('a scroll still running as the cards swap leaves them the first screen of the swap', () {
    exposure
      ..enter()
      ..refreshed([a, b])
      ..scrolled();
    look(0, [a]);
    exposure.scrolled();
    look(100, [a, b]);
    expect(log.starting('show'), ['show a first', 'show b']);
  });

  test("a refresh ends every stay, and a card kept under its cards starts a new one, not shown again", () {
    exposure.enter();
    look(0, [a, b]);
    now = epoch.add(const Duration(milliseconds: 100));
    exposure.refreshed([c]);
    look(150, [c, a]);
    leave(200);
    expect(log.lines, [
      'show a',
      'show b',
      'stay a 0-100',
      'stay b 0-100',
      'show c first',
      'stay c 150-200',
      'stay a 150-200',
      'page 0-200',
    ]);
  });

  test('scrolled while the log was off: the cards it comes back to are no first screen', () {
    log.on = false;
    exposure
      ..refreshed([a, b])
      ..scrolled();
    log.on = true;
    exposure.enter();
    look(0, [b]);
    expect(log.lines, ['show b']);
  });

  test("a lost login's cards count for nothing until a refresh", () {
    exposure.enter();
    look(0, [a]);
    now = epoch.add(const Duration(milliseconds: 100));
    exposure.lapse();
    expect(log.take(), ['show a', 'stay a 0-100', 'page 0-100']);
    exposure
      ..tapped(a)
      ..barTapped();
    expect(exposure.on, isFalse);
    expect(log.lines, isEmpty);
    exposure.refreshed([b]);
    expect(exposure.on, isTrue);
  });

  test('a page opened while 推荐 is off screen is not where its next stay comes from', () {
    exposure
      ..opens(FeedExposure.searchPage)
      ..enter();
    leave(100);
    expect(log.pages.single.from, '');
  });

  test('the shortest stay is 1 ms, with the clock set back too', () {
    exposure.enter();
    look(1000, [a, b]);
    look(1000, [b]);
    leave(500);
    expect(log.stays, [(card: 'a', start: 1000, end: 1001), (card: 'b', start: 1000, end: 1001)]);
  });

  test('a stay ends once: leaving twice says nothing more, and coming back starts new ones', () {
    exposure.enter();
    look(0, [a]);
    leave(100);
    leave(200);
    now = epoch.add(const Duration(milliseconds: 300));
    exposure.enter();
    look(300, [a]);
    leave(400);
    expect(log.lines, ['show a', 'stay a 0-100', 'page 0-100', 'stay a 300-400', 'page 300-400']);
  });

  test('the page event names the page it came back from, once', () {
    exposure
      ..enter()
      ..tapped(a);
    leave(100);
    exposure.enter();
    leave(200);
    exposure
      ..enter()
      ..opens(FeedExposure.searchPage);
    leave(300);
    exposure.enter();
    leave(400);
    expect(log.pages.map((page) => page.from), ['', FeedExposure.videoPage, '', FeedExposure.searchPage]);
  });

  test('刚刚看到这里 is shown each time it comes on', () {
    exposure.enter();
    look(0, [], bar: true);
    look(100, [], bar: true);
    look(200, []);
    look(300, [], bar: true);
    exposure.barTapped();
    leave(400);
    exposure.enter();
    look(500, [], bar: true);
    expect(log.lines, ['bar', 'bar', 'bar tap', 'page 0-400', 'bar']);
  });

  test("a website's card's tap is not told, an official one's is", () {
    exposure
      ..tapped(_card('web', official: false))
      ..tapped(a);
    expect(log.lines, ['tap a']);
  });

  test('the log going off forgets the stays under way, and nothing old comes back with it on again', () {
    exposure.enter();
    look(0, [a]);
    log
      ..on = false
      ..take();
    exposure.tapped(a);
    exposure.barTapped();
    leave(100);
    expect(log.lines, isEmpty);
    log.on = true;
    now = epoch.add(const Duration(milliseconds: 200));
    exposure.enter();
    look(200, [a]);
    leave(300);
    expect(log.lines, ['stay a 200-300', 'page 200-300 from ${FeedExposure.videoPage}']);
  });

  test('a client with no event log is off, and hears nothing', () {
    final client = BiliClient(transport: _NoHttp(), cookies: CookieJar());
    final off = FeedEventLog(client);
    expect(off.on, isFalse);
    off
      ..flush()
      ..refreshBar(at: now, tapped: false);
  });
}

final class _NoHttp implements HTTPTransport {
  @override
  Future<HTTPResponse> send(HTTPRequest request) => throw StateError('no network here');
}
