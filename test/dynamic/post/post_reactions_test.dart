import 'dart:async';

import 'package:bili_core/api.dart';
import 'package:bili_core/devlog.dart';
import 'package:bilifast/account/keychain_store.dart';
import 'package:bilifast/app/app_environment.dart';
import 'package:bilifast/app/app_scope.dart';
import 'package:bilifast/app/swipe_back_route.dart';
import 'package:bilifast/dynamic/card/dynamic_open.dart';
import 'package:bilifast/dynamic/fake_dynamic_api.dart';
import 'package:bilifast/dynamic/post/post_page.dart';
import 'package:bilifast/home/recent_store.dart';
import 'package:bilifast/playback/playback_controller.dart';
import 'package:bilifast/shared/loading_tv.dart';
import 'package:bilifast/shared/theme.dart';
import 'package:bilifast/video/fake_page_api.dart';
import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../app/fake_keychain.dart';
import '../../home/fake_login_gate.dart';
import '../../playback/fakes.dart';

/// The text-only demo post, short enough that the tabs reach the bar after a small scroll.
const _id = '9005';

/// [count] made-up people from mid [from]; every third forwarded, and 1001 both liked and forwarded.
List<DynamicReaction> _crowd(int count, {int from = 1001}) => [
  for (var i = 0; i < count; i++)
    DynamicReaction(
      mid: from + i,
      name: '演示网友${from + i}',
      face: '',
      kind: i % 3 == 1 ? DynamicReactionKind.forward : DynamicReactionKind.like,
    ),
];

class _Harness {
  _Harness(this.services, this.dynamicApi, this.pageApi, this.gate, this.navigator);

  final AppServices services;
  final FakeDynamicApi dynamicApi;
  final FakePageApi pageApi;
  final FakeLoginGate gate;
  final GlobalKey<NavigatorState> navigator;

  List<String> get reactionCalls => [
    for (final call in dynamicApi.calls)
      if (call.startsWith('reactions')) call,
  ];
}

