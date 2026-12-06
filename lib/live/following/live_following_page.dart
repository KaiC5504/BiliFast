import 'dart:async';

import 'package:bili_core/api.dart';
import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../app/app_scope.dart';
import '../../app/zoom_back_route.dart';
import '../../dynamic/following/following_page.dart' show FollowingBarLook;
import '../../home/live/live_cards.dart';
import '../../shared/loading_tv.dart';
import '../../shared/paging/near_end.dart';
import '../../shared/paging/paged_list.dart';
import '../../shared/release_refresh.dart';
import '../../shared/theme.dart';
import '../../shared/toast.dart';
import '../../skin/skin.dart';
import '../live_api.dart';
import '../live_entry.dart';
import '../live_routes.dart';
import 'live_following_model.dart';

/// 206: the followed rooms that are live, two to a row.
class LiveFollowingPage extends StatefulWidget {
  const LiveFollowingPage({super.key, this.api});

  /// Tests' calls; the app's otherwise.
  final LiveApi? api;

  static const emptyMessage = '暂时没有正在直播的主播';

  @override
  State<LiveFollowingPage> createState() => _LiveFollowingPageState();
}

class _LiveFollowingPageState extends State<LiveFollowingPage> with SkinRefreshRoom {
  LiveFollowingModel? _model;
  late final _paging = NearEnd(
    canAsk: () => _model?.list.canLoadMore ?? false,
    ask: () => _model!.list.loadMore(),
    ahead: LiveTabTheme.loadAhead,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_model != null) return;
    final api = widget.api ?? AppScope.of(context).liveApi;
    final model = _model = LiveFollowingModel(api: api);
    model.list.addListener(_changed);
    model.start();
  }

  @override
  void dispose() {
    _paging.dispose();
    _model?.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    _paging.check();
  }

  Future<void> _pull() async {
    final failure = await _model!.refresh();
    if (failure != null && mounted) showToast(context, failure);
  }

  Future<void> _login() async {
    final loggedIn = await AppScope.of(context).loginGate.request(context);
    if (loggedIn && mounted) await _model!.refresh();
  }

  void _open(LiveCard card, ZoomSource source) =>
      unawaited(openLiveRoom(context, LiveRoomEntry.fromCard(card), source: source));

  void _back() => unawaited(Navigator.of(context).maybePop());

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Skin?>(
    valueListenable: AppScope.of(context).skin,
    builder: (context, skin, _) => _page(context, FollowingBarLook.of(skin)),
  );

  Widget _page(BuildContext context, FollowingBarLook look) {
    final model = _model!;
    final list = model.list;
    final inset = MediaQuery.paddingOf(context).bottom;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: look.lightStatus ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: ColoredBox(
        color: LiveTabTheme.followingPage,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Bar(look: look, title: list.loaded ? '${model.total}人正在直播' : '', onBack: _back),
            Expanded(
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                child: _paging.listen(
                  CustomScrollView(
                    key: const ValueKey('live-following-list'),
                    physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
                    slivers: [
                      ReleaseRefreshControl(
                        refreshTriggerPullDistance: refreshTrigger,
                        refreshIndicatorExtent: refreshRoom,
                        onRefresh: _pull,
                      ),
                      if (list.items.isEmpty)
                        SliverFillRemaining(
                          hasScrollBody: false,
                          child: Padding(
                            padding: EdgeInsets.only(bottom: inset),
                            child: Center(child: _state(list)),
                          ),
                        )
                      else ...[
                        SliverPadding(
                          padding: const EdgeInsets.symmetric(horizontal: LiveTabTheme.followingSide),
                          sliver: SliverLayoutBuilder(
                            builder: (context, constraints) {
                              final column = (constraints.crossAxisExtent - LiveTabTheme.followingGap) / 2;
                              return SliverGrid(
                                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 2,
                                  mainAxisSpacing: LiveTabTheme.followingGap,
                                  crossAxisSpacing: LiveTabTheme.followingGap,
                                  mainAxisExtent: LiveFollowedCard.height(column),
                                ),
                                delegate: SliverChildBuilderDelegate((context, index) {
                                  final card = list.items[index];
                                  return LiveFollowedCard(
                                    key: ValueKey('live-following-card-${card.roomId}'),
                                    card: card,
                                    onOpen: (source) => _open(card, source),
                                  );
                                }, childCount: list.items.length),
                              );
                            },
                          ),
                        ),
                        SliverToBoxAdapter(child: _footer(list)),
                        SliverToBoxAdapter(child: SizedBox(height: inset)),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// In place of the rows; a pull over none shows the TV until it answers.
  Widget _state(PagedList<LiveCard> list) {
    if (list.refreshing) return const LoadingTvState(key: ValueKey('live-following-loading'));
    return switch (list.phase) {
      PagedPhase.needsLogin => _StateMessage(
        message: '登录后查看关注的直播',
        messageKey: const ValueKey('live-following-logged-out'),
        action: '登录',
        actionKey: const ValueKey('live-following-login'),
        onAction: () => unawaited(_login()),
      ),
      PagedPhase.firstFailed => _failure(list),
      PagedPhase.ended => const _Words(LiveFollowingPage.emptyMessage, key: ValueKey('live-following-empty')),
      _ => const LoadingTvState(key: ValueKey('live-following-loading')),
    };
  }

  Widget _failure(PagedList<LiveCard> list) => _StateMessage(
    message: list.error ?? '',
    messageKey: const ValueKey('live-following-error'),
    action: '重试',
    actionKey: const ValueKey('live-following-retry'),
    onAction: () => unawaited(list.retry()),
  );

  Widget _footer(PagedList<LiveCard> list) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: LiveTabTheme.footerPad),
      child: Center(
        child: list.phase == PagedPhase.moreFailed && !list.refreshing
            ? _failure(list)
            : list.phase == PagedPhase.loadingMore
            ? const SizedBox(
                height: LiveTabTheme.footerLine,
                child: CupertinoActivityIndicator(
                  key: ValueKey('live-following-more'),
                  radius: LiveTabTheme.spinnerRadius,
                ),
              )
            // 206 draws nothing under the last card once the list has ended.
            : const SizedBox(height: LiveTabTheme.footerLine),
      ),
    );
  }
}

/// The bar in the following pages' look: ‹, the title in the middle and 全…注 at the right.
class _Bar extends StatelessWidget {
  const _Bar({required this.look, required this.title, required this.onBack});

  final FollowingBarLook look;
  final String title;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    const half = LiveTabTheme.followingBackTarget / 2;
    return ColoredBox(
      key: const ValueKey('live-following-bar'),
      color: look.fill,
      child: SizedBox(
        height: top + FollowingListTheme.barRow,
        child: Stack(
          children: [
            Positioned(
              left: 0,
              right: 0,
              top: top,
              height: FollowingListTheme.rowCentre * 2,
              child: Center(
                child: liveLine(
                  title,
                  liveStyle(LiveTabTheme.followingTitleText, look.ink),
                  key: const ValueKey('live-following-title'),
                ),
              ),
            ),
            Positioned(
              left: LiveTabTheme.followingBackCentre - half,
              top: top + FollowingListTheme.rowCentre - half,
              width: LiveTabTheme.followingBackTarget,
              height: LiveTabTheme.followingBackTarget,
              child: Semantics(
                button: true,
                label: '返回',
                onTap: onBack,
                excludeSemantics: true,
                child: GestureDetector(
                  key: const ValueKey('live-following-back'),
                  behavior: HitTestBehavior.opaque,
                  onTap: onBack,
                  child: Center(
                    child: SizedBox(
                      width: LiveTabTheme.followingBackWidth,
                      height: LiveTabTheme.followingBackHeight,
                      child: CustomPaint(painter: LiveChevronPainter(color: look.ink, left: true)),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              right: LiveTabTheme.followingActionRight - LiveTabTheme.sectionInset,
              top: top + FollowingListTheme.rowCentre - half,
              height: LiveTabTheme.followingBackTarget,
              child: Semantics(
                button: true,
                label: '全部关注',
                onTap: () => showToast(context, '暂未开放'),
                excludeSemantics: true,
                child: GestureDetector(
                  key: const ValueKey('live-following-filter'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => showToast(context, '暂未开放'),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: LiveTabTheme.sectionInset),
                    child: Center(child: Text('全…注', style: liveStyle(LiveTabTheme.followingActionText, look.ink))),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Words extends StatelessWidget {
  const _Words(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final style = liveStyle(LiveTabTheme.stateText, LiveTabTheme.secondary);
    return Text(text, maxLines: 1, style: style, strutStyle: BiliFonts.strut(style));
  }
}

/// Words over a pink-ringed button: a failure with 重试, or 登录.
class _StateMessage extends StatelessWidget {
  const _StateMessage({
    required this.message,
    required this.messageKey,
    required this.action,
    required this.actionKey,
    required this.onAction,
  });

  final String message;
  final Key messageKey;
  final String action;
  final Key actionKey;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        message,
        key: messageKey,
        textAlign: TextAlign.center,
        style: liveStyle(LiveTabTheme.stateText, LiveTabTheme.secondary),
      ),
      const SizedBox(height: LiveTabTheme.stateGap),
      Semantics(
        button: true,
        label: action,
        onTap: onAction,
        excludeSemantics: true,
        child: GestureDetector(
          key: actionKey,
          behavior: HitTestBehavior.opaque,
          onTap: onAction,
          child: Container(
            height: LiveTabTheme.retryHeight,
            padding: const EdgeInsets.symmetric(horizontal: LiveTabTheme.retryPadX),
            alignment: Alignment.center,
            decoration: ShapeDecoration(
              shape: StadiumBorder(
                side: BorderSide(color: BiliColors.pink, width: LiveTabTheme.retryRim),
              ),
            ),
            child: Text(action, style: liveStyle(LiveTabTheme.retryText, BiliColors.pink)),
          ),
        ),
      ),
    ],
  );
}
