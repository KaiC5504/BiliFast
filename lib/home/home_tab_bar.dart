import 'dart:io';

import 'package:flutter/widgets.dart';

import '../shared/theme.dart';
import '../skin/skin.dart';
import 'tab_bar_icons.dart';

/// The bottom bar's five places (01, 02).
enum HomeTab {
  home('首页', 0),
  follow('关注', 1),
  post('发布'),
  messages('消息', 3),
  mine('我的', 4);

  const HomeTab(this.label, [this.skinIcon]);

  final String label;

  /// Which of a 装扮's five icons (main, channel, dynamic, shop, myself) is this place's. The official app drops the
  /// middle one (dynamic) when it has fewer places, so 关注 takes channel and 消息 shop.
  final int? skinIcon;
}

/// The iPhone's bottom bar under 首页 and 我的 (01, 02): 首页, 关注, the pink +, 消息 and 我的 over the home indicator,
/// [selected] pink. A [skin] that [dresses] it draws its picture, icons and label colours instead (109, 110), once its
/// still pictures have decoded; until then, or for good when one won't, the bar stays stock. [glass] puts the stock
/// row in a floating capsule instead, where the system's own tab bar isn't drawn. The iPad has `PadRail` instead.
class HomeTabBar extends StatelessWidget {
  const HomeTabBar({
    super.key,
    required this.selected,
    required this.onTap,
    this.skin,
    this.glass = false,
    this.messageBadge = 0,
    this.followBadge = 0,
  });

  final HomeTab selected;
  final ValueChanged<HomeTab> onTap;

  /// The equipped 装扮; null, or one [dresses] refuses, leaves it stock.
  final Skin? skin;

  /// 液态玻璃底栏 (`GlassBar.shows`) where `GlassBarSurface` is its plain capsule (off iOS, and while Flutter blurs
  /// over the bar): the stock row inside that capsule, its places sharing the capsule's width and the selected one
  /// on a pill; no fill, no hairline and no 装扮. Each place takes taps over the capsule's whole height.
  final bool glass;

  /// 消息's red count (211); none at 0.
  final int messageBadge;

  /// 关注's red count (238), drawn as [messageBadge]; none at 0.
  final int followBadge;

  /// Whether [skin] dresses the bar: its picture, both label colours and all five icons each way. Without any of
  /// them the bar stays stock.
  static bool dresses(Skin? skin) => skin != null && skin.themesBar;

  /// The still pictures of a dressed bar's icons. Animated ones wait on their own decode, over a still fallback.
  static List<File> iconStills(Skin skin) => [
    for (final icon in [
      for (final tab in HomeTab.values)
        if (tab.skinIcon case final index?) ...[skin.tailIcons[index], skin.tailIconsSelected[index]],
      ?skin.pubButton,
    ])
      if (!icon.animated) icon.file,
  ];

  int _count(HomeTab tab) => switch (tab) {
    HomeTab.messages => messageBadge,
    HomeTab.follow => followBadge,
    _ => 0,
  };

  @override
  Widget build(BuildContext context) {
    if (glass) return _glass(context);
    final skin = dresses(this.skin) ? this.skin : null;
    return SkinDecodeGate(
      pictures: skin == null ? const [] : [skin.tailBg!, ...iconStills(skin)],
      builder: (context, decoded) => skin != null && decoded ? _dressed(context, skin) : _stock(context),
    );
  }

  /// The places share the width.
  static Widget _slots(Widget Function(HomeTab tab) slot) =>
      Row(children: [for (final tab in HomeTab.values) Expanded(child: slot(tab))]);

  Widget _places([Skin? skin]) => _slots(
    (tab) => _Slot(
      tab: tab,
      selected: tab == selected,
      onTap: () => onTap(tab),
      count: _count(tab),
      skin: skin,
      glass: glass,
    ),
  );