void main() {
  final logs = MemorySink();
  setUp(() => Logger.shared.add(logs));
  tearDown(() => Logger.shared.remove(logs));

  Finder key(String value) => find.byKey(ValueKey(value));
  Finder reaction(int mid, DynamicReactionKind kind) => key('post-reaction-$mid-${kind.name}');
  Finder comment(int rpid) => find.byKey(ValueKey(rpid));
  Finder inReactions(Finder finder) => find.descendant(of: key('post-reactions'), matching: finder);

  Future<void> frames(WidgetTester tester, [int count = 12]) async {
    for (var i = 0; i < count; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// The post page over a blank home at the iPhone's size, the post's 赞和转发 [reactions] [pageSize] to a page.
  Future<_Harness> show(
    WidgetTester tester, {
    List<DynamicReaction>? reactions,
    int pageSize = 30,
    bool loggedIn = true,
    bool holdComments = false,
    bool holdReactions = false,
    Object? reactionsFailure,
  }) async {
    tester.view
      ..physicalSize = const Size(440, 956)
      ..devicePixelRatio = 1
      ..padding = const FakeViewPadding(top: 62, bottom: 34)
      ..viewPadding = const FakeViewPadding(top: 62, bottom: 34);
    addTearDown(tester.view.reset);
    addTearDown(DynamicOpen.reset);
    final logger = Logger(session: 'test');
    final environment = await AppEnvironment.load(
      keychain: FakeKeychain(const StoredCookies(Canned.cookies)),
      http: Canned.http(loggedIn: loggedIn),
      logger: logger,
    );
    if (loggedIn) {
      environment.useFakeAccount();
    } else {
      await environment.refreshAccount();
    }
    final playback = AppPlayback(() => Completer<PlaybackController>().future);
    addTearDown(playback.dispose);
    final dynamicApi = FakeDynamicApi(
      posts: FakeDynamicApi.demoPosts,
      postReactions: {_id: reactions ?? _crowd(70)},
      pageSize: pageSize,
    );
    if (holdReactions) dynamicApi.holds['reactions'] = Completer<void>();
    if (reactionsFailure != null) dynamicApi.failures['reactions'] = reactionsFailure;
    final pageApi = FakePageApi()
      ..commentList = [
        for (var i = 1; i <= 30; i++)
          Comment(
            rpid: 300 + i,
            oid: 9005,
            mid: 2001,
            ctime: i,
            member: CommentMember(mid: 2001, name: '测试用户$i', level: 5),
            message: '第$i条评论',
            runs: [TextRun('第$i条评论')],
          ),
      ];
    if (holdComments) pageApi.holds['comments'] = Completer<void>();
    final gate = FakeLoginGate();
    final services = AppServices(
      environment: environment,
      playback: playback,
      recents: await RecentStore.load(null, logger: logger),
      pageApi: pageApi,
      dynamicApi: dynamicApi,
      loginGate: gate,
    );
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        builder: (context, child) => AppScope(services: services, child: child!),
        home: const SizedBox(),
      ),
    );
    unawaited(navigator.currentState!.push(SwipeBackPageRoute<void>(builder: (_) => const DynamicPostPage(id: _id))));
    await frames(tester);
    return _Harness(services, dynamicApi, pageApi, gate, navigator);
  }

  Future<void> close(WidgetTester tester, _Harness harness) async {
    unawaited(harness.navigator.currentState!.maybePop());
    await frames(tester);
  }

  Future<void> toReactions(WidgetTester tester) async {
    await tester.tap(key('post-tab-reactions'));
    await frames(tester);
  }

  bool chosen(WidgetTester tester, String tab) =>
      find.descendant(of: key(tab), matching: key('post-tab-underline')).evaluate().isNotEmpty;

  /// A drag up at [speed] px/s, each move stamped 20 ms after the last, as a finger's are.
  Future<void> swipeUp(WidgetTester tester, Offset from, {int steps = 20, double speed = 1500}) async {
    final gesture = await tester.startGesture(from);
    var time = Duration.zero;
    final step = speed * 0.02;
    for (var i = 0; i < steps; i++) {
      time += const Duration(milliseconds: 20);
      await gesture.moveBy(Offset(0, -step), timeStamp: time);
      await tester.pump(const Duration(milliseconds: 20));
    }
    await gesture.up(timeStamp: time + const Duration(milliseconds: 20));
    await frames(tester, 40);
  }

  testWidgets('a tab tap slides to its list, and the other tab slides back', (tester) async {
    final harness = await show(tester);
    expect(chosen(tester, 'post-tab-comments'), isTrue);
    expect(harness.reactionCalls, isEmpty, reason: 'nothing asked before 赞和转发 shows');

    await toReactions(tester);
    expect(chosen(tester, 'post-tab-reactions'), isTrue);
    expect(chosen(tester, 'post-tab-comments'), isFalse);
    expect(tester.getTopLeft(key('post-reactions')).dx, 0);
    expect(harness.reactionCalls, ['reactions $_id offset=']);
    expect(reaction(1001, DynamicReactionKind.like), findsOneWidget);

    await tester.tap(key('post-tab-comments'));
    await frames(tester);
    expect(chosen(tester, 'post-tab-comments'), isTrue);
    expect(comment(301), findsOneWidget);
    expect(key('post-reactions'), findsNothing);
    await close(tester, harness);
  });

  testWidgets('a sideways drag on the list swipes between the two', (tester) async {
    final harness = await show(tester);
    await tester.drag(key('post-pages'), const Offset(-300, 0));
    await frames(tester, 30);
    expect(chosen(tester, 'post-tab-reactions'), isTrue);
    expect(tester.getTopLeft(key('post-reactions')).dx, 0);
    expect(reaction(1001, DynamicReactionKind.like), findsOneWidget);

    await tester.drag(key('post-pages'), const Offset(300, 0));
    await frames(tester, 30);
    expect(chosen(tester, 'post-tab-comments'), isTrue);
    expect(comment(301), findsOneWidget);
    await close(tester, harness);
  });

  testWidgets('each tab keeps its own place in its list', (tester) async {
    final harness = await show(tester, reactions: _crowd(30), pageSize: 30);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
    await frames(tester);
    final commentTop = tester.getTopLeft(comment(310)).dy;

    await toReactions(tester);
    await tester.drag(inReactions(find.byType(CustomScrollView)), const Offset(0, -500));
    await frames(tester);
    final row = reaction(1012, DynamicReactionKind.like);
    final rowTop = tester.getTopLeft(row).dy;

    await tester.tap(key('post-tab-comments'));
    await frames(tester);
    expect(tester.getTopLeft(comment(310)).dy, closeTo(commentTop, 0.5));

    await toReactions(tester);
    expect(tester.getTopLeft(row).dy, closeTo(rowTop, 0.5));
    await close(tester, harness);
  });

  testWidgets('the TV shows until the first page lands, then rows of both kinds', (tester) async {
    final harness = await show(tester, holdReactions: true);
    await toReactions(tester);
    expect(inReactions(find.byType(LoadingTvState)), findsOneWidget);
    expect(key('post-reactions-loading'), findsOneWidget);

    harness.dynamicApi.holds['reactions']!.complete();
    await frames(tester);
    expect(key('post-reactions-loading'), findsNothing);
    final like = reaction(1001, DynamicReactionKind.like);
    final forward = reaction(1002, DynamicReactionKind.forward);
    expect(find.descendant(of: like, matching: find.text('演示网友1001')), findsOneWidget);
    expect(find.descendant(of: like, matching: find.text('赞了')), findsOneWidget);
    expect(find.descendant(of: forward, matching: find.text('转发了')), findsOneWidget);
    expect(tester.getSize(like).height, DynamicReactionsTheme.rowHeight);
    await close(tester, harness);
  });

  testWidgets('the same person liked and forwarded: two rows', (tester) async {
    final harness = await show(
      tester,
      reactions: const [
        DynamicReaction(mid: 7, name: '演示阿木', face: '', kind: DynamicReactionKind.forward),
        DynamicReaction(mid: 7, name: '演示阿木', face: '', kind: DynamicReactionKind.like),
      ],
    );
    await toReactions(tester);
    expect(reaction(7, DynamicReactionKind.forward), findsOneWidget);
    expect(reaction(7, DynamicReactionKind.like), findsOneWidget);
    await close(tester, harness);
  });

  testWidgets('a swipe at 1500 px/s toward the end asks for the next page', (tester) async {
    final harness = await show(tester, reactions: _crowd(70), pageSize: 30);
    await toReactions(tester);
    expect(harness.reactionCalls, ['reactions $_id offset=']);

    await swipeUp(tester, tester.getCenter(key('post-reactions')), steps: 10);
    expect(harness.reactionCalls, ['reactions $_id offset=', 'reactions $_id offset={"page":2}']);
    await close(tester, harness);
  });

  testWidgets('the spinner shows under the rows while the next page is out', (tester) async {
    final harness = await show(tester, reactions: _crowd(70), pageSize: 30);
    await toReactions(tester);
    harness.dynamicApi.holds['reactions'] = Completer<void>();
    await tester.fling(inReactions(find.byType(CustomScrollView)), const Offset(0, -2000), 3000);
    await frames(tester, 40);
    expect(harness.reactionCalls, hasLength(2));
    await tester.drag(inReactions(find.byType(CustomScrollView)), const Offset(0, -2000));
    await frames(tester);
    expect(inReactions(find.byType(CupertinoActivityIndicator)), findsOneWidget);
    harness.dynamicApi.holds['reactions']!.complete();
    await frames(tester);
    expect(inReactions(find.byType(CupertinoActivityIndicator)), findsNothing);
    await close(tester, harness);
  });

  testWidgets('at the end nothing more is asked and nothing is drawn under the last row', (tester) async {
    final harness = await show(tester, reactions: _crowd(3));
    await toReactions(tester);
    final end = find.byKey(const ValueKey('post-reactions-end'), skipOffstage: false);
    expect(end, findsOneWidget);
    expect(tester.getSize(end).height, 0);
    expect(find.text('没有更多了'), findsNothing);
    await tester.drag(inReactions(find.byType(CustomScrollView)), const Offset(0, -400));
    await frames(tester);
    expect(harness.reactionCalls, hasLength(1));
    await close(tester, harness);
  });

  testWidgets('a post nobody liked or forwarded says so', (tester) async {
    final harness = await show(tester, reactions: const []);
    await toReactions(tester);
    expect(key('post-reactions-empty'), findsOneWidget);
    expect(find.text('还没有人赞和转发'), findsOneWidget);
    await close(tester, harness);
  });

  testWidgets('a failed first page offers 重试, which asks again', (tester) async {
    final harness = await show(tester, reactionsFailure: const BiliHTTPError(500));
    await toReactions(tester);
    expect(key('post-reactions-failed'), findsOneWidget);
    expect(find.textContaining('点击重试', findRichText: true), findsOneWidget);

    harness.dynamicApi.failures.remove('reactions');
    await tester.tap(key('post-reactions-failed'));
    await frames(tester);
    expect(harness.reactionCalls, hasLength(2));
    expect(reaction(1001, DynamicReactionKind.like), findsOneWidget);
    await close(tester, harness);
  });

  testWidgets('a failed next page offers 重试 under the rows, which asks for that page again', (tester) async {
    final harness = await show(tester, reactions: _crowd(70), pageSize: 30);
    await toReactions(tester);
    harness.dynamicApi.failures['reactions'] = const BiliHTTPError(500);
    final list = inReactions(find.byType(CustomScrollView));
    await tester.drag(list, const Offset(0, -2000));
    await frames(tester, 20);
    await tester.drag(list, const Offset(0, -2000));
    await frames(tester, 20);
    expect(harness.reactionCalls, ['reactions $_id offset=', 'reactions $_id offset={"page":2}']);
    expect(key('post-reactions-more-failed'), findsOneWidget);

    harness.dynamicApi.failures.remove('reactions');
    await tester.tap(key('post-reactions-more-failed'));
    await frames(tester);
    expect(harness.reactionCalls.last, 'reactions $_id offset={"page":2}');
    expect(harness.reactionCalls, hasLength(3));
    expect(key('post-reactions-more-failed'), findsNothing);
    await close(tester, harness);
  });

  testWidgets('-101 asks for the login, and offers 登录 rather than 重试', (tester) async {
    final harness = await show(tester, reactionsFailure: const BiliAPIError(code: -101, message: '账号未登录'));
    await toReactions(tester);
    expect(harness.gate.requests, 1);
    expect(key('post-reactions-login'), findsOneWidget);
    expect(key('post-reactions-failed'), findsNothing);
    expect(find.textContaining('重试', findRichText: true), findsNothing);

    await tester.tap(key('post-reactions-login'));
    await frames(tester);
    expect(harness.gate.requests, 2);
    expect(harness.reactionCalls, hasLength(1), reason: 'a login that was turned down asks nothing');
    await close(tester, harness);
  });

  testWidgets("a row's tap opens the person's space", (tester) async {
    final harness = await show(tester);
    final opened = <UploaderRefSeen>[];
    DynamicOpen.space = (context, uploader) async =>
        opened.add(UploaderRefSeen(uploader.mid, uploader.name ?? '', uploader.face ?? ''));
    await toReactions(tester);
    await tester.tap(reaction(1002, DynamicReactionKind.forward));
    await tester.pump();
    expect(opened, [const UploaderRefSeen(1002, '演示网友1002', '')]);
    await close(tester, harness);
  });

  testWidgets('+ 关注 follows through the book and shows 已关注 on every row of that person', (tester) async {
    final harness = await show(
      tester,
      reactions: const [
        DynamicReaction(mid: 7, name: '演示阿木', face: '', kind: DynamicReactionKind.forward),
        DynamicReaction(mid: 7, name: '演示阿木', face: '', kind: DynamicReactionKind.like),
        DynamicReaction(mid: 8, name: '演示山海', face: '', kind: DynamicReactionKind.like, attend: 2),
        DynamicReaction(mid: 9, name: '演示星河', face: '', kind: DynamicReactionKind.like),
      ],
    );
    harness.services.follows.changed(9, following: true);
    await toReactions(tester);
    Finder label(int mid, DynamicReactionKind kind, String text) => find.descendant(
      of: find.descendant(of: reaction(mid, kind), matching: key('post-reaction-follow')),
      matching: find.text(text),
    );
    expect(label(7, DynamicReactionKind.like, '关注'), findsOneWidget);
    expect(label(8, DynamicReactionKind.like, '已关注'), findsOneWidget, reason: 'attend 2: already followed');
    expect(label(9, DynamicReactionKind.like, '已关注'), findsOneWidget, reason: 'the book knows better than the list');

    await tester.tap(
      find.descendant(of: reaction(7, DynamicReactionKind.forward), matching: key('post-reaction-follow')),
    );
    await frames(tester);
    expect(harness.pageApi.calls.where((call) => call.startsWith('follow')), ['follow on=true']);
    expect(harness.services.follows.following(7), isTrue);
    expect(label(7, DynamicReactionKind.forward, '已关注'), findsOneWidget);
    expect(label(7, DynamicReactionKind.like, '已关注'), findsOneWidget);
    await close(tester, harness);
  });

  testWidgets('logged out, + 关注 goes to the login gate and follows nobody', (tester) async {
    final harness = await show(tester, loggedIn: false);
    await toReactions(tester);
    await tester.tap(
      find.descendant(of: reaction(1001, DynamicReactionKind.like), matching: key('post-reaction-follow')),
    );
    await frames(tester);
    expect(harness.gate.requests, 1);
    expect(harness.pageApi.calls.where((call) => call.startsWith('follow')), isEmpty);
    await close(tester, harness);
  });

  testWidgets('the comments and the 赞和转发 never have calls out at once', (tester) async {
    final harness = await show(tester, holdComments: true);
    expect(harness.pageApi.calls.where((call) => call.startsWith('comments')), hasLength(1));
    await toReactions(tester);
    expect(harness.reactionCalls, isEmpty, reason: 'it waits for the comments page out');

    harness.pageApi.holds['comments']!.complete();
    await frames(tester);
    expect(harness.reactionCalls, ['reactions $_id offset=']);
    expect(reaction(1001, DynamicReactionKind.like), findsOneWidget);
    await close(tester, harness);
  });
}

/// What a row handed the space, compared by value.
@immutable
class UploaderRefSeen {
  const UploaderRefSeen(this.mid, this.name, this.face);

  final int mid;
  final String name;
  final String face;

  @override
  bool operator ==(Object other) =>
      other is UploaderRefSeen && other.mid == mid && other.name == name && other.face == face;

  @override
  int get hashCode => Object.hash(mid, name, face);

  @override
  String toString() => 'UploaderRefSeen($mid, $name, $face)';
}