  Widget _row(BuildContext context, [Skin? skin]) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
    child: SizedBox(height: HomeTabBarTheme.height, child: _places(skin)),
  );

  Widget _stock(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: HomeTabBarTheme.bar,
      border: Border(
        top: BorderSide(color: HomeTabBarTheme.hairline, width: HomeTabBarTheme.hairlineWidth),
      ),
    ),
    child: _row(context),
  );

  /// The capsule's own box: [GlassBarTheme.side] from the screen's sides, [GlassBarTheme.bottom] above its bottom.
  /// The clip draws nothing away: it only keeps taps past the capsule's round ends for the page.
  Widget _glass(BuildContext context) => Padding(
    padding: EdgeInsets.only(
      left: GlassBarTheme.side,
      right: GlassBarTheme.side,
      bottom: GlassBarTheme.bottom(MediaQuery.paddingOf(context).bottom),
    ),
    child: ClipPath(
      clipper: const ShapeBorderClipper(shape: StadiumBorder()),
      clipBehavior: Clip.none,
      child: SizedBox(height: GlassBarTheme.height, child: _places()),
    ),
  );

  /// The picture's own shape sets how far it rises over the row; one too flat to reach the row's top is cropped at
  /// the sides to cover it. Above the row the bar takes taps only over the icons' tops: the rest of a rising picture
  /// leaves them to the page under it.
  Widget _dressed(BuildContext context, Skin skin) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: HomeTabBarTheme.skinIconOverhang,
          child: _slots(
            (tab) => tab.skinIcon == null
                ? const SizedBox.shrink()
                : Center(
                    child: GestureDetector(
                      key: ValueKey('home-tab-${tab.name}-rise'),
                      behavior: HitTestBehavior.opaque,
                      excludeFromSemantics: true,
                      onTap: () => onTap(tab),
                      child: const SizedBox(
                        width: HomeTabBarTheme.skinIconWidth,
                        height: HomeTabBarTheme.skinIconOverhang,
                      ),
                    ),
                  ),
          ),
        ),
        Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: ConstrainedBox(
                key: const ValueKey('home-tab-art'),
                constraints: BoxConstraints(minHeight: HomeTabBarTheme.height + bottom),
                child: SkinDecodeGate.image(skin.tailBg!, alignment: Alignment.bottomCenter),
              ),
            ),
            _row(context, skin),
          ],
        ),
      ],
    );
  }
}

/// A glyph over its label, or the + alone, centred in the bar. Dressed, the 装扮's picture rises over the bar's top.
/// In the [glass] capsule the same row sits [GlassBarTheme.rowTop] under its top, over the selected place's pill.
class _Slot extends StatelessWidget {
  const _Slot({
    required this.tab,
    required this.selected,
    required this.onTap,
    required this.count,
    required this.skin,
    required this.glass,
  });

  final HomeTab tab;
  final bool selected;
  final VoidCallback onTap;
  final int count;
  final Skin? skin;
  final bool glass;

  @override
  Widget build(BuildContext context) {
    final row = _row();
    return Semantics(
      button: true,
      selected: selected,
      label: tab.label,
      value: count > 0 ? TabCount.label(count) : null,
      child: GestureDetector(
        key: ValueKey('home-tab-${tab.name}'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ExcludeSemantics(
          child: glass
              ? Stack(
                  children: [
                    if (selected && tab != HomeTab.post)
                      Positioned.fill(
                        child: Padding(
                          padding: const EdgeInsets.all(GlassBarTheme.pillInset),
                          child: DecoratedBox(
                            key: const ValueKey('home-tab-pill'),
                            decoration: ShapeDecoration(color: GlassBarTheme.pill, shape: const StadiumBorder()),
                          ),
                        ),
                      ),
                    Positioned(
                      top: GlassBarTheme.rowTop,
                      left: 0,
                      right: 0,
                      height: HomeTabBarTheme.height,
                      child: row,
                    ),
                  ],
                )
              : row,
        ),
      ),
    );
  }

  Widget _row() {
    final post = tab == HomeTab.post;
    final centre = post ? HomeTabBarTheme.postCentre : HomeTabBarTheme.iconCentre;
    final skin = this.skin;
    final pub = skin?.pubButton;
    final labelColour = skin == null
        ? (selected ? HomeTabBarTheme.selected : HomeTabBarTheme.label)
        : (selected ? skin.tailColorSelected! : skin.tailColor!);
    return Stack(
      clipBehavior: skin == null ? Clip.hardEdge : Clip.none,
      children: [
        if (skin == null || (post && pub == null))
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: centre * 2,
            child: Center(child: HomeTabIcon(tab, selected: selected)),
          )
        else if (pub != null && post)
          _box(
            centre: HomeTabBarTheme.skinPostCentre,
            width: HomeTabBarTheme.skinPostSize,
            height: HomeTabBarTheme.skinPostSize,
            child: SkinPicture(pub),
          )
        else if (tab.skinIcon case final index?)
          _box(
            centre: HomeTabBarTheme.skinIconCentre,
            width: HomeTabBarTheme.skinIconWidth,
            height: HomeTabBarTheme.skinIconHeight,
            child: SkinTabIcon(
              icon: skin.tailIcons[index],
              selectedIcon: skin.tailIconsSelected[index],
              selected: selected,
              loop: skin.equip.colors.tailIconCycle,
              rise: skin.equip.colors.tailIconAnimated,
            ),
          ),
        if (!post)
          Positioned(
            top: HomeTabBarTheme.labelTop,
            left: 0,
            right: 0,
            child: Text(
              tab.label,
              textAlign: TextAlign.center,
              maxLines: 1,
              style: TextStyle(fontSize: HomeTabBarTheme.labelText, color: labelColour),
            ),
          ),
        if (count > 0)
          Positioned(
            top: skin == null ? MessageTabTheme.countStockTop : MessageTabTheme.countDressedTop,
            left: 0,
            right: 0,
            child: Center(
              child: Transform.translate(
                offset: const Offset(MessageTabTheme.countRight, 0),
                child: FractionalTranslation(
                  translation: const Offset(0, -0.5),
                  child: TabCount(count, key: ValueKey('home-tab-${tab.name}-count')),
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// A dressed picture's box, centred on the slot's column [centre] pt under the bar's top.
  Widget _box({required double centre, required double width, required double height, required Widget child}) =>
      Positioned(
        key: ValueKey('home-tab-${tab.name}-skin'),
        top: centre - height / 2,
        left: 0,
        right: 0,
        height: height,
        child: Center(
          child: SizedBox(width: width, height: height, child: child),
        ),
      );
}

/// A red count as 211 draws it on a place of the bar: white numbers on a red stadium in a white ring, 99+ past 99;
/// nothing at 0. 消息's entries and sessions draw it too.
class TabCount extends StatelessWidget {
  const TabCount(this.count, {super.key});

  final int count;

  static String label(int count) => count > 99 ? '99+' : '$count';

  @override
  Widget build(BuildContext context) {
    if (count <= 0) return const SizedBox.shrink();
    return DecoratedBox(
      decoration: ShapeDecoration(color: MessageTabTheme.countRim, shape: const StadiumBorder()),
      child: Padding(
        padding: const EdgeInsets.all(MessageTabTheme.countRing),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minWidth: MessageTabTheme.count,
            minHeight: MessageTabTheme.count,
            maxHeight: MessageTabTheme.count,
          ),
          child: DecoratedBox(
            decoration: ShapeDecoration(color: MessageTabTheme.countFill, shape: const StadiumBorder()),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: MessageTabTheme.countPadX),
              child: Center(
                widthFactor: 1,
                child: Text(
                  label(count),
                  maxLines: 1,
                  softWrap: false,
                  style: TextStyle(
                    fontFamily: BiliFonts.family,
                    fontFamilyFallback: BiliFonts.fallback,
                    fontSize: MessageTabTheme.countText,
                    fontWeight: MessageTabTheme.countWeight,
                    height: MessageTabTheme.count / MessageTabTheme.countText,
                    leadingDistribution: TextLeadingDistribution.even,
                    color: MessageTabTheme.countInk,
                    letterSpacing: 0,
                    decoration: TextDecoration.none,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
